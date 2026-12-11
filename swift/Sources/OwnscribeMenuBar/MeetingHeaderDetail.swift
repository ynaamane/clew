import Foundation

enum MeetingHeaderDetail {
    static func text(date: String, duration: TimeInterval?, speakerCount: Int?) -> String {
        var parts = [date]
        if let duration = DurationFormat.text(seconds: duration) { parts.append(duration) }
        if let speakerCount, speakerCount > 0 { parts.append("\(speakerCount) voix") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
