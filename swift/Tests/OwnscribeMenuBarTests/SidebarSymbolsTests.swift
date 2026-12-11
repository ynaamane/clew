import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class SidebarSymbolsTests: XCTestCase {
    private let shown: [LibraryFilter] = [.all, .withActions, .unanchored, .notIndexed]

    func testEverySidebarSymbolResolvesOnThisOS() {
        for filter in shown + [.speaker("Sam")] {
            XCTAssertNotNil(
                NSImage(systemSymbolName: filter.symbolName, accessibilityDescription: nil),
                "\(filter) names \"\(filter.symbolName)\", which is not an SF Symbol here: SwiftUI would draw nothing in that icon column")
        }
    }

    func testNoTwoSidebarRowsShareASymbol() {
        let names = shown.map(\.symbolName)

        XCTAssertEqual(Set(names).count, names.count, "two rows with one glyph cannot be told apart by their icon: \(names)")
    }

    func testTheSymbolsThatLookedLikeAnotherControlAreGone() {
        let names = Set(shown.map(\.symbolName))

        for retired in ["square.stack", "star", "slash.circle", "flag", "plus"] {
            XCTAssertFalse(names.contains(retired), "\"\(retired)\" was replaced: square.stack read as a trash can beside the real trash, star and slash.circle meant nothing here")
        }
    }

    func testTheValidatedSetIsPinnedSoAChangeIsDeliberate() {
        XCTAssertEqual(LibraryFilter.all.symbolName, "tray.full")
        XCTAssertEqual(LibraryFilter.withActions.symbolName, "checklist")
        XCTAssertEqual(LibraryFilter.unanchored.symbolName, "pin.slash", "the same glyph marks an unanchored row in the list")
        XCTAssertEqual(LibraryFilter.notIndexed.symbolName, "text.badge.xmark")
    }

    func testTheSidebarFilterAndTheRowIndicatorShareTheirGlyphs() {
        XCTAssertEqual(LibraryFilter.unanchored.symbolName, RowIndicator.unanchored(count: 1).symbolName)
        XCTAssertEqual(LibraryFilter.withActions.symbolName, RowIndicator.actions(count: 1).symbolName)
    }
}
