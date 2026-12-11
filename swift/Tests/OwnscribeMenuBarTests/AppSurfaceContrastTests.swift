import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class AppSurfaceContrastTests: XCTestCase {
    private struct Condition {
        let label: String
        let appearance: NSAppearance.Name
        let variant: DynamicColor.Variant
    }

    private let conditions = [
        Condition(label: "light", appearance: .aqua, variant: .light),
        Condition(label: "dark", appearance: .darkAqua, variant: .dark),
        Condition(label: "light+contrast*", appearance: .aqua, variant: .lightIncreasedContrast),
        Condition(label: "dark+contrast*", appearance: .darkAqua, variant: .darkIncreasedContrast),
    ]

    private let surfaces: [(label: String, token: AppColorToken)] = [
        ("content", AppSurface.content),
        ("list", AppSurface.list),
        ("inspector", AppSurface.inspector),
    ]

    private var table: [String] = []

    override func tearDown() {
        print(
            "CONTRAST TABLE (measured, WCAG 2.x, sRGB). * = increased-contrast palette against the standard-contrast system surface: NSAppearance(named:) cannot produce the real increased-contrast appearance outside the running app, so those rows are unverified under the real setting.\n"
                + table.joined(separator: "\n"))
        table.removeAll()
        super.tearDown()
    }

    private func resolve(_ token: AppColorToken, _ condition: Condition) -> WCAGContrast.ResolvedColor {
        if let palette = token.palette {
            return WCAGContrast.ResolvedColor(rgb: WCAGContrast.RGB(hex: palette.hex(for: condition.variant)), alpha: 1)
        }
        return WCAGContrast.resolve(token.nsColor, in: condition.appearance)
    }

    private func surface(_ token: AppColorToken, _ condition: Condition) -> WCAGContrast.RGB {
        let resolved = resolve(token, condition)
        return WCAGContrast.blend(resolved.rgb, alpha: resolved.alpha, over: .white)
    }

    private func flattened(_ token: AppColorToken, _ condition: Condition, over background: WCAGContrast.RGB) -> WCAGContrast.RGB {
        let resolved = resolve(token, condition)
        return WCAGContrast.blend(resolved.rgb, alpha: resolved.alpha, over: background)
    }

    private func assertRatio(
        _ foreground: AppColorToken,
        _ foregroundLabel: String,
        onEverySurfaceAtLeast minimum: Double,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for condition in conditions {
            for surfaceCase in surfaces {
                let background = surface(surfaceCase.token, condition)
                let ratio = WCAGContrast.ratio(flattened(foreground, condition, over: background), background)
                table.append(
                    String(format: "%@ on %@ [%@]: %.2f (need %.1f)", foregroundLabel, surfaceCase.label, condition.label, ratio, minimum))
                XCTAssertGreaterThanOrEqual(
                    ratio, minimum,
                    "\(foregroundLabel) on \(surfaceCase.label) in \(condition.label) measures \(ratio); information-bearing text needs 4.5 and meaningful graphics 3.",
                    file: file, line: line)
            }
        }
    }

    func testSecondaryTextIsReadableOnEverySurfaceInEveryAppearance() {
        assertRatio(AppSurface.secondaryText, "secondary text", onEverySurfaceAtLeast: 4.5)
    }

    func testAccentTextIsReadableOnEverySurfaceInEveryAppearance() {
        assertRatio(AppAccentColor.text, "accent text", onEverySurfaceAtLeast: 4.5)
    }

    func testAccentAsAGraphicClearsThreeToOneOnEverySurface() {
        assertRatio(AppAccentColor.token, "accent", onEverySurfaceAtLeast: 3)
    }

    func testTheEnvelopeBarClearsThreeToOneOnTheContentSurface() {
        for condition in conditions {
            let background = surface(AppSurface.content, condition)
            let ratio = WCAGContrast.ratio(flattened(AppSurface.envelope, condition, over: background), background)
            table.append(String(format: "envelope bar on content [%@]: %.2f (need 3)", condition.label, ratio))
            XCTAssertGreaterThanOrEqual(ratio, 3, "envelope bar in \(condition.label) measures \(ratio)")
        }
    }

    func testStatusIconsClearThreeToOneOnEverySurface() {
        assertRatio(AppSurface.attention, "attention icon", onEverySurfaceAtLeast: 3)
        assertRatio(AppSurface.ok, "ok icon", onEverySurfaceAtLeast: 3)
        assertRatio(AppSurface.recordingDot, "recording dot", onEverySurfaceAtLeast: 3)
    }

    func testWhiteLabelOnTheRecordingFillClearsFourPointFive() {
        for condition in conditions {
            let fill = surface(AppSurface.recording, condition)
            let ratio = WCAGContrast.ratio(.white, fill)
            table.append(String(format: "white on recording fill [%@]: %.2f (need 4.5)", condition.label, ratio))
            XCTAssertGreaterThanOrEqual(ratio, 4.5, "Arrêter's label on its red fill in \(condition.label) measures \(ratio)")
        }
    }

    func testPrimaryTextIsReadableOnTheBannerFill() {
        for condition in conditions {
            let content = surface(AppSurface.content, condition)
            let fill = flattened(AppSurface.bannerFill, condition, over: content)
            let text = WCAGContrast.opaque(NSColor.labelColor, in: condition.appearance, over: fill)
            let ratio = WCAGContrast.ratio(text, fill)
            table.append(String(format: "primary on banner fill [%@]: %.2f (need 4.5)", condition.label, ratio))
            XCTAssertGreaterThanOrEqual(ratio, 4.5, "banner text in \(condition.label) measures \(ratio)")
        }
    }

    func testTheSystemSecondaryLabelAloneWouldNotHaveBeenEnough() {
        let content = WCAGContrast.opaque(AppSurface.content.nsColor, in: .aqua, over: .white)
        let system = WCAGContrast.opaque(NSColor.secondaryLabelColor, in: .aqua, over: content)
        let custom = WCAGContrast.opaque(AppSurface.secondaryText.nsColor, in: .aqua, over: content)

        table.append(
            String(
                format: "NSColor.secondaryLabelColor on content [light]: %.2f vs AppSurface.secondaryText %.2f",
                WCAGContrast.ratio(system, content), WCAGContrast.ratio(custom, content)))
        XCTAssertGreaterThan(
            WCAGContrast.ratio(custom, content), WCAGContrast.ratio(system, content),
            "AppSurface.secondaryText exists because the system secondary label is lighter; if it stops being stronger, delete the custom token and use the system one.")
    }
}
