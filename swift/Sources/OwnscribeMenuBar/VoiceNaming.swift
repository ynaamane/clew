import Foundation

enum VoiceNameValidation: Equatable {
    case valid(String)
    case empty
    case reserved
}

enum VoiceNaming {
    private static let reservedLabels: Set<String> = ["owner", "moi", "inconnu", "unknown"]

    static func validate(_ raw: String) -> VoiceNameValidation {
        let cleaned = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if cleaned.isEmpty { return .empty }
        if isReserved(cleaned) { return .reserved }
        return .valid(cleaned)
    }

    static func suggestions(candidate: String?, enrolled: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for name in [candidate].compactMap({ $0 }) + enrolled {
            guard case .valid(let cleaned) = validate(name), seen.insert(cleaned.lowercased()).inserted else { continue }
            result.append(cleaned)
        }
        return result
    }

    static func arguments(directory: URL, label: String, name: String) -> [String] {
        ["name-voice", directory.path, "--label", label, "--name", name]
    }

    private static func isReserved(_ cleaned: String) -> Bool {
        let lowered = cleaned.lowercased()
        if reservedLabels.contains(lowered) { return true }
        guard lowered.hasPrefix("voix ") else { return false }
        let digits = lowered.dropFirst("voix ".count)
        return !digits.isEmpty && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
