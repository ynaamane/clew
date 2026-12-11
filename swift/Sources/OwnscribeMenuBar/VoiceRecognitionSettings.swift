import Foundation

enum VoiceModelLocator {
    private static let modelFolder = "models--pyannote--speaker-diarization-community-1"
    private static let requiredSubfolders = ["segmentation", "embedding"]

    static func hubCache(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDir: URL = HomeDirectory.resolve()
    ) -> URL {
        if let cache = environment["HF_HUB_CACHE"], !cache.isEmpty { return URL(fileURLWithPath: cache) }
        if let home = environment["HF_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: home).appendingPathComponent("hub")
        }
        return homeDir.appendingPathComponent(".cache/huggingface/hub")
    }

    static func isInstalled(hubCache: URL = hubCache(), fileManager: FileManager = .default) -> Bool {
        let snapshots = hubCache.appendingPathComponent(modelFolder).appendingPathComponent("snapshots")
        guard let revisions = try? fileManager.contentsOfDirectory(at: snapshots, includingPropertiesForKeys: nil) else {
            return false
        }
        return revisions.contains { revision in
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: revision.appendingPathComponent("config.yaml").path) else { return false }
            return requiredSubfolders.allSatisfy {
                fileManager.fileExists(atPath: revision.appendingPathComponent($0).path, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }
        }
    }
}

enum VoiceRecognitionSettings {
    static let sectionTitle = "Reconnaissance des voix"
    static let toggleTitle = "Distinguer les voix des participants"
    static let tokenTitle = "Jeton Hugging Face"

    static func statusText(enabled: Bool, hasToken: Bool, modelInstalled: Bool) -> String {
        if !enabled { return "Désactivée : les voix des autres participants restent « Inconnu »." }
        if !hasToken { return "Activée, mais le jeton Hugging Face ci-dessous manque." }
        if !modelInstalled {
            return "Activée, mais le modèle de voix n’est pas installé. Dans le dossier des sources : bash scripts/setup-voice-models.sh"
        }
        return "Prête : les voix seront distinguées dès la prochaine transcription."
    }
}
