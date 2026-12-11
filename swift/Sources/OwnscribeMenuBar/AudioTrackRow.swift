import Foundation

struct AudioTrackRow: Equatable {
    let title: String
    let filename: String
    let symbolName: String
    let isAttention: Bool
    let durationText: String
    let accessibilityLabel: String

    private static let titles = ["system.wav": "Système", "mic.wav": "Micro", "recording.wav": "Mixage"]

    static func rows(from tracks: [AudioTrackPresence]) -> [AudioTrackRow] {
        tracks.map(row(for:))
    }

    private static func row(for track: AudioTrackPresence) -> AudioTrackRow {
        let title = titles[track.filename] ?? track.filename
        let hasSound = track.isPresent && track.hasContent
        let length = track.isPresent ? track.duration.flatMap(readableLength) : nil
        return AudioTrackRow(
            title: title,
            filename: track.filename,
            symbolName: hasSound ? "checkmark.circle" : "exclamationmark.triangle",
            isAttention: !hasSound,
            durationText: length.map(clock(from:)) ?? "—",
            accessibilityLabel: spoken(title: title, track: track, length: length))
    }

    private static func readableLength(_ seconds: TimeInterval) -> TimeInterval? {
        seconds.isFinite && seconds >= 0 && seconds < Double(Int32.max) ? seconds : nil
    }

    private static func clock(from seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private static func spoken(title: String, track: AudioTrackPresence, length: TimeInterval?) -> String {
        guard track.isPresent else { return "\(title), absent" }
        guard let length else { return "\(title), fichier vide" }
        let state = track.hasContent ? "audio présent" : "silence"
        return "\(title), \(state), \(spokenLength(of: length))"
    }

    private static func spokenLength(of seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let minutes = total / 60
        let remainder = total % 60
        var parts: [String] = []
        if minutes > 0 { parts.append(minutes == 1 ? "1 minute" : "\(minutes) minutes") }
        if remainder > 0 || minutes == 0 { parts.append(remainder == 1 ? "1 seconde" : "\(remainder) secondes") }
        return parts.joined(separator: " ")
    }
}
