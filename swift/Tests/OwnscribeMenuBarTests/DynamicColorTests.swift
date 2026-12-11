import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class DynamicColorTests: XCTestCase {
    func testTheAppearanceNameDecidesWhichPaletteEntryApplies() {
        XCTAssertEqual(DynamicColor.variant(forMatch: .aqua), .light)
        XCTAssertEqual(DynamicColor.variant(forMatch: .darkAqua), .dark)
        XCTAssertEqual(DynamicColor.variant(forMatch: .accessibilityHighContrastAqua), .lightIncreasedContrast)
        XCTAssertEqual(DynamicColor.variant(forMatch: .accessibilityHighContrastDarkAqua), .darkIncreasedContrast)
        XCTAssertEqual(DynamicColor.variant(forMatch: nil), .light, "an unmatched appearance falls back to the light palette")
    }

    func testAMissingIncreasedContrastValueFallsBackToTheStandardOneOfTheSameScheme() {
        let palette = DynamicColor.Palette(light: 0x111111, dark: 0xEEEEEE)

        XCTAssertEqual(palette.hex(for: .lightIncreasedContrast), 0x111111)
        XCTAssertEqual(palette.hex(for: .darkIncreasedContrast), 0xEEEEEE)
    }

    func testADeclaredIncreasedContrastValueIsUsedForThatVariantOnly() {
        let palette = DynamicColor.Palette(light: 0x111111, dark: 0xEEEEEE, lightIncreasedContrast: 0x000000, darkIncreasedContrast: 0xFFFFFF)

        XCTAssertEqual(palette.hex(for: .light), 0x111111)
        XCTAssertEqual(palette.hex(for: .dark), 0xEEEEEE)
        XCTAssertEqual(palette.hex(for: .lightIncreasedContrast), 0x000000)
        XCTAssertEqual(palette.hex(for: .darkIncreasedContrast), 0xFFFFFF)
    }

    func testTheBuiltColourResolvesToTheLightAndDarkEntriesUnderTheRealAppearances() {
        let colour = DynamicColor.make(DynamicColor.Palette(light: 0x336699, dark: 0x99CCFF))

        let light = WCAGContrast.resolve(colour, in: .aqua).rgb
        let dark = WCAGContrast.resolve(colour, in: .darkAqua).rgb

        XCTAssertEqual(light, WCAGContrast.RGB(hex: 0x336699))
        XCTAssertEqual(dark, WCAGContrast.RGB(hex: 0x99CCFF))
    }

    func testTheProviderAsksForAllFourAppearancesSoIncreasedContrastCanBeMatched() throws {
        let source = try SourceGuard.text("AppSurface.swift")

        XCTAssertTrue(
            source.contains(".aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua"),
            "bestMatch can only return an increased-contrast appearance that is in the candidate list; NSAppearance(named:) cannot fake one outside the running app, so this list is guarded by source")
        XCTAssertTrue(source.contains("appearance.bestMatch(from: appearanceCandidates)"))
    }
}
