import SwiftData
import SwiftUI

struct ScheduleCalendarView: View {
    @Bindable var profile: UserProfile
    @Query(sort: \FoodEntry.date, order: .forward) private var foodEntries: [FoodEntry]
    @Query(sort: \WorkoutCompletion.completedAt, order: .forward) private var completions: [WorkoutCompletion]
    @Query(sort: \WeightLog.date, order: .forward) private var weightLogs: [WeightLog]

    @State private var weekStart = ScheduleDateHelper.startOfWeek(for: .now)
    @State private var selectedEvent: ScheduleEvent?

    private let hourRange = Array(6...22)
    private let hourHeight: CGFloat = 64
    private let dayWidth: CGFloat = 132
    private let timeColumnWidth: CGFloat = 48

    private var days: [Date] {
        (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: weekStart) }
    }

    private var weekEvents: [ScheduleEvent] {
        ScheduleEventFactory.events(
            for: days,
            profile: profile.snapshot,
            foodEntries: foodEntries,
            completions: completions,
            weightLogs: weightLogs
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                calendarToolbar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)

                Divider()

                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    VStack(spacing: 0) {
                        weekHeader
                        allDayRow
                        timeGrid
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 24)
                }
                .background(Color(.systemBackground))
            }
            .navigationTitle("Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selectedEvent) { event in
                ScheduleEventDetail(event: event)
                    .presentationDetents([.height(260)])
            }
        }
    }

    private var calendarToolbar: some View {
        HStack(spacing: 12) {
            Button {
                moveWeek(by: -1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Previous week")

            Button("Today") {
                weekStart = ScheduleDateHelper.startOfWeek(for: .now)
            }
            .buttonStyle(.borderedProminent)

            Button {
                moveWeek(by: 1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Next week")

            Spacer()

            Text(ScheduleDateHelper.weekTitle(start: weekStart))
                .font(.headline)
                .lineLimit(1)
        }
    }

    private var weekHeader: some View {
        HStack(spacing: 0) {
            Text(TimeZone.current.abbreviation() ?? "")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: timeColumnWidth, height: 46, alignment: .bottomTrailing)
                .padding(.trailing, 6)

            ForEach(days, id: \.self) { day in
                VStack(spacing: 5) {
                    Text(ScheduleDateHelper.weekdayText(for: day))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ScheduleDateHelper.dayNumberText(for: day))
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .background(
                            Circle()
                                .fill(Calendar.current.isDateInToday(day) ? Color.blue : .clear)
                        )
                        .foregroundStyle(Calendar.current.isDateInToday(day) ? .white : .primary)
                }
                .frame(width: dayWidth, height: 46)
                .background(Calendar.current.isDateInToday(day) ? Color.blue.opacity(0.08) : .clear)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(.separator)
                        .frame(width: 0.5)
                }
            }
        }
        .background(Color(.secondarySystemBackground))
    }

    private var allDayRow: some View {
        HStack(spacing: 0) {
            Text("All-day")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: timeColumnWidth, height: 42, alignment: .topTrailing)
                .padding(.trailing, 6)

            ForEach(days, id: \.self) { day in
                let events = weekEvents.filter { $0.isAllDay && Calendar.current.isDate($0.date, inSameDayAs: day) }
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(Color(.systemBackground))
                    VStack(spacing: 3) {
                        ForEach(events.prefix(2)) { event in
                            scheduleBlock(event: event, compact: true)
                                .frame(height: 18)
                                .onTapGesture { selectedEvent = event }
                        }
                    }
                    .padding(.horizontal, 3)
                    .padding(.vertical, 3)
                }
                .frame(width: dayWidth, height: 42)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(.separator)
                        .frame(width: 0.5)
                }
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.separator)
                .frame(height: 0.5)
        }
    }

    private var timeGrid: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                ForEach(hourRange, id: \.self) { hour in
                    Text(ScheduleDateHelper.hourText(hour))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: timeColumnWidth, height: hourHeight, alignment: .topTrailing)
                        .padding(.trailing, 6)
                }
            }

            ForEach(days, id: \.self) { day in
                dayColumn(for: day)
            }
        }
    }

    private func dayColumn(for day: Date) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(hourRange, id: \.self) { _ in
                    Rectangle()
                        .fill(Color(.systemBackground))
                        .frame(width: dayWidth, height: hourHeight)
                        .overlay(alignment: .top) {
                            Rectangle()
                                .fill(.separator.opacity(0.7))
                                .frame(height: 0.5)
                        }
                }
            }

            ForEach(weekEvents.filter { !$0.isAllDay && Calendar.current.isDate($0.date, inSameDayAs: day) }) { event in
                scheduleBlock(event: event, compact: false)
                    .frame(width: dayWidth - 8, height: blockHeight(for: event))
                    .offset(x: 4, y: yOffset(for: event))
                    .onTapGesture { selectedEvent = event }
            }

            if Calendar.current.isDateInToday(day), let y = currentTimeOffset {
                HStack(spacing: 0) {
                    Circle()
                        .fill(.red)
                        .frame(width: 7, height: 7)
                        .offset(x: -3.5)
                    Rectangle()
                        .fill(.red)
                        .frame(height: 1)
                }
                .offset(y: y)
                .accessibilityHidden(true)
            }
        }
        .frame(width: dayWidth, height: CGFloat(hourRange.count) * hourHeight, alignment: .topLeading)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(.separator)
                .frame(width: 0.5)
        }
    }

    private func scheduleBlock(event: ScheduleEvent, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 0 : 3) {
            Text(event.title)
                .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
                .lineLimit(compact ? 1 : 2)
            if !compact {
                Text(event.subtitle)
                    .font(.caption2)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(compact ? 3 : 6)
        .background(event.color.opacity(event.isAllDay ? 0.85 : 0.78))
        .foregroundStyle(.black)
        .overlay(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .stroke(event.color, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .accessibilityLabel("\(event.title), \(event.subtitle)")
    }

    private func moveWeek(by amount: Int) {
        weekStart = Calendar.current.date(byAdding: .day, value: amount * 7, to: weekStart) ?? weekStart
    }

    private func yOffset(for event: ScheduleEvent) -> CGFloat {
        let start = max(event.startHour, Double(hourRange.first ?? 6))
        return CGFloat(start - Double(hourRange.first ?? 6)) * hourHeight
    }

    private func blockHeight(for event: ScheduleEvent) -> CGFloat {
        max(CGFloat(event.durationHours) * hourHeight - 4, 28)
    }

    private var currentTimeOffset: CGFloat? {
        let components = Calendar.current.dateComponents([.hour, .minute], from: .now)
        guard let hour = components.hour, let minute = components.minute else { return nil }
        let current = Double(hour) + Double(minute) / 60
        guard let first = hourRange.first, let last = hourRange.last, current >= Double(first), current <= Double(last) else {
            return nil
        }
        return CGFloat(current - Double(first)) * hourHeight
    }
}

private struct ScheduleEvent: Identifiable {
    var id: String
    var date: Date
    var startHour: Double
    var durationHours: Double
    var title: String
    var subtitle: String
    var color: Color
    var isAllDay: Bool
}

private struct ScheduleEventDetail: View {
    var event: ScheduleEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Capsule()
                .fill(.tertiary)
                .frame(width: 38, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

            Text(event.title)
                .font(.title2.bold())
            Text(event.subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(event.isAllDay ? "All-day" : ScheduleDateHelper.timeRangeText(for: event))
                .font(.subheadline.weight(.medium))

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color(.systemBackground))
    }
}

private enum ScheduleEventFactory {
    static func events(
        for days: [Date],
        profile: ProfileSnapshot,
        foodEntries: [FoodEntry],
        completions: [WorkoutCompletion],
        weightLogs: [WeightLog]
    ) -> [ScheduleEvent] {
        var events: [ScheduleEvent] = []

        for day in days {
            let target = NutritionCalculator.target(for: profile, on: day)
            let plan = NutritionCalculator.plan(for: profile, on: day)
            events.append(
                ScheduleEvent(
                    id: "target-\(day.timeIntervalSince1970)",
                    date: day,
                    startHour: 0,
                    durationHours: 0,
                    title: "W\(plan.timeline.currentWeek): \(target.macros.calories) kcal",
                    subtitle: "\(target.macros.proteinGrams)g protein - \(plan.timeline.safetyStatus.title)",
                    color: .yellow,
                    isAllDay: true
                )
            )

            let prescription = WorkoutPlanner.prescription(for: day, profile: profile)
            let isRecovery = prescription.title.localizedCaseInsensitiveContains("Recovery")
            events.append(
                ScheduleEvent(
                    id: "workout-\(prescription.id)-\(day.timeIntervalSince1970)",
                    date: day,
                    startHour: isRecovery ? 18.0 : 7.5,
                    durationHours: max(Double(prescription.items.reduce(0) { $0 + $1.estimatedMinutes }) / 60.0, 0.75),
                    title: prescription.title,
                    subtitle: prescription.focus,
                    color: isRecovery ? .mint : .blue,
                    isAllDay: false
                )
            )
        }

        events += foodEntries.map { entry in
            ScheduleEvent(
                id: "food-\(entry.id.uuidString)",
                date: entry.date,
                startHour: ScheduleDateHelper.hourValue(for: entry.date),
                durationHours: 0.45,
                title: entry.name,
                subtitle: "\(entry.calories) kcal - \(Int(entry.proteinGrams.rounded()))g protein",
                color: .orange,
                isAllDay: false
            )
        }

        events += weightLogs.map { log in
            ScheduleEvent(
                id: "weight-\(log.id.uuidString)",
                date: log.date,
                startHour: 7.0,
                durationHours: 0.35,
                title: "Weight check",
                subtitle: "\(log.weightPounds.formatted(.number.precision(.fractionLength(1)))) lb",
                color: .cyan,
                isAllDay: false
            )
        }

        events += completions.map { completion in
            ScheduleEvent(
                id: "completion-\(completion.id.uuidString)",
                date: completion.completedAt,
                startHour: ScheduleDateHelper.hourValue(for: completion.completedAt),
                durationHours: 0.38,
                title: completion.itemTitle,
                subtitle: completion.status == .done ? "Marked done" : "Marked missed",
                color: completion.status == .done ? .green : .red,
                isAllDay: false
            )
        }

        let weekStart = days.first ?? .now
        let weekEnd = days.last.flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? .now
        return events
            .filter { $0.date >= weekStart && $0.date < weekEnd }
            .sorted { lhs, rhs in
                if lhs.date != rhs.date { return lhs.date < rhs.date }
                return lhs.startHour < rhs.startHour
            }
    }
}

private enum ScheduleDateHelper {
    static func startOfWeek(for date: Date, calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: startOfDay)
        return calendar.date(byAdding: .day, value: 1 - weekday, to: startOfDay) ?? startOfDay
    }

    static func hourValue(for date: Date, calendar: Calendar = .current) -> Double {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return Double(components.hour ?? 0) + Double(components.minute ?? 0) / 60
    }

    static func hourText(_ hour: Int) -> String {
        let suffix = hour >= 12 ? "pm" : "am"
        let value = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour)
        return "\(value)\(suffix)"
    }

    static func weekdayText(for date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated))
    }

    static func dayNumberText(for date: Date) -> String {
        date.formatted(.dateTime.day())
    }

    static func weekTitle(start: Date, calendar: Calendar = .current) -> String {
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let sameMonth = calendar.component(.month, from: start) == calendar.component(.month, from: end)
        if sameMonth {
            return "\(start.formatted(.dateTime.month(.abbreviated))) \(start.formatted(.dateTime.day()))-\(end.formatted(.dateTime.day()))"
        }
        return "\(start.formatted(.dateTime.month(.abbreviated).day())) - \(end.formatted(.dateTime.month(.abbreviated).day()))"
    }

    static func timeRangeText(for event: ScheduleEvent) -> String {
        let startText = decimalHourText(event.startHour)
        let endText = decimalHourText(event.startHour + event.durationHours)
        return "\(startText) - \(endText)"
    }

    private static func decimalHourText(_ value: Double) -> String {
        let hour = Int(value.rounded(.down))
        let minute = Int(((value - Double(hour)) * 60).rounded())
        let suffix = hour >= 12 ? "PM" : "AM"
        let displayHour = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour)
        return "\(displayHour):\(String(format: "%02d", minute)) \(suffix)"
    }
}
