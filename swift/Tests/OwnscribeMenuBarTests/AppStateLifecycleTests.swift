import XCTest
@testable import OwnscribeCapture
@testable import OwnscribeMenuBar

private struct RunnerBoom: Error {}

@MainActor
private final class GatedRunner: PipelineRunning {
    final class Run {
        let arguments: [String]
        var continuation: CheckedContinuation<Void, Error>?
        var isFinished = false

        init(arguments: [String]) {
            self.arguments = arguments
        }
    }

    private(set) var runs: [Run] = []
    private(set) var cancelCount = 0
    var gatedRunCount = Int.max

    nonisolated func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {
        try await gate(arguments)
    }

    nonisolated func cancel() {
        MainActor.assumeIsolated {
            cancelCount += 1
            finishAll(throwing: CancellationError())
        }
    }

    private func gate(_ arguments: [String]) async throws {
        let run = Run(arguments: arguments)
        runs.append(run)
        if runs.count > gatedRunCount { return }
        try await withCheckedThrowingContinuation { run.continuation = $0 }
    }

    func release(_ index: Int, error: Error? = nil) {
        guard runs.indices.contains(index), let continuation = runs[index].continuation else { return }
        runs[index].continuation = nil
        runs[index].isFinished = true
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }

    func finishAll(throwing error: Error? = nil) {
        for index in runs.indices { release(index, error: error) }
    }
}

private final class StartingCapture: SystemAudioCapturing {
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var micCapture: MicCapture?
    var startHostTime: UInt64 = 0
    var startDelay: UInt64 = 0
    var startError: Error?
    private(set) var stopCalls = 0

    func start() async throws {
        if startDelay > 0 { try await Task.sleep(nanoseconds: startDelay) }
        if let startError { throw startError }
    }

    func stop() { stopCalls += 1 }
}

@MainActor
final class AppStateLifecycleTests: XCTestCase {
    private var home: URL!
    private var outputDir: URL { home.appendingPathComponent("clew") }

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("lifecycle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: home)
    }

    private func makeState(
        muteDevice: AudioMuteDevice = ScriptedMuteDevice(),
        runnerFactory: @escaping () -> PipelineRunning?
    ) -> AppState {
        let state = AppState(
            homeDir: home,
            muteDevice: muteDevice,
            terminationSignals: TerminationSignalHandlers(
                makeSource: { _ in InertTerminationSource() },
                ignoreDefaultDisposition: { _ in },
                onTerminate: {}),
            clock: FakeRecordingClock())
        state.isMicCaptureEnabled = false
        state.micCaptureFactory = { nil }
        state.systemCaptureFactory = { _ in StartingCapture() }
        state.pipelineRunnerFactory = runnerFactory
        return state
    }

    private func makeMeeting(_ name: String) throws -> URL {
        let directory = outputDir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: directory.appendingPathComponent("recording.wav"))
        return directory
    }

    private func writeTranscript(in directory: URL) throws {
        try Data("# transcript".utf8).write(to: directory.appendingPathComponent("transcript.md"))
    }

    private func waitUntil(_ what: String, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("timed out waiting for \(what)")
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    private func hasTranscript(_ directory: URL, in state: AppState) -> Bool? {
        state.recentMeetings.first { $0.directory.lastPathComponent == directory.lastPathComponent }?.hasTranscript
    }

    func testAPipelineThatFinishesWhileTheNextMeetingRecordsStillRefreshesTheLibrary() async throws {
        let first = try makeMeeting("2020-01-01_0900_first")
        let runner = GatedRunner()
        let state = makeState { runner }
        state.refreshRecentMeetings()
        let transcription = Task { await state.retranscribe(directory: first, modelID: "qwen3-asr-1.7b") }
        try await waitUntil("the first pipeline to start") { runner.runs.count == 1 }
        await state.toggleRecording()
        XCTAssertTrue(state.isRecording, "precondition: the next meeting is recording")
        try writeTranscript(in: first)

        runner.release(0)
        await transcription.value

        XCTAssertEqual(
            hasTranscript(first, in: state), true,
            "The completion was dropped because the phase was .recording: the Library kept showing a meeting without transcript until some unrelated refresh")
        XCTAssertTrue(state.isRecording, "a finishing pipeline must never overwrite the recording phase")
    }

    func testAPipelineThatFailsWhileTheNextMeetingRecordsIsShownOnceTheRecordingHasBeenProcessed() async throws {
        let first = try makeMeeting("2020-01-01_0900_first")
        let runner = GatedRunner()
        runner.gatedRunCount = 1
        let state = makeState { runner }
        let transcription = Task { await state.retranscribe(directory: first, modelID: "qwen3-asr-1.7b") }
        try await waitUntil("the first pipeline to start") { runner.runs.count == 1 }
        await state.toggleRecording()

        runner.release(0, error: RunnerBoom())
        await transcription.value
        XCTAssertTrue(state.isRecording, "the failure must not interrupt the recording display")

        await state.toggleRecording()

        guard case .failed(let message) = state.phase else {
            return XCTFail("the first meeting's failure vanished without a trace; phase is \(state.phase)")
        }
        XCTAssertTrue(message.contains("La transcription a échoué."), message)
    }

    func testAPipelineThatEndsWhileAnotherIsStillProcessingDoesNotDeclareTheWorkDone() async throws {
        let first = try makeMeeting("2020-01-01_0900_first")
        let runner = GatedRunner()
        let state = makeState { runner }
        let transcription = Task { await state.retranscribe(directory: first, modelID: "qwen3-asr-1.7b") }
        try await waitUntil("the first pipeline to start") { runner.runs.count == 1 }
        await state.toggleRecording()
        let stopping = Task { await state.toggleRecording() }
        try await waitUntil("the second pipeline to start") { runner.runs.count == 2 }
        let second = try XCTUnwrap(state.activeMeetingDirectory)
        try writeTranscript(in: first)
        try writeTranscript(in: second)

        runner.release(0)
        await transcription.value

        guard case .processing = state.phase else {
            runner.finishAll()
            return XCTFail("the second meeting is still being transcribed; phase is \(state.phase)")
        }

        runner.release(1)
        await stopping.value

        XCTAssertEqual(state.phase, .done(directory: second))
        XCTAssertEqual(hasTranscript(second, in: state), true, "the last pipeline to finish was dropped because the phase had already gone terminal")
        XCTAssertEqual(hasTranscript(first, in: state), true)
    }

    func testAnnulerReachesTheRunnerThatOwnsTheChildEvenAfterTheRunnerWasRefreshed() async throws {
        let first = try makeMeeting("2020-01-01_0900_first")
        var runners: [GatedRunner] = []
        let state = makeState {
            let runner = GatedRunner()
            runners.append(runner)
            return runner
        }
        let transcription = Task { await state.retranscribe(directory: first, modelID: "qwen3-asr-1.7b") }
        try await waitUntil("the pipeline to start") { runners.contains { !$0.runs.isEmpty } }
        let owner = try XCTUnwrap(runners.first { !$0.runs.isEmpty })

        state.refreshCliAvailability()
        state.cancelProcessing()

        let cancelCount = owner.cancelCount
        runners.forEach { $0.finishAll() }
        await transcription.value
        XCTAssertEqual(
            cancelCount, 1,
            "The Library window refreshes the CLI on every appearance: the fresh runner owns no child, so Annuler said idle while the transcription kept running")
        XCTAssertEqual(state.phase, .idle)
    }

    func testAnnulerCancelsEveryPipelineStillInFlight() async throws {
        let first = try makeMeeting("2020-01-01_0900_first")
        var runners: [GatedRunner] = []
        let state = makeState {
            let runner = GatedRunner()
            runners.append(runner)
            return runner
        }
        let transcription = Task { await state.retranscribe(directory: first, modelID: "qwen3-asr-1.7b") }
        try await waitUntil("the first pipeline to start") { runners.contains { !$0.runs.isEmpty } }
        await state.toggleRecording()
        let stopping = Task { await state.toggleRecording() }
        try await waitUntil("the second pipeline to start") { runners.filter { !$0.runs.isEmpty }.count == 2 }

        state.cancelProcessing()

        let counts = runners.filter { !$0.runs.isEmpty }.map(\.cancelCount)
        runners.forEach { $0.finishAll() }
        await transcription.value
        await stopping.value
        XCTAssertEqual(counts.filter { $0 == 1 }.count, 2, "both children must be cancelled, not only the last runner created: \(counts)")
    }

    func testTwoRecordButtonPressesAtOnceStartExactlyOneCapture() async throws {
        let state = makeState { GatedRunner() }
        var created: [StartingCapture] = []
        state.systemCaptureFactory = { _ in
            let capture = StartingCapture()
            capture.startDelay = 200_000_000
            created.append(capture)
            return capture
        }

        async let first: Void = state.toggleRecording()
        async let second: Void = state.toggleRecording()
        _ = await (first, second)

        XCTAssertEqual(
            created.count, 1,
            "A double click built two taps; the second recording was orphaned and nothing could ever stop it")
        XCTAssertTrue(state.isRecording)
        XCTAssertEqual(
            state.inFlightMeetingDirectories.count, 1,
            "The refused second press cleared the live recording's folder from the busy list, so the Library would have let the user trash a meeting being recorded")
    }

    func testAFailedRecordingStartLeavesNoMicrophoneRunning() async {
        let state = makeState { GatedRunner() }
        let mic = HardwareFreeMic()
        let capture = StartingCapture()
        capture.startError = RunnerBoom()
        state.isMicCaptureEnabled = true
        state.micCaptureFactory = { mic }
        state.systemCaptureFactory = { _ in capture }

        await state.toggleRecording()

        guard case .failed = state.phase else { return XCTFail("phase is \(state.phase)") }
        XCTAssertEqual(mic.stopCalls, 1, "the mic started before the system capture failed and was never stopped")
        XCTAssertEqual(capture.stopCalls, 1)
    }

    func testAFailedRecordingStartLeavesNoGhostMeetingFolderInTheLibrary() async throws {
        let state = makeState { GatedRunner() }
        let capture = StartingCapture()
        capture.startError = RunnerBoom()
        state.systemCaptureFactory = { path in
            FileManager.default.createFile(atPath: path, contents: Data())
            return capture
        }

        await state.toggleRecording()

        guard case .failed = state.phase else { return XCTFail("phase is \(state.phase)") }
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: outputDir.path), [],
            "Every folder in the output directory is a meeting: a start refused by a permission left an empty one in the Library")
        XCTAssertTrue(state.recentMeetings.isEmpty)
    }

    func testAFailedRecordingStartKeepsAMeetingFolderThatHoldsAnythingElse() async throws {
        let state = makeState { GatedRunner() }
        let capture = StartingCapture()
        capture.startError = RunnerBoom()
        var meetingFolder: URL?
        state.systemCaptureFactory = { path in
            let folder = URL(fileURLWithPath: path).deletingLastPathComponent()
            meetingFolder = folder
            FileManager.default.createFile(atPath: folder.appendingPathComponent("notes.txt").path, contents: Data("keep".utf8))
            return capture
        }

        await state.toggleRecording()

        let folder = try XCTUnwrap(meetingFolder)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: folder.appendingPathComponent("notes.txt").path),
            "Cleaning up a failed start may only remove a folder that is empty, never one that holds user files")
    }

    func testAnUnverifiedMuteIsAppliedToTheMicOfARecordingStartedAfterwards() async {
        let device = ScriptedMuteDevice()
        device.refuseSet = true
        let state = makeState(muteDevice: device) { GatedRunner() }
        state.toggleMasterMute()
        XCTAssertEqual(state.muteIndicator, .mutedUnverified, "precondition: only the local fallback is muting")
        let mic = HardwareFreeMic()
        state.isMicCaptureEnabled = true
        state.micCaptureFactory = { mic }

        await state.toggleRecording()

        XCTAssertTrue(state.isRecording)
        XCTAssertTrue(
            mic.isMuted,
            "The indicator said muted while the new recording's mic track was live: the local mute was only applied at toggle time")
    }

    func testARefusedUnmuteDoesNotMuteTheMicOfARecordingStartedAfterwards() async {
        let device = ScriptedMuteDevice()
        let state = makeState(muteDevice: device) { GatedRunner() }
        state.toggleMasterMute()
        device.refuseSet = true
        state.toggleMasterMute()
        XCTAssertEqual(state.muteIndicator, .mutedUnverified, "precondition: the unmute was refused and the hardware is still muted")
        let mic = HardwareFreeMic()
        state.isMicCaptureEnabled = true
        state.micCaptureFactory = { mic }

        await state.toggleRecording()

        XCTAssertFalse(mic.isMuted, "the user asked to be live; only a refused MUTE may be carried to the recording")
    }

    func testStartingARecordingReadsTheMuteStateFromTheHardware() async {
        let device = ScriptedMuteDevice()
        let state = makeState(muteDevice: device) { GatedRunner() }
        state.toggleMasterMute()
        XCTAssertEqual(state.muteIndicator, .mutedVerified)
        _ = device.setInputMute(false)

        await state.toggleRecording()

        XCTAssertEqual(state.muteIndicator, .notMuted, "the hardware was unmuted elsewhere before the recording began")
    }

    func testQuittingWhileRecordingStopsBothCapturesInsteadOfLeavingUnfinalizedFiles() async {
        let state = makeState { GatedRunner() }
        let mic = HardwareFreeMic()
        let capture = StartingCapture()
        state.isMicCaptureEnabled = true
        state.micCaptureFactory = { mic }
        state.systemCaptureFactory = { _ in capture }
        await state.toggleRecording()
        XCTAssertTrue(state.isRecording, "precondition")

        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: NSApplication.shared)

        XCTAssertEqual(
            capture.stopCalls, 1,
            "Cmd+Q, the signals and the Quit button all end in willTerminate; a WAV never released keeps a 0-frame header and the whole meeting is lost")
        XCTAssertEqual(mic.stopCalls, 1)
        XCTAssertFalse(state.isRecording)
    }

    func testQuittingWithNothingRecordingStopsNothing() async {
        let state = makeState { GatedRunner() }
        let capture = StartingCapture()
        state.systemCaptureFactory = { _ in capture }

        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: NSApplication.shared)

        XCTAssertEqual(capture.stopCalls, 0)
        XCTAssertFalse(state.isRecording)
    }

    func testTheQuitButtonUnmutesStopsTheRecordingThenTerminates() async {
        let device = ScriptedMuteDevice()
        let state = makeState(muteDevice: device) { GatedRunner() }
        let capture = StartingCapture()
        state.systemCaptureFactory = { _ in capture }
        state.toggleMasterMute()
        await state.toggleRecording()
        var events: [String] = []
        state.presentMuteNotRestoredAlert = { _ in events.append("alert") }
        state.terminateApplication = {
            events.append("terminate:unmuted=\(!device.hardwareMuted):stopped=\(capture.stopCalls)")
        }

        state.quitApplication()

        XCTAssertEqual(events, ["terminate:unmuted=true:stopped=1"])
    }

    func testAQuitThatCannotUnmuteTellsTheUserInFrenchBeforeTheAppGoes() {
        let device = ScriptedMuteDevice()
        let state = makeState(muteDevice: device) { GatedRunner() }
        state.toggleMasterMute()
        device.refuseSet = true
        var events: [String] = []
        state.presentMuteNotRestoredAlert = { warning in events.append("alert:\(warning.headline)|\(warning.detail)") }
        state.terminateApplication = { events.append("terminate") }

        state.quitApplication()

        XCTAssertEqual(events.count, 2, "\(events)")
        XCTAssertTrue(events.first?.hasPrefix("alert:Le micro reste coupé.|") == true, "\(events)")
        XCTAssertTrue(events.first?.contains("Réglages Système › Son › Entrée") == true, "\(events)")
        XCTAssertEqual(events.last, "terminate")
    }
}

final class AppStateLifecycleWiringTests: XCTestCase {
    func testTheQuitMenuItemGoesThroughQuitApplication() throws {
        let file = try SourceGuard.text("MenuBarContentView.swift")
        let quit = try SourceGuard.block(after: "Button(\"Quitter Clew\")", in: file)

        XCTAssertTrue(quit.contains("appState.quitApplication()"), "the menu item is the one exit path that can still show an alert; it must not terminate directly")
        XCTAssertFalse(quit.contains("terminate("))
    }

    func testTheProductionDefaultsReachTheRealAlertAndTheRealTermination() throws {
        let state = try SourceGuard.text("AppState.swift")
        let terminate = try SourceGuard.block(after: "var terminateApplication: () -> Void =", in: state)
        let alert = try SourceGuard.block(after: "var presentMuteNotRestoredAlert: (MuteWarning) -> Void =", in: state)

        XCTAssertTrue(terminate.contains("NSApplication.shared.terminate(nil)"), "every test injects its own terminate; a no-op default would leave the Quit item inert")
        XCTAssertTrue(alert.contains("NSAlert()"))
        XCTAssertTrue(alert.contains("runModal()"))
    }

    func testThePopoverRereadsTheMicrophoneStateEachTimeItOpens() throws {
        let file = try SourceGuard.text("MenuBarContentView.swift")

        XCTAssertTrue(file.contains("appState.refreshMuteStateFromHardware()"), "the mute indicator is a cache; opening the popover is the moment a user looks at it")
    }
}
