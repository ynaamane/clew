import XCTest
@testable import OwnscribeMenuBar

final class MeetingInspectorRailStyleTests: XCTestCase {
    private func source() throws -> String {
        try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/OwnscribeMenuBar/MeetingInspector.swift"),
            encoding: .utf8)
    }

    private func lines() throws -> [String] {
        try source().split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// Returns the modifier lines chained directly onto the construct whose opening line contains
    /// `marker` — found by balancing braces from that line forward until they close, then collecting
    /// every subsequent line that starts with `.` (stopping at the first line that doesn't). A TARGET
    /// assertion: it names which construct a modifier attaches to, not merely what text sits near it.
    /// Mirrors GlassPlacementTests.modifierChain(attachedTo:in:) (LibraryWindow.swift) — kept as a
    /// separate copy in this file rather than shared, so this lane's guard never depends on another
    /// lane's test file surviving unchanged.
    private func modifierChain(attachedTo marker: String, in lines: [String]) -> [String] {
        guard let openIndex = lines.firstIndex(where: { $0.contains(marker) }) else {
            XCTFail("could not find a construct opening with '\(marker)'")
            return []
        }

        var balance = 0
        var closeIndex: Int?
        for index in openIndex..<lines.count {
            balance += lines[index].filter { $0 == "{" }.count
            balance -= lines[index].filter { $0 == "}" }.count
            if balance == 0 {
                closeIndex = index
                break
            }
        }

        guard let closeIndex else {
            XCTFail("construct opened by '\(marker)' never balances its braces")
            return []
        }

        var chain: [String] = []
        var index = closeIndex + 1
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(".") else { break }
            chain.append(trimmed)
            index += 1
        }
        return chain
    }

    func testTheRailIsOpaqueContentWithNoGlassAnywhereInTheFile() throws {
        let all = try lines()

        let scrollChain = modifierChain(attachedTo: "ScrollView {", in: all)
        XCTAssertTrue(
            scrollChain.contains { $0.contains(".background(AppSurface.inspector.color)") },
            "The inspector is content: it gets an opaque semantic background. Its own modifier chain: \(scrollChain)")
        XCTAssertTrue(
            scrollChain.contains { $0.contains(".overlay(alignment: .leading)") && $0.contains("AppSurface.hairline.color") },
            "A leading hairline separates it from the transcript. Its own modifier chain: \(scrollChain)")
        XCTAssertFalse(
            try source().contains(".glassEffect("),
            "The old rail wrapped the ScrollView in a ZStack to host glass; the glass is gone, and so is the wrapper that existed for it.")
        XCTAssertFalse(try source().contains("ZStack"))
    }

    func testTheInsetGroupedBoxesAreGoneInFavourOfAFlatRail() throws {
        let text = try source()

        XCTAssertFalse(
            text.contains(".formStyle(.grouped)"),
            "formStyle(.grouped) draws the inset boxes the mockup's flat rail does not have")
    }

    func testSectionHeadingsAreSentenceCaseWithNoTrackingNoCapitalsNoItalic() throws {
        let text = try source()

        for forbidden in [".tracking(", ".uppercased()", ".italic()", ".tertiary"] {
            XCTAssertFalse(
                text.contains(forbidden),
                "MeetingInspector uses \(forbidden). The Prise redesign replaced the tracked uppercase caption2 with a sentence-case callout heading in the secondary ink; "
                    + "tracked capitals and italics were the old design's, and .tertiary does not reach 4.5 to 1")
        }
        XCTAssertTrue(
            text.contains(".font(.callout.weight(.medium))"),
            "the heading is a medium callout (12 pt) in AppSurface.secondaryText")
    }

    func testKeyPointsHeaderUsesTheSharedRatioFormatterNotAHardcodedString() throws {
        let text = try source()

        XCTAssertTrue(
            text.contains("PointsClesCaption.ratioText(for:"),
            "\"6/7 ancrés\" must come from the same AnchoringSummary the band is built from, "
                + "so the ratio and the band can never show different numbers for the same meeting")
        XCTAssertFalse(text.contains("\"Points clés · "), "the heading and the ratio are two pieces now: the heading on the left, the ratio on the right")
    }

    func testEvidenceChipTimestampIsMonospacedAndUsesTheAmbientTint() throws {
        let text = try source()

        XCTAssertTrue(
            text.contains(".monospacedDigit()"),
            "The evidence chip's timestamp must line up in a table-like column, which needs monospaced digits")
        XCTAssertTrue(
            text.contains(".tint"),
            "The chip must resolve to whatever tint the app sets (LibraryWindow's .tint()), never a literal "
                + "Color — hardcoding one here would silently diverge from the accent-color ruling made elsewhere")
        XCTAssertFalse(
            text.contains("foregroundStyle(.blue)") || text.contains("foregroundStyle(Color.blue)")
                || text.contains("foregroundStyle(.purple)") || text.contains("foregroundStyle(Color.purple)"),
            "A literal accent color here would silently diverge from the one true tint decision")
    }

    func testInspectorFormIdentifierSurvivesTheRailRewrite() throws {
        let text = try source()

        XCTAssertTrue(
            text.contains(".accessibilityIdentifier(\"inspector.form\")"),
            "AccessibilityIdentifierTests pins this identifier; renaming the container must not silently drop it")
    }
}
