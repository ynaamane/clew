import Foundation

public enum MeetingTrash {
    public enum Refusal: Equatable {
        case busy
        case captureInProgress
        case outsideLibrary
        case notAMeeting
        case notFound
    }

    public enum Outcome: Equatable {
        case trashed(count: Int)
        case refused(Refusal)
        case failed(String)
        case incomplete(String)

        var logKind: String {
            switch self {
            case .trashed(let count): return "trashed(\(count))"
            case .refused(let refusal): return "refused(\(refusal))"
            case .failed: return "failed"
            case .incomplete: return "incomplete"
            }
        }
    }

    public typealias TrashItem = (URL) throws -> URL?

    public static let systemTrash: TrashItem = { url in
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return resulting as URL?
    }

    static let inProgressCaptureSuffix = ".tmp.wav"
    static let freshActivityWindow: TimeInterval = 120

    public static func trash(
        directory: URL,
        outputDir: URL,
        audioDir: URL,
        busyDirectories: [URL],
        fileManager: FileManager = .default,
        now: Date = Date(),
        trashItem: TrashItem
    ) -> Outcome {
        let name = directory.standardizedFileURL.lastPathComponent
        guard isDirectChild(directory, of: outputDir, fileManager: fileManager) else {
            return .refused(.outsideLibrary)
        }
        guard meetingStamp(of: name) != nil else {
            return .refused(.notAMeeting)
        }
        guard isRealDirectory(directory, fileManager: fileManager) else {
            return .refused(.notFound)
        }
        if isBusy(name: name, among: busyDirectories) {
            return .refused(.busy)
        }

        var recordings: URL?
        if canonical(audioDir) != canonical(outputDir) {
            let audioSide = audioDir.appendingPathComponent(name)
            if isRealDirectory(audioSide, fileManager: fileManager),
               isDirectChild(audioSide, of: audioDir, fileManager: fileManager) {
                recordings = audioSide
            }
        }

        let folders = [directory, recordings].compactMap { $0 }
        let liveCapture = folders.contains { holdsFreshTemporaryCapture($0, now: now, fileManager: fileManager) }
        let justRecorded = !RecentTranscriptsStore.hasTranscript(in: directory, fileManager: fileManager)
            && folders.contains { holdsFreshAudio($0, now: now, fileManager: fileManager) }
        if liveCapture || justRecorded {
            return .refused(.captureInProgress)
        }

        if let recordings {
            do {
                _ = try trashItem(recordings)
            } catch {
                return .failed("Impossible de mettre les enregistrements audio à la corbeille : \(error.localizedDescription). Rien n’a été supprimé.")
            }
        }

        do {
            _ = try trashItem(directory)
        } catch {
            if recordings != nil {
                return .incomplete(
                    "Les enregistrements audio sont dans la Corbeille, mais le dossier de la réunion n’a pas pu y être déplacé : \(error.localizedDescription). Relancez la suppression pour terminer.")
            }
            return .failed("Impossible de mettre la réunion à la corbeille : \(error.localizedDescription). Rien n’a été supprimé.")
        }

        return .trashed(count: recordings == nil ? 1 : 2)
    }

    static func meetingStamp(of folderName: String) -> String? {
        let range = NSRange(folderName.startIndex..., in: folderName)
        guard let match = meetingFolderPattern.firstMatch(in: folderName, range: range),
              let stampRange = Range(match.range(at: 1), in: folderName)
        else {
            return nil
        }
        return String(folderName[stampRange])
    }

    private static let meetingFolderPattern = try! NSRegularExpression(
        pattern: "^(\\d{4}-\\d{2}-\\d{2}_\\d{4})(?:_.*)?\\z",
        options: [.dotMatchesLineSeparators])

    private static func isBusy(name: String, among busyDirectories: [URL]) -> Bool {
        let stamp = meetingStamp(of: name)
        return busyDirectories.contains { busy in
            let busyName = busy.standardizedFileURL.lastPathComponent
            if busyName == name { return true }
            guard let stamp, let busyStamp = meetingStamp(of: busyName) else { return false }
            return stamp == busyStamp
        }
    }

    public static func message(for refusal: Refusal) -> String {
        switch refusal {
        case .busy:
            return "Cette réunion est en cours d’enregistrement ou de traitement. Attendez la fin avant de la supprimer."
        case .captureInProgress:
            return "Un enregistrement semble encore en cours dans le dossier de cette réunion. Arrêtez-le, ou attendez quelques minutes s’il s’agit d’un enregistrement interrompu, puis réessayez. Rien n’a été supprimé."
        case .outsideLibrary:
            return "Ce dossier n’est pas une réunion de la bibliothèque. Rien n’a été supprimé."
        case .notAMeeting:
            return "Ce dossier n’a pas le format d’une réunion (AAAA-MM-JJ_HHMM). Rien n’a été supprimé."
        case .notFound:
            return "Ce dossier de réunion n’existe plus."
        }
    }

    private static func canonical(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private static func isDirectChild(_ url: URL, of parent: URL, fileManager: FileManager) -> Bool {
        let standardized = url.standardizedFileURL
        let name = standardized.lastPathComponent
        guard !name.isEmpty, name != ".", name != "..", name != "/" else { return false }
        guard canonical(standardized.deletingLastPathComponent()) == canonical(parent) else { return false }
        if let type = (try? fileManager.attributesOfItem(atPath: standardized.path))?[.type] as? FileAttributeType,
           type == .typeSymbolicLink {
            return false
        }
        return true
    }

    private static func isRealDirectory(_ url: URL, fileManager: FileManager) -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: url.standardizedFileURL.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    static let audioSuffixes = [".wav", ".flac", ".m4a", ".mp3"]

    private static func isFresh(_ entry: URL, now: Date, fileManager: FileManager) -> Bool {
        let modified = (try? fileManager.attributesOfItem(atPath: entry.path))?[.modificationDate] as? Date
        guard let modified else { return true }
        return now.timeIntervalSince(modified) < freshActivityWindow
    }

    private static func holdsFreshFile(
        in directory: URL, suffixes: [String], now: Date, fileManager: FileManager
    ) -> Bool {
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        return names
            .filter { name in suffixes.contains { name.hasSuffix($0) } }
            .contains { isFresh(directory.appendingPathComponent($0), now: now, fileManager: fileManager) }
    }

    private static func holdsFreshTemporaryCapture(_ directory: URL, now: Date, fileManager: FileManager) -> Bool {
        holdsFreshFile(in: directory, suffixes: [inProgressCaptureSuffix], now: now, fileManager: fileManager)
    }

    private static func holdsFreshAudio(_ directory: URL, now: Date, fileManager: FileManager) -> Bool {
        holdsFreshFile(in: directory, suffixes: audioSuffixes, now: now, fileManager: fileManager)
    }
}

public enum MeetingDeletionPrompt {
    public static let message =
        "La réunion (transcription, résumé et enregistrements audio) sera déplacée dans la Corbeille, où il est possible de la récupérer tant qu’elle n’est pas vidée."

    public static func title(for meeting: MeetingSummary?) -> String {
        guard let meeting else { return "Mettre la réunion à la corbeille ?" }
        return "Mettre « \(meeting.displayTitle) » à la corbeille ?"
    }

    public static func alert(for outcome: MeetingTrash.Outcome) -> MeetingDeletionAlert? {
        switch outcome {
        case .trashed:
            return nil
        case .refused(let refusal):
            return MeetingDeletionAlert(title: "Réunion non supprimée", message: MeetingTrash.message(for: refusal))
        case .failed(let detail):
            return MeetingDeletionAlert(title: "Réunion non supprimée", message: detail)
        case .incomplete(let detail):
            return MeetingDeletionAlert(title: "Suppression incomplète", message: detail)
        }
    }
}

public struct MeetingDeletionAlert: Equatable {
    public let title: String
    public let message: String
}
