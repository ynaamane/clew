import XCTest
@testable import OwnscribeMenuBar

final class MeetingDetailViewWiringTests: XCTestCase {
    private func detail() throws -> String { try SourceGuard.text("MeetingDetailView.swift") }

    func testTranscriptIsRenderedThroughTurnGroupingNotOnePerUtteranceRow() throws {
        let text = try detail()

        XCTAssertTrue(
            text.contains("TranscriptTurnGrouping.turns(from:"),
            "The view must consume the pure grouping function rather than iterating utterances directly, otherwise TranscriptTurnGroupingTests proves nothing about what actually renders")
        XCTAssertFalse(text.contains("private struct UtteranceRow"), "a per-utterance avatar row must stay gone")
    }

    func testTheAnchoringBandIsGatedOnTheSummaryExistingWithAtLeastOneKeyPoint() throws {
        let text = try detail()

        XCTAssertTrue(
            text.contains("AnchoringSummaryCalculator.summary(for:"),
            "The band's N/M must come from the same calculator the inspector's ratio caption uses, so the two can never disagree")
        XCTAssertTrue(
            text.contains("AnchoringBandText.content(for:"),
            "The band copy must come from the shared pure formatter, not be hand-written inline")
        XCTAssertTrue(
            text.contains("if let anchoringSummary"),
            "AnchoringSummaryCalculator.summary(for:) already returns nil when anchors data is absent or there are zero key points; the view must gate rendering on that nil rather than showing an empty box")
    }

    func testScrollToAnchorSetsTheHighlightBeforeScrollingAndScrollsThroughTheReduceMotionAwareHelper() throws {
        let text = try detail()
        let body = try SourceGuard.block(after: "private func scrollToAnchor", in: text)

        XCTAssertTrue(
            body.contains("highlightedUtteranceID = target.utteranceID"),
            "The scroll-target line must be tinted by driving state from scrollToAnchor, not by a one-off view hack")
        XCTAssertFalse(
            body.contains("withAnimation"),
            "scrollToAnchor must not animate by itself: every scroll goes through scroll(to:using:) so Reduce Motion has one place to be honoured")
        XCTAssertGreaterThanOrEqual(body.components(separatedBy: "scroll(to: target.utteranceID, using: proxy)").count - 1, 2)

        let scroll = try SourceGuard.block(after: "private func scroll(to id: UUID", in: text)
        let reduced = try XCTUnwrap(scroll.range(of: "if reduceMotion {"))
        let animated = try XCTUnwrap(scroll.range(of: "withAnimation(.easeOut(duration: 0.2))"))
        XCTAssertTrue(reduced.lowerBound < animated.lowerBound, "the instant path comes first and the animated one is the else")
        XCTAssertTrue(text.contains("@Environment(\\.accessibilityReduceMotion) private var reduceMotion"))
    }

    func testTheLineHighlightIsDecidedByThePureFunctionInTheTurnView() throws {
        XCTAssertTrue(
            try SourceGuard.text("TranscriptTurnView.swift").contains("LineHighlightDecision.isHighlighted("),
            "The line highlight must be decided by the pure, unit-tested function, not an inline == comparison that no test can reach")
    }

    func testTheFoldIsAChevronRowBuiltFromTheTestedPresentationAndCountsEveryShortLine() throws {
        let text = try detail()

        XCTAssertFalse(text.contains("Toggle(") && text.contains(".toggleStyle(.switch)"), "the stock switch must stay gone")
        XCTAssertTrue(
            text.contains("return BackchannelFoldSummary.label(for: transcript.utterances)"),
            "the count must come from every utterance of the transcript, never from the visible ones: a count taken after the fold is applied reads 0 once the fold opens, and the title and VoiceOver would disagree with the lines")
        XCTAssertTrue(text.contains("FoldPresentation.make(label: foldLabel, expanded: showBackchannel)"))

        let row = try SourceGuard.text("BackchannelFoldRow.swift")
        XCTAssertTrue(row.contains("Image(systemName: \"chevron.right\")"))
        XCTAssertTrue(row.contains(".rotationEffect(.degrees(presentation.chevronDegrees))"), "the chevron turns with the tested angle")
        XCTAssertFalse(row.contains("Capsule"), "the fold is a radius-8 row, not a pill")
        XCTAssertTrue(row.contains(".accessibilityValue(presentation.accessibilityValue)"))
        XCTAssertTrue(row.contains(".accessibilityLabel(presentation.accessibilityLabel)"))
        XCTAssertTrue(row.contains(".accessibilityIdentifier(\"meeting.backchannelToggle\")"))
        XCTAssertTrue(row.contains("@Environment(\\.accessibilityReduceMotion)"))
        XCTAssertTrue(
            row.contains(".animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: presentation.chevronDegrees)"),
            "the quarter turn is instant under Reduce Motion")
        XCTAssertTrue(row.contains(".lineLimit(1)") && row.contains(".truncationMode(.tail)"), "the preview is one line, truncated")
    }

    func testTheReadingColumnIsCappedAndCentredThroughTheReadingMeasure() throws {
        let lines = try SourceGuard.lines("MeetingDetailView.swift")
        let receiver = try XCTUnwrap(lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "readingColumn" }, "the reading column receiver was renamed")
        var chain: [String] = []
        for line in lines[(receiver + 1)...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(".") else { break }
            chain.append(trimmed)
        }

        XCTAssertEqual(
            chain,
            [
                ".frame(maxWidth: ReadingMeasure.columnWidth)",
                ".padding(.horizontal, ReadingMeasure.pageMargin)",
                ".padding(.top, 20)",
                ".padding(.bottom, 32)",
                ".frame(maxWidth: .infinity)",
            ],
            "the cap and the page margins sit on the reading column itself, and the last frame centres it; moving the cap onto the ScrollView would let the scroller, the banner and the band share one measure")
    }

    func testTheEnvelopeAnchoringFoldAndTurnsAreOneColumnInTheDesignedOrder() throws {
        let column = try SourceGuard.block(after: "private var readingColumn: some View", in: try detail())
        let order = try ["MeetingHeaderView(", "EnvelopeStrip(", "AnchoringBand(", "BackchannelFoldRow(", "transcriptBody"].map {
            try XCTUnwrap(SourceGuard.position(of: $0, in: column), "\($0) missing from the reading column")
        }

        XCTAssertEqual(order, order.sorted(), "header, envelope, anchoring band, fold, turns: the order of Prise")
    }

    func testHoveringALineMovesTheMarkerWithoutRebuildingTheWholeTranscript() throws {
        let text = try detail()

        XCTAssertFalse(
            text.contains("focus.hovered"),
            "reading the hovered line in the detail view would re-evaluate every row each time the pointer crosses one; only the marker overlay may read it")
        XCTAssertTrue(try SourceGuard.text("EnvelopeStrip.swift").contains("hovered: focus.hovered"))
        XCTAssertTrue(try SourceGuard.text("TranscriptLineRow.swift").contains("focus.hoverChanged(utterance.id, isHovering: hovering)"))
    }

    func testTheMarkerFollowsTheCopiedAndTheAnchoredLineToo() throws {
        let text = try detail()
        let from = try XCTUnwrap(text.range(of: "EnvelopeStrip("))
        let to = try XCTUnwrap(text.range(of: ".padding(.top, 16)", range: from.upperBound..<text.endIndex))
        let call = String(text[from.lowerBound..<to.lowerBound])

        XCTAssertTrue(call.contains("copied: copiedReferenceLineID, highlighted: highlightedUtteranceID"))
        XCTAssertTrue(call.contains("utterances: transcript?.utterances ?? []"))
    }

    func testTheEmptyTranscriptMessagesAreInFrenchWithTheWordTranscription() throws {
        let text = try detail()

        XCTAssertTrue(text.contains("\"Transcription illisible.\""))
        XCTAssertTrue(text.contains("Pas encore de transcription pour cette réunion."))
    }
}
