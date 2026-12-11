import Foundation

public enum MuteIndicator: Equatable {
    case notMuted
    case mutedVerified
    case mutedUnverified

    public var symbolName: String {
        switch self {
        case .notMuted: return "waveform"
        case .mutedVerified: return "mic.slash"
        case .mutedUnverified: return "exclamationmark.triangle.fill"
        }
    }

    public var words: String {
        switch self {
        case .notMuted: return "Micro actif"
        case .mutedVerified: return "Micro coupé"
        case .mutedUnverified: return "Micro coupé, non confirmé"
        }
    }

    public var menuBarWord: String? {
        switch self {
        case .notMuted: return nil
        case .mutedVerified: return "Coupé"
        case .mutedUnverified: return "Non confirmé"
        }
    }

    public var isMuted: Bool {
        self != .notMuted
    }
}
