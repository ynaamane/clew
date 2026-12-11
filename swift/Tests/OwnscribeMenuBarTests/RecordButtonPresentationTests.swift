import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class RecordButtonPresentationTests: XCTestCase {
    func testTheGlassProminentStyleIsUsedWhenNothingAsksForOpacity() {
        XCTAssertEqual(RecordButtonPresentation.style(reduceTransparency: false, increasedContrast: false), .glassProminent)
    }

    func testReduceTransparencyFallsBackToTheOpaqueProminentStyle() {
        XCTAssertEqual(RecordButtonPresentation.style(reduceTransparency: true, increasedContrast: false), .borderedProminent)
    }

    func testIncreasedContrastFallsBackToTheOpaqueProminentStyle() {
        XCTAssertEqual(RecordButtonPresentation.style(reduceTransparency: false, increasedContrast: true), .borderedProminent)
    }

    func testEitherFlagAloneIsEnoughAndBothTogetherStayOpaque() {
        XCTAssertEqual(RecordButtonPresentation.style(reduceTransparency: true, increasedContrast: true), .borderedProminent)
    }

    func testRedIsReservedForTheRecordingState() {
        XCTAssertEqual(RecordButtonPresentation.tint(isRecording: true), AppSurface.recording)
        XCTAssertNotEqual(
            RecordButtonPresentation.tint(isRecording: false), AppSurface.recording,
            "the idle button is neutral ink; red appears only while a recording is running")
        XCTAssertEqual(RecordButtonPresentation.tint(isRecording: false), AppSurface.ink)
    }

    func testTheSymbolChangesShapeWithTheStateAndNotOnlyColour() {
        XCTAssertNotEqual(
            RecordButtonPresentation.symbolName(isRecording: true),
            RecordButtonPresentation.symbolName(isRecording: false))
    }

    func testEverySymbolTheShellToolbarUsesResolvesOnThisOS() {
        for name in LibraryToolbarSymbols.all {
            XCTAssertNotNil(
                NSImage(systemSymbolName: name, accessibilityDescription: nil),
                "SF Symbol \(name) does not exist on this macOS; the toolbar item would render empty")
        }
    }

    func testToolbarSymbolsAreDistinctSoNoTwoButtonsLookAlike() {
        XCTAssertEqual(Set(LibraryToolbarSymbols.all).count, LibraryToolbarSymbols.all.count)
    }
}
