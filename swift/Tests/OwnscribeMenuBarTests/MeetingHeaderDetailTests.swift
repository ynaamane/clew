import XCTest
@testable import OwnscribeMenuBar

final class MeetingHeaderDetailTests: XCTestCase {
    func testSpeakerCountDoesNotLeakInflectionMarkupToTheUser() {
        let detail = MeetingHeaderDetail.text(
            date: "30 Jul · 11:41",
            duration: 5,
            speakerCount: 1
        )

        XCTAssertFalse(
            detail.contains("^["),
            "Inflection markup reached the user verbatim: \(detail). Text(String) renders a String variable literally — only a literal or LocalizedStringKey resolves ^[…](inflect:).")
        XCTAssertFalse(detail.contains("inflect"), "Rendered detail must not name the inflection API: \(detail)")
        XCTAssertTrue(detail.contains("1 voix"), "Singular speaker count must still read naturally: \(detail)")
    }

    func testPluralSpeakerCountReadsNaturally() {
        let detail = MeetingHeaderDetail.text(date: "27 Jul · 15:36", duration: 1050, speakerCount: 3)

        XCTAssertTrue(detail.contains("3 voix"), "Expected a plural speaker count in: \(detail)")
        XCTAssertFalse(detail.contains("^["), "Plural path must not leak markup either: \(detail)")
    }

    func testAbsentTranscriptFactsAreOmittedRatherThanShownAsZero() {
        let detail = MeetingHeaderDetail.text(date: "29 Jul · 15:37", duration: nil, speakerCount: nil)

        XCTAssertEqual(detail, "29 Jul · 15:37", "A meeting with no transcript must show its date alone, never 0:00 or 0 voix")
    }

    func testDurationUsesTheSharedUnitFormat() {
        let detail = MeetingHeaderDetail.text(date: "27 juil. · 15:36", duration: 1050, speakerCount: nil)

        XCTAssertEqual(detail, "27 juil. · 15:36 · 18 min", "1050 s is 17 min 30 s, which rounds to 18 min; mm:ss is for timecodes only")
        XCTAssertEqual(
            MeetingHeaderDetail.text(date: "26 nov.", duration: 4320, speakerCount: 3),
            "26 nov. · 1 h 12 · 3 voix")
    }
}
