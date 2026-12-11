import Foundation

public struct AnchoringSummary: Equatable {
    public let anchored: Int
    public let total: Int

    public init(anchored: Int, total: Int) {
        self.anchored = anchored
        self.total = total
    }
}

public enum AnchoringSummaryCalculator {
    /// nil means anchoring has never run for this meeting (anchors.json absent, so every key point
    /// carries `anchors == nil`) — that must never render as a ratio, not even 0/N.
    public static func summary(for keyPoints: [KeyPointWithAnchors]) -> AnchoringSummary? {
        guard !keyPoints.isEmpty else { return nil }
        guard keyPoints.contains(where: { $0.anchors != nil }) else { return nil }

        let anchored = keyPoints.filter { keyPoint in
            if case .evidence = AnchorEvidenceDisplayModel.display(for: keyPoint) { return true }
            return false
        }.count

        return AnchoringSummary(anchored: anchored, total: keyPoints.count)
    }
}

public enum PointsClesCaption {
    public static func text(for summary: AnchoringSummary?) -> String {
        guard let summary else { return "Points clés" }
        return "Points clés · \(summary.anchored)/\(summary.total) ancrés"
    }

    public static func ratioText(for summary: AnchoringSummary?) -> String? {
        summary.map { "\($0.anchored)/\($0.total) ancrés" }
    }
}

struct AnchoringBandContent: Equatable {
    let primary: String
    let secondary: String?
    let hasUnanchored: Bool
    let help: String

    var accessibilityLabel: String {
        [primary, secondary].compactMap { $0 }.joined(separator: ", ")
    }
}

enum AnchoringBandText {
    static func content(for summary: AnchoringSummary) -> AnchoringBandContent {
        let keyPoints = summary.anchored > 1 ? "points clés" : "point clé"
        let anchored = summary.total > 1 ? "ancrés" : "ancré"
        let unanchored = summary.total - summary.anchored
        return AnchoringBandContent(
            primary: "\(summary.anchored) \(keyPoints) sur \(summary.total) \(anchored)",
            secondary: unanchored > 0 ? "\(unanchored) sans passage correspondant" : nil,
            hasUnanchored: unanchored > 0,
            help: "Un point clé est ancré quand son passage est retrouvé dans la transcription. Cliquer sur un point clé dans l’inspecteur pour sauter à son passage.")
    }
}
