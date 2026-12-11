import CoreGraphics
import Foundation

enum EnvelopeGeometry {
    static let barWidth: CGFloat = 3.5
    static let barPitch: CGFloat = 5

    static func fraction(x: CGFloat, width: CGFloat) -> Double {
        guard width > 0 else { return 0 }
        return Double(min(1, max(0, x / width)))
    }

    static func barCount(forWidth width: CGFloat) -> Int {
        guard width > 0 else { return 0 }
        return Int(width / barPitch)
    }

    static func reduce(buckets: [Double], to count: Int) -> [Double] {
        guard count > 0, !buckets.isEmpty else { return [] }
        guard buckets.count > count else { return buckets }
        return (0..<count).map { index in
            let start = index * buckets.count / count
            let end = (index + 1) * buckets.count / count
            return buckets[start..<end].max() ?? 0
        }
    }
}

struct EnvelopeMarker: Equatable {
    let fraction: Double
    let timecode: String

    static func resolve(
        hovered: UUID?, copied: UUID?, highlighted: UUID?, utterances: [Utterance], duration: TimeInterval
    ) -> EnvelopeMarker? {
        guard let target = hovered ?? copied ?? highlighted,
              let line = utterances.first(where: { $0.id == target })
        else { return nil }
        let span = duration.isFinite && duration > 0 ? duration : (utterances.map(\.start).max() ?? 0)
        return EnvelopeMarker(fraction: SpeakerOnsetLanes.fraction(of: line.start, in: span), timecode: line.timecode)
    }
}
