import XCTest
@testable import OwnscribeMenuBar

final class GlassPlacementTests: XCTestCase {
    func testTheSidebarListCarriesNoManualGlassBecauseTheSystemAlreadyGivesTheSidebarItsOwn() throws {
        let lines = try SourceGuard.lines("LibrarySidebarView.swift")

        let listChain = SourceGuard.modifierChain(attachedTo: "List(selection: $selection)", in: lines)

        XCTAssertFalse(
            listChain.contains { $0.contains(".glassEffect(") },
            "LibrarySidebarView.swift: a manual glassEffect on the sidebar List stacks a second glass on the system's. Its own modifier chain: \(listChain)")
    }

    func testTheInspectorScrollViewCarriesNoGlassBecauseTheInspectorIsContent() throws {
        let lines = try SourceGuard.lines("MeetingInspector.swift")

        let chain = SourceGuard.modifierChain(attachedTo: "ScrollView {", in: lines)

        XCTAssertFalse(
            chain.contains { $0.contains(".glassEffect(") },
            "MeetingInspector.swift: HIG, \"Don't use Liquid Glass in the content layer.\" The inspector is text reread the next morning. Its own modifier chain: \(chain)")
        XCTAssertTrue(
            chain.contains { $0.contains(".background(AppSurface.inspector.color)") },
            "the inspector replaces the glass with an opaque semantic background. Its own modifier chain: \(chain)")
    }

    func testTheTranscriptKeepsAnOpaqueBackgroundBecauseItIsTheContentLayer() throws {
        let detail = try SourceGuard.text("MeetingDetailView.swift")

        XCTAssertTrue(
            detail.contains(".background(.background)"),
            "The transcript is the content layer and must stay opaque.")
        XCTAssertFalse(
            detail.contains(".glassEffect("),
            "HIG: \"Don't use Liquid Glass in the content layer.\" A transcript is text that gets reread the next morning; glass behind it costs legibility, which is the one thing this view exists for.")
    }
}
