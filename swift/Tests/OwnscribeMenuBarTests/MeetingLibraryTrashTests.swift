import XCTest
@testable import OwnscribeMenuBar
@testable import OwnscribeCapture

private final class StillMuteDevice: AudioMuteDevice {
    func isBluetooth() -> Bool { false }
    func setInputMute(_ muted: Bool) -> Bool { true }
    func readInputMute() -> Bool? { false }
    func nominalSampleRate() -> Double? { nil }
}

@MainActor
private final class TrashTestSignalSource: TerminationSignalSource {
    func setHandler(_ handler: @escaping () -> Void) {}
    func begin() {}
}

private final class TrashTestSystemCapture: SystemAudioCapturing {
    struct StartRefused: Error {}

    var micCapture: MicCapture?
    var silenceTimeout: TimeInterval = 0
    var onSilenceTimeout: (() -> Void)?
    var startHostTime: UInt64 = 0
    let failsToStart: Bool

    init(failsToStart: Bool = false) {
        self.failsToStart = failsToStart
    }

    func start() async throws {
        if failsToStart { throw StartRefused() }
    }

    func stop() {}
}

@MainActor
private func makeIsolatedAppState(home: URL, captureFailsToStart: Bool = false) -> AppState {
    let state = AppState(
        homeDir: home,
        muteDevice: StillMuteDevice(),
        terminationSignals: TerminationSignalHandlers(
            makeSource: { _ in TrashTestSignalSource() },
            ignoreDefaultDisposition: { _ in },
            onTerminate: {}))
    state.systemCaptureFactory = { _ in TrashTestSystemCapture(failsToStart: captureFailsToStart) }
    state.isMicCaptureEnabled = false
    state.micCaptureFactory = { nil }
    return state
}

private final class TrashSpy {
    var trashed: [String] = []
    var failOn: Set<String> = []

    func trash(_ url: URL) throws -> URL? {
        if failOn.contains(url.lastPathComponent + "@" + url.deletingLastPathComponent().lastPathComponent) {
            throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "disk said no"])
        }
        trashed.append(url.standardizedFileURL.path)
        return nil
    }
}

private final class RunsOnceDuringRunRunner: PipelineRunning {
    private let duringFirstRun: @MainActor () async -> Void
    private var hasRun = false

    init(duringFirstRun: @escaping @MainActor () async -> Void) {
        self.duringFirstRun = duringFirstRun
    }

    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {
        guard !hasRun else { return }
        hasRun = true
        await Task.yield()
        await duringFirstRun()
    }

    func cancel() {}
}

@MainActor
final class LibraryShowsEveryMeetingTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("library-all-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testTheLibraryListsMeetingsOlderThanTheTenMostRecent() throws {
        let library = home.appendingPathComponent("clew")
        for day in 1...14 {
            let dir = library.appendingPathComponent(String(format: "2026-10-%02d_0930", day))
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try "# Transcript".write(to: dir.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)
        }

        let state = makeIsolatedAppState(home: home)
        state.refreshRecentMeetings()

        XCTAssertEqual(
            state.recentMeetings.count, 14,
            "The user could not see any meeting older than the 10 most recent: refreshRecentMeetings() used recentMeetings(limit: 10). The Library must list the whole archive; only the menu bar trims to 5.")
        XCTAssertEqual(state.recentMeetings.last?.directory.lastPathComponent, "2026-10-01_0930")
    }
}

final class MeetingTrashTests: XCTestCase {
    private var root: URL!
    private var library: URL!
    private var audio: URL!
    private let spy = TrashSpy()

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("meeting-trash-\(UUID().uuidString)")
        library = root.appendingPathComponent("clew")
        audio = root.appendingPathComponent("audio")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func makeMeeting(_ name: String, in base: URL, files: [String] = ["transcript.md", "recording.wav"]) throws -> URL {
        let dir = base.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for file in files {
            try Data("x".utf8).write(to: dir.appendingPathComponent(file))
        }
        return dir
    }

    private func trash(_ dir: URL, audioDir: URL? = nil, busy: URL? = nil) -> MeetingTrash.Outcome {
        MeetingTrash.trash(
            directory: dir, outputDir: library, audioDir: audioDir ?? library, busyDirectories: busy.map { [$0] } ?? [],
            trashItem: spy.trash)
    }

    func testAFinishedMeetingFolderGoesToTheTrash() throws {
        let dir = try makeMeeting("2026-11-05_0931", in: library)

        let outcome = trash(dir)

        XCTAssertEqual(outcome, .trashed(count: 1))
        XCTAssertEqual(spy.trashed, [dir.standardizedFileURL.path])
    }

    func testASeparateAudioFolderIsTrashedWithTheTranscript() throws {
        let dir = try makeMeeting("2026-11-05_0931", in: library, files: ["transcript.md"])
        let audioDir = try makeMeeting("2026-11-05_0931", in: audio, files: ["recording.wav", "mic.wav"])

        let outcome = trash(dir, audioDir: audio)

        XCTAssertEqual(
            outcome, .trashed(count: 2),
            "With [output] audio_dir set, the recordings live in <audio_dir>/<meeting>. Trashing only the transcript would leave the user's voice on disk after they asked to delete the meeting.")
        XCTAssertEqual(Set(spy.trashed), [dir.standardizedFileURL.path, audioDir.standardizedFileURL.path])
    }

    func testAnotherMeetingsAudioIsNeverTouched() throws {
        let dir = try makeMeeting("2026-11-05_0931", in: library)
        try makeMeeting("2026-11-06_1000", in: audio, files: ["recording.wav"])

        let outcome = trash(dir, audioDir: audio)

        XCTAssertEqual(outcome, .trashed(count: 1))
        XCTAssertEqual(spy.trashed, [dir.standardizedFileURL.path])
    }

    func testTheMeetingBeingRecordedOrProcessedIsRefused() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library)

        let outcome = trash(dir, busy: library.appendingPathComponent("2026-11-25_1404"))

        XCTAssertEqual(outcome, .refused(.busy))
        XCTAssertEqual(spy.trashed, [], "Deleting the folder the pipeline is writing into would destroy a meeting mid-transcription.")
    }

    func testTheBusyGuardMatchesTheAudioSideOfTheSameMeeting() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library)

        let outcome = trash(dir, audioDir: audio, busy: audio.appendingPathComponent("2026-11-25_1404"))

        XCTAssertEqual(outcome, .refused(.busy))
        XCTAssertEqual(spy.trashed, [])
    }

    func testABusyDifferentMeetingDoesNotBlockDeletion() throws {
        let dir = try makeMeeting("2026-11-05_0931", in: library)

        let outcome = trash(dir, busy: library.appendingPathComponent("2026-11-25_1404"))

        XCTAssertEqual(outcome, .trashed(count: 1))
    }

    func testTheBusyGuardSurvivesThePythonRenameToASluggedFolder() throws {
        let renamed = try makeMeeting("2026-11-25_1404_budget-review", in: library)

        let outcome = trash(renamed, busy: library.appendingPathComponent("2026-11-25_1404"))

        XCTAssertEqual(
            outcome, .refused(.busy),
            "pipeline.py renames <stamp> to <stamp>_<slug> while the pipeline is still running (audio rename, keep_recording=false cleanup). The app's marker still holds the old name, so an exact-name comparison lets the user trash a meeting mid-pipeline.")
        XCTAssertEqual(spy.trashed, [])
    }

    func testTheBusyGuardSurvivesTheRenameOfASameMinuteSuffixedFolder() throws {
        let renamed = try makeMeeting("2026-11-25_1404_budget-review", in: library)

        let outcome = trash(renamed, busy: library.appendingPathComponent("2026-11-25_1404_2"))

        XCTAssertEqual(outcome, .refused(.busy), "_rename_output_dir strips the _2 same-minute suffix before appending the slug")
    }

    func testTheBusyGuardAlsoHoldsWhenOnlyTheMarkerWasRenamed() throws {
        let original = try makeMeeting("2026-11-25_1404", in: library)

        let outcome = trash(original, busy: library.appendingPathComponent("2026-11-25_1404_budget-review"))

        XCTAssertEqual(outcome, .refused(.busy))
    }

    func testAnotherMinuteOrAnotherDayStaysDeletableWhileAMeetingIsBusy() throws {
        let busy = library.appendingPathComponent("2026-11-25_1404_budget-review")
        let nextMinute = try makeMeeting("2026-11-25_1405_other", in: library)
        let sameClockTimeYesterday = try makeMeeting("2026-11-24_1404", in: library)

        XCTAssertEqual(trash(nextMinute, busy: busy), .trashed(count: 1))
        XCTAssertEqual(trash(sameClockTimeYesterday, busy: busy), .trashed(count: 1))
    }

    func testAFolderWithAnInProgressCaptureIsRefusedEvenWhenTheAppDoesNotKnowIt() throws {
        let dir = try makeMeeting(
            "2026-11-25_1404", in: library, files: ["recording.wav.mic.tmp.wav", "recording.wav.sys.tmp.wav"])

        let outcome = trash(dir)

        XCTAssertEqual(
            outcome, .refused(.captureInProgress),
            "*.tmp.wav is the signature of a live capture (the CLI can record without the app knowing). Trashing it would kill a meeting being recorded right now.")
        XCTAssertEqual(spy.trashed, [])
    }

    func testAnInProgressCaptureInTheSeparateAudioFolderIsRefused() throws {
        let dir = try makeMeeting("2026-11-25_1404", in: library, files: [])
        try makeMeeting("2026-11-25_1404", in: audio, files: ["recording.wav.sys.tmp.wav"])

        let outcome = trash(dir, audioDir: audio)

        XCTAssertEqual(outcome, .refused(.captureInProgress))
        XCTAssertEqual(spy.trashed, [])
    }

    func testAPathOutsideTheLibraryIsRefused() throws {
        let outside = try makeMeeting("2026-11-05_0931", in: root.appendingPathComponent("elsewhere"))

        XCTAssertEqual(trash(outside), .refused(.outsideLibrary))
        XCTAssertEqual(trash(library), .refused(.outsideLibrary), "The library root itself is never a meeting.")
        XCTAssertEqual(trash(library.appendingPathComponent("..")), .refused(.outsideLibrary))
        XCTAssertEqual(
            trash(library.appendingPathComponent("2026-11-05_0931/../../elsewhere/2026-11-05_0931")),
            .refused(.outsideLibrary))
        XCTAssertEqual(spy.trashed, [])
    }

    func testASymlinkedMeetingFolderIsRefused() throws {
        let outside = try makeMeeting("2026-11-05_0931", in: root.appendingPathComponent("elsewhere"))
        let link = library.appendingPathComponent("2026-11-05_0931")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        XCTAssertEqual(trash(link), .refused(.outsideLibrary))
        XCTAssertEqual(spy.trashed, [])
    }

    func testAMissingFolderIsRefusedRatherThanReportedAsDeleted() {
        XCTAssertEqual(trash(library.appendingPathComponent("2026-11-05_0931")), .refused(.notFound))
        XCTAssertEqual(spy.trashed, [])
    }

    func testFoldersThatAreNotMeetingsAreNeverTrashed() throws {
        for name in [
            "notes-misc", "audio", "2026-11-05", "20261105_0931", "2026-11-05_093", "2026-11-05_09311", "2026-11-05_0931x",
            "backup-2026-11-05_0931",
        ] {
            let folder = try makeMeeting(name, in: library)

            XCTAssertEqual(
                trash(folder), .refused(.notAMeeting),
                "\(name) does not carry the yyyy-MM-dd_HHmm stamp every meeting folder starts with. The Library lists every folder under the output dir, so without this guard a stray folder, or an audio_dir nested in the library, is one confirmation from the Trash.")
        }
        XCTAssertEqual(spy.trashed, [])
    }

    func testEveryNameThePipelineGivesAMeetingFolderIsStillTrashable() throws {
        let names = [
            "2026-11-05_0931", "2026-11-05_0931_2", "2026-11-05_0931_budget-review",
            "2026-11-05_0931_budget-review-2", "2026-11-05_0931_réunion-été",
        ]
        for name in names {
            let folder = try makeMeeting(name, in: library)

            XCTAssertEqual(trash(folder), .trashed(count: 1), name)
        }
        XCTAssertEqual(spy.trashed.count, names.count)
    }

    func testAnAudioFolderNestedInTheLibraryIsNotOfferedAsAMeeting() throws {
        let nestedAudio = library.appendingPathComponent("audio")
        try makeMeeting("2026-11-05_0931", in: nestedAudio, files: ["recording.wav"])

        let outcome = trash(nestedAudio, audioDir: nestedAudio)

        XCTAssertEqual(outcome, .refused(.notAMeeting))
        XCTAssertEqual(spy.trashed, [], "Trashing audio/ would send every recording the user owns to the Trash in one click.")
    }

    func testATrashFailureIsReportedNotSwallowed() throws {
        let dir = try makeMeeting("2026-11-05_0931", in: library)
        spy.failOn = ["2026-11-05_0931@clew"]

        let outcome = trash(dir)

        guard case .failed(let message) = outcome else {
            return XCTFail("expected .failed, got \(outcome)")
        }
        XCTAssertTrue(message.contains("disk said no"), message)
        XCTAssertFalse(message.contains(root.path), "the user does not need a /var/folders path: \(message)")
    }

    func testWhenTheRecordingsCannotBeTrashedNothingAtAllIsMoved() throws {
        let dir = try makeMeeting("2026-11-05_0931", in: library, files: ["transcript.md"])
        try makeMeeting("2026-11-05_0931", in: audio, files: ["recording.wav"])
        spy.failOn = ["2026-11-05_0931@audio"]

        let outcome = trash(dir, audioDir: audio)

        guard case .failed(let message) = outcome else {
            return XCTFail("expected .failed, got \(outcome)")
        }
        XCTAssertTrue(message.contains("disk said no"), message)
        XCTAssertEqual(
            spy.trashed, [],
            "A recordings folder on another volume is the likeliest trash failure (no Trash there). Trashing the transcript first would leave an unlisted orphan recording and a meeting that looks deleted.")
        XCTAssertTrue(dir.path.hasPrefix(root.path) && FileManager.default.fileExists(atPath: dir.path))
    }

    func testAMeetingFolderThatFailsAfterTheRecordingsMovedIsReportedAsIncompleteAndARetryFinishesTheJob() throws {
        let dir = try makeMeeting("2026-11-05_0931", in: library, files: ["transcript.md"])
        let audioSide = try makeMeeting("2026-11-05_0931", in: audio, files: ["recording.wav"])
        spy.failOn = ["2026-11-05_0931@clew"]

        let outcome = trash(dir, audioDir: audio)

        guard case .incomplete(let message) = outcome else {
            return XCTFail("expected .incomplete, got \(outcome)")
        }
        XCTAssertTrue(message.contains("enregistrements"), "must say what already moved: \(message)")
        XCTAssertTrue(message.contains("Corbeille"), message)
        XCTAssertTrue(message.contains("disk said no"), message)
        XCTAssertEqual(spy.trashed, [audioSide.standardizedFileURL.path])

        try FileManager.default.removeItem(at: audioSide)
        spy.failOn = []
        let retry = trash(dir, audioDir: audio)

        XCTAssertEqual(retry, .trashed(count: 1), "the meeting is still listed after an incomplete delete, so trying again must finish it")
        XCTAssertEqual(spy.trashed.last, dir.standardizedFileURL.path)
    }

    func testEveryRefusalHasAMessageTheUserCanRead() {
        let refusals: [MeetingTrash.Refusal] = [.busy, .captureInProgress, .outsideLibrary, .notAMeeting, .notFound]
        let messages = refusals.map { MeetingTrash.message(for: $0) }

        XCTAssertTrue(messages.allSatisfy { !$0.isEmpty })
        XCTAssertEqual(Set(messages).count, refusals.count, "each refusal must say something different")
        XCTAssertFalse(MeetingTrash.message(for: .captureInProgress).contains(".tmp.wav"), "file-extension jargon in a user dialog")
    }

    func testTheShippedTrashSeamReallyMovesTheFolderToTheTrash() throws {
        let dir = try makeMeeting("clew-trash-test-\(UUID().uuidString)", in: library, files: ["transcript.md"])

        let resulting = try MeetingTrash.systemTrash(dir)
        defer { if let resulting { try? FileManager.default.removeItem(at: resulting) } }

        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path), "the folder must leave the library")
        let landed = try XCTUnwrap(resulting, "trashItem must report where the folder went, so it stays recoverable")
        XCTAssertTrue(FileManager.default.fileExists(atPath: landed.path))
        XCTAssertTrue(landed.path.contains("/.Trash/"), landed.path)
    }
}

@MainActor
final class AppStateDeleteMeetingTests: XCTestCase {
    private var home: URL!
    private var library: URL!
    private let spy = TrashSpy()

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("delete-meeting-\(UUID().uuidString)")
        library = home.appendingPathComponent("clew")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    private func makeMeeting(_ name: String) throws -> URL {
        let dir = library.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "# Transcript".write(to: dir.appendingPathComponent("transcript.md"), atomically: true, encoding: .utf8)
        return dir
    }

    func testDeletingAMeetingTrashesItAndDropsItFromTheList() throws {
        let doomed = try makeMeeting("2026-11-05_0931")
        _ = try makeMeeting("2026-11-06_1000")
        let state = makeIsolatedAppState(home: home)
        state.trashItem = { [spy] url in
            let result = try spy.trash(url)
            try FileManager.default.removeItem(at: url)
            return result
        }

        let outcome = state.deleteMeeting(directory: doomed)

        XCTAssertEqual(outcome, .trashed(count: 1))
        XCTAssertEqual(spy.trashed, [doomed.standardizedFileURL.path])
        XCTAssertEqual(state.recentMeetings.map(\.directory.lastPathComponent), ["2026-11-06_1000"])
    }

    func testTheAppReadsAudioDirFromTheConfigSoRecordingsAreTrashedToo() throws {
        let audioRoot = home.appendingPathComponent("audio")
        let doomed = try makeMeeting("2026-11-05_0931")
        let audioSide = audioRoot.appendingPathComponent("2026-11-05_0931")
        try FileManager.default.createDirectory(at: audioSide, withIntermediateDirectories: true)
        let config = home.appendingPathComponent(".config/clew")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try """
        [audio]
        mic = false

        [output]
        dir = "\(library.path)"
        audio_dir = "\(audioRoot.path)"   # recordings elsewhere
        """.write(to: config.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        let state = makeIsolatedAppState(home: home)
        state.trashItem = spy.trash

        let outcome = state.deleteMeeting(directory: doomed)

        XCTAssertEqual(outcome, .trashed(count: 2))
        XCTAssertEqual(Set(spy.trashed), [doomed.standardizedFileURL.path, audioSide.standardizedFileURL.path])
    }

    func testTheMeetingThePipelineIsProcessingCannotBeDeleted() async throws {
        let busy = try makeMeeting("2026-11-05_0931")
        let state = makeIsolatedAppState(home: home)
        state.trashItem = spy.trash
        var outcomeDuringRun: MeetingTrash.Outcome?
        state.pipelineRunnerFactory = {
            RunsOnceDuringRunRunner { outcomeDuringRun = state.deleteMeeting(directory: busy) }
        }

        await state.retranscribe(directory: busy, modelID: TranscriptionModelChoice.recommended.id)

        XCTAssertEqual(
            outcomeDuringRun, .refused(.busy),
            "AppState must tell MeetingTrash which folder the running pipeline owns; otherwise the user can trash a meeting mid-transcription.")
        XCTAssertEqual(spy.trashed, [])
    }

    func testOnceThePipelineHasFinishedTheSameMeetingCanBeDeleted() async throws {
        let dir = try makeMeeting("2026-11-05_0931")
        let state = makeIsolatedAppState(home: home)
        state.trashItem = spy.trash
        state.pipelineRunnerFactory = { RunsOnceDuringRunRunner {} }

        await state.retranscribe(directory: dir, modelID: TranscriptionModelChoice.recommended.id)
        let outcome = state.deleteMeeting(directory: dir)

        XCTAssertEqual(outcome, .trashed(count: 1), "a finished pipeline must not leave the meeting locked forever")
    }

    func testAMeetingStillProcessingStaysProtectedWhenTheUserStartsANewRecording() async throws {
        let processing = try makeMeeting("2026-11-05_0931")
        let state = makeIsolatedAppState(home: home)
        state.trashItem = spy.trash
        var outcomeWhileBothAreBusy: MeetingTrash.Outcome?
        let runner = RunsOnceDuringRunRunner {
            await state.toggleRecording()
            outcomeWhileBothAreBusy = state.deleteMeeting(directory: processing)
        }
        state.pipelineRunnerFactory = { runner }

        await state.retranscribe(directory: processing, modelID: TranscriptionModelChoice.recommended.id)

        XCTAssertTrue(state.isRecording, "precondition: toggleRecording() from .processing starts the next recording")
        XCTAssertEqual(
            outcomeWhileBothAreBusy, .refused(.busy),
            "toggleRecording() also starts a recording from .processing and used to overwrite the single busy slot, so the meeting the pipeline was still writing to became deletable. Back-to-back meetings make this the normal case.")
        XCTAssertEqual(spy.trashed, [])
        await state.toggleRecording()
    }

    func testEachOfTwoOverlappingActivitiesReleasesItsOwnMeetingWhenItEnds() async throws {
        let first = try makeMeeting("2026-11-05_0931")
        let state = makeIsolatedAppState(home: home)
        state.trashItem = spy.trash
        let runner = RunsOnceDuringRunRunner { await state.toggleRecording() }
        state.pipelineRunnerFactory = { runner }

        await state.retranscribe(directory: first, modelID: TranscriptionModelChoice.recommended.id)
        let recording = try XCTUnwrap(
            try FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent != first.lastPathComponent })

        XCTAssertTrue(state.isRecording)
        XCTAssertEqual(state.deleteMeeting(directory: recording), .refused(.busy), "the live recording stays protected")
        XCTAssertEqual(
            state.deleteMeeting(directory: first), .trashed(count: 1),
            "the pipeline finished, so its meeting must be released even though another recording is running")
        await state.toggleRecording()
    }

    func testAMeetingIsDeletableAgainOnceItsRecordingAndProcessingAreOver() async throws {
        let state = makeIsolatedAppState(home: home)
        state.trashItem = spy.trash
        let runner = RunsOnceDuringRunRunner {}
        state.pipelineRunnerFactory = { runner }

        await state.toggleRecording()
        let recording = try XCTUnwrap(try FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: nil).first)
        XCTAssertEqual(state.deleteMeeting(directory: recording), .refused(.busy))
        await state.toggleRecording()

        guard case .done = state.phase else { return XCTFail("precondition: the recording stopped and the pipeline completed, got \(state.phase)") }
        XCTAssertEqual(
            state.deleteMeeting(directory: recording), .trashed(count: 1),
            "a stopped recording must not leave its meeting locked until the app restarts")
    }

    func testARecordingThatFailsToStartDoesNotLockItsMeeting() async throws {
        let state = makeIsolatedAppState(home: home, captureFailsToStart: true)
        state.trashItem = spy.trash
        state.systemCaptureFactory = { path in
            let folder = URL(fileURLWithPath: path).deletingLastPathComponent()
            FileManager.default.createFile(atPath: folder.appendingPathComponent("notes.txt").path, contents: Data("keep".utf8))
            return TrashTestSystemCapture(failsToStart: true)
        }

        await state.toggleRecording()
        guard case .failed = state.phase else { return XCTFail("precondition: the fake capture refuses to start, got \(state.phase)") }
        let leftover = try XCTUnwrap(try FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: nil).first)

        XCTAssertEqual(
            state.deleteMeeting(directory: leftover), .trashed(count: 1),
            "the folder of a recording that never started, once it holds anything, must be deletable, not locked by a marker nobody will clear")
    }

    func testARecordingThatFailsToStartLeavesNoEmptyFolderAndNothingBusy() async throws {
        let state = makeIsolatedAppState(home: home, captureFailsToStart: true)

        await state.toggleRecording()

        guard case .failed = state.phase else { return XCTFail("precondition: the fake capture refuses to start, got \(state.phase)") }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: library.path), [])
        XCTAssertTrue(state.inFlightMeetingDirectories.isEmpty)
    }
}

final class MeetingDeletionPromptTests: XCTestCase {
    func testARefusalReachesTheUserAsAnAlert() {
        XCTAssertEqual(
            MeetingDeletionPrompt.alert(for: .refused(.busy)),
            MeetingDeletionAlert(title: "Réunion non supprimée", message: MeetingTrash.message(for: .busy)),
            "A refused delete that shows nothing looks like a delete that worked.")
        XCTAssertEqual(
            MeetingDeletionPrompt.alert(for: .failed("disk said no")),
            MeetingDeletionAlert(title: "Réunion non supprimée", message: "disk said no"))
        XCTAssertNil(MeetingDeletionPrompt.alert(for: .trashed(count: 1)))
    }

    func testAnIncompleteDeleteIsNotTitledAsIfNothingHappened() {
        let alert = MeetingDeletionPrompt.alert(for: .incomplete("Les enregistrements sont dans la Corbeille, pas le dossier."))

        XCTAssertEqual(alert?.title, "Suppression incomplète")
        XCTAssertEqual(alert?.message, "Les enregistrements sont dans la Corbeille, pas le dossier.")
    }

    func testTheConfirmationSaysTheMeetingGoesToTheTrashAndCanBeGotBack() {
        XCTAssertTrue(MeetingDeletionPrompt.message.contains("Corbeille"))
        XCTAssertTrue(MeetingDeletionPrompt.message.contains("enregistrements"))
        XCTAssertTrue(MeetingDeletionPrompt.message.contains("récupérer"))
    }

    func testTheDialogTitleNamesTheActionTheButtonPerforms() {
        let meeting = MeetingSummary(
            directory: URL(fileURLWithPath: "/tmp/clew/2026-11-05_0931_budget-review"), hasTranscript: true, hasSummary: false)

        XCTAssertEqual(MeetingDeletionPrompt.title(for: meeting), "Mettre « Budget review » à la corbeille ?")
        XCTAssertEqual(MeetingDeletionPrompt.title(for: nil), "Mettre la réunion à la corbeille ?")
    }
}

final class ResolvedAudioDirTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/someone")

    func testAnEmptyAudioDirWithATrailingCommentMeansTheRecordingsLiveInTheLibrary() {
        let config = """
        [output]
        dir = "~/clew"   # where meetings go
        audio_dir = ""   # directory for audio recordings; empty = same as dir
        """

        XCTAssertEqual(
            OwnscribeConfigReader.resolvedAudioDir(configText: config, homeDir: home),
            OwnscribeConfigReader.resolvedOutputDir(configText: config, homeDir: home))
        XCTAssertEqual(OwnscribeConfigReader.resolvedAudioDir(configText: config, homeDir: home).path, "/Users/someone/clew")
    }

    func testAConfiguredAudioDirIsExpandedAndKeptApartFromTheLibrary() {
        let config = """
        [output]
        dir = "~/clew"
        audio_dir = "~/recordings"   # separate volume later
        """

        XCTAssertEqual(OwnscribeConfigReader.resolvedAudioDir(configText: config, homeDir: home).path, "/Users/someone/recordings")
    }

    func testACommentedOutAudioDirIsIgnored() {
        let config = """
        [output]
        dir = "~/clew"
        # audio_dir = "/elsewhere"
        """

        XCTAssertEqual(OwnscribeConfigReader.resolvedAudioDir(configText: config, homeDir: home).path, "/Users/someone/clew")
    }

    func testAnAudioDirKeyInAnotherSectionIsIgnored() {
        let config = """
        [audio]
        audio_dir = "/not-this-one"

        [output]
        dir = "~/clew"
        """

        XCTAssertEqual(OwnscribeConfigReader.resolvedAudioDir(configText: config, homeDir: home).path, "/Users/someone/clew")
    }

    func testNoConfigFileMeansTheDefaultLibrary() {
        XCTAssertEqual(
            OwnscribeConfigReader.resolvedAudioDir(configText: nil, homeDir: home),
            OwnscribeConfigReader.resolvedOutputDir(configText: nil, homeDir: home))
    }
}
