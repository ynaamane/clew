import Foundation

enum RowIndicator: Equatable {
    case processing
    case unanchored(count: Int)
    case actions(count: Int)

    static func all(isProcessing: Bool, anchor: UnanchoredClaimBadge, actionCount: Int?) -> [RowIndicator] {
        var states: [RowIndicator] = []
        if isProcessing { states.append(.processing) }
        if case .unanchored(let count) = anchor { states.append(.unanchored(count: count)) }
        if let actionCount, actionCount > 0 { states.append(.actions(count: actionCount)) }
        return states
    }

    static func decide(isProcessing: Bool, anchor: UnanchoredClaimBadge, actionCount: Int?) -> RowIndicator? {
        all(isProcessing: isProcessing, anchor: anchor, actionCount: actionCount).first
    }

    static func accessibilitySummary(of states: [RowIndicator]) -> String? {
        guard !states.isEmpty else { return nil }
        return states.map(\.spokenText).joined(separator: ", ")
    }

    var symbolName: String {
        switch self {
        case .processing: return "circle.dotted"
        case .unanchored: return "pin.slash"
        case .actions: return "checklist"
        }
    }

    var isAttention: Bool {
        if case .unanchored = self { return true }
        return false
    }

    var help: String {
        switch self {
        case .processing: return "En traitement"
        case .unanchored(let count): return "\(spokenCount(count, one: "point clé non ancré", many: "points clés non ancrés")) dans la transcription"
        case .actions(let count): return spokenCount(count, one: "action relevée", many: "actions relevées")
        }
    }

    fileprivate var spokenText: String {
        switch self {
        case .processing: return "En traitement"
        case .unanchored(let count): return spokenCount(count, one: "point clé non ancré", many: "points clés non ancrés")
        case .actions(let count): return spokenCount(count, one: "action relevée", many: "actions relevées")
        }
    }

    private func spokenCount(_ count: Int, one: String, many: String) -> String {
        count == 1 ? "1 \(one)" : "\(count) \(many)"
    }
}

enum MeetingRowAccessibility {
    static func label(title: String, meta: String, states: [RowIndicator]) -> String {
        [title, meta, RowIndicator.accessibilitySummary(of: states) ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}
