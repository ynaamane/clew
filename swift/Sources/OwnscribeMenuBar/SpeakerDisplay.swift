import Foundation

enum SpeakerDisplay {
    static func name(for speaker: String) -> String {
        SpeakerKind.classify(speaker).displayName
    }
}
