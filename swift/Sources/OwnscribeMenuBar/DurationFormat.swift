import Foundation

enum DurationFormat {
    static func text(seconds: TimeInterval?) -> String? {
        guard let seconds, seconds.isFinite, seconds > 0, seconds < 1e9 else { return nil }
        guard seconds >= 60 else { return "< 1 min" }
        let totalMinutes = Int((seconds / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        guard hours > 0 else { return "\(minutes) min" }
        return "\(hours) h \(String(format: "%02d", minutes))"
    }
}
