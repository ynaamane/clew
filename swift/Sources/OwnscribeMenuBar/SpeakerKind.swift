import Foundation

public enum SpeakerKind: Equatable {
    case owner
    case unknown
    case unnamedVoice(Int)
    case legacyUnnamedVoice(Int)
    case named(String)

    public static func classify(_ speaker: String) -> SpeakerKind {
        if speaker == "Owner" { return .owner }
        if speaker == "Unknown" { return .unknown }
        if let number = number(after: "Voix ", in: speaker) { return .unnamedVoice(number) }
        if let number = number(after: "SPEAKER_", in: speaker) { return .unnamedVoice(number + 1) }
        if let number = number(after: "Unknown-", in: speaker) { return .legacyUnnamedVoice(number) }
        return .named(speaker)
    }

    public var displayName: String {
        switch self {
        case .owner: return "Moi"
        case .unknown: return "Inconnu"
        case .unnamedVoice(let number), .legacyUnnamedVoice(let number): return "Voix \(number)"
        case .named(let name): return name
        }
    }

    public var isNameable: Bool {
        if case .unnamedVoice = self { return true }
        return false
    }

    private static func number(after prefix: String, in speaker: String) -> Int? {
        guard speaker.hasPrefix(prefix) else { return nil }
        let digits = speaker.dropFirst(prefix.count)
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(digits)
    }
}
