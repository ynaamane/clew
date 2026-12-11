import Foundation

public enum MeetingRowTitle {
    public struct Pair {
        public let title: String
        public let subtitle: String
    }

    public static func resolve(
        directory: URL,
        fileManager: FileManager = .default,
        cache: MeetingFactsCache = .shared
    ) -> Pair {
        let parts = directory.lastPathComponent.split(separator: "_", maxSplits: 2, omittingEmptySubsequences: false)
        let slug = parts.count >= 3 ? withoutCollisionCounter(String(parts[2])) : (parts.count == 1 ? String(parts[0]) : "")
        let timestamp = parts.count >= 2 ? "\(parts[0])_\(parts[1])" : ""

        if !slug.isEmpty, !isLLMRefusal(slug) {
            let titleText = slug.replacingOccurrences(of: "-", with: " ").capitalizedFirstLetter
            return Pair(title: titleText, subtitle: formatDate(timestamp, includeTime: true))
        }

        if let firstLine = firstTranscriptLine(directory: directory, cache: cache) {
            return Pair(title: firstLine, subtitle: formatDate(timestamp, includeTime: true))
        }

        let timeText = formatTime(timestamp)
        return Pair(title: timeText, subtitle: formatDate(timestamp, includeTime: false))
    }

    static let excerptBudget = 90

    private static let collisionCounter = try! NSRegularExpression(pattern: "^\\d+(?:_|\\z)")

    private static func withoutCollisionCounter(_ remainder: String) -> String {
        let range = NSRange(remainder.startIndex..., in: remainder)
        guard let match = collisionCounter.firstMatch(in: remainder, range: range),
              let counter = Range(match.range, in: remainder)
        else { return remainder }
        return String(remainder[counter.upperBound...])
    }

    private static func firstTranscriptLine(directory: URL, cache: MeetingFactsCache) -> String? {
        let transcriptURL = directory.appendingPathComponent("transcript.md")
        guard let first = cache.facts(forTranscriptAt: transcriptURL)?.firstSubstantiveLine else {
            return nil
        }

        return ExcerptTruncation.wordBoundary(first, max: excerptBudget)
    }

    private static func isLLMRefusal(_ slug: String) -> Bool {
        let lower = slug.lowercased()

        let firstPersonStarts = [
            "i-m-",
            "i-cannot-",
            "i-need-",
            "i-don-t-",
            "i-apologize-",
            "sorry-but-",
            "sorry-i-",
            "i-am-sorry-",
        ]

        if firstPersonStarts.contains(where: { lower.hasPrefix($0) }) {
            return true
        }

        let unambiguousRefusals = [
            "please-provide",
            "could-you",
            "transcript-of-the",
            "more-information",
        ]

        return unambiguousRefusals.contains { lower.contains($0) }
    }

    private static func formatTime(_ timestamp: String) -> String {
        let parts = timestamp.split(separator: "_")
        guard parts.count >= 2 else { return "" }

        let timeComponent = String(parts[1])
        guard timeComponent.count == 4 else { return "" }

        let hour = String(timeComponent.prefix(2))
        let minute = String(timeComponent.suffix(2))
        return "\(hour):\(minute)"
    }

    private static func formatDate(_ timestamp: String, includeTime: Bool) -> String {
        let calendar = Calendar.current
        guard let day = FolderTimestamp.date(fromFolderName: timestamp, calendar: calendar) else {
            return ""
        }
        let date = FrenchDate.dayMonth(of: day, calendar: calendar)
        return includeTime ? "\(date) · \(FrenchDate.time(of: day, calendar: calendar))" : date
    }
}
