import AppKit
import SwiftUI
import XCTest
@testable import OwnscribeMenuBar

final class AppAccentColorTests: XCTestCase {
    private func channels(_ colour: NSColor, in appearance: NSAppearance.Name) -> (Int, Int, Int) {
        let resolved = WCAGContrast.resolve(colour, in: appearance)
        return (
            Int((resolved.rgb.red * 255).rounded()),
            Int((resolved.rgb.green * 255).rounded()),
            Int((resolved.rgb.blue * 255).rounded()))
    }

    private func hex(_ value: UInt32) -> (Int, Int, Int) {
        (Int((value >> 16) & 0xFF), Int((value >> 8) & 0xFF), Int(value & 0xFF))
    }

    func testTheAccentResolvesToTheValidatedVioletPerAppearance() {
        let accent = AppAccentColor.token.nsColor

        XCTAssertTrue(channels(accent, in: .aqua) == hex(0x7C3AED), "light accent is #7C3AED")
        XCTAssertTrue(channels(accent, in: .darkAqua) == hex(0xA855F7), "dark accent is #A855F7")
    }

    func testTheAccentDeclaresDarkerAndLighterIncreasedContrastValues() throws {
        let palette = try XCTUnwrap(AppAccentColor.token.palette)

        XCTAssertEqual(palette.hex(for: .lightIncreasedContrast), 0x5B21B6)
        XCTAssertEqual(palette.hex(for: .darkIncreasedContrast), 0xD8B4FE)
    }

    func testTheAccentTextIsADarkerShadeThanTheAccentOnLightAndALighterOneOnDark() {
        let text = AppAccentColor.text.nsColor

        XCTAssertTrue(channels(text, in: .aqua) == hex(0x6D28D9))
        XCTAssertTrue(channels(text, in: .darkAqua) == hex(0xCBA9FF))
    }

    func testTheSwiftUIColourWrapsTheSameDynamicColourAsTheToken() {
        XCTAssertEqual(AppAccentColor.color, Color(nsColor: AppAccentColor.token.nsColor))
    }

    func testTheOverrideAppliesWhenTheSystemAccentIsMulticolour() {
        XCTAssertEqual(
            AppAccentColor.tintOverride(preference: { _ in nil }), AppAccentColor.color,
            "Multicolor leaves AppleAccentColor unset, so the app's own violet applies")
    }

    func testAnyChosenSystemAccentWinsOverTheAppsViolet() {
        for chosen in [-1, 0, 4, 5] {
            XCTAssertNil(
                AppAccentColor.tintOverride(preference: { _ in chosen }),
                "AppleAccentColor = \(chosen) is the user's explicit choice; HIG says the system accent wins, so no override")
        }
    }

    func testTheOverrideAsksForTheSystemAccentKey() {
        var asked: [String] = []

        _ = AppAccentColor.tintOverride(preference: { key in asked.append(key); return nil })

        XCTAssertEqual(asked, ["AppleAccentColor"])
    }

    func testTheShippedDefaultReadsRealUserDefaults() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: "AppleAccentColor")
        defer {
            if let previous { defaults.set(previous, forKey: "AppleAccentColor") } else { defaults.removeObject(forKey: "AppleAccentColor") }
            XCTAssertEqual(defaults.object(forKey: "AppleAccentColor") as? Int, previous as? Int, "the test must restore what it found")
        }

        defaults.set(5, forKey: "AppleAccentColor")

        XCTAssertNil(
            AppAccentColor.tintOverride(),
            "with no injected reader the override must read UserDefaults itself; an injected-only seam lets a default that always returns violet pass every other test")
    }

    func testNoLiteralPurpleSurvivesInTheFilesTheShellRewriteTouches() throws {
        for file in ["LibraryWindow.swift", "MeetingInspector.swift", "InlineBanner.swift", "AppAccentColor.swift", "AppSurface.swift"] {
            let text = try SourceGuard.text(file)
            for forbidden in [".purple", "Color.purple", ".tertiary"] {
                XCTAssertFalse(
                    text.contains(forbidden),
                    "\(file) contains \(forbidden). The accent is AppAccentColor (dynamic, light/dark/high-contrast, overridden by a chosen system accent); a literal colour bypasses all of that.")
            }
        }
    }

    func testTintAppliesToTheWholeSplitViewNotOneColumn() throws {
        let all = try SourceGuard.lines("LibraryWindow.swift")

        guard let titleIndex = all.firstIndex(where: { $0.contains(".navigationTitle(\"Réunions\")") }) else {
            XCTFail("could not find .navigationTitle(\"Réunions\") — this test anchors on it to confirm .tint sits at the same NavigationSplitView level")
            return
        }
        guard let tintIndex = all.firstIndex(where: { $0.contains(".tint(AppAccentColor.tintOverride())") }) else {
            XCTFail("LibraryWindow does not apply .tint(AppAccentColor.tintOverride()) — the accent must come from the single token, with the system accent winning when one is chosen")
            return
        }

        let titleIndent = all[titleIndex].prefix { $0 == " " }
        let tintIndent = all[tintIndex].prefix { $0 == " " }
        XCTAssertEqual(
            tintIndent.count, titleIndent.count,
            ".tint must be chained at the same level as .navigationTitle — on the whole NavigationSplitView, not nested inside one column, or it would not reach the sidebar's selection highlight")
    }
}
