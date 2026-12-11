import AppKit
import SwiftUI

public enum AppAccentColor {
    static let token = AppColorToken(palette: DynamicColor.Palette(light: 0x7C3AED, dark: 0xA855F7, lightIncreasedContrast: 0x5B21B6, darkIncreasedContrast: 0xD8B4FE))

    static let text = AppColorToken(palette: DynamicColor.Palette(light: 0x6D28D9, dark: 0xCBA9FF, lightIncreasedContrast: 0x4C1D95, darkIncreasedContrast: 0xE9D5FF))

    static let wash = AppColorToken(nsColor: DynamicColor.wash(of: token.nsColor, lightAlpha: 0.09, darkAlpha: 0.14))

    public static let color: Color = token.color

    static let systemAccentPreferenceKey = "AppleAccentColor"

    static func tintOverride(
        preference: (String) -> Any? = { UserDefaults.standard.object(forKey: $0) }
    ) -> Color? {
        preference(systemAccentPreferenceKey) == nil ? color : nil
    }
}
