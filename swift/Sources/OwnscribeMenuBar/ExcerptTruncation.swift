import Foundation

enum ExcerptTruncation {
    private static let trailingMarks = CharacterSet(charactersIn: ",;:").union(.whitespacesAndNewlines)

    static func wordBoundary(_ text: String, max: Int) -> String {
        guard text.count > max else { return text }
        guard max > 0 else { return "…" }

        let end = text.index(text.startIndex, offsetBy: max)
        let prefix = text[text.startIndex..<end]
        let cutsAtAWordEnd = text[end].isWhitespace
        let kept: Substring
        if cutsAtAWordEnd {
            kept = prefix
        } else if let lastSpace = prefix.lastIndex(where: \.isWhitespace) {
            kept = prefix[prefix.startIndex..<lastSpace]
        } else {
            kept = prefix
        }
        return strippingTrailingMarks(kept) + "…"
    }

    private static func strippingTrailingMarks(_ text: Substring) -> String {
        var result = text
        while let last = result.last, last.unicodeScalars.allSatisfy(trailingMarks.contains) {
            result = result.dropLast()
        }
        return String(result)
    }
}
