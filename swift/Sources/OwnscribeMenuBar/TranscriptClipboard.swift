import AppKit

enum TranscriptClipboard {
    static let speakerLabelsFilename = "speaker_labels.json"

    static func text(for transcript: TranscriptDocument, meetingDirectory: URL?) -> String {
        guard let labels = inferredLabels(in: meetingDirectory) else { return transcript.copyText }
        var warning = "(Noms des intervenants attribués automatiquement par IA (\(labels.model)) : à vérifier."
        let rated = labels.confidences.map { "\($0.name) \($0.confidence) %" }
        if !rated.isEmpty {
            warning += " Confiance : " + rated.joined(separator: ", ") + "."
        }
        return warning + ")\n\n" + transcript.copyText
    }

    @discardableResult
    static func copy(
        _ transcript: TranscriptDocument,
        meetingDirectory: URL?,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text(for: transcript, meetingDirectory: meetingDirectory), forType: .string)
    }

    @discardableResult
    static func copyTranscript(of directory: URL, to pasteboard: NSPasteboard = .general) -> Bool {
        let url = directory.appendingPathComponent("transcript.md")
        guard let transcript = try? TranscriptDocument(contentsOf: url), !transcript.utterances.isEmpty else {
            return false
        }
        return copy(transcript, meetingDirectory: directory, to: pasteboard)
    }

    private static func inferredLabels(in directory: URL?) -> (model: String, confidences: [(name: String, confidence: Int)])? {
        guard let directory,
              let data = try? Data(contentsOf: directory.appendingPathComponent(speakerLabelsFilename)),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["source"] as? String == "llm"
        else { return nil }
        let model = (object["model"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "modèle inconnu"
        let participants = object["participants"] as? [[String: Any]] ?? []
        let confidences = participants.compactMap { p -> (name: String, confidence: Int)? in
            guard let name = p["name"] as? String, let confidence = p["confidence"] as? Int else { return nil }
            return (name, confidence)
        }
        return (model, confidences)
    }
}
