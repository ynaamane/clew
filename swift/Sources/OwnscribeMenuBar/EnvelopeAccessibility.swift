import Foundation

enum EnvelopeAccessibility {
    static func label(duration: TimeInterval?, speakers: [String], markerTimecode: String?) -> String {
        var sentence = "Enveloppe sonore de la réunion"
        if let duration = DurationFormat.text(seconds: duration) { sentence += ", \(duration)" }
        if !speakers.isEmpty {
            sentence += ", \(speakers.count) voix : " + speakers.map(SpeakerDisplay.name(for:)).joined(separator: ", ")
        }
        if let markerTimecode { sentence += ". Repère à \(markerTimecode)" }
        return sentence
    }
}
