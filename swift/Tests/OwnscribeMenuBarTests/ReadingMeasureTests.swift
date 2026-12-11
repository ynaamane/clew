import AppKit
import SwiftUI
import XCTest
@testable import OwnscribeMenuBar

final class ReadingMeasureTests: XCTestCase {
    private let frenchSample = "Oui, une seconde. Voilà. Donc côté données, il reste trois tables à migrer, dont les factures archivées, et le risque principal est la fenêtre de coupure."

    private var newYork: NSFont { ReadingMeasure.transcriptFont }

    private var averageAdvance: CGFloat {
        (frenchSample as NSString).size(withAttributes: [.font: newYork]).width / CGFloat(frenchSample.count)
    }

    func testTheTranscriptFaceIsTheSerifOneAtTheTitleThreeSize() {
        XCTAssertEqual(newYork.pointSize, 15, "title3 is 15 pt on macOS; the serif face is New York")
        XCTAssertTrue(newYork.fontName.lowercased().contains("newyork") || newYork.familyName?.contains("New York") == true, "got \(newYork.fontName)")
    }

    func testALineHoldsBetweenFiftyFiveAndSeventyCharactersOfNewYork() {
        let characters = ReadingMeasure.textWidth / averageAdvance

        XCTAssertGreaterThanOrEqual(characters, 55, "measured \(characters) characters per line")
        XCTAssertLessThanOrEqual(characters, 70, "measured \(characters) characters per line; the whole reading column is \(ReadingMeasure.columnWidth) pt")
    }

    func testTheReadingColumnIsTheDesignedFiveHundredAndSixtyPoints() {
        XCTAssertEqual(ReadingMeasure.columnWidth, 560)
    }

    func testTheTextWidthIsTheColumnMinusTheGutterTheCopySlotAndTheLineInsets() {
        XCTAssertEqual(
            ReadingMeasure.textWidth,
            ReadingMeasure.columnWidth - ReadingMeasure.gutterWidth - ReadingMeasure.trailingSlotWidth - 2 * ReadingMeasure.lineInset)
    }

    func testTheWholeColumnFitsTheDetailPaneAtTheDefaultWindowWithTheInspectorClosed() {
        let detail = LibraryLayout.detailWidth(windowWidth: LibraryLayout.defaultWindow.width, inspectorOpen: false)

        XCTAssertGreaterThanOrEqual(detail, ReadingMeasure.columnWidth + 2 * ReadingMeasure.pageMargin)
    }

    func testTheColumnCompressesRatherThanOverflowsWithTheInspectorOpen() {
        let detail = LibraryLayout.detailWidth(windowWidth: LibraryLayout.defaultWindow.width, inspectorOpen: true)

        XCTAssertGreaterThanOrEqual(detail, LibraryLayout.detailMinWidth)
        XCTAssertLessThan(detail, ReadingMeasure.columnWidth + 2 * ReadingMeasure.pageMargin)
        XCTAssertGreaterThan(detail - 2 * ReadingMeasure.pageMargin, ReadingMeasure.gutterWidth + ReadingMeasure.trailingSlotWidth)
    }

    @MainActor
    func testTheLinePitchSwiftUIActuallyLaysOutIsOnePointFourFiveTimesTheFontSize() {
        func height(lines: Int) -> CGFloat {
            let text = Array(repeating: "Alors pour la revue", count: lines).joined(separator: "\n")
            let host = NSHostingView(
                rootView: Text(text)
                    .font(.title3)
                    .fontDesign(.serif)
                    .lineSpacing(ReadingMeasure.lineSpacing)
                    .fixedSize())
            return host.fittingSize.height
        }

        let pitch = (height(lines: 3) - height(lines: 1)) / 2

        XCTAssertEqual(pitch / newYork.pointSize, 1.45, accuracy: 0.03, "measured pitch \(pitch) pt for a \(newYork.pointSize) pt face")
    }

    func testTheExtraSpacingIsAFewPointsNotTheDoubleSpacingOfARatioTakenOnTheWrongHeight() {
        XCTAssertGreaterThan(ReadingMeasure.lineSpacing, 3)
        XCTAssertLessThan(ReadingMeasure.lineSpacing, 5)
    }
}
