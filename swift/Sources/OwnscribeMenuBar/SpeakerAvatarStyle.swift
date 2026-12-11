import SwiftUI

enum SpeakerAvatarStyle {
    static let tintOpacity: CGFloat = 0.17

    static let palette: [AppColorToken] = [
        AppColorToken(palette: DynamicColor.Palette(light: 0x2F7BE0, dark: 0x5A9CF5)),
        AppColorToken(palette: DynamicColor.Palette(light: 0xC8346F, dark: 0xEE6A9E)),
        AppColorToken(palette: DynamicColor.Palette(light: 0x057688, dark: 0x4CA7B9)),
        AppColorToken(palette: DynamicColor.Palette(light: 0xC564AA, dark: 0xFC96DE)),
        AppColorToken(palette: DynamicColor.Palette(light: 0x803668, dark: 0xB7679A)),
        AppColorToken(palette: DynamicColor.Palette(light: 0x089AC3, dark: 0x58CEF8)),
    ]

    static let owner = AppColorToken(palette: DynamicColor.Palette(light: 0x55555B, dark: 0xC4C4CA))
    static let unidentified = AppColorToken(palette: DynamicColor.Palette(light: 0x6E6E73, dark: 0x98989F))

    static func tint(of fill: AppColorToken) -> AppColorToken {
        AppColorToken(nsColor: DynamicColor.wash(of: fill.nsColor, alpha: tintOpacity))
    }

    static func displayLabel(for speaker: String) -> String {
        switch SpeakerKind.classify(speaker) {
        case .unknown: return "?"
        case .unnamedVoice(let number), .legacyUnnamedVoice(let number): return String(number)
        case .owner, .named: break
        }

        let initials = SpeakerDisplay.name(for: speaker)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
            .compactMap { $0.first }
            .map { String($0).uppercased() }
            .joined()

        return initials.isEmpty ? "?" : initials
    }
}

struct SpeakerPalette: Equatable {
    private let slots: [String: Int]

    init(speakers: [String]) {
        var slots: [String: Int] = [:]
        for speaker in speakers where speaker != "Owner" && speaker != "Unknown" && slots[speaker] == nil {
            slots[speaker] = slots.count % SpeakerAvatarStyle.palette.count
        }
        self.slots = slots
    }

    func fill(for speaker: String) -> AppColorToken {
        switch speaker {
        case "Owner": return SpeakerAvatarStyle.owner
        case "Unknown": return SpeakerAvatarStyle.unidentified
        default: return slots[speaker].map { SpeakerAvatarStyle.palette[$0] } ?? SpeakerAvatarStyle.unidentified
        }
    }

    func tint(for speaker: String) -> AppColorToken {
        SpeakerAvatarStyle.tint(of: fill(for: speaker))
    }
}
