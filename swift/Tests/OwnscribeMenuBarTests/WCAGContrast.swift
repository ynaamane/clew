import AppKit
import Foundation

enum WCAGContrast {
    struct RGB: Equatable {
        var red: Double
        var green: Double
        var blue: Double

        static let black = RGB(red: 0, green: 0, blue: 0)
        static let white = RGB(red: 1, green: 1, blue: 1)

        init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        init(hex: UInt32) {
            self.init(
                red: Double((hex >> 16) & 0xFF) / 255.0,
                green: Double((hex >> 8) & 0xFF) / 255.0,
                blue: Double(hex & 0xFF) / 255.0)
        }
    }

    struct ResolvedColor {
        let rgb: RGB
        let alpha: Double
    }

    static func relativeLuminance(_ colour: RGB) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(colour.red) + 0.7152 * linear(colour.green) + 0.0722 * linear(colour.blue)
    }

    static func ratio(_ first: RGB, _ second: RGB) -> Double {
        let a = relativeLuminance(first)
        let b = relativeLuminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func blend(_ foreground: RGB, alpha: Double, over background: RGB) -> RGB {
        RGB(
            red: foreground.red * alpha + background.red * (1 - alpha),
            green: foreground.green * alpha + background.green * (1 - alpha),
            blue: foreground.blue * alpha + background.blue * (1 - alpha))
    }

    static func resolve(_ colour: NSColor, in appearanceName: NSAppearance.Name) -> ResolvedColor {
        let appearance = NSAppearance(named: appearanceName)!
        var resolved = ResolvedColor(rgb: .black, alpha: 1)
        appearance.performAsCurrentDrawingAppearance {
            let converted = colour.usingColorSpace(.sRGB) ?? .black
            resolved = ResolvedColor(
                rgb: RGB(
                    red: Double(converted.redComponent),
                    green: Double(converted.greenComponent),
                    blue: Double(converted.blueComponent)),
                alpha: Double(converted.alphaComponent))
        }
        return resolved
    }

    static func opaque(_ colour: NSColor, in appearanceName: NSAppearance.Name, over background: RGB) -> RGB {
        let resolved = resolve(colour, in: appearanceName)
        return blend(resolved.rgb, alpha: resolved.alpha, over: background)
    }
}
