import AppKit
import Foundation
import OSLog
import OwnscribeCapture

@MainActor
@Observable
public final class AppState {
    public enum Phase: Equatable {
        case idle
        case recording(startedAt: Date)
        case processing(step: String, fraction: Double?, detail: String? = nil)
        case done(directory: URL)
        case failed(String)

        public var isRecording: Bool {
            if case .recording = self { return true }
            return false
        }
    }

    public private(set) var phase: Phase = .idle {
        didSet {
            guard phase != oldValue else { return }
            AppLogger.recording.info("Phase transition: \(oldValue.logDescription()) -> \(self.phase.logDescription())")
            if case .failed(let message) = phase {
                AppLogger.recording.error("Recording failed: \(message)")
            }
            syncClock(from: oldValue)
        }
    }
    public private(set) var recentMeetings: [MeetingSummary] = []
    public private(set) var isMuted: Bool = false
    public private(set) var muteIndicator: MuteIndicator = .notMuted
    public private(set) var clockNow: Date = Date()
    public private(set) var requestedMeetingFolder: String?
    private var muteFailure: MuteFailure?

    private var liveRecordingMuteState: MuteRecordingState {
        MuteRecordingState(isLive: recordingController.isRecording, micLocallyMuted: recordingController.isLocalMicMuted)
    }

    var muteWarningContent: MuteWarning? {
        muteFailure.map { MuteWording.warning(for: $0, recording: liveRecordingMuteState) }
    }

    public var muteWarning: String? {
        muteWarningContent?.text
    }

    var unmuteOnQuitAttempts = 3
    private var appOwnsMute = false
    private var isStartingRecording = false

    private let recordingController = RecordingController()
    private let muteDevice: AudioMuteDevice
    private let hotKeyRegistration = GlobalHotKeyRegistration()
    private let terminationSignals: TerminationSignalHandlers
    private let clock: any RecordingClockTicking
    private let homeDir: URL
    private var pipelineRunner: PipelineRunning?

    public init(
        homeDir: URL = HomeDirectory.resolve(),
        muteDevice: AudioMuteDevice = DefaultInputAudioMuteDevice(),
        terminationSignals: TerminationSignalHandlers? = nil,
        clock: (any RecordingClockTicking)? = nil
    ) {
        self.homeDir = homeDir
        self.muteDevice = muteDevice
        self.terminationSignals = terminationSignals ?? TerminationSignalHandlers()
        self.clock = clock ?? SystemRecordingClock()
        self.pipelineRunner = PipelineRunner.makeDefault(homeDir: homeDir)
        seedMuteStateFromHardware()
        applyConfigSettings()
        refreshRecentMeetings()
        registerMuteHotKey()
        registerTerminationObserver()
        registerTerminationSignalHandlers()
    }

    private func seedMuteStateFromHardware() {
        guard let hardwareMuted = muteDevice.readInputMute() else {
            isMuted = false
            muteIndicator = .notMuted
            appOwnsMute = false
            return
        }

        isMuted = hardwareMuted
        muteIndicator = hardwareMuted ? .mutedVerified : .notMuted
        appOwnsMute = false
    }

    private func applyConfigSettings() {
        let configPath = homeDir.appendingPathComponent(".config/clew/config.toml")
        let configText = try? String(contentsOf: configPath, encoding: .utf8)
        let audioSettings = OwnscribeConfigReader.parseAudioSettings(fromTOML: configText)
        recordingController.enableMic = audioSettings.mic
        recordingController.silenceTimeout = audioSettings.silenceTimeout
        recordingController.onSilenceTimeout = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.stopRecordingIfStillRecording()
            }
        }
    }

    private func stopRecordingIfStillRecording() async {
        guard case .recording = phase else { return }
        await stopRecordingAndProcess()
    }

    private func registerMuteHotKey() {
        _ = hotKeyRegistration.register(.defaultMuteToggle) { [weak self] in
            Task { @MainActor [weak self] in
                self?.toggleMasterMute()
            }
        }
    }

    private func registerTerminationObserver() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restoreUnmutedOnQuit()
                self?.finalizeRecordingOnQuit()
            }
        }
    }

    private func registerTerminationSignalHandlers() {
        terminationSignals.register { [weak self] in
            self?.restoreUnmutedOnQuit()
        }
    }

    public func refreshMuteStateFromHardware() {
        guard let hardwareMuted = muteDevice.readInputMute() else { return }
        guard muteIndicator != .mutedUnverified, hardwareMuted != isMuted else { return }

        AppLogger.mute.info("Mute state re-read from hardware: \(hardwareMuted)")
        isMuted = hardwareMuted
        muteIndicator = hardwareMuted ? .mutedVerified : .notMuted
        if !hardwareMuted { appOwnsMute = false }
    }

    public func toggleMasterMute() {
        refreshMuteStateFromHardware()
        let requestedMuted = !isMuted
        AppLogger.mute.info("Mute toggle requested: \(requestedMuted)")

        let ledger = MuteWriteLedger(muteDevice)
        let outcome = applyMasterMute(requestedMuted, device: ledger) { [weak self] muted in
            self?.recordingController.setLocalMicMute(muted)
        }

        let verified = !outcome.usedLocalFallback
        let hardwareReadback = muteDevice.readInputMute()
        AppLogger.mute.info("Mute outcome: requested=\(requestedMuted), display=\(outcome.displayMuted), verified=\(verified)")

        let refusedUnmuteOnMutedHardware = !requestedMuted && !verified && hardwareReadback == true
        isMuted = refusedUnmuteOnMutedHardware || outcome.displayMuted
        muteFailure = outcome.failure
        muteIndicator = refusedUnmuteOnMutedHardware ? .mutedUnverified : indicator(for: outcome)
        appOwnsMute = MuteOwnership.ownsMute(
            afterRequestingMuted: requestedMuted,
            setAccepted: ledger.lastSetAccepted,
            hardwareReadback: hardwareReadback,
            previouslyOwned: appOwnsMute)
        AppLogger.mute.info("Mute ownership: appOwnsMute=\(self.appOwnsMute)")
    }

    private func indicator(for outcome: MasterMuteOutcome) -> MuteIndicator {
        guard outcome.displayMuted else { return .notMuted }
        return outcome.usedLocalFallback ? .mutedUnverified : .mutedVerified
    }

    private func syncClock(from previous: Phase) {
        switch (previous.isRecording, phase.isRecording) {
        case (false, true):
            clockNow = Date()
            clock.start { [weak self] date in self?.clockNow = date }
        case (true, false):
            clock.stop()
        default:
            break
        }
    }

    public func requestMeeting(folderName: String) {
        requestedMeetingFolder = folderName
    }

    public func consumeRequestedMeeting() {
        requestedMeetingFolder = nil
    }

    @discardableResult
    public func restoreUnmutedOnQuit() -> Bool {
        guard appOwnsMute else {
            AppLogger.mute.info("restoreUnmutedOnQuit: skipped (isMuted=\(self.isMuted), appOwnsMute=\(self.appOwnsMute))")
            return true
        }

        AppLogger.mute.info("restoreUnmutedOnQuit: attempting unmute with \(self.unmuteOnQuitAttempts) attempts")

        for attempt in 1...unmuteOnQuitAttempts {
            let outcome = applyMasterMute(false, device: MuteWriteLedger(muteDevice)) { [weak self] muted in
                self?.recordingController.setLocalMicMute(muted)
            }
            if !outcome.usedLocalFallback {
                isMuted = false
                muteIndicator = .notMuted
                muteFailure = nil
                appOwnsMute = false
                AppLogger.mute.info("restoreUnmutedOnQuit: succeeded on attempt \(attempt)")
                return true
            }
            AppLogger.mute.warning("restoreUnmutedOnQuit: attempt \(attempt) failed")
            muteFailure = outcome.failure
        }

        let failureMessage = "[MUTE_NOT_RESTORED] \(MuteWording.notRestoredOnQuit.text)\n"
        AppLogger.mute.fault("restoreUnmutedOnQuit: FAILED after all attempts")
        FileHandle.standardError.write(Data(failureMessage.utf8))
        return false
    }

    var presentMuteNotRestoredAlert: (MuteWarning) -> Void = { warning in
        NSApplication.shared.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = warning.headline
        alert.informativeText = warning.detail
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    var terminateApplication: () -> Void = { NSApplication.shared.terminate(nil) }

    public func quitApplication() {
        let unmuted = restoreUnmutedOnQuit()
        finalizeRecordingOnQuit()
        if !unmuted {
            presentMuteNotRestoredAlert(MuteWording.notRestoredOnQuit)
        }
        terminateApplication()
    }

    func finalizeRecordingOnQuit() {
        guard recordingController.isRecording else { return }
        AppLogger.recording.info("Quit during a recording: stopping the captures so the files are finalized")
        let stopped = Result { try recordingController.stop() }
        recordingDirectory = nil
        if case .failure(let error) = stopped {
            AppLogger.recording.error("Recording stop on quit failed: \(String(describing: error))")
        }
        phase = .idle
    }

    public var outputDir: URL {
        let configPath = homeDir.appendingPathComponent(".config/clew/config.toml")
        let configText = try? String(contentsOf: configPath, encoding: .utf8)
        return OwnscribeConfigReader.resolvedOutputDir(configText: configText, homeDir: homeDir)
    }

    public var isCliAvailable: Bool {
        pipelineRunner != nil
    }

    public var audioDir: URL {
        let configPath = homeDir.appendingPathComponent(".config/clew/config.toml")
        let configText = try? String(contentsOf: configPath, encoding: .utf8)
        return OwnscribeConfigReader.resolvedAudioDir(configText: configText, homeDir: homeDir)
    }

    var trashItem: MeetingTrash.TrashItem = MeetingTrash.systemTrash
    private var recordingDirectory: URL?
    private var pipelineDirectories: [URL] = []
    private var inFlightRunners: [(directory: URL, runner: PipelineRunning)] = []
    private var deferredPipelineFailure: String?

    public var activeMeetingDirectory: URL? {
        pipelineDirectories.last
    }

    private var busyMeetingDirectories: [URL] {
        pipelineDirectories + [recordingDirectory].compactMap { $0 }
    }

    public var inFlightMeetingDirectories: [URL] {
        busyMeetingDirectories
    }

    public func deleteMeeting(directory: URL) -> MeetingTrash.Outcome {
        let outcome = MeetingTrash.trash(
            directory: directory,
            outputDir: outputDir,
            audioDir: audioDir,
            busyDirectories: busyMeetingDirectories,
            trashItem: trashItem)
        let timestamp = AppLogger.timestampPrefix(from: directory.lastPathComponent)
        AppLogger.library.info("Delete meeting requested: directory=\(timestamp, privacy: .public), outcome=\(outcome.logKind, privacy: .public)")
        refreshRecentMeetings()
        return outcome
    }

    public var isMicCaptureEnabled: Bool {
        get { recordingController.enableMic }
        set { recordingController.enableMic = newValue }
    }

    public var isRecording: Bool {
        phase.isRecording
    }

    var systemCaptureFactory: ((String) -> SystemAudioCapturing)? {
        get { recordingController.makeSystemCapture }
        set { recordingController.makeSystemCapture = newValue }
    }

    var micCaptureFactory: (() -> MicCapture?) {
        get { recordingController.makeMicCapture }
        set { recordingController.makeMicCapture = newValue }
    }

    var pipelineRunnerFactory: (() -> PipelineRunning?)? {
        didSet {
            if let factory = pipelineRunnerFactory {
                pipelineRunner = factory()
            }
        }
    }

    public var recordingControllerSilenceTimeout: TimeInterval {
        recordingController.silenceTimeout
    }

    public func refreshRecentMeetings() {
        let meetings = RecentTranscriptsStore.recentMeetings(in: outputDir)
        AppLogger.library.info("Refreshed recent meetings: found \(meetings.count) meetings")
        recentMeetings = RecordingFolderExclusion.meetings(meetings, excludingRecordingAt: recordingDirectory)
    }

    public func refreshCliAvailability() {
        if let factory = pipelineRunnerFactory {
            pipelineRunner = factory()
        } else {
            pipelineRunner = PipelineRunner.makeDefault(homeDir: homeDir)
        }

        if let runner = pipelineRunner as? PipelineRunner {
            AppLogger.pipeline.info("CLI binary found at: \(runner.binary.path, privacy: .public)")
        } else if pipelineRunner != nil {
            AppLogger.pipeline.info("CLI available via factory")
        } else {
            AppLogger.pipeline.warning("CLI binary not found")
        }
    }

    public func dismissFailure() {
        guard case .failed = phase else { return }
        phase = .idle
    }

    public func toggleRecording() async {
        guard !isStartingRecording else { return }
        switch phase {
        case .idle, .done, .failed, .processing:
            refreshCliAvailability()
            await startRecording()
        case .recording:
            await stopRecordingAndProcess()
        }
    }

    private func startRecording() async {
        isStartingRecording = true
        defer { isStartingRecording = false }
        refreshMuteStateFromHardware()

        let paths = MeetingOutputPaths(baseDir: outputDir)
        let micEnabled = recordingController.enableMic
        let silenceTimeout = recordingController.silenceTimeout

        let timestamp = AppLogger.timestampPrefix(from: paths.directory.lastPathComponent)
        AppLogger.recording.info("Starting recording: directory=\(timestamp, privacy: .public), micEnabled=\(micEnabled), silenceTimeout=\(silenceTimeout)s")

        recordingDirectory = paths.directory
        do {
            try paths.createDirectory()
            try await recordingController.start(outputPath: paths.recordingPath.path)
            carryAnUnverifiedMuteIntoTheNewRecording()
            phase = .recording(startedAt: Date())
        } catch {
            recordingDirectory = nil
            paths.removeDirectoryIfEmpty()
            AppLogger.recording.error("Recording start failed: \(String(describing: error))")
            phase = .failed(FailureWording.message(for: error, context: .recordingStart))
        }
    }

    private func carryAnUnverifiedMuteIntoTheNewRecording() {
        guard muteIndicator == .mutedUnverified, muteFailure?.requestedMuted == true else { return }
        recordingController.setLocalMicMute(true)
    }

    private func stopRecordingAndProcess() async {
        let stopped = Result { try recordingController.stop() }
        recordingDirectory = nil
        switch stopped {
        case .success(let recordingURL):
            await runPipeline(on: recordingURL)
        case .failure(let error):
            AppLogger.recording.error("Recording stop failed: \(String(describing: error))")
            phase = .failed(FailureWording.message(for: error, context: .recordingStop))
        }
    }

    public enum CancelDecision: Equatable {
        case cancel
        case refuse
    }

    static func cancelDecision(for currentPhase: Phase) -> CancelDecision {
        guard case .processing = currentPhase else { return .refuse }
        return .cancel
    }

    static func phaseAfterCancellation() -> Phase {
        .idle
    }

    public var isProcessing: Bool {
        Self.cancelDecision(for: phase) == .cancel
    }

    public func cancelProcessing() {
        guard Self.cancelDecision(for: phase) == .cancel else { return }

        AppLogger.pipeline.info("Cancellation requested by the user")
        for entry in inFlightRunners {
            entry.runner.cancel()
        }
        deferredPipelineFailure = nil
        phase = Self.phaseAfterCancellation()
    }

    static func terminalPhase(after currentPhase: Phase, completedWith directory: URL) -> Phase? {
        guard case .processing = currentPhase else { return nil }
        return .done(directory: directory)
    }

    static func terminalPhase(after currentPhase: Phase, failedWith error: String) -> Phase? {
        guard case .processing = currentPhase else { return nil }
        return .failed(error)
    }

    static func canRetranscribe(during currentPhase: Phase) -> Bool {
        switch currentPhase {
        case .recording, .processing: return false
        case .idle, .done, .failed: return true
        }
    }

    public var canRetranscribe: Bool {
        Self.canRetranscribe(during: phase)
    }

    public func retranscribe(directory: URL, modelID: String) async {
        guard Self.canRetranscribe(during: phase) else { return }
        refreshCliAvailability()
        AppLogger.pipeline.info("Retranscribe requested: model=\(modelID, privacy: .public)")
        await runPipeline(
            arguments: TranscriptionModelChoice.reprocessArguments(directory: directory, modelID: modelID),
            directory: directory)
    }

    public func nameVoice(directory: URL, label: String, name: String) async {
        guard Self.canRetranscribe(during: phase), SpeakerKind.classify(label).isNameable,
              case .valid(let cleaned) = VoiceNaming.validate(name) else { return }
        refreshCliAvailability()
        AppLogger.pipeline.info("Name voice requested")
        await runPipeline(
            arguments: VoiceNaming.arguments(directory: directory, label: label, name: cleaned),
            directory: directory)
    }

    private func runPipeline(on recordingURL: URL) async {
        let directory = recordingURL.deletingLastPathComponent()
        await runPipeline(arguments: ["resume", directory.path], directory: directory)
    }

    private func runPipeline(arguments: [String], directory: URL) async {
        guard let pipelineRunner else {
            phase = .failed(FailureWording.message(for: PipelineRunner.RunError.binaryNotFound, context: .pipeline))
            return
        }
        pipelineDirectories.append(directory)
        inFlightRunners.append((directory: directory, runner: pipelineRunner))
        defer {
            if let index = pipelineDirectories.firstIndex(of: directory) {
                pipelineDirectories.remove(at: index)
            }
            if let index = inFlightRunners.firstIndex(where: { $0.directory == directory }) {
                inFlightRunners.remove(at: index)
            }
        }
        phase = .processing(step: "starting", fraction: nil)

        let timestamp = AppLogger.timestampPrefix(from: directory.lastPathComponent)
        AppLogger.pipeline.info("Pipeline started: directory=\(timestamp, privacy: .public)")

        do {
            try await pipelineRunner.run(arguments: arguments) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handle(event)
                }
            }
            AppLogger.pipeline.info("Pipeline completed: directory=\(timestamp, privacy: .public)")
            refreshRecentMeetings()
            settlePipelineEnd(directory: directory, failure: nil)
        } catch {
            AppLogger.pipeline.error("Pipeline failed: \(String(describing: error))")
            refreshRecentMeetings()
            settlePipelineEnd(directory: directory, failure: FailureWording.message(for: error, context: .pipeline))
        }
    }

    struct PipelineSettlement: Equatable {
        let phase: Phase?
        let deferredFailure: String?
    }

    static func pipelineSettlement(
        currentPhase: Phase,
        directory: URL,
        failure: String?,
        otherPipelinesInFlight: Bool,
        deferredFailure: String?
    ) -> PipelineSettlement {
        let isStillWorking: Bool
        switch currentPhase {
        case .processing, .recording: isStillWorking = true
        case .idle, .done, .failed: isStillWorking = false
        }

        if otherPipelinesInFlight || currentPhase.isRecording {
            let remembered = (failure != nil && isStillWorking) ? failure : deferredFailure
            return PipelineSettlement(phase: nil, deferredFailure: remembered)
        }

        if let failureToShow = failure ?? deferredFailure,
           let failed = terminalPhase(after: currentPhase, failedWith: failureToShow) {
            return PipelineSettlement(phase: failed, deferredFailure: nil)
        }
        if let done = terminalPhase(after: currentPhase, completedWith: directory) {
            return PipelineSettlement(phase: done, deferredFailure: nil)
        }
        return PipelineSettlement(phase: nil, deferredFailure: deferredFailure)
    }

    private func settlePipelineEnd(directory: URL, failure: String?) {
        let settlement = Self.pipelineSettlement(
            currentPhase: phase,
            directory: directory,
            failure: failure,
            otherPipelinesInFlight: pipelineDirectories.count > 1,
            deferredFailure: deferredPipelineFailure)
        deferredPipelineFailure = settlement.deferredFailure
        if let nextPhase = settlement.phase {
            phase = nextPhase
        }
    }

    internal func handle(_ event: ProgressEvent) {
        guard case .processing(let currentStep, let currentFraction, _) = phase else { return }

        AppLogger.pipeline.debug("Pipeline progress: event=\(event.event.rawValue, privacy: .public), step=\(event.step, privacy: .public)")

        switch event.event {
        case .begin, .update:
            phase = .processing(step: event.step, fraction: event.fraction, detail: nil)
        case .detail:
            phase = .processing(step: currentStep, fraction: currentFraction, detail: event.detail)
        case .complete, .fail:
            break
        }
    }
}
