import Foundation

enum MeetingFactsLine {
    static func text(start: Date?, duration: TimeInterval?, speakerCount: Int?, calendar: Calendar) -> String {
        var date = ""
        if let start {
            date = "\(FrenchDate.weekdayDayMonth(of: start, calendar: calendar)) · \(FrenchDate.time(of: start, calendar: calendar))"
        }
        return MeetingHeaderDetail.text(date: date, duration: duration, speakerCount: speakerCount)
    }

    static func languageHelp(_ code: String) -> String? {
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let name = Locale(identifier: "fr_FR").localizedString(forLanguageCode: trimmed) ?? trimmed
        return "Langue de la transcription : \(name)"
    }
}
