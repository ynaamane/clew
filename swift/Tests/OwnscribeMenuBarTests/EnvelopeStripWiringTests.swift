import XCTest
@testable import OwnscribeMenuBar

final class EnvelopeStripWiringTests: XCTestCase {
    private func strip() throws -> String { try SourceGuard.text("EnvelopeStrip.swift") }

    func testTheAxisThinsItsTicksToTheWidthTheCanvasIsDrawnAt() throws {
        let axis = try SourceGuard.block(after: "private func drawAxis(in context: inout GraphicsContext, size: CGSize)", in: try strip())

        XCTAssertTrue(
            axis.contains("TimeAxis.ticks(duration: duration, maxCount: TimeAxis.maxCount(forWidth: size.width))"),
            "MEASURED at a 467 pt detail pane: eight ticks put 00:00 and 10:00 on top of each other. The budget has to come from the width the Canvas is actually given, which only the Canvas knows")
    }

    func testTheBarsAreMaxPooledToTheWidthAndDrawnInTheNeutralEnvelopeToken() throws {
        let bars = try SourceGuard.block(after: "private func drawBars(in context: inout GraphicsContext, size: CGSize)", in: try strip())

        XCTAssertTrue(bars.contains("EnvelopeGeometry.reduce(buckets: buckets, to: EnvelopeGeometry.barCount(forWidth: size.width))"))
        XCTAssertTrue(bars.contains("AppSurface.envelope.color"), "neutral ink: the accent belongs to the marker alone")
        XCTAssertFalse(try strip().contains("AppAccentColor.color.opacity"), "no accent-coloured bars")
    }

    func testEachLaneIsDrawnInItsVoicesColourFromTheMeetingsPalette() throws {
        let lanes = try SourceGuard.block(after: "private func drawLanes(in context: inout GraphicsContext, size: CGSize)", in: try strip())

        XCTAssertTrue(lanes.contains("palette.fill(for: lane.speaker).color"))
        XCTAssertTrue(lanes.contains("for onset in lane.onsets"), "ticks at the real onsets, never a drawn width")
        XCTAssertFalse(lanes.contains("duration"), "a lane mark has no width: the transcript carries a start per line and no end")
    }

    func testTheStripIsOneSpokenElementDescribedByTheTestedLabel() throws {
        let text = try strip()

        XCTAssertTrue(text.contains(".accessibilityElement(children: .ignore)"))
        XCTAssertTrue(text.contains("EnvelopeAccessibility.label("))
    }

    func testTheMarkerOverlayNeverStealsThePointerFromTheLinesBelow() throws {
        let overlay = try SourceGuard.block(after: "private struct EnvelopeMarkerOverlay: View", in: try strip())

        XCTAssertTrue(overlay.contains(".allowsHitTesting(false)"))
        XCTAssertTrue(overlay.contains(".animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: marker)"), "the marker glides in 120 ms and jumps under Reduce Motion")
        XCTAssertTrue(overlay.contains("AppAccentColor.color") && overlay.contains("AppAccentColor.text.color"))
    }
}
