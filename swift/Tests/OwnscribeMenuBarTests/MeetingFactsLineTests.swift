import XCTest
@testable import OwnscribeMenuBar

final class MeetingFactsLineTests: XCTestCase {
    private let calendar = FrenchCalendarFixture.paris

    func testTheFactsLineReadsWeekdayDateTimeDurationAndVoices() {
        let text = MeetingFactsLine.text(
            start: FrenchCalendarFixture.date(2026, 11, 26, 11, 30), duration: 4320, speakerCount: 3, calendar: calendar)

        XCTAssertEqual(text, "jeu. 26 nov. · 11:30 · 1 h 12 · 3 voix")
    }

    func testTheFrenchNamesHoldWhateverTheHostCalendarLocaleIs() {
        XCTAssertEqual(calendar.locale?.identifier, "en_US", "the fixture calendar is deliberately not French")

        let text = MeetingFactsLine.text(
            start: FrenchCalendarFixture.date(2026, 11, 26, 11, 30), duration: nil, speakerCount: nil, calendar: calendar)

        XCTAssertEqual(text, "jeu. 26 nov. · 11:30")
    }

    func testTheLanguageIsNotPartOfTheLine() {
        let text = MeetingFactsLine.text(
            start: FrenchCalendarFixture.date(2026, 11, 26, 11, 30), duration: 4320, speakerCount: 3, calendar: calendar)

        XCTAssertFalse(text.contains("fr"))
        XCTAssertFalse(text.contains("français"))
    }

    func testAMeetingWithoutAReadableFolderDateStillShowsWhatItKnows() {
        XCTAssertEqual(MeetingFactsLine.text(start: nil, duration: 4320, speakerCount: 3, calendar: calendar), "1 h 12 · 3 voix")
        XCTAssertEqual(MeetingFactsLine.text(start: nil, duration: nil, speakerCount: nil, calendar: calendar), "")
    }

    func testTheLanguageMovesToTheHelpTagInFrench() {
        XCTAssertEqual(MeetingFactsLine.languageHelp("fr"), "Langue de la transcription : français")
        XCTAssertEqual(MeetingFactsLine.languageHelp("en"), "Langue de la transcription : anglais")
    }

    func testNoLanguageMeansNoHelpTag() {
        XCTAssertNil(MeetingFactsLine.languageHelp(""))
        XCTAssertNil(MeetingFactsLine.languageHelp("   "))
    }
}
