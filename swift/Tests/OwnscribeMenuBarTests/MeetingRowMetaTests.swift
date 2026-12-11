import XCTest
@testable import OwnscribeMenuBar

final class MeetingRowMetaTests: XCTestCase {
    func testComposesTimeDurationAndVoiceCountOnOneLine() {
        let text = MeetingRowMeta.text(time: "11:30", duration: 4320, speakerCount: 3)

        XCTAssertEqual(text, "11:30 · 1 h 12 · 3 voix")
    }

    func testTheDurationUsesTheSharedUnitFormatNotMinutesAndSeconds() {
        XCTAssertEqual(MeetingRowMeta.text(time: "09:15", duration: 480, speakerCount: 1), "09:15 · 8 min · 1 voix")
    }

    func testNeverShowsALanguageUnlikeTheDetailHeader() {
        let text = MeetingRowMeta.text(time: "11:30", duration: 4320, speakerCount: 3)

        XCTAssertFalse(text.contains("français"))
        XCTAssertFalse(text.contains("fr"))
    }

    func testAnUnknownDurationOrVoiceCountRendersAsAbsentNeverZero() {
        let text = MeetingRowMeta.text(time: "15:37", duration: nil, speakerCount: nil)

        XCTAssertEqual(text, "15:37", "a meeting with no transcript must show its time alone, never 0 min or 0 voix")
    }

    func testOnlyOneMissingFactStillOmitsJustThatPart() {
        XCTAssertEqual(MeetingRowMeta.text(time: "10:05", duration: 1931, speakerCount: nil), "10:05 · 32 min")
        XCTAssertEqual(MeetingRowMeta.text(time: nil, duration: 1931, speakerCount: 2), "32 min · 2 voix")
    }

    func testAZeroDurationOrVoiceCountIsAbsentToo() {
        XCTAssertEqual(MeetingRowMeta.text(time: "10:05", duration: 0, speakerCount: 0), "10:05")
    }

    func testTheRowPassesATimeOfDayAndNotTheDateThatTheDayHeaderAlreadyShows() throws {
        let row = try SourceGuard.text("MeetingRowView.swift")

        XCTAssertTrue(row.contains("MeetingRowMeta.text(time:"), "the row meta line starts with the time of day")
        XCTAssertFalse(row.contains("displayDate"), "the date is the day header's job; repeating it on every row is what the day headers replace")
    }
}
