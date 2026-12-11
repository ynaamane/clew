import XCTest
@testable import OwnscribeMenuBar

final class PopoverRecentsSelectionTests: XCTestCase {
    private func meetings(_ folders: [String]) -> [MeetingSummary] { folders.map { FrenchCalendarFixture.meeting($0) } }
    private func names(_ list: [MeetingSummary]) -> [String] { list.map { $0.directory.lastPathComponent } }
    private func url(_ folder: String) -> URL { URL(fileURLWithPath: "/tmp/clew-fixture/\(folder)") }

    func testTheFolderBeingRecordedIsNotARecentMeetingYet() {
        let all = meetings(["2026-11-26_1506", "2026-11-26_1130_a", "2026-11-25_1640_b"])

        let shown = PopoverRecentsSelection.meetings(from: all, inFlight: [url("2026-11-26_1506")], limit: 5)

        XCTAssertEqual(names(shown), ["2026-11-26_1130_a", "2026-11-25_1640_b"])
    }

    func testTheLimitIsAppliedAfterTheExclusionSoFiveFinishedMeetingsStillShow() {
        let all = meetings(["f0", "f1", "f2", "f3", "f4", "f5"])

        let shown = PopoverRecentsSelection.meetings(from: all, inFlight: [url("f0")], limit: 5)

        XCTAssertEqual(names(shown), ["f1", "f2", "f3", "f4", "f5"])
    }

    func testNothingInFlightKeepsTheOrderAndTrimsToTheLimit() {
        let all = meetings(["f0", "f1", "f2", "f3"])

        XCTAssertEqual(names(PopoverRecentsSelection.meetings(from: all, inFlight: [], limit: 3)), ["f0", "f1", "f2"])
    }

    func testThePathsAreComparedStandardizedSoATrailingDotSegmentStillMatches() {
        let all = meetings(["2026-11-26_1506"])

        let shown = PopoverRecentsSelection.meetings(from: all, inFlight: [URL(fileURLWithPath: "/tmp/clew-fixture/./2026-11-26_1506")], limit: 5)

        XCTAssertTrue(shown.isEmpty)
    }
}

@MainActor
final class InFlightMeetingDirectoriesTests: XCTestCase {
    func testARecordingMakesItsFolderInFlightAndTheStopReleasesIt() async {
        let state = SliceDTestState.make()
        XCTAssertTrue(state.inFlightMeetingDirectories.isEmpty)

        await state.toggleRecording()
        XCTAssertEqual(state.inFlightMeetingDirectories.count, 1)

        await state.toggleRecording()
        XCTAssertTrue(state.inFlightMeetingDirectories.isEmpty, "a finished meeting becomes a recent one")
    }
}
