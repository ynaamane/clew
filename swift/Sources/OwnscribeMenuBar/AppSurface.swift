import AppKit
import SwiftUI

struct AppColorToken: Equatable {
    let nsColor: NSColor
    let palette: DynamicColor.Palette?

    init(nsColor: NSColor, palette: DynamicColor.Palette? = nil) {
        self.nsColor = nsColor
        self.palette = palette
    }

    init(palette: DynamicColor.Palette) {
        self.init(nsColor: DynamicColor.make(palette), palette: palette)
    }

    var color: Color { Color(nsColor: nsColor) }
}

enum DynamicColor {
    enum Variant: Equatable, CaseIterable {
        case light
        case dark
        case lightIncreasedContrast
        case darkIncreasedContrast
    }

    struct Palette: Equatable {
        let light: UInt32
        let dark: UInt32
        let lightIncreasedContrast: UInt32?
        let darkIncreasedContrast: UInt32?

        init(light: UInt32, dark: UInt32, lightIncreasedContrast: UInt32? = nil, darkIncreasedContrast: UInt32? = nil) {
            self.light = light
            self.dark = dark
            self.lightIncreasedContrast = lightIncreasedContrast
            self.darkIncreasedContrast = darkIncreasedContrast
        }

        func hex(for variant: Variant) -> UInt32 {
            switch variant {
            case .light: return light
            case .dark: return dark
            case .lightIncreasedContrast: return lightIncreasedContrast ?? light
            case .darkIncreasedContrast: return darkIncreasedContrast ?? dark
            }
        }
    }

    static let appearanceCandidates: [NSAppearance.Name] = [
        .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
    ]

    static func variant(forMatch name: NSAppearance.Name?) -> Variant {
        switch name {
        case .some(.accessibilityHighContrastAqua): return .lightIncreasedContrast
        case .some(.accessibilityHighContrastDarkAqua): return .darkIncreasedContrast
        case .some(.darkAqua): return .dark
        default: return .light
        }
    }

    static func srgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
    }

    static func make(_ palette: Palette) -> NSColor {
        NSColor(name: nil) { appearance in
            srgb(palette.hex(for: variant(forMatch: appearance.bestMatch(from: appearanceCandidates))))
        }
    }

    static func isDark(_ variant: Variant) -> Bool {
        variant == .dark || variant == .darkIncreasedContrast
    }

    static func wash(of base: NSColor, lightAlpha: CGFloat, darkAlpha: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            let alpha = isDark(variant(forMatch: appearance.bestMatch(from: appearanceCandidates))) ? darkAlpha : lightAlpha
            var washed = base
            appearance.performAsCurrentDrawingAppearance {
                washed = (base.usingColorSpace(.sRGB) ?? base).withAlphaComponent(alpha)
            }
            return washed
        }
    }

    static func wash(of base: NSColor, alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            var washed = base
            appearance.performAsCurrentDrawingAppearance {
                washed = (base.usingColorSpace(.sRGB) ?? base).withAlphaComponent(alpha)
            }
            return washed
        }
    }
}

enum AppSurface {
    static let content = AppColorToken(nsColor: .textBackgroundColor)
    static let list = AppColorToken(nsColor: .windowBackgroundColor)
    static let inspector = AppColorToken(nsColor: .controlBackgroundColor)
    static let hairline = AppColorToken(nsColor: .separatorColor)
    static let quaternaryFill = AppColorToken(nsColor: .quaternarySystemFill)

    static let secondaryText = AppColorToken(palette: DynamicColor.Palette(light: 0x5C5C61, dark: 0xA1A1A8, lightIncreasedContrast: 0x3C3C41, darkIncreasedContrast: 0xC8C8CE))

    static let recording = AppColorToken(palette: DynamicColor.Palette(light: 0xB42318, dark: 0xD92D20, lightIncreasedContrast: 0x8E1B12, darkIncreasedContrast: 0xB42318))
    static let recordingDot = AppColorToken(palette: DynamicColor.Palette(light: 0xB42318, dark: 0xFF6A5F, lightIncreasedContrast: 0x8E1B12, darkIncreasedContrast: 0xFF8A80))

    static let attention = AppColorToken(palette: DynamicColor.Palette(light: 0xB25000, dark: 0xFF9F0A, lightIncreasedContrast: 0x8A3D00, darkIncreasedContrast: 0xFFB84D))
    static let ok = AppColorToken(palette: DynamicColor.Palette(light: 0x1D7F3E, dark: 0x30D158, lightIncreasedContrast: 0x145C2C, darkIncreasedContrast: 0x5FE07D))

    static let envelope = AppColorToken(palette: DynamicColor.Palette(light: 0x85858B, dark: 0x7C7C83, lightIncreasedContrast: 0x5C5C61, darkIncreasedContrast: 0xA1A1A8))

    static let ink = AppColorToken(palette: DynamicColor.Palette(light: 0x1D1D1F, dark: 0xF2F2F4))

    static let bannerFill = AppColorToken(nsColor: DynamicColor.wash(of: attention.nsColor, alpha: 0.14))

    static let recordingWash = AppColorToken(nsColor: DynamicColor.wash(of: recordingDot.nsColor, lightAlpha: 0.07, darkAlpha: 0.12))
}
