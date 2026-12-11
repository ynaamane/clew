import Foundation

public struct TranscriptionModelChoice: Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let label: String

    public static let recommended = TranscriptionModelChoice(
        id: "local:qwen3-asr-1.7b", label: "Qwen3-ASR 1.7B — local (qualité recommandée)")

    public static let all: [TranscriptionModelChoice] = [
        recommended,
        TranscriptionModelChoice(id: "local:medium", label: "Whisper medium — local"),
        TranscriptionModelChoice(id: "local:qwen3-asr-0.6b", label: "Qwen3-ASR 0.6B — local (MLX)"),
    ]

    static func configuredID() -> String? {
        OwnscribeConfigWriter.readTranscriptionModel(from: OwnscribeConfigWriter.defaultConfigURL())
    }

    public static func options(including currentID: String?) -> [TranscriptionModelChoice] {
        guard let currentID, !currentID.isEmpty, !all.contains(where: { $0.id == currentID }) else { return all }
        return all + [TranscriptionModelChoice(id: currentID, label: currentID)]
    }

    public static func reprocessArguments(directory: URL, modelID: String) -> [String] {
        ["reprocess", "--local-model", OwnscribeConfigWriter.localModelName(from: modelID), directory.path]
    }
}
