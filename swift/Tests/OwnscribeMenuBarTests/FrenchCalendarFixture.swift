import Foundation
@testable import OwnscribeMenuBar

enum FrenchCalendarFixture {
    static let paris: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return paris.date(from: components)!
    }

    static func meeting(_ folder: String, summary: Bool = true, actions: Int? = nil, unanchored: Int? = nil) -> MeetingSummary {
        MeetingSummary(
            directory: URL(fileURLWithPath: "/tmp/clew-fixture/\(folder)"),
            hasTranscript: true,
            hasSummary: summary,
            actionItemCount: actions,
            unanchoredClaimCount: unanchored)
    }
}
