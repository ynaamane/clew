import Foundation

enum ProcessingRowText {
    static func percent(fraction: Double?) -> String? {
        guard let fraction, !fraction.isNaN else { return nil }
        return "\(Int((min(max(fraction, 0), 1) * 100).rounded())) %"
    }

    static func toolbarLabel(step: String, detail: String?) -> String {
        if let detail, !detail.isEmpty { return detail }
        return title(step: step)
    }

    static func title(step: String) -> String {
        switch step {
        case "transcribing": return "Transcription en cours"
        case "diarizing", "segmentation", "speaker_counting", "embeddings", "clustering": return "Attribution des voix en cours"
        case "summarizing": return "Résumé en cours"
        case "starting", "preparing_models": return "Préparation en cours"
        case "downloading_model": return "Téléchargement du modèle en cours"
        default: return "Traitement en cours"
        }
    }
}

struct ProcessingRowState: Equatable {
    let directory: URL
    let step: String
    let fraction: Double?

    static func resolve(phase: AppState.Phase, activeDirectory: URL?) -> ProcessingRowState? {
        guard case .processing(let step, let fraction, _) = phase, let activeDirectory else { return nil }
        return ProcessingRowState(directory: activeDirectory, step: step, fraction: fraction)
    }

    func applies(to meeting: MeetingSummary) -> Bool {
        directory.standardizedFileURL.path == meeting.directory.standardizedFileURL.path
    }
}
