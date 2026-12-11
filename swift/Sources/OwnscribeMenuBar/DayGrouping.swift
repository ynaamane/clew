import Foundation

struct DaySection: Identifiable, Equatable {
    let id: String
    let title: String
    let meetings: [MeetingSummary]
}

enum DayGrouping {
    static let undatedTitle = "Sans date"

    static func sections(meetings: [MeetingSummary], now: Date, calendar: Calendar) -> [DaySection] {
        var order: [Date] = []
        var byDay: [Date: [MeetingSummary]] = [:]
        var undated: [MeetingSummary] = []

        for meeting in meetings {
            guard let start = meeting.startDate(calendar: calendar) else {
                undated.append(meeting)
                continue
            }
            let day = calendar.startOfDay(for: start)
            if byDay[day] == nil { order.append(day) }
            byDay[day, default: []].append(meeting)
        }

        var sections = order.map { day in
            DaySection(
                id: identifier(for: day, calendar: calendar),
                title: FrenchDate.dayHeader(for: day, now: now, calendar: calendar),
                meetings: byDay[day] ?? [])
        }
        if !undated.isEmpty {
            sections.append(DaySection(id: "undated", title: undatedTitle, meetings: undated))
        }
        return sections
    }

    private static func identifier(for day: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
