import Foundation

public enum LibraryNavigationSubtitle {
    public static func text(shownCount: Int, totalCount: Int, knownDurations: [TimeInterval]) -> String {
        let countText = shownCount == totalCount ? meetingNoun(totalCount) : "\(shownCount) sur \(totalCount)"
        guard let duration = DurationFormat.text(seconds: knownDurations.reduce(0, +)) else { return countText }
        return "\(countText) · \(duration)"
    }

    private static func meetingNoun(_ count: Int) -> String {
        count < 2 ? "\(count) réunion" : "\(count) réunions"
    }
}
