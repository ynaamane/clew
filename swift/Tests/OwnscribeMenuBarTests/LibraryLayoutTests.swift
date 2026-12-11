import XCTest
@testable import OwnscribeMenuBar

final class LibraryLayoutTests: XCTestCase {
    func testTheDefaultWindowIs1280By800() {
        XCTAssertEqual(LibraryLayout.defaultWindow.width, 1280)
        XCTAssertEqual(LibraryLayout.defaultWindow.height, 800)
    }

    func testEveryColumnDeclaresMinBelowIdealBelowMax() {
        for (name, column) in [("sidebar", LibraryLayout.sidebar), ("list", LibraryLayout.list), ("inspector", LibraryLayout.inspector)] {
            XCTAssertLessThanOrEqual(column.min, column.ideal, "\(name) minimum must not exceed its ideal")
            XCTAssertLessThanOrEqual(column.ideal, column.max, "\(name) ideal must not exceed its maximum")
        }
    }

    func testTheListColumnIsAtLeast320PointsWide() {
        XCTAssertGreaterThanOrEqual(LibraryLayout.list.min, 320)
        XCTAssertGreaterThanOrEqual(LibraryLayout.list.ideal, 320)
    }

    func testTheReadingColumnKeeps460PointsAtTheDefaultWindowWithTheInspectorClosed() {
        let detail = LibraryLayout.detailWidth(windowWidth: LibraryLayout.defaultWindow.width, inspectorOpen: false)

        XCTAssertGreaterThanOrEqual(detail, LibraryLayout.detailMinWidth)
        XCTAssertGreaterThanOrEqual(detail, 460)
    }

    func testTheReadingColumnKeeps460PointsAtTheDefaultWindowWithTheInspectorOpen() {
        let detail = LibraryLayout.detailWidth(windowWidth: LibraryLayout.defaultWindow.width, inspectorOpen: true)

        XCTAssertGreaterThanOrEqual(
            detail, 460,
            "opening the inspector at 1280 must not squeeze the reading column under 460; measured \(detail)")
    }

    func testOpeningTheInspectorTakesExactlyItsIdealWidthFromTheReadingColumn() {
        let closed = LibraryLayout.detailWidth(windowWidth: 1280, inspectorOpen: false)
        let open = LibraryLayout.detailWidth(windowWidth: 1280, inspectorOpen: true)

        XCTAssertEqual(closed - open, LibraryLayout.inspector.ideal)
    }

    func testTheMinimumWindowWidthIsTheSumOfTheColumnMinimaPlusTheChromeWithTheInspectorClosed() {
        XCTAssertEqual(
            LibraryLayout.minimumWindowWidth,
            LibraryLayout.sidebar.min + LibraryLayout.floatingSidebarInset + LibraryLayout.list.min
                + LibraryLayout.columnDivider + LibraryLayout.detailMinWidth)
    }

    func testTheModelMatchesTheWidthsMeasuredInTheRenderedSplitView() {
        XCTAssertEqual(
            LibraryLayout.detailWidth(windowWidth: 1280, inspectorOpen: false), 747,
            "MEASURED in the hosted NSSplitView at 1280 wide: sidebar 212 (204 plus the 8 pt floating inset), list 320, 1 pt divider, detail 747")
        XCTAssertEqual(
            LibraryLayout.detailWidth(windowWidth: 1280, inspectorOpen: true), 467,
            "MEASURED with the inspector open: 747 minus its 280 leaves a 467 pt reading column")
    }

    func testTheDefaultWindowIsWiderThanTheMinimumWithTheInspectorOpenAsWell() {
        let minimumWithInspector = LibraryLayout.minimumWindowWidth + LibraryLayout.inspector.min

        XCTAssertGreaterThan(LibraryLayout.defaultWindow.width, minimumWithInspector)
    }
}
