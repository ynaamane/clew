import Foundation

enum FrenchDate {
    static func dayHeader(for date: Date, now: Date, calendar: Calendar) -> String {
        let daysAgo = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch daysAgo {
        case 0: return "Aujourd\u{2019}hui"
        case 1: return "Hier"
        default:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            return format(date, calendar: calendar, pattern: sameYear ? "EEE d MMM" : "d MMM yyyy")
        }
    }

    static func time(of date: Date, calendar: Calendar) -> String {
        format(date, calendar: calendar, pattern: "HH:mm")
    }

    static func weekdayDayMonth(of date: Date, calendar: Calendar) -> String {
        format(date, calendar: calendar, pattern: "EEE d MMM")
    }

    static func dayMonth(of date: Date, calendar: Calendar) -> String {
        format(date, calendar: calendar, pattern: "d MMM")
    }

    private static func format(_ date: Date, calendar: Calendar, pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

enum FolderTimestamp {
    static func date(fromFolderName name: String, calendar: Calendar) -> Date? {
        let parts = name.split(separator: "_", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return nil }
        let day = parts[0].split(separator: "-", omittingEmptySubsequences: false)
        let clock = parts[1]
        guard day.count == 3, day[0].count == 4, day[1].count == 2, day[2].count == 2, clock.count == 4,
              let year = Int(day[0]), let month = Int(day[1]), let dayOfMonth = Int(day[2]),
              let hour = Int(clock.prefix(2)), let minute = Int(clock.suffix(2)),
              (0..<24).contains(hour), (0..<60).contains(minute)
        else { return nil }
        let wanted = DateComponents(year: year, month: month, day: dayOfMonth, hour: hour, minute: minute)
        guard let date = calendar.date(from: wanted) else { return nil }
        let got = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard got.year == year, got.month == month, got.day == dayOfMonth, got.hour == hour, got.minute == minute else { return nil }
        return date
    }
}
