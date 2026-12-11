import XCTest
@testable import OwnscribeMenuBar

final class DurationFormatTests: XCTestCase {
    func testUnderAnHourIsWholeMinutesWithAUnit() {
        XCTAssertEqual(DurationFormat.text(seconds: 3540), "59 min")
        XCTAssertEqual(DurationFormat.text(seconds: 8 * 60), "8 min")
        XCTAssertEqual(DurationFormat.text(seconds: 90), "2 min")
        XCTAssertEqual(DurationFormat.text(seconds: 89), "1 min")
    }

    func testAnHourOrMoreIsHoursAndTwoDigitMinutes() {
        XCTAssertEqual(DurationFormat.text(seconds: 3600), "1 h 00")
        XCTAssertEqual(DurationFormat.text(seconds: 4320), "1 h 12")
        XCTAssertEqual(DurationFormat.text(seconds: 111_900), "31 h 05")
        XCTAssertEqual(DurationFormat.text(seconds: 3600 + 9 * 60), "1 h 09", "the minutes are zero-padded so a column of durations aligns")
    }

    func testRoundingCarriesIntoTheHourInsteadOfPrintingSixtyMinutes() {
        XCTAssertEqual(DurationFormat.text(seconds: 3570), "1 h 00", "59 min 30 s rounds to the next hour, never to \"59 min\" or \"0 h 60\"")
        XCTAssertEqual(DurationFormat.text(seconds: 3569), "59 min")
    }

    func testUnderAMinuteIsNamedAsSuchRatherThanShownAsZero() {
        XCTAssertEqual(DurationFormat.text(seconds: 30), "< 1 min")
        XCTAssertEqual(DurationFormat.text(seconds: 59), "< 1 min")
        XCTAssertEqual(DurationFormat.text(seconds: 1), "< 1 min")
        XCTAssertEqual(DurationFormat.text(seconds: 60), "1 min")
    }

    func testAnAbsentOrMeaninglessDurationIsNilNeverZero() {
        XCTAssertNil(DurationFormat.text(seconds: nil))
        XCTAssertNil(DurationFormat.text(seconds: 0))
        XCTAssertNil(DurationFormat.text(seconds: -5))
        XCTAssertNil(DurationFormat.text(seconds: .nan))
        XCTAssertNil(DurationFormat.text(seconds: .infinity))
        XCTAssertNil(DurationFormat.text(seconds: 1e30), "an absurd value must not trap in the Int conversion")
    }

    func testNoDurationSurfaceFormatsMinutesAndSecondsAnyMore() throws {
        for file in ["MeetingHeaderDetail.swift", "MeetingRowMeta.swift", "LibraryNavigationSubtitle.swift"] {
            let text = try SourceGuard.text(file)
            XCTAssertFalse(
                text.contains("%d:%02d"),
                "\(file) formats a meeting duration as mm:ss. One format with a unit everywhere (59 min, 1 h 12); mm:ss is reserved for per-line timecodes and audio-track lengths.")
        }
    }
}
