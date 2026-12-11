import XCTest
@testable import OwnscribeMenuBar

final class TranscriptLineRowLayoutTests: XCTestCase {
    func testTheTrailingSlotIsReservedInEveryStateSoTheTextNeverRewrapsOnHoverCopyOrHighlight() throws {
        let text = try SourceGuard.text("TranscriptLineRow.swift")
        let lines = try SourceGuard.lines("TranscriptLineRow.swift")
        let chain = SourceGuard.modifierChain(attachedTo: "Text(utterance.text)", in: lines)

        let padding = try XCTUnwrap(chain.firstIndex(of: ".padding(.trailing, ReadingMeasure.trailingSlotWidth)"), "the slot is reserved on the text itself, always: \(chain)")
        let overlay = try XCTUnwrap(chain.firstIndex(of: ".overlay(alignment: .topTrailing) { trailingSlot }"), "the icon and the word Copié are drawn over the reserved slot, they take no room: \(chain)")
        XCTAssertLessThan(padding, overlay, "the overlay must attach to the padded frame, not to the text before the padding")
        let mentions = try NSRegularExpression(pattern: #"\btrailingSlot\b"#).numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
        XCTAssertEqual(
            mentions, 2,
            "the slot is declared once and drawn once; a sibling in the HStack would only exist while active, which is the reflow this guards")
    }

    func testTheReservedSlotIsWiderThanTheWordCopieSoItNeverClips() {
        let copied = "Copié" as NSString
        let width = copied.size(withAttributes: [.font: NSFont.preferredFont(forTextStyle: .callout)]).width

        XCTAssertLessThan(width, ReadingMeasure.trailingSlotWidth)
    }

    func testTheTextWidthMeasureCountsTheSlotInEveryState() {
        XCTAssertEqual(
            ReadingMeasure.textWidth,
            ReadingMeasure.columnWidth - ReadingMeasure.gutterWidth - ReadingMeasure.trailingSlotWidth - 2 * ReadingMeasure.lineInset)
    }
}
