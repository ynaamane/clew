import AppKit
import Foundation

enum ReferenceChipLabel {
    private static let timestampPrefixLength = 15
    private static let minimumTail = 3

    static func truncated(_ identifier: String, max: Int) -> String {
        guard max > 0 else { return "" }
        guard identifier.count > max else { return identifier }
        if hasTimestampPrefix(identifier), max >= timestampPrefixLength + 1 + minimumTail {
            return String(identifier.prefix(timestampPrefixLength)) + "…" + String(identifier.suffix(max - timestampPrefixLength - 1))
        }
        return String(identifier.prefix(max - 1)) + "…"
    }

    private static func hasTimestampPrefix(_ identifier: String) -> Bool {
        let characters = Array(identifier.prefix(timestampPrefixLength))
        guard characters.count == timestampPrefixLength else { return false }
        let digitPositions = [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 13, 14]
        return digitPositions.allSatisfy { characters[$0].isASCII && characters[$0].isNumber }
            && characters[4] == "-" && characters[7] == "-" && characters[10] == "_"
    }
}

enum ChipMetrics {
    static let height: CGFloat = 28
    static let cornerRadius: CGFloat = 8
    static let leadingPadding: CGFloat = 10
    static let trailingPadding: CGFloat = 8
    static let itemSpacing: CGFloat = 8
    static let glyphWidth: CGFloat = 14

    static var monospacedFont: NSFont {
        NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular)
    }

    static var confirmationFont: NSFont {
        NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .medium)
    }

    private static func chrome() -> CGFloat {
        leadingPadding + itemSpacing + glyphWidth + trailingPadding
    }

    static func idleWidth(idleLabel: String) -> CGFloat {
        (idleLabel as NSString).size(withAttributes: [.font: monospacedFont]).width + chrome()
    }

    static func copiedWidth(copiedLabel: String) -> CGFloat {
        (copiedLabel as NSString).size(withAttributes: [.font: confirmationFont]).width + chrome()
    }

    static func width(idleLabel: String, copiedLabel: String) -> CGFloat {
        max(idleWidth(idleLabel: idleLabel), copiedWidth(copiedLabel: copiedLabel))
    }
}
