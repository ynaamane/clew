import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class RowIndicatorTests: XCTestCase {
    private func decide(processing: Bool = false, unanchored: Int? = nil, actions: Int? = nil) -> RowIndicator? {
        RowIndicator.decide(
            isProcessing: processing,
            anchor: UnanchoredClaimBadge.state(unanchoredClaimCount: unanchored),
            actionCount: actions)
    }

    func testTheDefaultMeetingCarriesNoIndicatorAtAll() {
        XCTAssertNil(decide(), "a meeting nobody analysed is the common case; marking it makes every row noisy")
        XCTAssertNil(decide(unanchored: nil, actions: nil))
    }

    func testUnknownAndCleanAnchoringAreBothQuiet() {
        XCTAssertNil(decide(unanchored: nil), "unchecked is not alarming")
        XCTAssertNil(decide(unanchored: 0), "every key point has its evidence: nothing to flag")
    }

    func testOnlyARealActionCountIsMarked() {
        XCTAssertNil(decide(actions: 0))
        XCTAssertNil(decide(actions: nil))
        XCTAssertEqual(decide(actions: 3), .actions(count: 3))
    }

    func testUnanchoredClaimsAreMarkedWithTheirCount() {
        XCTAssertEqual(decide(unanchored: 2), .unanchored(count: 2))
    }

    func testPriorityIsProcessingThenUnanchoredThenActions() {
        XCTAssertEqual(decide(processing: true, unanchored: 2, actions: 3), .processing)
        XCTAssertEqual(decide(processing: false, unanchored: 2, actions: 3), .unanchored(count: 2))
        XCTAssertEqual(decide(processing: false, unanchored: 0, actions: 3), .actions(count: 3))
        XCTAssertEqual(decide(processing: true), .processing)
    }

    func testEveryMinorityStateIsListedEvenWhenOnlyTheFirstGetsAnIcon() {
        let states = RowIndicator.all(isProcessing: true, anchor: .unanchored(count: 1), actionCount: 4)

        XCTAssertEqual(states, [.processing, .unanchored(count: 1), .actions(count: 4)])
        XCTAssertTrue(RowIndicator.all(isProcessing: false, anchor: .neverChecked, actionCount: nil).isEmpty)
    }

    func testTheSpokenSummaryNamesEveryStateNotJustTheVisibleOne() {
        let summary = RowIndicator.accessibilitySummary(of: [.unanchored(count: 1), .actions(count: 4)])

        XCTAssertEqual(summary, "1 point clé non ancré, 4 actions relevées")
        XCTAssertNil(RowIndicator.accessibilitySummary(of: []))
    }

    func testHelpTextInflectsForOneAndMany() {
        XCTAssertEqual(RowIndicator.unanchored(count: 1).help, "1 point clé non ancré dans la transcription")
        XCTAssertEqual(RowIndicator.unanchored(count: 3).help, "3 points clés non ancrés dans la transcription")
        XCTAssertEqual(RowIndicator.actions(count: 1).help, "1 action relevée")
        XCTAssertEqual(RowIndicator.actions(count: 5).help, "5 actions relevées")
        XCTAssertEqual(RowIndicator.processing.help, "En traitement")
    }

    func testEveryIndicatorUsesADistinctRealSymbol() {
        let symbols = [RowIndicator.processing, .unanchored(count: 1), .actions(count: 1)].map(\.symbolName)

        XCTAssertEqual(Set(symbols).count, symbols.count)
        for symbol in symbols {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), "\(symbol) is not an SF Symbol on this OS")
        }
    }

    func testOnlyTheAttentionStateIsDrawnInTheAttentionColour() {
        XCTAssertTrue(RowIndicator.unanchored(count: 1).isAttention)
        XCTAssertFalse(RowIndicator.actions(count: 1).isAttention, "orange is reserved for attention; an action list is not a warning")
        XCTAssertFalse(RowIndicator.processing.isAttention)
    }

    func testNoGreyPillSurvivesInTheSources() throws {
        XCTAssertFalse(FileManager.default.fileExists(atPath: SourceGuard.sourceURL("MeetingStatusBadge.swift").path), "the pill component is replaced by the indicator column")
        let row = try SourceGuard.text("MeetingRowView.swift")
        XCTAssertFalse(row.contains("MeetingStatusBadge"))
        XCTAssertFalse(row.contains("non vérifiée") || row.contains("non indexée"), "per-row pills for the default state are gone; the sidebar filter carries the not-indexed count")
    }
}
