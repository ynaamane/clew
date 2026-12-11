import XCTest
@testable import OwnscribeMenuBar

final class MeetingRowTitleCollisionTests: XCTestCase {
    private func resolve(_ name: String) -> MeetingRowTitle.Pair {
        MeetingRowTitle.resolve(directory: URL(fileURLWithPath: "/tmp/\(name)"), cache: MeetingFactsCache())
    }

    func testASameMinuteCounterIsNotATitle() {
        let pair = resolve("2026-11-25_1404_2")

        XCTAssertEqual(pair.title, "14:04", "the _2 the app adds when two recordings start in one minute is a counter, not a slug")
        XCTAssertEqual(pair.subtitle, "25 nov.")
    }

    func testACounterOfSeveralDigitsIsNotATitleEither() {
        XCTAssertEqual(resolve("2026-11-25_1404_10").title, "14:04")
    }

    func testACounterInFrontOfASlugIsDroppedAndTheSlugIsTheTitle() {
        let pair = resolve("2026-11-25_1404_2_budget-review")

        XCTAssertEqual(pair.title, "Budget review")
        XCTAssertEqual(pair.subtitle, "25 nov. · 14:04")
    }

    func testADigitInsideARealSlugIsKept() {
        XCTAssertEqual(resolve("2026-11-25_1404_budget-2").title, "Budget 2")
        XCTAssertEqual(resolve("2026-11-25_1404_2024-plan").title, "2024 plan")
    }

    func testAFolderWithoutAnySuffixStillShowsItsTime() {
        XCTAssertEqual(resolve("2026-11-25_1404").title, "14:04")
    }
}
