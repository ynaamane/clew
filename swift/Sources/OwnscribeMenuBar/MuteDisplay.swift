import Foundation

struct MuteDisplay: Equatable {
    let symbolName: String
    let words: String
    let needsAttention: Bool

    static func make(indicator: MuteIndicator, micCaptureEnabled: Bool) -> MuteDisplay {
        switch indicator {
        case .mutedUnverified:
            return MuteDisplay(symbolName: "exclamationmark.triangle.fill", words: "Coupure non confirmée", needsAttention: true)
        case .mutedVerified:
            return MuteDisplay(symbolName: "mic.slash", words: "Micro coupé, vérifié", needsAttention: false)
        case .notMuted:
            return micCaptureEnabled
                ? MuteDisplay(symbolName: "mic", words: "Micro actif", needsAttention: false)
                : MuteDisplay(symbolName: "mic.slash", words: "Micro non enregistré", needsAttention: false)
        }
    }
}
