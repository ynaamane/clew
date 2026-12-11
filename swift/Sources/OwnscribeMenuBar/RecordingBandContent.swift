import Foundation

struct RecordingBandContent: Equatable {
    let title: String
    let elapsed: String
    let since: String
    let mic: MuteDisplay

    var accessibilityLabel: String {
        "\(title), \(since), \(mic.words.prefix(1).lowercased() + mic.words.dropFirst())"
    }

    static func make(
        startedAt: Date, now: Date, indicator: MuteIndicator, micCaptureEnabled: Bool, calendar: Calendar
    ) -> RecordingBandContent {
        RecordingBandContent(
            title: "Enregistrement en cours",
            elapsed: ElapsedTime.text(since: startedAt, now: now),
            since: "depuis \(FrenchDate.time(of: startedAt, calendar: calendar))",
            mic: MuteDisplay.make(indicator: indicator, micCaptureEnabled: micCaptureEnabled))
    }
}
