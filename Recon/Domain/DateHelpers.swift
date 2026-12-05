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

enum WorkoutLoggingWindow {
    static let calendarDayCount = 2

    static func contains(
        _ date: Date,
        today: Date = .now,
        calendar: Calendar = .current
    ) -> Bool {
        let selectedDay = calendar.startOfDay(for: date)
        let currentDay = calendar.startOfDay(for: today)
        guard selectedDay <= currentDay,
              let earliestDay = calendar.date(
                byAdding: .day,
                value: -(calendarDayCount - 1),
                to: currentDay
              ) else { return false }
        return selectedDay >= earliestDay
    }

    static func closesOn(_ workoutDate: Date, calendar: Calendar = .current) -> Date {
        calendar.date(
            byAdding: .day,
            value: calendarDayCount - 1,
            to: calendar.startOfDay(for: workoutDate)
        ) ?? workoutDate
    }
}

/// Calendar-day encoding shared by planning, schedule edits and fixed-date imports.
enum PlanCalendarDay {
    static func string(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(_ value: String, in timeZone: TimeZone) -> Date? {
        let parts = value.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              string(date, calendar: calendar) == value else { return nil }
        return date
    }
}
