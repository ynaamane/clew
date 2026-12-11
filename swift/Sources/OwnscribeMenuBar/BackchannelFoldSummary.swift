import Foundation

public struct BackchannelFoldLabel: Equatable {
    public let count: Int
    public let examples: [String]

    public init(count: Int, examples: [String]) {
        self.count = count
        self.examples = examples
    }
}

public enum BackchannelFoldSummary {
    static let exampleLimit = 6

    public static func label(for utterances: [Utterance]) -> BackchannelFoldLabel? {
        let hidden = utterances.filter(\.isBackchannel)
        guard !hidden.isEmpty else { return nil }

        var examples: [String] = []
        for utterance in hidden {
            guard !examples.contains(utterance.text) else { continue }
            examples.append(utterance.text)
            if examples.count == exampleLimit { break }
        }

        return BackchannelFoldLabel(count: hidden.count, examples: examples)
    }
}
