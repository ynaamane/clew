import Foundation

enum KeyPointTrailing: Equatable {
    case evidence([AnchorEvidenceChip])
    case unanchored
    case unverified

    static func make(for keyPoint: KeyPointWithAnchors) -> KeyPointTrailing {
        switch AnchorEvidenceDisplayModel.display(for: keyPoint) {
        case .notYetVerified: return .unverified
        case .noEvidenceFound: return .unanchored
        case .evidence(let chips): return .evidence(onePerTimecode(chronological(chips)))
        }
    }

    var words: String? {
        switch self {
        case .evidence: return nil
        case .unanchored: return InspectorCopy.unanchoredWord
        case .unverified: return InspectorCopy.unverifiedWord
        }
    }

    var symbolName: String? {
        switch self {
        case .unanchored: return "pin.slash"
        case .evidence, .unverified: return nil
        }
    }

    private static func chronological(_ chips: [AnchorEvidenceChip]) -> [AnchorEvidenceChip] {
        chips.enumerated()
            .sorted { lhs, rhs in
                let left = AnchorScrollTargeting.seconds(fromAnchorTimestamp: lhs.element.timestamp) ?? .infinity
                let right = AnchorScrollTargeting.seconds(fromAnchorTimestamp: rhs.element.timestamp) ?? .infinity
                return left == right ? lhs.offset < rhs.offset : left < right
            }
            .map(\.element)
    }

    private static func onePerTimecode(_ chips: [AnchorEvidenceChip]) -> [AnchorEvidenceChip] {
        var seen: Set<String> = []
        return chips.filter { seen.insert($0.timestamp).inserted }
    }
}
