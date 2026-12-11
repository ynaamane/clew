import XCTest
@testable import OwnscribeMenuBar

final class DayGroupingTests: XCTestCase {
    private let calendar = FrenchCalendarFixture.paris
    private let now = FrenchCalendarFixture.date(2026, 11, 26, 13, 0)

    private func sections(_ folders: [String], now: Date? = nil) -> [DaySection] {
        DayGrouping.sections(meetings: folders.map { FrenchCalendarFixture.meeting($0) }, now: now ?? self.now, calendar: calendar)
    }

    private func names(_ section: DaySection) -> [String] {
        section.meetings.map { $0.directory.lastPathComponent }
    }

    func testMeetingsOfTheSameDayShareOneHeaderInTheOrderGiven() {
        let result = sections([
            "2026-11-26_1130_a", "2026-11-26_0915_b",
            "2026-11-25_1640_c", "2026-11-25_1005_d",
            "2026-11-24_1530_e",
        ])

        XCTAssertEqual(result.map(\.title), ["Aujourd\u{2019}hui", "Hier", "mar. 24 nov."])
        XCTAssertEqual(names(result[0]), ["2026-11-26_1130_a", "2026-11-26_0915_b"])
        XCTAssertEqual(names(result[1]), ["2026-11-25_1640_c", "2026-11-25_1005_d"])
        XCTAssertEqual(names(result[2]), ["2026-11-24_1530_e"])
    }

    func testJustAfterMidnightYesterdayEveningIsStillYesterday() {
        let justAfterMidnight = FrenchCalendarFixture.date(2026, 11, 26, 0, 5)

        let result = sections(["2026-11-26_0000_a", "2026-11-25_2359_b"], now: justAfterMidnight)

        XCTAssertEqual(result.map(\.title), ["Aujourd\u{2019}hui", "Hier"], "23:59 is 6 minutes ago and it is yesterday; 00:00 is today")
    }

    func testTheDayBeforeTheFirstOfTheMonthIsYesterday() {
        let firstOfDecember = FrenchCalendarFixture.date(2026, 12, 1, 10, 0)

        let result = sections(["2026-11-30_1000_a", "2026-11-29_1000_b"], now: firstOfDecember)

        XCTAssertEqual(result.map(\.title), ["Hier", "dim. 29 nov."])
    }

    func testAWholeDayIsACalendarDayNotTwentyFourHours() {
        let afterTheClocksWentBack = FrenchCalendarFixture.date(2026, 10, 26, 0, 30)

        let result = sections(["2026-10-24_2350_saturday-late"], now: afterTheClocksWentBack)

        XCTAssertEqual(
            result.map(\.title), ["sam. 24 oct."],
            "25 hours and 40 minutes passed, but the calendar says two days ago; the clock change on 25 October made that day 25 hours long")
    }

    func testAMeetingFromAnotherYearSaysSo() {
        XCTAssertEqual(sections(["2025-11-24_1530_a"]).map(\.title), ["24 nov. 2025"])
    }

    func testAFolderWithNoDateGoesLastUnderItsOwnHeaderWhereverItSat() {
        let result = sections(["not-a-meeting", "2026-11-26_1130_a", "other-folder", "2026-11-25_1000_b"])

        XCTAssertEqual(result.map(\.title), ["Aujourd\u{2019}hui", "Hier", "Sans date"])
        XCTAssertEqual(names(result[2]), ["not-a-meeting", "other-folder"])
    }

    func testTwoVisitsToTheSameDayAreOneSectionSoNoHeaderRepeats() {
        let result = sections(["2026-11-26_1130_a", "2026-11-25_1000_b", "2026-11-26_0900_c"])

        XCTAssertEqual(result.map(\.title), ["Aujourd\u{2019}hui", "Hier"])
        XCTAssertEqual(names(result[0]), ["2026-11-26_1130_a", "2026-11-26_0900_c"])
    }

    func testSectionIdentifiersAreUniqueSoTheListCanDiffThem() {
        let result = sections(["2026-11-26_1130_a", "2026-11-25_1000_b", "2025-11-26_1000_c", "undated"])

        XCTAssertEqual(Set(result.map(\.id)).count, result.count)
    }

    func testNoMeetingsMeansNoSections() {
        XCTAssertTrue(sections([]).isEmpty)
    }
}
