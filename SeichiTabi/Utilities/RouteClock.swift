import Foundation

nonisolated enum RouteClock {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    // The picker uses a fixed UTC day to represent local wall-clock minutes.
    static func date(for minuteOfDay: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(minuteOfDay) * 60)
    }

    static func minute(of date: Date) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    static func summary(for minuteOfDay: Int, locale: Locale) -> String {
        let format = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale,
                                      calendar: calendar, timeZone: calendar.timeZone)
        return format.format(date(for: minuteOfDay))
    }
}
