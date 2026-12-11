import XCTest
@testable import OwnscribeMenuBar

private struct LateFailure: Error {}

private final class WritesTranscriptThenFails: PipelineRunning {
    let transcript: URL

    init(transcript: URL) {
        self.transcript = transcript
    }

    func run(arguments: [String], onEvent: @escaping @Sendable (ProgressEvent) -> Void) async throws {
        try Data("# Transcript\n".utf8).write(to: transcript)
        throw LateFailure()
    }

    func cancel() {}
}

@MainActor
final class PipelineFailureRefreshTests: XCTestCase {
    private var home: URL!
    private var outputDir: URL { home.appendingPathComponent("clew") }

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("failure-refresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: home)
    }

    private func makeState(runner: PipelineRunning) -> AppState {
        let state = AppState(
            homeDir: home,
            muteDevice: ScriptedMuteDevice(),
            terminationSignals: TerminationSignalHandlers(
                makeSource: { _ in InertTerminationSource() },
                ignoreDefaultDisposition: { _ in },
                onTerminate: {}),
            clock: FakeRecordingClock())
        state.isMicCaptureEnabled = false
        state.micCaptureFactory = { nil }
        state.pipelineRunnerFactory = { runner }
        return state
    }

    func testAPipelineThatFailsAfterWritingTheTranscriptStillShowsItInTheLibrary() async throws {
        let meeting = outputDir.appendingPathComponent("2020-01-01_0900")
        try FileManager.default.createDirectory(at: meeting, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: meeting.appendingPathComponent("recording.wav"))
        let state = makeState(runner: WritesTranscriptThenFails(transcript: meeting.appendingPathComponent("transcript.md")))
        state.refreshRecentMeetings()
        XCTAssertEqual(state.recentMeetings.first?.hasTranscript, false, "precondition: the meeting starts without a transcript")

        await state.retranscribe(directory: meeting, modelID: "qwen3-asr-1.7b")

        guard case .failed = state.phase else { return XCTFail("precondition: the pipeline failed, got \(state.phase)") }
        XCTAssertEqual(
            state.recentMeetings.first?.hasTranscript, true,
            "the transcript is on disk; a failure after it was written (summary, title) must not leave the Library showing a meeting without one")
    }
}
