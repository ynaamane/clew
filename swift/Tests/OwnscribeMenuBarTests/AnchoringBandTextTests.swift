import XCTest
@testable import OwnscribeMenuBar

final class AnchoringBandTextTests: XCTestCase {
    func testSomeUnanchoredReadsAsTwoClausesWithTheMissingOneNamed() {
        let content = AnchoringBandText.content(for: AnchoringSummary(anchored: 6, total: 7))

        XCTAssertEqual(content.primary, "6 points clés sur 7 ancrés")
        XCTAssertEqual(content.secondary, "1 sans passage correspondant")
        XCTAssertTrue(content.hasUnanchored)
    }

    func testEveryPointAnchoredHasNoSecondClauseAndNoAttention() {
        let content = AnchoringBandText.content(for: AnchoringSummary(anchored: 7, total: 7))

        XCTAssertEqual(content.primary, "7 points clés sur 7 ancrés")
        XCTAssertNil(content.secondary)
        XCTAssertFalse(content.hasUnanchored)
    }

    func testASingleKeyPointAgreesInTheSingular() {
        XCTAssertEqual(AnchoringBandText.content(for: AnchoringSummary(anchored: 1, total: 1)).primary, "1 point clé sur 1 ancré")
        XCTAssertEqual(AnchoringBandText.content(for: AnchoringSummary(anchored: 0, total: 1)).primary, "0 point clé sur 1 ancré")
    }

    func testARealZeroIsStatedNotHidden() {
        let content = AnchoringBandText.content(for: AnchoringSummary(anchored: 0, total: 3))

        XCTAssertEqual(content.primary, "0 point clé sur 3 ancrés")
        XCTAssertEqual(content.secondary, "3 sans passage correspondant")
    }

    func testTheClickInstructionMovedToTheHelpTagAndSpeaksInTheInfinitive() {
        let content = AnchoringBandText.content(for: AnchoringSummary(anchored: 6, total: 7))

        XCTAssertFalse(content.primary.contains("Clique "))
        XCTAssertNil(content.help.range(of: #"\bClique\b"#, options: .regularExpression), "no tutoiement anywhere in the interface")
        XCTAssertTrue(content.help.contains("Cliquer sur un point clé"), "the infinitive is the single address form")
        XCTAssertTrue(content.help.contains("inspecteur"))
        XCTAssertFalse(content.help.contains("transcript "), "the interface says transcription")
    }

    func testTheSpokenSummaryJoinsBothClausesWithoutTheSeparatorGlyph() {
        let content = AnchoringBandText.content(for: AnchoringSummary(anchored: 6, total: 7))

        XCTAssertEqual(content.accessibilityLabel, "6 points clés sur 7 ancrés, 1 sans passage correspondant")
    }
}
