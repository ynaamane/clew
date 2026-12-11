import SwiftUI

struct MenuBarStatus: Equatable {
    let leadingSymbol: String?
    let word: String?
    let showsRecordingDot: Bool
    let elapsed: String?
    let accessibilityValue: String
    let help: String

    static func presentation(phase: AppState.Phase, indicator: MuteIndicator, now: Date) -> MenuBarStatus {
        var startedAt: Date?
        if case .recording(let start) = phase { startedAt = start }
        let isRecording = startedAt != nil
        return MenuBarStatus(
            leadingSymbol: indicator.isMuted || !isRecording ? indicator.symbolName : nil,
            word: indicator.menuBarWord,
            showsRecordingDot: isRecording,
            elapsed: startedAt.map { ElapsedTime.text(since: $0, now: now) },
            accessibilityValue: spokenValue(isRecording: isRecording, indicator: indicator),
            help: helpText(isRecording: isRecording, indicator: indicator))
    }

    private static func spokenValue(isRecording: Bool, indicator: MuteIndicator) -> String {
        switch (isRecording, indicator) {
        case (false, .notMuted): return "Au repos"
        case (false, .mutedVerified): return "Micro coupé"
        case (false, .mutedUnverified): return "Coupure du micro non confirmée"
        case (true, .notMuted): return "Enregistrement"
        case (true, .mutedVerified): return "Enregistrement, micro coupé"
        case (true, .mutedUnverified): return "Enregistrement, coupure du micro non confirmée"
        }
    }

    private static func helpText(isRecording: Bool, indicator: MuteIndicator) -> String {
        switch (isRecording, indicator) {
        case (false, .notMuted): return "Clew, au repos"
        case (false, .mutedVerified): return "Clew, micro coupé et vérifié"
        case (false, .mutedUnverified): return "Clew, coupure du micro non confirmée"
        case (true, .notMuted): return "Clew, enregistrement en cours"
        case (true, .mutedVerified): return "Clew, enregistrement en cours, micro coupé et vérifié"
        case (true, .mutedUnverified): return "Clew, enregistrement en cours, coupure du micro non confirmée"
        }
    }
}

struct MenuBarStatusLabel: View {
    let appState: AppState

    var body: some View {
        MenuBarStatusView(
            status: MenuBarStatus.presentation(phase: appState.phase, indicator: appState.muteIndicator, now: appState.clockNow))
    }
}

struct MenuBarStatusView: View {
    let status: MenuBarStatus

    var body: some View {
        HStack(spacing: 4) {
            if let symbol = status.leadingSymbol {
                Image(systemName: symbol)
            }
            if let word = status.word {
                Text(word)
            }
            if status.showsRecordingDot {
                Image(systemName: "circle.fill")
                    .imageScale(.small)
            }
            if let elapsed = status.elapsed {
                Text(elapsed)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Clew")
        .accessibilityValue(status.accessibilityValue)
        .help(status.help)
        .accessibilityIdentifier("menubar.status")
    }
}
