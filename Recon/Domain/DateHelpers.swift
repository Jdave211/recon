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
