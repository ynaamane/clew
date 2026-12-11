import Foundation

public struct MeetingTranscriptFacts: Equatable, Sendable {
    public let duration: TimeInterval
    public let speakerCount: Int?
    public let firstSubstantiveLine: String?

    public static func load(from url: URL) -> MeetingTranscriptFacts? {
        guard let document = try? TranscriptDocument(contentsOf: url) else { return nil }
        let first = document.utterances.first(where: { !$0.isBackchannel })?.text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return MeetingTranscriptFacts(
            duration: document.duration, speakerCount: document.voiceCount, firstSubstantiveLine: first)
    }
}

public final class MeetingFactsCache: @unchecked Sendable {
    public typealias Parse = @Sendable (URL) -> MeetingTranscriptFacts?

    private struct FileStamp: Equatable {
        let seconds: Int
        let nanoseconds: Int
        let size: Int64
    }

    private struct Entry {
        let stamp: FileStamp
        let facts: MeetingTranscriptFacts?
    }

    public static let shared = MeetingFactsCache()

    private let parse: Parse
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    public init(parse: @escaping Parse = { MeetingTranscriptFacts.load(from: $0) }) {
        self.parse = parse
    }

    public func facts(forTranscriptAt url: URL) -> MeetingTranscriptFacts? {
        let path = url.path
        guard let stamp = Self.stamp(ofFileAt: path) else {
            lock.withLock { entries[path] = nil }
            return nil
        }
        if let cached = lock.withLock({ entries[path] }), cached.stamp == stamp {
            return cached.facts
        }
        let parsed = parse(url)
        lock.withLock { entries[path] = Entry(stamp: stamp, facts: parsed) }
        return parsed
    }

    public func retain(transcriptPaths: Set<String>) {
        lock.withLock { entries = entries.filter { transcriptPaths.contains($0.key) } }
    }

    private static func stamp(ofFileAt path: String) -> FileStamp? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return FileStamp(
            seconds: Int(info.st_mtimespec.tv_sec),
            nanoseconds: Int(info.st_mtimespec.tv_nsec),
            size: Int64(info.st_size))
    }
}

public enum MeetingFactsLoader {
    private static func transcriptURLs(of meetings: [MeetingSummary]) -> [(id: String, url: URL)] {
        meetings.map { (id: $0.id, url: $0.directory.appendingPathComponent("transcript.md")) }
    }

    public static func durations(
        for meetings: [MeetingSummary], cache: MeetingFactsCache = .shared
    ) async -> [String: TimeInterval] {
        let transcripts = transcriptURLs(of: meetings)
        let work = Task.detached(priority: .utility) { () -> [String: TimeInterval] in
            var result: [String: TimeInterval] = [:]
            for transcript in transcripts {
                if Task.isCancelled { return result }
                if let facts = cache.facts(forTranscriptAt: transcript.url), facts.duration > 0 {
                    result[transcript.id] = facts.duration
                }
            }
            cache.retain(transcriptPaths: Set(transcripts.map(\.url.path)))
            return result
        }
        return await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
    }

    public static func facts(for meeting: MeetingSummary, cache: MeetingFactsCache = .shared) async -> MeetingTranscriptFacts? {
        let url = meeting.directory.appendingPathComponent("transcript.md")
        return await Task.detached(priority: .utility) { cache.facts(forTranscriptAt: url) }.value
    }
}
