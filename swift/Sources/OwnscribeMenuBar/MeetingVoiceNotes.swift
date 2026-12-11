import Foundation

enum MicBleedSidecar {
    private struct Document: Decodable {
        let count: Int?
    }

    static func droppedCount(in directory: URL) -> Int? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("mic_bleed.json")),
              let count = (try? JSONDecoder().decode(Document.self, from: data))?.count,
              count > 0
        else { return nil }
        return count
    }

    static func note(droppedCount count: Int) -> String {
        let lines = count == 1 ? "1 ligne du micro écartée" : "\(count) lignes du micro écartées"
        return "\(lines) : l’écho des autres voix, gardé dans mic_bleed.json"
    }
}

enum MeetingVoiceNotes {
    static func load(from directory: URL) -> [String] {
        var notes = TranscriptionEngineInfo.load(from: directory)?.voiceNotes ?? []
        if let count = MicBleedSidecar.droppedCount(in: directory) {
            notes.append(MicBleedSidecar.note(droppedCount: count))
        }
        return notes
    }
}
