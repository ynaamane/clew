import Foundation

public struct MeetingSummary: Identifiable, Hashable {
    public let id: String
    public let directory: URL
    public let hasTranscript: Bool
    public let hasSummary: Bool
    public let actionItemCount: Int?
    public let unanchoredClaimCount: Int?
    public let transcriptModifiedAt: Date?

    public init(
        directory: URL,
        hasTranscript: Bool,
        hasSummary: Bool,
        actionItemCount: Int? = nil,
        unanchoredClaimCount: Int? = nil,
        transcriptModifiedAt: Date? = nil
    ) {
        self.id = directory.path
        self.directory = directory
        self.hasTranscript = hasTranscript
        self.hasSummary = hasSummary
        self.actionItemCount = actionItemCount
        self.unanchoredClaimCount = unanchoredClaimCount
        self.transcriptModifiedAt = transcriptModifiedAt
    }

    public var displayTitle: String {
        MeetingRowTitle.resolve(directory: directory).title
    }

    public var displayDate: String {
        MeetingRowTitle.resolve(directory: directory).subtitle
    }

    func startDate(calendar: Calendar = .current) -> Date? {
        FolderTimestamp.date(fromFolderName: directory.lastPathComponent, calendar: calendar)
    }
}

extension String {
    var capitalizedFirstLetter: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

public struct RecentTranscriptsStore {
    public static func recentMeetings(
        in outputDir: URL,
        limit: Int? = nil,
        fileManager: FileManager = .default
    ) -> [MeetingSummary] {
        guard let entries = try? fileManager.contentsOfDirectory(
            at: outputDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let directories = entries.filter { url in
            (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                && MeetingTrash.meetingStamp(of: url.lastPathComponent) != nil
                && holdsAnythingVisible(url, fileManager: fileManager)
        }

        let summaries = directories.map { dir in
            let counts = MeetingCounts.compute(
                summaryDirectory: dir,
                fileManager: fileManager
            )

            return MeetingSummary(
                directory: dir,
                hasTranscript: hasAny(named: "transcript", in: dir, fileManager: fileManager),
                hasSummary: hasAny(named: "summary", in: dir, fileManager: fileManager),
                actionItemCount: counts.actionItemCount,
                unanchoredClaimCount: counts.unanchoredClaimCount,
                transcriptModifiedAt: transcriptModificationDate(in: dir, fileManager: fileManager)
            )
        }

        let newestFirst = summaries.sorted { $0.directory.lastPathComponent > $1.directory.lastPathComponent }
        guard let limit else { return newestFirst }
        return Array(newestFirst.prefix(limit))
    }

    static func hasTranscript(in directory: URL, fileManager: FileManager = .default) -> Bool {
        hasAny(named: "transcript", in: directory, fileManager: fileManager)
    }

    private static func holdsAnythingVisible(_ directory: URL, fileManager: FileManager) -> Bool {
        guard let contents = try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        else { return false }
        return !contents.isEmpty
    }

    private static func transcriptModificationDate(in directory: URL, fileManager: FileManager) -> Date? {
        ["transcript.md", "transcript.json"].compactMap { name in
            (try? fileManager.attributesOfItem(atPath: directory.appendingPathComponent(name).path))?[.modificationDate]
                as? Date
        }.max()
    }

    private static func hasAny(named stem: String, in directory: URL, fileManager: FileManager) -> Bool {
        ["md", "json"].contains { ext in
            fileManager.fileExists(atPath: directory.appendingPathComponent("\(stem).\(ext)").path)
        }
    }
}
