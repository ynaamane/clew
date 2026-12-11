import Foundation

enum VoiceStatus: Equatable {
    case enrolled
    case borderline(candidate: String?)
    case unknown
}

struct MeetingVoiceIdentities: Equatable {
    private struct Document: Decodable {
        struct Identity: Decodable {
            let label: String
            let status: String
            let candidate: String?
        }
        let identities: [String: Identity]?
    }

    let statuses: [String: VoiceStatus]

    init(statuses: [String: VoiceStatus]) {
        self.statuses = statuses
    }

    static func load(from directory: URL) -> MeetingVoiceIdentities {
        let url = directory.appendingPathComponent("speaker_embeddings.json")
        guard let data = try? Data(contentsOf: url),
              let document = try? JSONDecoder().decode(Document.self, from: data),
              let identities = document.identities
        else { return MeetingVoiceIdentities(statuses: [:]) }

        var statuses: [String: VoiceStatus] = [:]
        for identity in identities.values {
            switch identity.status {
            case "enrolled": statuses[identity.label] = .enrolled
            case "borderline": statuses[identity.label] = .borderline(candidate: identity.candidate)
            default: statuses[identity.label] = .unknown
            }
        }
        return MeetingVoiceIdentities(statuses: statuses)
    }

    func status(for label: String) -> VoiceStatus? {
        statuses[label]
    }
}

struct VoiceRow: Equatable, Identifiable {
    let speaker: String
    let title: String
    let caption: String?
    let canName: Bool
    let candidate: String?

    var id: String { speaker }

    static func rows(speakers: [String], identities: MeetingVoiceIdentities) -> [VoiceRow] {
        speakers.map { speaker in
            let kind = SpeakerKind.classify(speaker)
            let status = identities.status(for: speaker)
            var candidate: String?
            if case .borderline(let name)? = status { candidate = name }
            return VoiceRow(
                speaker: speaker, title: SpeakerDisplay.name(for: speaker),
                caption: caption(kind: kind, status: status, candidate: candidate),
                canName: kind.isNameable, candidate: candidate)
        }
    }

    private static func caption(kind: SpeakerKind, status: VoiceStatus?, candidate: String?) -> String? {
        switch kind {
        case .owner, .unknown: return nil
        case .legacyUnnamedVoice: return VoiceCopy.legacyVoice
        case .named: return status == .enrolled ? VoiceCopy.recognised : nil
        case .unnamedVoice:
            if let candidate { return VoiceCopy.resembles(candidate) }
            return VoiceCopy.notNamedYet
        }
    }
}

enum VoiceCopy {
    static let recognised = "Reconnue"
    static let notNamedYet = "Pas encore nommée"
    static let legacyVoice = "Ancien format : retranscrire pour pouvoir la nommer"
    static let nameButton = "Nommer…"
    static let sheetTitle = "Nommer cette voix"
    static let sheetPrompt = "Prénom ou nom de la personne"
    static let confirm = "Nommer"
    static let cancel = "Annuler"
    static let sheetExplanation = "Les prochaines réunions reconnaîtront cette voix. Cette transcription est mise à jour tout de suite."
    static let reserved = "Ce mot est déjà utilisé par la transcription : choisissez le nom de la personne."

    static func resembles(_ name: String) -> String { "Ressemble à \(name) · à confirmer" }
}

extension TranscriptionEngineInfo {
    var voiceNotes: [String] {
        var notes: [String] = []
        if let voices {
            switch voices.status {
            case "ok": break
            case "off": notes.append("Voix non distinguées · reconnaissance désactivée")
            case "no_token": notes.append("Voix non distinguées · jeton Hugging Face absent")
            case "model_missing": notes.append("Voix non distinguées · modèle de voix absent")
            default: notes.append("Voix non distinguées · état inconnu (\(voices.status))")
            }
        }
        if mic_only == true {
            notes.append("Micro seul · la piste système est silencieuse, toutes les voix sont étiquetées « Moi »")
        }
        return notes
    }
}
