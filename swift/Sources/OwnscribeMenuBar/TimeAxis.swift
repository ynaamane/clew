import CoreGraphics
import Foundation

struct TimeAxisTick: Equatable {
    let seconds: Int
    let fraction: Double
    let label: String
}

enum TimeAxis {
    static let maximumTicks = 8
    static let minimumLabelSpacing: CGFloat = 56
    private static let steps = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 14400, 28800, 86400, 172_800]

    static func maxCount(forWidth width: CGFloat) -> Int {
        guard width.isFinite else { return maximumTicks }
        return min(maximumTicks, max(2, Int(width / minimumLabelSpacing)))
    }

    static func ticks(duration: TimeInterval, maxCount: Int = maximumTicks) -> [TimeAxisTick] {
        guard duration.isFinite, duration > 0 else { return [] }
        let step = steps.first { Int(duration) / $0 + 1 <= max(2, maxCount) } ?? steps[steps.count - 1]
        return stride(from: 0, through: Int(duration), by: step).map { seconds in
            TimeAxisTick(
                seconds: seconds,
                fraction: min(1, Double(seconds) / duration),
                label: String(format: "%02d:%02d", seconds / 60, seconds % 60))
        }
    }
}

enum MarkerLabelAnchor: Equatable {
    case leading
    case trailing
}

enum MarkerPlacement {
    static let labelGap: CGFloat = 9

    static func labelAnchor(x: CGFloat, width: CGFloat, labelWidth: CGFloat) -> MarkerLabelAnchor {
        x + labelGap + labelWidth > width ? .leading : .trailing
    }
}
