import XCTest
@testable import OwnscribeMenuBar

final class RecordingFolderExclusionTests: XCTestCase {
    private func meetings(_ folders: [String]) -> [MeetingSummary] { folders.map { FrenchCalendarFixture.meeting($0) } }
    private func names(_ list: [MeetingSummary]) -> [String] { list.map { $0.directory.lastPathComponent } }

    func testTheFolderBeingRecordedIsLeftOutAndTheOthersKeepTheirOrder() {
        let all = meetings(["2026-11-26_1533", "2026-11-26_1130_a", "2026-11-25_1640_b"])

        let shown = RecordingFolderExclusion.meetings(all, excludingRecordingAt: URL(fileURLWithPath: "/tmp/clew-fixture/2026-11-26_1533"))

        XCTAssertEqual(names(shown), ["2026-11-26_1130_a", "2026-11-25_1640_b"])
    }

    func testWithoutALiveRecordingNothingIsLeftOut() {
        let all = meetings(["f0", "f1"])

        XCTAssertEqual(names(RecordingFolderExclusion.meetings(all, excludingRecordingAt: nil)), ["f0", "f1"])
    }

    func testAnotherFolderWithTheSamePrefixIsNotTakenForTheLiveOne() {
        let all = meetings(["2026-11-26_1533", "2026-11-26_1533_suite"])

        let shown = RecordingFolderExclusion.meetings(all, excludingRecordingAt: URL(fileURLWithPath: "/tmp/clew-fixture/2026-11-26_1533"))

        XCTAssertEqual(names(shown), ["2026-11-26_1533_suite"])
    }

    func testThePathsAreComparedStandardized() {
        let all = meetings(["2026-11-26_1533"])

        let shown = RecordingFolderExclusion.meetings(all, excludingRecordingAt: URL(fileURLWithPath: "/tmp/clew-fixture/./2026-11-26_1533"))

        XCTAssertTrue(shown.isEmpty)
    }
}

@MainActor
final class LiveRecordingFolderAppStateTests: XCTestCase {
    func testTheFolderOfARecordingInProgressIsNotAMeetingOfTheLibraryYet() async throws {
        let state = SliceDTestState.make()

        await state.toggleRecording()
        let live = try XCTUnwrap(state.inFlightMeetingDirectories.first, "precondition: a recording is in flight")
        XCTAssertTrue(FileManager.default.fileExists(atPath: live.path), "precondition: its folder exists on disk, so excluding it is a decision and not an accident")
        state.refreshRecentMeetings()

        XCTAssertFalse(
            state.recentMeetings.contains { $0.directory.standardizedFileURL == live.standardizedFileURL },
            "listed, it becomes a row titled with its own time and the newest meeting, so it is auto-selected over an empty detail")
        await state.toggleRecording()
    }

    func testOnceTheRecordingStopsItsFolderJoinsTheLibraryForTheProcessingRow() async throws {
        let state = SliceDTestState.make()

        await state.toggleRecording()
        let live = try XCTUnwrap(state.inFlightMeetingDirectories.first)
        try Data("x".utf8).write(to: live.appendingPathComponent("recording.wav"))
        await state.toggleRecording()

        XCTAssertTrue(
            state.recentMeetings.contains { $0.directory.standardizedFileURL == live.standardizedFileURL },
            "the finished recording is the meeting the processing row and the transcript belong to")
    }

    func testTheRefreshReadsTheRecordingFolderOfTheMomentNotACachedOne() throws {
        let source = try SourceGuard.text("AppState.swift")

        XCTAssertTrue(source.contains("RecordingFolderExclusion.meetings(meetings, excludingRecordingAt: recordingDirectory)"))
    }
}
