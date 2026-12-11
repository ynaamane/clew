import Foundation

struct SpeakerLane: Equatable {
    let speaker: String
    let onsets: [Double]
}

enum SpeakerOnsetLanes {
    static func derive(utterances: [Utterance], duration: TimeInterval) -> [SpeakerLane] {
        guard !utterances.isEmpty else { return [] }
        let span = duration.isFinite && duration > 0 ? duration : (utterances.map(\.start).max() ?? 0)

        var order: [String] = []
        var onsets: [String: [Double]] = [:]
        for utterance in utterances {
            if onsets[utterance.speaker] == nil { order.append(utterance.speaker) }
            onsets[utterance.speaker, default: []].append(fraction(of: utterance.start, in: span))
        }

        let owner = order.filter { $0 == "Owner" }
        let others = order.filter { $0 != "Owner" }
        return (owner + others).map { SpeakerLane(speaker: $0, onsets: onsets[$0] ?? []) }
    }

    static func fraction(of start: TimeInterval, in span: TimeInterval) -> Double {
        guard span > 0 else { return 0 }
        return min(1, max(0, start / span))
    }
}
