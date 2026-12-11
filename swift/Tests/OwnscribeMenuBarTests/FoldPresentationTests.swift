import XCTest
@testable import OwnscribeMenuBar

final class FoldPresentationTests: XCTestCase {
    private func interjections(_ texts: [String]) -> [Utterance] {
        texts.enumerated().map { Utterance(speaker: "Lucie", start: TimeInterval($0.offset * 10), text: $0.element) }
    }

    private func label(_ texts: [String]) throws -> BackchannelFoldLabel {
        try XCTUnwrap(BackchannelFoldSummary.label(for: interjections(texts)))
    }

    func testTheTitleCountsTheShortLinesAndDropsTheOldMasquedWording() throws {
        let fold = FoldPresentation.make(label: try label(["Ouais.", "OK.", "Mm-hm."]), expanded: false)

        XCTAssertEqual(fold.title, "3 interventions courtes")
        XCTAssertFalse(fold.title.contains("masquée"))
    }

    func testASingleShortLineReadsInTheSingular() throws {
        let fold = FoldPresentation.make(label: try label(["Ouais."]), expanded: false)

        XCTAssertEqual(fold.title, "1 intervention courte")
    }

    func testThePreviewQuotesTheFirstDistinctLinesInTheirOwnWords() throws {
        let fold = FoldPresentation.make(label: try label(["Ouais.", "OK.", "Ouais.", "Mm-hm."]), expanded: false)

        XCTAssertEqual(fold.preview, "« Ouais. » « OK. » « Mm-hm. »")
    }

    func testTheTitleAndTheVoiceOverCountAreTheSameNumberOfShortLines() throws {
        let texts = (0..<41).map { ["Ouais.", "OK.", "Mm-hm.", "Voilà."][$0 % 4] }
        let fold = FoldPresentation.make(label: try label(texts), expanded: false)

        XCTAssertEqual(fold.title, "41 interventions courtes")
        XCTAssertEqual(fold.accessibilityLabel, "41 interventions courtes")
    }

    func testTheStateIsSpokenAsReduitOrDeveloppe() throws {
        let collapsed = FoldPresentation.make(label: try label(["Ouais."]), expanded: false)
        let expanded = FoldPresentation.make(label: try label(["Ouais."]), expanded: true)

        XCTAssertEqual(collapsed.accessibilityValue, "réduit")
        XCTAssertEqual(expanded.accessibilityValue, "développé")
    }

    func testOpeningTheFoldTurnsTheChevronAQuarterTurnAndDropsThePreview() throws {
        let collapsed = FoldPresentation.make(label: try label(["Ouais.", "OK."]), expanded: false)
        let expanded = FoldPresentation.make(label: try label(["Ouais.", "OK."]), expanded: true)

        XCTAssertEqual(collapsed.chevronDegrees, 0)
        XCTAssertEqual(expanded.chevronDegrees, 90)
        XCTAssertFalse(collapsed.preview.isEmpty)
        XCTAssertEqual(expanded.preview, "", "once the lines are in the flow the preview repeats them")
    }

    func testTheExamplesGoUpToSixDistinctLinesSoTheOneLinePreviewIsFilledInTheReadingColumn() throws {
        let fold = FoldPresentation.make(
            label: try label(["Ouais.", "OK.", "Mm-hm.", "Voilà.", "D’accord.", "Oui.", "Hmm.", "Ah."]), expanded: false)

        XCTAssertEqual(fold.preview.components(separatedBy: "»").count - 1, 6)
    }
}
