import XCTest
@testable import OwnscribeMenuBar

final class LibraryNavigationSubtitleTests: XCTestCase {
    func testTheWholeLibraryIsCountedAndSummedWithOneDurationFormat() {
        let text = LibraryNavigationSubtitle.text(shownCount: 57, totalCount: 57, knownDurations: [111_900])

        XCTAssertEqual(text, "57 réunions · 31 h 05")
    }

    func testANarrowedListSaysHowManyOfHowMany() {
        let text = LibraryNavigationSubtitle.text(shownCount: 12, totalCount: 57, knownDurations: [30_000, 1_200])

        XCTAssertEqual(text, "12 sur 57 · 8 h 40", "the duration is the displayed set's, not the library's")
    }

    func testSingularAndZeroUseTheSingularNoun() {
        XCTAssertEqual(LibraryNavigationSubtitle.text(shownCount: 1, totalCount: 1, knownDurations: []), "1 réunion")
        XCTAssertEqual(LibraryNavigationSubtitle.text(shownCount: 0, totalCount: 0, knownDurations: []), "0 réunion")
    }

    func testNarrowedToNothingStillNamesTheTotal() {
        XCTAssertEqual(LibraryNavigationSubtitle.text(shownCount: 0, totalCount: 57, knownDurations: []), "0 sur 57")
    }

    func testCountAloneWhenNoDurationIsKnown() {
        XCTAssertEqual(
            LibraryNavigationSubtitle.text(shownCount: 5, totalCount: 5, knownDurations: []), "5 réunions",
            "an empty library, or one where nothing has been transcribed yet, must not claim a duration it doesn't know")
        XCTAssertEqual(LibraryNavigationSubtitle.text(shownCount: 2, totalCount: 5, knownDurations: []), "2 sur 5")
    }

    func testUnderAnHourOmitsTheHoursComponent() {
        XCTAssertEqual(LibraryNavigationSubtitle.text(shownCount: 2, totalCount: 2, knownDurations: [90, 30]), "2 réunions · 2 min")
    }

    func testTheCountIsIndependentOfHowManyDurationsAreKnown() {
        let text = LibraryNavigationSubtitle.text(shownCount: 10, totalCount: 10, knownDurations: [600])

        XCTAssertEqual(text, "10 réunions · 10 min", "only the one known duration is summed; the count still says 10")
    }

    func testTheWindowFeedsItTheShownSetAndTheWholeLibrary() throws {
        let window = try SourceGuard.text("LibraryWindow.swift")

        XCTAssertTrue(
            window.contains("LibraryNavigationSubtitle.text(shownCount: shownMeetings.count, totalCount: appState.recentMeetings.count, knownDurations: known)"),
            "the subtitle describes the displayed set; passing the total as the shown count prints \"57 réunions\" over a list of 12")
        XCTAssertTrue(
            window.contains("shownMeetings.compactMap { meetingDurations[$0.id] }"),
            "the duration is summed over the displayed meetings, not the whole library")
    }
}
