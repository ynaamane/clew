import AppKit
import Foundation

enum PopoverLayout {
    static let width: CGFloat = 380
    static let padding: CGFloat = 12
    static let rowInset: CGFloat = 8
    static let recordButtonHeight: CGFloat = 44
    static let recentLimit = 5
    static let timeColumnWidth: CGFloat = 44
    static let durationColumnWidth: CGFloat = 46
    static let columnGap: CGFloat = 8
    static let excerptBudget = 40

    static var rowContentWidth: CGFloat { width - 2 * padding - 2 * rowInset }
    static var chipMaxWidth: CGFloat { rowContentWidth - durationColumnWidth - columnGap }
    static var excerptMaxWidth: CGFloat { rowContentWidth - timeColumnWidth - 12 }

    static var chipCharacterBudget: Int {
        Int(((chipMaxWidth - PopoverChipMetrics.chrome) / PopoverChipMetrics.advance).rounded(.down))
    }
}

enum PopoverChipMetrics {
    static let height: CGFloat = 24
    static let horizontalPadding: CGFloat = 6
    static let itemSpacing: CGFloat = 6
    static let glyphWidth: CGFloat = 14

    static var chrome: CGFloat { 2 * horizontalPadding + itemSpacing + glyphWidth }

    static var advance: CGFloat {
        ("0" as NSString).size(withAttributes: [.font: ChipMetrics.monospacedFont]).width
    }

    static func width(forCharacters count: Int) -> CGFloat {
        advance * CGFloat(count) + chrome
    }

    static func width(idleLabel: String, copiedLabel: String) -> CGFloat {
        let idle = (idleLabel as NSString).size(withAttributes: [.font: ChipMetrics.monospacedFont]).width
        let copied = (copiedLabel as NSString).size(withAttributes: [.font: ChipMetrics.confirmationFont]).width
        return max(idle, copied) + chrome
    }
}

struct PopoverMicRow: Equatable {
    let symbolName: String
    let words: String
    let actionHint: String
    let accessibilityHint: String

    static func make(indicator: MuteIndicator, micCaptureEnabled: Bool, shortcut: String?) -> PopoverMicRow {
        let micIsNotRecorded = indicator == .notMuted && !micCaptureEnabled
        let action = indicator.isMuted ? "Réactiver le micro" : "Couper le micro"
        return PopoverMicRow(
            symbolName: indicator == .notMuted && micCaptureEnabled ? "mic" : "mic.slash",
            words: micIsNotRecorded ? "Micro non enregistré" : indicator.words,
            actionHint: action,
            accessibilityHint: shortcut.map { "\(action). Raccourci \($0)" } ?? action)
    }
}

enum PopoverStatus: Equatable {
    case recording(text: String)
    case processing(title: String, fraction: Double?, percent: String?)
    case failure(String)

    static func make(phase: AppState.Phase, activeDirectory: URL?, calendar: Calendar) -> PopoverStatus? {
        switch phase {
        case .idle, .done:
            return nil
        case .recording(let startedAt):
            return .recording(text: "Enregistrement depuis \(FrenchDate.time(of: startedAt, calendar: calendar))")
        case .processing(let step, let fraction, _):
            return .processing(
                title: processingTitle(step: step, activeDirectory: activeDirectory, calendar: calendar),
                fraction: fraction,
                percent: ProcessingRowText.percent(fraction: fraction))
        case .failed(let message):
            return .failure(message)
        }
    }

    private static func processingTitle(step: String, activeDirectory: URL?, calendar: Calendar) -> String {
        guard step == "transcribing",
              let directory = activeDirectory,
              let start = FolderTimestamp.date(fromFolderName: directory.lastPathComponent, calendar: calendar)
        else { return ProcessingRowText.title(step: step) }
        return "Transcription de \(FrenchDate.time(of: start, calendar: calendar))"
    }
}

struct PopoverRecent: Equatable, Identifiable {
    let id: String
    let folderName: String
    let fullExcerpt: String
    let excerpt: String
    let timeText: String
    let durationText: String?
    let chipLabel: String
    let accessibilityLabel: String

    static func make(meeting: MeetingSummary, facts: MeetingTranscriptFacts?, calendar: Calendar) -> PopoverRecent {
        let folderName = meeting.directory.lastPathComponent
        let fullExcerpt = meeting.displayTitle
        let timeText = meeting.startDate(calendar: calendar).map { FrenchDate.time(of: $0, calendar: calendar) } ?? ""
        let durationText = DurationFormat.text(seconds: facts?.duration)
        return PopoverRecent(
            id: meeting.id,
            folderName: folderName,
            fullExcerpt: fullExcerpt,
            excerpt: ExcerptTruncation.wordBoundary(fullExcerpt, max: PopoverLayout.excerptBudget),
            timeText: timeText,
            durationText: durationText,
            chipLabel: ReferenceChipLabel.truncated(folderName, max: PopoverLayout.chipCharacterBudget),
            accessibilityLabel: [timeText.isEmpty ? "Réunion" : "Réunion de \(timeText)", durationText]
                .compactMap { $0 }
                .joined(separator: ", "))
    }
}

enum PopoverRecentsSelection {
    static func meetings(from all: [MeetingSummary], inFlight: [URL], limit: Int) -> [MeetingSummary] {
        let busy = Set(inFlight.map { $0.standardizedFileURL.path })
        return Array(all.filter { !busy.contains($0.directory.standardizedFileURL.path) }.prefix(limit))
    }
}
