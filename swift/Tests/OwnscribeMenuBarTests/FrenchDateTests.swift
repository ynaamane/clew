import XCTest
@testable import OwnscribeMenuBar

final class FrenchDateTests: XCTestCase {
    private let calendar = FrenchCalendarFixture.paris
    private let now = FrenchCalendarFixture.date(2026, 11, 26, 13, 0)

    private func header(_ date: Date) -> String {
        FrenchDate.dayHeader(for: date, now: now, calendar: calendar)
    }

    func testTodayAndYesterdayAreNamedWithATypographicApostrophe() {
        XCTAssertEqual(header(FrenchCalendarFixture.date(2026, 11, 26, 9, 15)), "Aujourd\u{2019}hui")
        XCTAssertEqual(header(FrenchCalendarFixture.date(2026, 11, 25, 23, 59)), "Hier")
    }

    func testOlderDaysInTheSameYearCarryTheWeekdayAndAnAbbreviatedFrenchMonth() {
        XCTAssertEqual(header(FrenchCalendarFixture.date(2026, 11, 24, 15, 30)), "mar. 24 nov.")
        XCTAssertEqual(header(FrenchCalendarFixture.date(2026, 11, 20, 9, 45)), "ven. 20 nov.")
        XCTAssertEqual(header(FrenchCalendarFixture.date(2026, 3, 2, 9, 45)), "lun. 2 mars")
    }

    func testAWholeDayIsACalendarDayEvenWhenTheClockChangedInBetween() {
        let afterTheClocksWentBack = FrenchCalendarFixture.date(2026, 10, 26, 0, 30)

        XCTAssertEqual(
            FrenchDate.dayHeader(for: FrenchCalendarFixture.date(2026, 10, 24, 23, 50), now: afterTheClocksWentBack, calendar: calendar),
            "sam. 24 oct.",
            "two calendar days ago: 25 h 40 min elapsed because 25 October lasted 25 hours, and counting from the clock time instead of the day would say Hier")
        XCTAssertEqual(
            FrenchDate.dayHeader(for: FrenchCalendarFixture.date(2026, 10, 25, 23, 50), now: afterTheClocksWentBack, calendar: calendar),
            "Hier")
    }

    func testADayInAnotherYearCarriesTheYear() {
        XCTAssertEqual(header(FrenchCalendarFixture.date(2025, 11, 24, 15, 30)), "24 nov. 2025")
    }

    func testFrenchNamesHoldWhateverTheHostLocaleIs() {
        XCTAssertEqual(calendar.locale?.identifier, "en_US", "the fixture calendar is deliberately not French")
        XCTAssertFalse(header(FrenchCalendarFixture.date(2026, 11, 24, 15, 30)).contains("Tue"))
        XCTAssertFalse(header(FrenchCalendarFixture.date(2026, 11, 24, 15, 30)).contains("Nov"))
    }

    func testTheTimeOfDayIsTwentyFourHourAndZeroPadded() {
        XCTAssertEqual(FrenchDate.time(of: FrenchCalendarFixture.date(2026, 11, 26, 11, 30), calendar: calendar), "11:30")
        XCTAssertEqual(FrenchDate.time(of: FrenchCalendarFixture.date(2026, 11, 26, 9, 5), calendar: calendar), "09:05")
        XCTAssertEqual(FrenchDate.time(of: FrenchCalendarFixture.date(2026, 11, 26, 21, 40), calendar: calendar), "21:40")
    }

    func testTheShortDatesComposeTheHeaderAndTheFactsLine() {
        let thursday = FrenchCalendarFixture.date(2026, 11, 26, 11, 30)
        XCTAssertEqual(FrenchDate.weekdayDayMonth(of: thursday, calendar: calendar), "jeu. 26 nov.")
        XCTAssertEqual(FrenchDate.dayMonth(of: thursday, calendar: calendar), "26 nov.")
    }

    func testEveryMonthAgreesWithTheSystemsFrenchData() {
        let system = DateFormatter()
        system.locale = Locale(identifier: "fr_FR")
        system.calendar = calendar
        system.timeZone = calendar.timeZone
        system.dateFormat = "d MMM"
        for month in 1...12 {
            let date = FrenchCalendarFixture.date(2026, month, 14)
            XCTAssertEqual(FrenchDate.dayMonth(of: date, calendar: calendar), system.string(from: date), "month \(month)")
        }
    }
}

final class FolderTimestampTests: XCTestCase {
    private let calendar = FrenchCalendarFixture.paris

    func testAFolderNameWithASlugParsesToItsLocalStart() {
        let date = FolderTimestamp.date(fromFolderName: "2026-11-26_1130_revue-plan-de-bascule", calendar: calendar)

        XCTAssertEqual(date, FrenchCalendarFixture.date(2026, 11, 26, 11, 30))
    }

    func testAFolderNameWithoutASlugParsesToo() {
        XCTAssertEqual(FolderTimestamp.date(fromFolderName: "2026-07-29_1537", calendar: calendar), FrenchCalendarFixture.date(2026, 7, 29, 15, 37))
    }

    func testSomethingThatIsNotAMeetingFolderHasNoDate() {
        for name in ["not-a-meeting", "", "2026-11-26", "2026-13-01_1000_x", "2026-02-30_1000_x", "2026-11-26_2560_x", "2026-11-26_10_x", "26-11-2026_1000"] {
            XCTAssertNil(FolderTimestamp.date(fromFolderName: name, calendar: calendar), "\"\(name)\" must not be given an invented date")
        }
    }

    func testTheMeetingSummaryExposesItsFolderDate() {
        let meeting = FrenchCalendarFixture.meeting("2026-11-26_1130_x")

        XCTAssertEqual(meeting.startDate(calendar: calendar), FrenchCalendarFixture.date(2026, 11, 26, 11, 30))
    }
}
