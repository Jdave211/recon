import Foundation

enum DateHelpers {
    static func isSameDay(_ lhs: Date, _ rhs: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(lhs, inSameDayAs: rhs)
    }

    static func weekday(for date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.weekday, from: date)
    }

    static func daysAgo(_ days: Int, from date: Date = .now, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: -days, to: date) ?? date
    }
}
