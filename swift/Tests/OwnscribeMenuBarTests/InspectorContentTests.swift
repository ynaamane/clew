import XCTest
@testable import OwnscribeMenuBar

final class KeyPointTrailingTests: XCTestCase {
    private func anchored(_ pairs: [(String, String)]) -> KeyPointWithAnchors {
        var anchors: [String: [TokenAnchor]] = [:]
        for (token, timestamp) in pairs { anchors[token, default: []].append(TokenAnchor(timestamp: timestamp, context: "…")) }
        return KeyPointWithAnchors(text: "Un point clé", anchors: anchors)
    }

    func testAnAnchoredPointShowsItsTimecodeInChronologicalOrder() {
        let trailing = KeyPointTrailing.make(for: anchored([("Alpha", "13:32"), ("Zulu", "05:28")]))

        XCTAssertEqual(trailing, .evidence([AnchorEvidenceChip(token: "Zulu", timestamp: "05:28"), AnchorEvidenceChip(token: "Alpha", timestamp: "13:32")]))
    }

    func testTwoTokensAtTheSameTimecodeShowItOnce() {
        let trailing = KeyPointTrailing.make(for: anchored([("JWT", "05:28"), ("Lambda", "05:28")]))

        guard case .evidence(let chips) = trailing else { return XCTFail("\(trailing)") }
        XCTAssertEqual(chips.map(\.timestamp), ["05:28"])
    }

    func testAnHourLongTimecodeSortsAfterAMinuteOne() {
        let trailing = KeyPointTrailing.make(for: anchored([("a", "1:02:41"), ("b", "59:00")]))

        guard case .evidence(let chips) = trailing else { return XCTFail("\(trailing)") }
        XCTAssertEqual(chips.map(\.timestamp), ["59:00", "1:02:41"])
    }

    func testAPointWithNoPassageIsUnanchoredNotUnverified() {
        XCTAssertEqual(KeyPointTrailing.make(for: KeyPointWithAnchors(text: "x", anchors: [:])), .unanchored)
    }

    func testAPointWhoseAnchoringHasNeverRunIsUnverifiedNotUnanchored() {
        XCTAssertEqual(KeyPointTrailing.make(for: KeyPointWithAnchors(text: "x", anchors: nil)), .unverified)
    }

    func testTheWordsAndGlyphsOfTheTwoNegativeStatesAreDistinct() {
        XCTAssertEqual(KeyPointTrailing.unanchored.words, "non ancré")
        XCTAssertEqual(KeyPointTrailing.unverified.words, "non vérifié")
        XCTAssertEqual(KeyPointTrailing.unanchored.symbolName, "pin.slash")
        XCTAssertNil(KeyPointTrailing.unverified.symbolName)
        XCTAssertNil(KeyPointTrailing.evidence([]).words)
    }
}

final class InspectorCopyTests: XCTestCase {
    func testTheSectionTitlesAreSentenceCaseFrench() {
        XCTAssertEqual(InspectorCopy.summaryTitle, "Résumé")
        XCTAssertEqual(InspectorCopy.keyPointsTitle, "Points clés")
        XCTAssertEqual(InspectorCopy.actionsTitle, "Actions")
        XCTAssertEqual(InspectorCopy.voicesTitle, "Voix")
        XCTAssertEqual(InspectorCopy.tracksTitle, "Pistes audio")
    }

    func testTheSummaryIsFlaggedAsUnverifiedBecauseOnlyKeyPointsAreAnchored() {
        XCTAssertEqual(InspectorCopy.summaryUnverified, "non vérifiée")
    }

    func testTheEmptySummaryExplainsTheConsequenceForSearch() {
        XCTAssertEqual(
            InspectorCopy.noSummary,
            "Pas encore de résumé : la recherche par résumé ne trouve pas cette réunion.")
    }

    func testAMeetingWithoutActionsSaysSoInsteadOfShowingTheSummarisersEnglishPlaceholder() {
        XCTAssertEqual(InspectorCopy.noActions, "Aucune action")
    }

    func testTheKeyPointsRatioReadsAsAFractionOfAnchoredPoints() {
        XCTAssertEqual(PointsClesCaption.ratioText(for: AnchoringSummary(anchored: 6, total: 7)), "6/7 ancrés")
        XCTAssertNil(PointsClesCaption.ratioText(for: nil), "anchoring never ran: no ratio, not even 0/N")
    }
}
