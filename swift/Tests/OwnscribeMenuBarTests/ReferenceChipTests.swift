import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class ReferenceChipLabelTests: XCTestCase {
    private let realShape = "2026-11-26_1130_revue-du-plan-de-bascule-et-de-la-fenetre-de-maintenance"

    func testAnIdentifierThatFitsIsShownWhole() {
        XCTAssertEqual(ReferenceChipLabel.truncated("2026-11-26_1130_revue-plan", max: 40), "2026-11-26_1130_revue-plan")
    }

    func testATruncatedIdentifierKeepsItsDayAndTimeAndItsTail() {
        let shown = ReferenceChipLabel.truncated(realShape, max: 34)

        XCTAssertTrue(shown.hasPrefix("2026-11-26_1130"), "the day and the time are what tell two meetings apart: \(shown)")
        XCTAssertTrue(shown.hasSuffix("maintenance"), "the tail names the meeting: \(shown)")
        XCTAssertTrue(shown.contains("…"))
    }

    func testTheResultIsExactlyTheRequestedLength() {
        for max in [20, 28, 34, 50] {
            XCTAssertEqual(ReferenceChipLabel.truncated(realShape, max: max).count, max)
        }
    }

    func testTheEllipsisIsGluedToBothSidesWithNoSpace() {
        XCTAssertFalse(ReferenceChipLabel.truncated(realShape, max: 34).contains(" …"))
        XCTAssertFalse(ReferenceChipLabel.truncated(realShape, max: 34).contains("… "))
    }

    func testAnIdentifierWithoutTheTimestampShapeFallsBackToAPlainCut() {
        XCTAssertEqual(ReferenceChipLabel.truncated("un-identifiant-sans-horodatage", max: 12), "un-identifi…")
    }

    func testABudgetTooSmallForThePrefixStillReturnsSomethingOfThatLength() {
        XCTAssertEqual(ReferenceChipLabel.truncated(realShape, max: 10).count, 10)
        XCTAssertEqual(ReferenceChipLabel.truncated(realShape, max: 0), "")
    }
}

final class ChipMetricsTests: XCTestCase {
    func testTheCopiedStateKeepsTheWidthOfTheIdleOneForALongIdentifier() {
        let id = "2026-11-26_1130_revue-plan-bascule"

        XCTAssertEqual(
            ChipMetrics.width(idleLabel: id, copiedLabel: "Copié"),
            ChipMetrics.idleWidth(idleLabel: id), accuracy: 0.001,
            "the chip must not shrink when it says Copié, or the technical line reflows under the pointer")
    }

    func testAnIdentifierShorterThanTheConfirmationNeverClipsTheConfirmation() {
        let width = ChipMetrics.width(idleLabel: "a", copiedLabel: "Copié")

        XCTAssertGreaterThanOrEqual(width, ChipMetrics.idleWidth(idleLabel: "a"))
        XCTAssertGreaterThan(width, ChipMetrics.idleWidth(idleLabel: "a"), "Copié is wider than one monospaced character")
    }

    func testTheIdleWidthGrowsWithTheNumberOfMonospacedCharacters() {
        let short = ChipMetrics.idleWidth(idleLabel: String(repeating: "a", count: 10))
        let long = ChipMetrics.idleWidth(idleLabel: String(repeating: "a", count: 30))
        let mono = NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)
        let advance = ("a" as NSString).size(withAttributes: [.font: mono]).width

        XCTAssertEqual(long - short, advance * 20, accuracy: 0.5)
    }

    func testTheChipIsAtLeastTwentyEightPointsHighSoItIsAPointerTarget() {
        XCTAssertGreaterThanOrEqual(ChipMetrics.height, 28)
        XCTAssertEqual(ChipMetrics.cornerRadius, 8)
    }
}
