import AppKit
import XCTest
@testable import OwnscribeMenuBar

final class DetailContrastTests: XCTestCase {
    private let appearances: [(label: String, name: NSAppearance.Name, variant: DynamicColor.Variant)] = [
        ("light", .aqua, .light), ("dark", .darkAqua, .dark),
    ]

    private var table: [String] = []

    override func tearDown() {
        print("DETAIL CONTRAST TABLE (measured, WCAG 2.x, sRGB, standard-contrast appearances)\n" + table.joined(separator: "\n"))
        table.removeAll()
        super.tearDown()
    }

    private func flatten(
        _ token: AppColorToken, _ appearance: (label: String, name: NSAppearance.Name, variant: DynamicColor.Variant),
        over background: WCAGContrast.RGB
    ) -> WCAGContrast.RGB {
        if let palette = token.palette { return WCAGContrast.RGB(hex: palette.hex(for: appearance.variant)) }
        return WCAGContrast.opaque(token.nsColor, in: appearance.name, over: background)
    }

    private func content(_ appearance: (label: String, name: NSAppearance.Name, variant: DynamicColor.Variant)) -> WCAGContrast.RGB {
        WCAGContrast.opaque(AppSurface.content.nsColor, in: appearance.name, over: .white)
    }

    private func check(_ name: String, foreground: AppColorToken, background: AppColorToken, minimum: Double) {
        for appearance in appearances {
            let page = content(appearance)
            let fill = flatten(background, appearance, over: page)
            let ink = flatten(foreground, appearance, over: fill)
            let ratio = WCAGContrast.ratio(ink, fill)
            table.append(String(format: "%@ [%@]: %.2f (need %.1f)", name, appearance.label, ratio, minimum))
            XCTAssertGreaterThanOrEqual(ratio, minimum, "\(name) in \(appearance.label) measures \(ratio)")
        }
    }

    private func primary(_ appearance: (label: String, name: NSAppearance.Name, variant: DynamicColor.Variant), over fill: WCAGContrast.RGB) -> WCAGContrast.RGB {
        WCAGContrast.opaque(NSColor.labelColor, in: appearance.name, over: fill)
    }

    func testAccentTextReadsOnTheHoverWashOfAnActiveLine() {
        check("accent text on accent wash", foreground: AppAccentColor.text, background: AppAccentColor.wash, minimum: 4.5)
    }

    func testSecondaryTextReadsOnTheFoldAndAnchoringFill() {
        check("secondary text on quaternary fill", foreground: AppSurface.secondaryText, background: AppSurface.quaternaryFill, minimum: 4.5)
    }

    func testSecondaryTextReadsOnTheRecordingBand() {
        check("secondary text on recording wash", foreground: AppSurface.secondaryText, background: AppSurface.recordingWash, minimum: 4.5)
    }

    func testPrimaryTextReadsOnTheRecordingBandAndTheAnchoringFill() {
        for appearance in appearances {
            let page = content(appearance)
            for (name, fill) in [("recording wash", AppSurface.recordingWash), ("quaternary fill", AppSurface.quaternaryFill), ("accent wash", AppAccentColor.wash)] {
                let background = flatten(fill, appearance, over: page)
                let ratio = WCAGContrast.ratio(primary(appearance, over: background), background)
                table.append(String(format: "primary on %@ [%@]: %.2f (need 4.5)", name, appearance.label, ratio))
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "primary text on the \(name) in \(appearance.label) measures \(ratio)")
            }
        }
    }

    func testTheStatusIconsClearThreeToOneOnTheirOwnBands() {
        check("recording dot on recording wash", foreground: AppSurface.recordingDot, background: AppSurface.recordingWash, minimum: 3)
        check("attention icon on quaternary fill", foreground: AppSurface.attention, background: AppSurface.quaternaryFill, minimum: 3)
        check("ok icon on quaternary fill", foreground: AppSurface.ok, background: AppSurface.quaternaryFill, minimum: 3)
        check("attention icon on recording wash", foreground: AppSurface.attention, background: AppSurface.recordingWash, minimum: 3)
    }

    func testTheAccentMarkerClearsThreeToOneOnTheContentSurface() {
        check("accent marker on content", foreground: AppAccentColor.token, background: AppSurface.content, minimum: 3)
    }

    func testTheWashesAreTheDesignedOpacitiesPerAppearance() {
        let expected: [(String, AppColorToken, Double, Double)] = [
            ("accent wash", AppAccentColor.wash, 0.09, 0.14),
            ("recording wash", AppSurface.recordingWash, 0.07, 0.12),
        ]
        for (name, token, light, dark) in expected {
            XCTAssertEqual(WCAGContrast.resolve(token.nsColor, in: .aqua).alpha, light, accuracy: 0.005, "\(name) light")
            XCTAssertEqual(WCAGContrast.resolve(token.nsColor, in: .darkAqua).alpha, dark, accuracy: 0.005, "\(name) dark")
        }
    }

    func testTheWashesKeepTheirBaseHuePerAppearance() {
        let lightBase = WCAGContrast.RGB(hex: AppSurface.recordingDot.palette!.light)
        let darkBase = WCAGContrast.RGB(hex: AppSurface.recordingDot.palette!.dark)

        XCTAssertEqual(WCAGContrast.resolve(AppSurface.recordingWash.nsColor, in: .aqua).rgb.red, lightBase.red, accuracy: 0.01)
        XCTAssertEqual(WCAGContrast.resolve(AppSurface.recordingWash.nsColor, in: .darkAqua).rgb.red, darkBase.red, accuracy: 0.01)
        XCTAssertEqual(WCAGContrast.resolve(AppSurface.recordingWash.nsColor, in: .darkAqua).rgb.green, darkBase.green, accuracy: 0.01)
    }
}
