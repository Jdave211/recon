import SwiftData
import SwiftUI

enum WorkoutDayKind: Equatable {
    case strength
    case conditioning
    case rest

    var title: String {
        switch self {
        case .strength: "Strength workout"
        case .conditioning: "Conditioning"
        case .rest: "Rest day"
        }
    }

    var symbol: String {
        switch self {
        case .strength: "dumbbell.fill"
        case .conditioning: "figure.run"
        case .rest: "moon.fill"
        }
    }
}

struct WorkoutDayPlan {
    var prescription: WorkoutPrescription

    var strengthItems: [WorkoutItem] {
        prescription.items.filter(\.supportsSetLogging)
    }

    var conditioningItems: [WorkoutItem] {
        prescription.items.filter(CalendarActivityKind.isConditioningGoal)
    }

    var stepItem: WorkoutItem? {
        prescription.items.first(where: CalendarActivityKind.isStepGoal)
    }

    var optionalRecoveryItems: [WorkoutItem] {
        prescription.items.filter {
            $0.category.localizedCaseInsensitiveContains("recovery")
        }
    }

    var kind: WorkoutDayKind {
        if !strengthItems.isEmpty { return .strength }
        if !conditioningItems.isEmpty { return .conditioning }
        return .rest
    }

    var primaryItems: [WorkoutItem] {
        switch kind {
        case .strength: strengthItems + conditioningItems.filter { $0.id.hasPrefix("external-") }
        case .conditioning: conditioningItems
        case .rest: []
        }
    }

    var primaryItemIDs: Set<String> {
        Set(primaryItems.map(\.id))
    }

    var displayTitle: String {
        switch kind {
        case .strength:
            prescription.title
        case .conditioning:
            prescription.title.replacingOccurrences(of: " + Recovery", with: "")
        case .rest:
            "Rest day"
        }
    }

    var primaryMinutes: Int {
        switch kind {
        case .strength:
            prescription.plannedSessionMinutes > 0
                ? prescription.plannedSessionMinutes
                : strengthItems.reduce(0) { $0 + $1.estimatedMinutes }
        case .conditioning:
            conditioningItems.reduce(0) { $0 + $1.estimatedMinutes }
        case .rest:
            0
        }
    }

    var calendarKinds: [CalendarActivityKind] {
        switch kind {
        case .strength:
            [.strength]
        case .conditioning:
            conditioningItems.map(CalendarActivityKind.kind(for:)).reduce(into: []) { result, kind in
                if !result.contains(kind) { result.append(kind) }
            }
        case .rest:
            [.recovery]
        }
    }

    func progress(completedItemIDs: Set<String>) -> Double {
        guard !primaryItemIDs.isEmpty else { return 0 }
        return min(Double(primaryItemIDs.intersection(completedItemIDs).count) / Double(primaryItemIDs.count), 1)
    }

    func isComparableHealthWorkout(title: String, durationMinutes: Double) -> Bool {
        guard kind != .rest else { return false }
        let recordedKind = CalendarActivityKind.healthWorkoutKind(title: title)
        let kindMatches: Bool
        switch kind {
        case .strength:
            kindMatches = recordedKind == .strength
        case .conditioning:
            kindMatches = calendarKinds.contains(recordedKind)
                || (calendarKinds.contains(.steps) && recordedKind == .running)
        case .rest:
            kindMatches = false
        }
        let minimumMinutes = max(Double(primaryMinutes) * 0.6, 15)
        return kindMatches && durationMinutes >= minimumMinutes
    }

    func friendlyFocus(goal: GoalType) -> String {
        switch kind {
        case .strength:
            goal == .cut
                ? "Keep your lifts steady and make every rep clean."
                : "Add a rep where you can. Add weight only after the reps feel solid."
        case .conditioning:
            "Keep the pace sustainable and finish with energy left for your next lift."
        case .rest:
            "No workout to log today. Recover for your next gym session."
        }
    }

    var weekLabel: String? {
        guard let first = prescription.focus.components(separatedBy: " · ").first,
              first.hasPrefix("Week ") else { return nil }
        return first.replacingOccurrences(of: "/", with: " of ")
    }

}

private final class SchedulePlanCache {
    private var prescriptions: [Date: WorkoutPrescription] = [:]

    func prescription(for date: Date, make: () -> WorkoutPrescription) -> WorkoutPrescription {
        let day = Calendar.current.startOfDay(for: date)
        if let cached = prescriptions[day] {
            return cached
        }

        let prescription = make()
        prescriptions[day] = prescription
        return prescription
    }

    func removeAll() {
        prescriptions.removeAll(keepingCapacity: true)
    }
}

private final class ScheduleDayInfoCache {
    private var values: [Date: CalendarDayInfo] = [:]

    func value(for date: Date, make: () -> CalendarDayInfo) -> CalendarDayInfo {
        let day = Calendar.current.startOfDay(for: date)
        if let cached = values[day] {
            return cached
        }

        let value = make()
        values[day] = value
        return value
    }

    func removeAll() {
        values.removeAll(keepingCapacity: true)
    }
}

struct ScheduleCalendarView: View {
    @Bindable var profile: UserProfile
    @Query(sort: \FoodEntry.date, order: .forward) private var foodEntries: [FoodEntry]
    @Query(sort: \NutritionDayLog.date, order: .forward) private var nutritionDays: [NutritionDayLog]
    @Query(sort: \WorkoutCompletion.completedAt, order: .forward) private var completions: [WorkoutCompletion]
    @Query(sort: \WeightLog.date, order: .forward) private var weightLogs: [WeightLog]
    @Query(sort: \PlanRevision.effectiveDate, order: .forward) private var revisions: [PlanRevision]
    @Query(sort: \DailyActivitySummary.date, order: .forward) private var activitySummaries: [DailyActivitySummary]
    @Query(sort: \HealthWorkoutRecord.startDate, order: .forward) private var healthWorkouts: [HealthWorkoutRecord]
    @Query(sort: \TrainingPlanAdjustment.effectiveDate) private var trainingAdjustments: [TrainingPlanAdjustment]
    @Query(sort: \WorkoutProgramRecord.effectiveDate, order: .reverse) private var workoutPrograms: [WorkoutProgramRecord]

    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var focusedMonth = ScheduleDateHelper.startOfMonth(for: .now)
    @State private var focusedYear = Calendar.current.component(.year, from: .now)
    @State private var calendarMode = CalendarDisplayMode.launchValue
    @State private var showsDayDetail = ProcessInfo.processInfo.arguments.contains("-reconCalendarDay")
    @State private var selectedEvent: ScheduleEvent?
    @State private var interactionFeedback = 0
    @State private var planCache = SchedulePlanCache()
    @State private var dayInfoCache = ScheduleDayInfoCache()
    @State private var planCacheRevision = 0

    private var monthStarts: [Date] {
        (-6...12).compactMap {
            Calendar.current.date(byAdding: .month, value: $0, to: ScheduleDateHelper.startOfMonth(for: .now))
        }
    }

    private var selectedDayEvents: [ScheduleEvent] {
        ScheduleEventFactory.events(
            for: [selectedDay],
            profile: profile.snapshot,
            foodEntries: foodEntries,
            completions: completions,
            weightLogs: weightLogs,
            healthWorkouts: healthWorkouts,
            activitySummaries: activitySummaries,
            workoutProgram: activeWorkoutProgram
        )
    }

    private var prescription: WorkoutPrescription {
        plannedPrescription(for: selectedDay)
    }

    private var activeWorkoutProgram: GeneratedWorkoutProgram? {
        workoutPrograms.first { $0.profileID == profile.id && $0.isActive }?.program
    }

    private var selectedDayPlan: WorkoutDayPlan {
        WorkoutDayPlan(prescription: prescription)
    }

    private func trainingContext(for day: Date) -> TrainingAdaptationContext {
        WorkoutPlanner.adaptationContext(from: activitySummaries, on: day)
    }

    private var selectedCompletions: [WorkoutCompletion] {
        completions.filter { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
    }

    private var selectedCompletedPrimaryIDs: Set<String> {
        let completedIDs = Set(selectedCompletions.filter { $0.status == .done }.map(\.itemID))
        return selectedDayPlan.primaryItemIDs.intersection(completedIDs)
    }

    private var workoutProgress: Double {
        if selectedDayPlanHasMatchingHealthWorkout { return 1 }
        return selectedDayPlan.progress(completedItemIDs: selectedCompletedPrimaryIDs)
    }

    private var selectedDayPlanHasMatchingHealthWorkout: Bool {
        healthWorkouts.contains {
            Calendar.current.isDate($0.startDate, inSameDayAs: selectedDay)
                && selectedDayPlan.isComparableHealthWorkout(
                    title: $0.title,
                    durationMinutes: $0.durationMinutes
                )
        }
    }

    private var completedItemCount: Int {
        selectedDayPlanHasMatchingHealthWorkout
            ? selectedDayPlan.primaryItems.count
            : selectedCompletedPrimaryIDs.count
    }

    private var selectedActivitySummary: DailyActivitySummary? {
        activitySummaries.last { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
    }

    private var stepTarget: Int {
        let revision = ProgressEngine.activeRevision(on: selectedDay, revisions: revisions)
        if let revision { return revision.dailyStepTarget }
        if prescription.dailyStepTarget > 0 { return prescription.dailyStepTarget }
        return profile.snapshot.goal == .cut ? 8_000 : 7_000
    }

    private var selectedSteps: Int? {
        guard let selectedActivitySummary, selectedActivitySummary.hasStepData else { return nil }
        return selectedActivitySummary.steps
    }

    private var stepProgress: Double {
        guard let selectedSteps, stepTarget > 0 else { return 0 }
        return min(Double(selectedSteps) / Double(stepTarget), 1)
    }

    private var loggedEvents: [ScheduleEvent] {
        selectedDayEvents.filter {
            [.food, .weight, .completion, .healthWorkout].contains($0.kind)
        }
    }

    private var workoutStreak: Int {
        var streak = 0
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var hasReachedPast = false

        for offset in 0..<56 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let info = calendarDayInfo(for: day)
            guard info.dayKind == .strength else { continue }

            if offset == 0, !info.isComplete {
                continue
            }
            hasReachedPast = true
            if info.isComplete {
                streak += 1
            } else {
                break
            }
        }
        return hasReachedPast ? streak : 0
    }

    private var summaryDays: [Date] {
        switch calendarMode {
        case .month:
            ScheduleDateHelper.monthGridDates(for: focusedMonth).compactMap { $0 }
        case .week:
            ScheduleDateHelper.days(
                starting: ScheduleDateHelper.startOfWeekMonday(for: selectedDay),
                count: 7
            )
        case .year:
            days(in: focusedYear)
        }
    }

    private var workoutsDueInSummaryPeriod: Int {
        let today = Calendar.current.startOfDay(for: .now)
        return summaryDays.filter {
            Calendar.current.startOfDay(for: $0) <= today
                && calendarDayInfo(for: $0).dayKind == .strength
        }.count
    }

    private var workoutsCompletedInSummaryPeriod: Int {
        let today = Calendar.current.startOfDay(for: .now)
        return summaryDays.filter {
            let info = calendarDayInfo(for: $0)
            return Calendar.current.startOfDay(for: $0) <= today
                && info.dayKind == .strength
                && info.isComplete
        }.count
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    pageHeader(proxy: proxy)
                    if calendarMode == .year {
                        yearCalendarSummary
                    } else {
                        calendarSummary
                    }
                    calendarContent(proxy: proxy)
                        .id(calendarMode)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .task {
                    if calendarMode == .month {
                        let initialMonth = CalendarSampleData.initialMonth ?? ScheduleDateHelper.startOfMonth(for: .now)
                        focusedMonth = initialMonth
                        try? await Task.sleep(for: .milliseconds(150))
                        proxy.scrollTo(initialMonth, anchor: .top)
                    } else if calendarMode == .year {
                        let currentMonth = ScheduleDateHelper.startOfMonth(for: .now)
                        focusedYear = Calendar.current.component(.year, from: .now)
                        selectedDay = Calendar.current.startOfDay(for: .now)
                        try? await Task.sleep(for: .milliseconds(150))
                        proxy.scrollTo(currentMonth, anchor: .top)
                    }
                }
                .onChange(of: calendarMode) { _, newMode in
                    interactionFeedback += 1
                    if newMode == .month {
                        focusedMonth = ScheduleDateHelper.startOfMonth(for: selectedDay)
                        withAnimation(.snappy) {
                            proxy.scrollTo(focusedMonth, anchor: .top)
                        }
                    } else if newMode == .year {
                        let currentMonth = ScheduleDateHelper.startOfMonth(for: .now)
                        focusedYear = Calendar.current.component(.year, from: .now)
                        selectedDay = Calendar.current.startOfDay(for: .now)
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(100))
                            proxy.scrollTo(currentMonth, anchor: .top)
                        }
                    }
                }
                .onChange(of: profile.snapshot) {
                    planCache.removeAll()
                    dayInfoCache.removeAll()
                    planCacheRevision += 1
                }
                .onChange(of: activityFingerprint) {
                    planCache.removeAll()
                    dayInfoCache.removeAll()
                    planCacheRevision += 1
                }
                .onChange(of: calendarEvidenceFingerprint) {
                    dayInfoCache.removeAll()
                    planCacheRevision += 1
                }
                .onChange(of: trainingAdjustmentFingerprint) {
                    planCache.removeAll()
                    dayInfoCache.removeAll()
                    planCacheRevision += 1
                }
            }
            .reconScreenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.selection, trigger: interactionFeedback)
            .sheet(isPresented: $showsDayDetail) {
                dayDetailSheet
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $selectedEvent) { event in
                ScheduleEventDetail(event: event)
                    .presentationDetents([.height(260)])
            }
        }
    }

    private func pageHeader(proxy: ScrollViewProxy) -> some View {
        HStack {
            Text("Workouts")
                .font(ReconTypography.pageTitle)

            Spacer()

            Button {
                goToToday(proxy: proxy)
            } label: {
                Text("Today")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Go to today")

            Menu {
                ForEach(CalendarDisplayMode.allCases) { mode in
                    Button {
                        calendarMode = mode
                    } label: {
                        if calendarMode == mode {
                            Label(mode.title, systemImage: "checkmark")
                        } else {
                            Text(mode.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(calendarMode.title)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(ReconTheme.accentBright)
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Workout schedule view, \(calendarMode.title)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
    }

    private var calendarSummary: some View {
        let today = Calendar.current.startOfDay(for: .now)
        let dueStrengthDays = summaryDays.compactMap { day -> CalendarDayInfo? in
            guard Calendar.current.startOfDay(for: day) <= today else { return nil }
            let info = calendarDayInfo(for: day)
            return info.dayKind == .strength ? info : nil
        }
        let completedCount = dueStrengthDays.filter(\.isComplete).count

        return HStack(spacing: 0) {
            Label("\(workoutStreak)-workout streak", systemImage: "flame.fill")
                .foregroundStyle(workoutStreak > 0 ? ReconTheme.accentBright : .secondary)
                .frame(maxWidth: .infinity)

            Rectangle()
                .fill(ReconTheme.stroke)
                .frame(width: 1, height: 22)

            Label(
                "\(completedCount) of \(dueStrengthDays.count) lifts",
                systemImage: "dumbbell.fill"
            )
                .foregroundStyle(completedCount > 0 ? ReconTheme.accentBright : .secondary)
                .frame(maxWidth: .infinity)
        }
        .font(.caption.weight(.bold))
        .padding(.vertical, 12)
    }

    private var yearCalendarSummary: some View {
        HStack(spacing: 0) {
            Label("\(workoutStreak)-workout streak", systemImage: "flame.fill")
                .foregroundStyle(workoutStreak > 0 ? ReconTheme.accentBright : .secondary)
                .frame(maxWidth: .infinity)

            Rectangle()
                .fill(ReconTheme.stroke)
                .frame(width: 1, height: 22)

            Label("\(trackedDaysInFocusedYear.count) active days", systemImage: "circle.grid.3x3.fill")
                .foregroundStyle(trackedDaysInFocusedYear.isEmpty ? .secondary : ReconTheme.accentBright)
                .frame(maxWidth: .infinity)
        }
        .font(.caption.weight(.bold))
        .padding(.vertical, 12)
    }

    private var trackedDaysInFocusedYear: Set<Date> {
        let calendar = Calendar.current
        var tracked: Set<Date> = []

        for completion in completions where completion.status == .done {
            tracked.insert(calendar.startOfDay(for: completion.date))
        }
        for summary in activitySummaries
            where (summary.hasStepData && summary.steps > 0)
                || (summary.hasCardioData && summary.cardioMinutes > 0) {
            tracked.insert(calendar.startOfDay(for: summary.date))
        }
        for workout in healthWorkouts {
            tracked.insert(calendar.startOfDay(for: workout.startDate))
        }
        for entry in foodEntries {
            tracked.insert(calendar.startOfDay(for: entry.date))
        }
        for log in nutritionDays where log.status == .finished {
            tracked.insert(calendar.startOfDay(for: log.date))
        }

        return tracked.filter {
            calendar.component(.year, from: $0) == focusedYear
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(ScheduleDateHelper.weekdaySymbolsMondayFirst, id: \.self) { day in
                Text(day)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func calendarContent(proxy: ScrollViewProxy) -> some View {
        switch calendarMode {
        case .month:
            VStack(spacing: 0) {
                weekdayHeader
                Divider().overlay(ReconTheme.stroke)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        ForEach(monthStarts, id: \.self) { month in
                            CalendarMonthSection(
                                monthStart: month,
                                selectedDay: selectedDay,
                                dayInfo: calendarDayInfo,
                                onSelect: selectDay
                            )
                            .id(month)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 20)
                    .padding(.bottom, 104)
                }
                .scrollIndicators(.hidden)
            }
        case .week:
            weekView
        case .year:
            yearView
        }
    }

    private var weekView: some View {
        let days = ScheduleDateHelper.days(starting: ScheduleDateHelper.startOfWeekMonday(for: selectedDay), count: 7)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button {
                        moveWeek(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Previous week")

                    Spacer()

                    Text(ScheduleDateHelper.weekTitle(start: days.first ?? selectedDay))
                        .font(.system(size: 20, weight: .bold))

                    Spacer()

                    Button {
                        moveWeek(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next week")
                }

                weekdayHeader
                    .padding(.horizontal, -16)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 8) {
                    ForEach(days, id: \.self) { day in
                        CalendarMonthDayCell(
                            date: day,
                            info: calendarDayInfo(for: day),
                            isSelected: Calendar.current.isDate(day, inSameDayAs: selectedDay),
                            onSelect: { selectWeekDay(day) }
                        )
                    }
                }

                Divider()
                    .overlay(ReconTheme.stroke)

                weekSelectedDaySummary
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 104)
        }
        .scrollIndicators(.hidden)
    }

    private var yearView: some View {
        let trackedDays = trackedDaysInFocusedYear
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Button {
                        moveYear(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Previous year")

                    Spacer()

                    Text(String(focusedYear))
                        .font(.system(size: 22, weight: .bold))

                    Spacer()

                    Button {
                        moveYear(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next year")
                }

                CalendarYearHeatmap(
                    year: focusedYear,
                    selectedDay: selectedDay,
                    dayInfo: { yearHeatmapDayInfo(for: $0, trackedDays: trackedDays) },
                    onSelect: selectYearDay
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 104)
        }
        .scrollIndicators(.hidden)
    }

    private func yearHeatmapDayInfo(for day: Date, trackedDays: Set<Date>) -> CalendarDayInfo {
        let normalizedDay = Calendar.current.startOfDay(for: day)
        guard trackedDays.contains(normalizedDay) else {
            return CalendarDayInfo(
                label: "No activity",
                dayKind: .rest,
                isTrainingDay: false,
                isComplete: false,
                hasLog: false,
                stepGoalMet: false,
                executionLevel: .none,
                activityKinds: []
            )
        }
        return calendarDayInfo(for: normalizedDay)
    }

    private var weekSelectedDaySummary: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(selectedDay, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(selectedDayPlan.displayTitle)
                        .font(.system(size: 24, weight: .bold))
                }
                Spacer(minLength: 12)
                Label(dayStatusTitle, systemImage: dayStatusIcon)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(dayStatusColor)
            }

            Text(selectedDayPlan.friendlyFocus(goal: profile.snapshot.goal))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 20) {
                if selectedDayPlan.kind != .rest {
                    Label(primaryPlanSummary, systemImage: selectedDayPlan.kind.symbol)
                } else {
                    Label(nextStrengthDayText, systemImage: "calendar.badge.clock")
                }
                if stepTarget > 0 {
                    Label(stepSummaryText, systemImage: "figure.walk")
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            Button {
                showsDayDetail = true
            } label: {
                Text("View day details")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 2)
    }

    private var dayDetailSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Spacer()
                    Button {
                        showsDayDetail = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close day details")
                }

                selectedDayHeader
                workoutPlanSection
                dailyStepsSection
                optionalRecoverySection
                if selectedDayPlan.kind != .rest {
                    calendarLoggingNote
                }
                if !loggedEvents.isEmpty {
                    loggedSection
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .reconScreenBackground()
        .scrollIndicators(.hidden)
    }

    private var selectedDayHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(selectedDay, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.system(size: 28, weight: .bold))
                Spacer(minLength: 12)
                Label(dayStatusTitle, systemImage: dayStatusIcon)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(dayStatusColor)
            }

            if let weekLabel = selectedDayPlan.weekLabel {
                Text(weekLabel.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(ReconTheme.accentBright)
            }

            Text(selectedDayPlan.displayTitle)
                .font(.title3.weight(.bold))
            Text(selectedDayPlan.friendlyFocus(goal: profile.snapshot.goal))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var workoutPlanSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if selectedDayPlan.kind == .rest {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "moon.fill")
                        .font(.title3)
                        .foregroundStyle(ReconTheme.accentBright)
                        .frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recovery is already in the plan")
                            .font(.headline)
                        Text(nextStrengthDayText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text(selectedDayPlan.kind == .strength ? "Exercises" : "Activity")
                        .font(.headline)
                    Spacer()
                    Text("\(Int((workoutProgress * 100).rounded()))%")
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .foregroundStyle(workoutProgress > 0 ? ReconTheme.accentBright : .secondary)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(ReconTheme.stroke)
                        Capsule()
                            .fill(ReconTheme.accentBright)
                            .frame(width: proxy.size.width * workoutProgress)
                    }
                }
                .frame(height: 7)

                VStack(spacing: 0) {
                    ForEach(Array(selectedDayPlan.primaryItems.enumerated()), id: \.element.id) { index, item in
                        workoutItemRow(item, number: index + 1)
                        if index < selectedDayPlan.primaryItems.count - 1 {
                            Divider().overlay(ReconTheme.stroke)
                        }
                    }
                }
            }
        }
    }

    private var dailyStepsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Daily movement", systemImage: "figure.walk")
                    .font(.headline)
                Spacer()
                Text(stepSummaryText)
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(selectedSteps == nil ? .secondary : ReconTheme.warmWhite)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(ReconTheme.stroke)
                    Capsule()
                        .fill(stepProgress >= 1 ? Color.green : ReconTheme.accentBright)
                        .frame(width: proxy.size.width * stepProgress)
                }
            }
            .frame(height: 6)

            Text(selectedSteps == nil
                ? "Steps update from Apple Health when data is available."
                : "Daily movement supports the plan but does not change workout completion.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var optionalRecoverySection: some View {
        if !selectedDayPlan.optionalRecoveryItems.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Optional recovery")
                    .font(.headline)
                ForEach(selectedDayPlan.optionalRecoveryItems) { item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "figure.cooldown")
                            .foregroundStyle(.secondary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                            Text(item.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Optional recovery is never required for workout completion.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func workoutItemRow(_ item: WorkoutItem, number: Int) -> some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(ReconTheme.accentBright)
                .frame(width: 22, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                Text(item.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)
            workoutItemStatusIcon(for: item)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func workoutItemStatusIcon(for item: WorkoutItem) -> some View {
        switch completionStatus(for: item) {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(ReconTheme.accentBright)
                .accessibilityLabel("Logged")
        case .missed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Missed")
        case nil:
            Circle()
                .stroke(ReconTheme.stroke, lineWidth: 2)
                .frame(width: 18, height: 18)
                .accessibilityLabel("Not logged")
        }
    }

    private var calendarLoggingNote: some View {
        Label("Start, resume, and log workouts from Home.", systemImage: "house.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
    }

    private var loggedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Day log")
                    .font(.headline)
                Spacer()
                Text("\(loggedEvents.count)")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(loggedEvents.enumerated()), id: \.element.id) { index, event in
                Button {
                    open(event)
                } label: {
                    CalendarActivityRow(event: event)
                }
                .buttonStyle(.plain)

                if index < loggedEvents.count - 1 {
                    Divider()
                }
            }
        }
    }

    private var dayStatusTitle: String {
        if selectedDayPlan.kind == .rest { return "Rest day" }
        if workoutProgress >= 1 { return "Complete" }
        if completedItemCount > 0 { return "In progress" }
        if Calendar.current.startOfDay(for: selectedDay) > Calendar.current.startOfDay(for: .now) { return "Scheduled" }
        if Calendar.current.isDateInToday(selectedDay) { return "Today" }
        return "Not logged"
    }

    private var dayStatusIcon: String {
        if selectedDayPlan.kind == .rest { return "moon.fill" }
        if workoutProgress >= 1 { return "checkmark.circle.fill" }
        if completedItemCount > 0 { return "circle.lefthalf.filled" }
        if Calendar.current.isDateInToday(selectedDay) { return "calendar.circle.fill" }
        return "calendar"
    }

    private var dayStatusColor: Color {
        if selectedDayPlan.kind == .rest { return .secondary }
        return workoutProgress > 0 || Calendar.current.isDateInToday(selectedDay) ? ReconTheme.accentBright : .secondary
    }

    private var primaryPlanSummary: String {
        switch selectedDayPlan.kind {
        case .strength:
            "\(selectedDayPlan.primaryItems.count) exercises · \(selectedDayPlan.primaryMinutes) min"
        case .conditioning:
            "\(selectedDayPlan.primaryMinutes) min"
        case .rest:
            "Rest day"
        }
    }

    private var stepSummaryText: String {
        if let selectedSteps {
            return "\(selectedSteps.formatted()) / \(stepTarget.formatted())"
        }
        return "\(stepTarget.formatted()) target"
    }

    private var nextStrengthDayText: String {
        let calendar = Calendar.current
        for offset in 1...14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: selectedDay) else { continue }
            let plan = WorkoutPlanner.prescription(
                for: day,
                profile: profile.snapshot,
                context: trainingContext(for: day),
                program: activeWorkoutProgram
            )
            let dayPlan = WorkoutDayPlan(prescription: plan)
            if dayPlan.kind == .strength {
                return "Next lift: \(day.formatted(.dateTime.weekday(.wide))) · \(dayPlan.displayTitle)"
            }
        }
        return "Your next lift will appear here when it is scheduled."
    }

    private func completionStatus(for item: WorkoutItem) -> WorkoutCompletionStatus? {
        selectedCompletions.first { $0.itemID == item.id }?.status
    }

    private func moveWeek(by amount: Int) {
        guard let day = Calendar.current.date(byAdding: .day, value: amount * 7, to: selectedDay) else { return }
        selectedDay = Calendar.current.startOfDay(for: day)
        focusedMonth = ScheduleDateHelper.startOfMonth(for: day)
        interactionFeedback += 1
    }

    private func moveYear(by amount: Int) {
        focusedYear += amount
        interactionFeedback += 1
    }

    private func days(in year: Int) -> [Date] {
        let calendar = Calendar.current
        guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = calendar.date(byAdding: .year, value: 1, to: start) else { return [] }
        let count = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        return ScheduleDateHelper.days(starting: start, count: count)
    }

    private func goToToday(proxy: ScrollViewProxy) {
        let month = ScheduleDateHelper.startOfMonth(for: .now)
        focusedMonth = month
        focusedYear = Calendar.current.component(.year, from: .now)
        selectedDay = Calendar.current.startOfDay(for: .now)
        interactionFeedback += 1
        if calendarMode == .month {
            withAnimation(.snappy) {
                proxy.scrollTo(month, anchor: .top)
            }
        } else if calendarMode == .year {
            withAnimation(.snappy) {
                proxy.scrollTo(month, anchor: .top)
            }
        }
    }

    private func selectDay(_ day: Date) {
        selectedDay = day
        focusedMonth = ScheduleDateHelper.startOfMonth(for: day)
        focusedYear = Calendar.current.component(.year, from: day)
        showsDayDetail = true
        interactionFeedback += 1
    }

    private func selectYearDay(_ day: Date) {
        selectedDay = day
        focusedMonth = ScheduleDateHelper.startOfMonth(for: day)
        focusedYear = Calendar.current.component(.year, from: day)
        calendarMode = .month
        interactionFeedback += 1
    }

    private func selectWeekDay(_ day: Date) {
        selectedDay = day
        focusedMonth = ScheduleDateHelper.startOfMonth(for: day)
        focusedYear = Calendar.current.component(.year, from: day)
        interactionFeedback += 1
    }

    private func open(_ event: ScheduleEvent) {
        selectedEvent = event
    }

    private func calendarDayInfo(for day: Date) -> CalendarDayInfo {
        dayInfoCache.value(for: day) {
            makeCalendarDayInfo(for: day)
        }
    }

    private func makeCalendarDayInfo(for day: Date) -> CalendarDayInfo {
        if let sample = CalendarSampleData.info(for: day) {
            return sample
        }

        let plan = plannedPrescription(for: day)
        let dayPlan = WorkoutDayPlan(prescription: plan)
        let isTrainingDay = dayPlan.kind == .strength
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)
        let today = calendar.startOfDay(for: .now)

        if dayStart > today {
            return CalendarDayInfo(
                label: calendarLabel(for: dayPlan),
                dayKind: dayPlan.kind,
                isTrainingDay: isTrainingDay,
                isComplete: false,
                hasLog: false,
                stepGoalMet: false,
                executionLevel: .none,
                activityKinds: dayPlan.calendarKinds
            )
        }

        let dayCompletions = completions.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
        let dayActivity = activitySummaries.last { Calendar.current.isDate($0.date, inSameDayAs: day) }
        let dayHealthWorkouts = healthWorkouts.filter { Calendar.current.isDate($0.startDate, inSameDayAs: day) }
        let dayFoodEntries = foodEntries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
        let dayNutritionLog = nutritionDays.last { Calendar.current.isDate($0.date, inSameDayAs: day) }
        let foodWasFinished = dayNutritionLog?.status == .finished
        let hasFoodEvidence = !dayFoodEntries.isEmpty || foodWasFinished
        let hasRawActivityEvidence = (dayActivity?.hasStepData == true && (dayActivity?.steps ?? 0) > 0)
            || (dayActivity?.hasCardioData == true && (dayActivity?.cardioMinutes ?? 0) > 0)
            || !dayHealthWorkouts.isEmpty
        let hasDoneCompletion = dayCompletions.contains { $0.status == .done }

        if !hasDoneCompletion, !hasRawActivityEvidence, !hasFoodEvidence {
            let visibleKinds: [CalendarActivityKind]
            if dayPlan.kind == .rest {
                visibleKinds = [.recovery]
            } else if dayStart == today {
                visibleKinds = dayPlan.calendarKinds
            } else {
                visibleKinds = []
            }
            return CalendarDayInfo(
                label: calendarLabel(for: dayPlan),
                dayKind: dayPlan.kind,
                isTrainingDay: isTrainingDay,
                isComplete: false,
                hasLog: false,
                stepGoalMet: false,
                executionLevel: .none,
                activityKinds: visibleKinds
            )
        }

        var completedIDs = Set(dayCompletions.filter { $0.status == .done }.map(\.itemID))
        let requiredIDs = dayPlan.primaryItemIDs
        let activeRevision = ProgressEngine.activeRevision(on: day, revisions: revisions)
        let stepTarget = activeRevision?.dailyStepTarget ?? (profile.snapshot.goal == .cut ? 8_000 : 7_000)
        let stepGoalMet = dayActivity?.hasStepData == true && (dayActivity?.steps ?? 0) >= stepTarget

        let cardioItems = dayPlan.conditioningItems
        let cardioTarget = Double(cardioItems.reduce(0) { $0 + $1.estimatedMinutes })
        let recordedCardioMinutes = dayActivity?.hasCardioData == true ? dayActivity?.cardioMinutes ?? 0 : 0
        if cardioTarget > 0, recordedCardioMinutes >= cardioTarget * 0.8 {
            completedIDs.formUnion(cardioItems.map(\.id))
        }

        let hasMatchingHealthWorkout = dayHealthWorkouts.contains {
            dayPlan.isComparableHealthWorkout(title: $0.title, durationMinutes: $0.durationMinutes)
        }
        if hasMatchingHealthWorkout {
            completedIDs.formUnion(requiredIDs)
        }

        let isElapsed = dayStart <= today
        let strengthProgress = dayPlan.progress(completedItemIDs: completedIDs)
        let hasExternalStrength = dayHealthWorkouts.contains {
            CalendarActivityKind.healthWorkoutKind(title: $0.title) == .strength
        }
        let gymScore: Double? = isElapsed && (isTrainingDay || hasExternalStrength)
            ? (hasExternalStrength ? 1 : strengthProgress)
            : nil

        let stepScore = dayActivity?.hasStepData == true
            ? min(Double(dayActivity?.steps ?? 0) / Double(max(stepTarget, 1)), 1)
            : 0
        let conditioningCompletion = cardioItems.isEmpty
            ? 0
            : Double(cardioItems.filter { completedIDs.contains($0.id) }.count) / Double(cardioItems.count)
        let recordedConditioningScore = cardioTarget > 0
            ? min(recordedCardioMinutes / cardioTarget, 1)
            : min(recordedCardioMinutes / 30, 1)
        let externalActivityScore = dayHealthWorkouts
            .filter { CalendarActivityKind.healthWorkoutKind(title: $0.title) != .strength }
            .map { min($0.durationMinutes / 30, 1) }
            .max() ?? 0
        let conditioningScore = max(conditioningCompletion, recordedConditioningScore, externalActivityScore)
        let activityScore = isElapsed
            ? (cardioTarget > 0 ? stepScore * 0.75 + conditioningScore * 0.25 : max(stepScore, conditioningScore))
            : 0

        let macroTarget = ProgressEngine.targetMacros(on: day, profile: profile.snapshot, revisions: revisions)
        let foodTotals = NutritionCalculator.totals(for: dayFoodEntries)
        let foodScore = isElapsed
            ? CalendarObjectiveScoring.foodScore(
                calories: foodTotals.calories,
                proteinGrams: foodTotals.proteinGrams,
                target: macroTarget,
                isFinished: foodWasFinished,
                calorieFloor: PlanningPolicy.current.calorieFloor(for: profile.snapshot.sex),
                hasEntries: !dayFoodEntries.isEmpty
            )
            : 0

        let hasActivityEvidence = (dayActivity?.hasStepData == true && (dayActivity?.steps ?? 0) > 0)
            || (dayActivity?.hasCardioData == true && recordedCardioMinutes > 0)
            || !dayHealthWorkouts.filter { CalendarActivityKind.healthWorkoutKind(title: $0.title) != .strength }.isEmpty
            || conditioningCompletion > 0
        let hasGymEvidence = (gymScore ?? 0) > 0
        let hasTrackedEvidence = hasGymEvidence || hasActivityEvidence || hasFoodEvidence
        let dailyExecution = isElapsed
            ? CalendarObjectiveScoring.combined(gym: gymScore, activity: activityScore, food: foodScore)
            : 0

        let isComplete = dayPlan.kind != .rest
            && ((!requiredIDs.isEmpty && requiredIDs.isSubset(of: completedIDs)) || hasMatchingHealthWorkout)
        let activityKind = trackedActivityKind(
            plan: dayPlan,
            summary: dayActivity,
            healthWorkouts: dayHealthWorkouts,
            conditioningCompletion: conditioningCompletion
        )
        let visibleKinds = calendarKinds(
            for: dayStart,
            today: today,
            plan: dayPlan,
            hasGymEvidence: hasGymEvidence,
            activityKind: activityKind
        )

        return CalendarDayInfo(
            label: calendarLabel(for: dayPlan),
            dayKind: dayPlan.kind,
            isTrainingDay: isTrainingDay,
            isComplete: isComplete,
            hasLog: hasTrackedEvidence,
            stepGoalMet: stepGoalMet,
            executionLevel: CalendarExecutionLevel(
                progress: dailyExecution,
                hasActivity: hasTrackedEvidence
            ),
            activityKinds: Array(visibleKinds.prefix(3))
        )
    }

    private func trackedActivityKind(
        plan: WorkoutDayPlan,
        summary: DailyActivitySummary?,
        healthWorkouts: [HealthWorkoutRecord],
        conditioningCompletion: Double
    ) -> CalendarActivityKind? {
        if let specificKind = healthWorkouts
            .map({ CalendarActivityKind.healthWorkoutKind(title: $0.title) })
            .first(where: { ![.strength, .recovery].contains($0) }) {
            return specificKind
        }
        if (summary?.hasCardioData == true && (summary?.cardioMinutes ?? 0) > 0) || conditioningCompletion > 0 {
            return plan.conditioningItems.first.map(CalendarActivityKind.kind(for:)) ?? .running
        }
        if summary?.hasStepData == true, (summary?.steps ?? 0) > 0 {
            return .steps
        }
        return nil
    }

    private func calendarKinds(
        for day: Date,
        today: Date,
        plan: WorkoutDayPlan,
        hasGymEvidence: Bool,
        activityKind: CalendarActivityKind?
    ) -> [CalendarActivityKind] {
        if day > today {
            return plan.calendarKinds
        }

        var kinds: [CalendarActivityKind] = []
        if plan.kind == .rest {
            kinds.append(.recovery)
        }
        if hasGymEvidence {
            kinds.append(.strength)
        }
        if let activityKind {
            kinds.append(activityKind)
        }
        if day == today {
            for plannedKind in plan.calendarKinds where !kinds.contains(plannedKind) {
                kinds.insert(plannedKind, at: 0)
            }
        }
        return kinds
    }

    private func plannedPrescription(for day: Date) -> WorkoutPrescription {
        planCache.prescription(for: day) {
            WorkoutPlanner.prescription(
                for: day,
                profile: TrainingAdaptationEngine.effectiveProfile(
                    base: profile.snapshot,
                    adjustments: trainingAdjustments,
                    on: day
                ),
                context: trainingContext(for: day),
                program: activeWorkoutProgram
            )
        }
    }

    private var trainingAdjustmentFingerprint: [String] {
        trainingAdjustments.map {
            "\($0.signature)|\($0.decisionRaw)|\($0.effectiveDate.timeIntervalSinceReferenceDate)"
        }
    }

    private var activityFingerprint: [String] {
        activitySummaries.map {
            "\($0.id.uuidString)|\($0.date.timeIntervalSinceReferenceDate)|\($0.steps)|\($0.cardioMinutes)|\($0.hasStepData)|\($0.hasCardioData)"
        }
    }

    private var calendarEvidenceFingerprint: Int {
        var hasher = Hasher()
        foodEntries.forEach {
            hasher.combine($0.id)
            hasher.combine($0.date)
            hasher.combine($0.calories)
            hasher.combine($0.proteinGrams)
        }
        nutritionDays.forEach {
            hasher.combine($0.id)
            hasher.combine($0.date)
            hasher.combine($0.statusRaw)
        }
        completions.forEach {
            hasher.combine($0.id)
            hasher.combine($0.date)
            hasher.combine($0.itemID)
            hasher.combine($0.statusRaw)
        }
        healthWorkouts.forEach {
            hasher.combine($0.id)
            hasher.combine($0.startDate)
            hasher.combine($0.title)
            hasher.combine($0.durationMinutes)
        }
        revisions.forEach {
            hasher.combine($0.id)
            hasher.combine($0.effectiveDate)
            hasher.combine($0.trainingCalories)
            hasher.combine($0.trainingProteinGrams)
            hasher.combine($0.restCalories)
            hasher.combine($0.restProteinGrams)
            hasher.combine($0.dailyStepTarget)
        }
        return hasher.finalize()
    }

    private func calendarLabel(for dayPlan: WorkoutDayPlan) -> String {
        switch dayPlan.kind {
        case .strength:
            ScheduleDateHelper.shortPlanLabel(dayPlan.displayTitle, isTrainingDay: true)
        case .conditioning:
            dayPlan.displayTitle
        case .rest:
            "Rest"
        }
    }
}

private enum CalendarDisplayMode: String, CaseIterable, Identifiable {
    case month
    case week
    case year

    var id: String { rawValue }

    var title: String {
        switch self {
        case .month: "Month"
        case .week: "Week"
        case .year: "Year"
        }
    }

    static var launchValue: CalendarDisplayMode {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-reconCalendarMode"),
              arguments.indices.contains(index + 1),
              let mode = CalendarDisplayMode(rawValue: arguments[index + 1]) else {
            return .month
        }
        return mode
    }
}

private struct CalendarDayInfo {
    var label: String
    var dayKind: WorkoutDayKind
    var isTrainingDay: Bool
    var isComplete: Bool
    var hasLog: Bool
    var stepGoalMet: Bool
    var executionLevel: CalendarExecutionLevel
    var activityKinds: [CalendarActivityKind]
}

enum CalendarExecutionLevel: Int, Equatable {
    case rest
    case none
    case started
    case building
    case halfway
    case strong
    case nearlyThere
    case complete

    init(progress: Double, hasActivity: Bool, isRest: Bool = false) {
        if isRest {
            self = .rest
            return
        }
        switch progress {
        case 1...: self = .complete
        case 0.84...: self = .nearlyThere
        case 0.66...: self = .strong
        case 0.46...: self = .halfway
        case 0.26...: self = .building
        case 0.01...: self = .started
        default: self = hasActivity ? .started : .none
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .rest: "rest day"
        case .none: "not started"
        case .started: "started"
        case .building: "building momentum"
        case .halfway: "halfway complete"
        case .strong: "mostly complete"
        case .nearlyThere: "nearly complete"
        case .complete: "goal complete"
        }
    }
}

enum CalendarObjectiveScoring {
    static func combined(gym: Double?, activity: Double, food: Double) -> Double {
        var scores = [clamp(activity), clamp(food)]
        if let gym {
            scores.append(clamp(gym))
        }
        return scores.reduce(0, +) / Double(scores.count)
    }

    static func foodScore(
        calories: Int,
        proteinGrams: Double,
        target: MacroTarget,
        isFinished: Bool,
        calorieFloor: Int,
        hasEntries: Bool
    ) -> Double {
        guard hasEntries || isFinished else { return 0 }
        guard isFinished else { return 0.25 }
        guard calories >= calorieFloor else { return 0 }

        let calorieDifference = abs(Double(calories - target.calories)) / Double(max(target.calories, 1))
        let calorieScore: Double
        if calorieDifference <= 0.10 {
            calorieScore = 1
        } else if calorieDifference >= 0.25 {
            calorieScore = 0
        } else {
            calorieScore = 1 - ((calorieDifference - 0.10) / 0.15)
        }
        let proteinScore = min(proteinGrams / (Double(max(target.proteinGrams, 1)) * 0.90), 1)
        return clamp(calorieScore * 0.65 + proteinScore * 0.35)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

private enum CalendarExecutionPalette {
    static func fill(for level: CalendarExecutionLevel) -> Color {
        switch level {
        case .rest, .none:
            Color(red: 0.075, green: 0.075, blue: 0.085)
        case .started:
            Color(red: 0.16, green: 0.025, blue: 0.04)
        case .building:
            Color(red: 0.31, green: 0.045, blue: 0.07)
        case .halfway:
            Color(red: 0.47, green: 0.065, blue: 0.10)
        case .strong:
            Color(red: 0.63, green: 0.085, blue: 0.13)
        case .nearlyThere:
            Color(red: 0.79, green: 0.12, blue: 0.17)
        case .complete:
            Color(red: 0.94, green: 0.19, blue: 0.24)
        }
    }
}

enum CalendarActivityKind: String, Hashable {
    case strength
    case steps
    case running
    case swimming
    case cycling
    case sport
    case recovery
    case nutrition

    var title: String {
        switch self {
        case .strength: "Strength"
        case .steps: "Steps"
        case .running: "Cardio"
        case .swimming: "Swimming"
        case .cycling: "Cycling"
        case .sport: "Sport"
        case .recovery: "Recovery"
        case .nutrition: "Food"
        }
    }

    var symbol: String {
        switch self {
        case .strength: "dumbbell.fill"
        case .steps: "figure.walk"
        case .running: "figure.run"
        case .swimming: "figure.pool.swim"
        case .cycling: "bicycle"
        case .sport: "sportscourt.fill"
        case .recovery: "moon.fill"
        case .nutrition: "fork.knife"
        }
    }

    static func plannedKinds(for plan: WorkoutPrescription) -> [CalendarActivityKind] {
        WorkoutDayPlan(prescription: plan).calendarKinds
    }

    static func isStepGoal(_ item: WorkoutItem) -> Bool {
        item.id.localizedCaseInsensitiveContains("step")
            || item.title.localizedCaseInsensitiveContains("step")
    }

    static func isConditioningGoal(_ item: WorkoutItem) -> Bool {
        item.category.localizedCaseInsensitiveContains("cardio")
            || item.id.localizedCaseInsensitiveContains("cardio")
            || item.id.localizedCaseInsensitiveContains("zone2")
            || item.id.localizedCaseInsensitiveContains("conditioning")
    }

    static func isCardioGoal(_ item: WorkoutItem) -> Bool {
        isConditioningGoal(item)
    }

    static func kind(for item: WorkoutItem) -> CalendarActivityKind {
        let value = "\(item.id) \(item.title)".lowercased()
        if value.contains("swim") { return .swimming }
        if value.contains("cycl") || value.contains("bike") || value.contains("ride") { return .cycling }
        if value.contains("walk") || value.contains("hik") { return .steps }
        if value.contains("sport") { return .sport }
        return .running
    }

    static func healthWorkoutKind(title: String) -> CalendarActivityKind {
        let value = title.lowercased()
        if value.contains("strength") || value.contains("core") || value.contains("cross training") {
            return .strength
        }
        if value.contains("swim") || value.contains("water") || value.contains("rowing") {
            return .swimming
        }
        if value.contains("cycl") || value.contains("bike") {
            return .cycling
        }
        if value.contains("walk") || value.contains("hik") {
            return .steps
        }
        if value.contains("run") || value.contains("hiit") || value.contains("elliptical") || value.contains("stair") {
            return .running
        }
        if value.contains("yoga") || value.contains("pilates") || value.contains("flexibility") || value.contains("cooldown") {
            return .recovery
        }
        return .sport
    }
}

enum CalendarActivityVisibility {
    static func displayedKinds(
        _ kinds: [CalendarActivityKind],
        on date: Date,
        isComplete: Bool,
        today: Date = .now,
        calendar: Calendar = .current
    ) -> [CalendarActivityKind] {
        if kinds.contains(.recovery) {
            return [.recovery]
        }
        let day = calendar.startOfDay(for: date)
        let currentDay = calendar.startOfDay(for: today)
        guard day >= currentDay || isComplete else { return [] }
        return kinds
    }
}

private enum CalendarSampleData {
    static var isEnabled: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-reconCalendarSamples")
        #else
        false
        #endif
    }

    static var initialMonth: Date? {
        guard isEnabled,
              let date = Calendar.current.date(byAdding: .month, value: -1, to: .now) else { return nil }
        return ScheduleDateHelper.startOfMonth(for: date)
    }

    static func info(for date: Date, calendar: Calendar = .current) -> CalendarDayInfo? {
        guard isEnabled else { return nil }
        let samples: [(daysAgo: Int, kinds: [CalendarActivityKind], progress: Double)] = [
            (2, [.swimming], 1.00),
            (5, [.strength], 0.88),
            (8, [.cycling], 0.72),
            (11, [.sport], 0.55),
            (14, [.steps], 0.38),
            (18, [.strength, .running], 1.00),
            (22, [.running], 0.68),
            (26, [.strength], 0.18)
        ]
        guard let match = samples.first(where: { sample in
            guard let sampleDate = calendar.date(byAdding: .day, value: -sample.daysAgo, to: .now) else { return false }
            return calendar.isDate(date, inSameDayAs: sampleDate)
        }) else { return nil }

        let isComplete = match.progress >= 1
        return CalendarDayInfo(
            label: match.kinds.map(\.title).joined(separator: " + "),
            dayKind: match.kinds.contains(.strength) ? .strength : .conditioning,
            isTrainingDay: match.kinds.contains(.strength),
            isComplete: isComplete,
            hasLog: true,
            stepGoalMet: match.kinds.contains(.steps),
            executionLevel: CalendarExecutionLevel(progress: match.progress, hasActivity: true),
            activityKinds: isComplete ? match.kinds : []
        )
    }
}

private struct CalendarYearHeatmap: View {
    var year: Int
    var selectedDay: Date
    var dayInfo: (Date) -> CalendarDayInfo
    var onSelect: (Date) -> Void

    private var monthStarts: [Date] {
        (1...12).compactMap {
            Calendar.current.date(from: DateComponents(year: year, month: $0, day: 1))
        }
    }

    private let monthColumns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 2)

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            LazyVGrid(columns: monthColumns, alignment: .leading, spacing: 22) {
                ForEach(monthStarts, id: \.self) { monthStart in
                    CalendarYearMonthHeatmap(
                        monthStart: monthStart,
                        selectedDay: selectedDay,
                        dayInfo: dayInfo,
                        onSelect: onSelect
                    )
                    .id(monthStart)
                }
            }

            HStack(spacing: 5) {
                Text("Less")
                ForEach(CalendarYearHeatmapDay.legendLevels, id: \.rawValue) { level in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(CalendarYearHeatmapDay.fill(for: level))
                        .frame(width: 8, height: 8)
                }
                Text("More")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(year) workout activity calendar")
    }
}

private struct CalendarYearMonthHeatmap: View {
    var monthStart: Date
    var selectedDay: Date
    var dayInfo: (Date) -> CalendarDayInfo
    var onSelect: (Date) -> Void

    private let daySize: CGFloat = 14
    private let columns = Array(repeating: GridItem(.fixed(14), spacing: 4), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text(monthStart.formatted(.dateTime.month(.wide)))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ReconTheme.warmWhite)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)

                Rectangle()
                    .fill(ReconTheme.stroke)
                    .frame(height: 1)
            }

            LazyVGrid(columns: columns, alignment: .center, spacing: 4) {
                ForEach(Array(ScheduleDateHelper.monthGridDates(for: monthStart).enumerated()), id: \.offset) { _, day in
                    if let day {
                        CalendarYearHeatmapDay(
                            date: day,
                            info: dayInfo(day),
                            isSelected: Calendar.current.isDate(day, inSameDayAs: selectedDay),
                            size: daySize,
                            onSelect: { onSelect(day) }
                        )
                        .frame(width: daySize, height: daySize)
                    } else {
                        Color.clear
                            .frame(width: daySize, height: daySize)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CalendarYearHeatmapDay: View {
    var date: Date
    var info: CalendarDayInfo
    var isSelected: Bool
    var size: CGFloat
    var onSelect: () -> Void

    static let legendLevels: [CalendarExecutionLevel] = [.none, .building, .halfway, .strong, .complete]

    var body: some View {
        Button(action: onSelect) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(Self.fill(for: info.executionLevel))
                .overlay {
                    if isSelected || Calendar.current.isDateInToday(date) {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .stroke(ReconTheme.warmWhite, lineWidth: 0.8)
                    }
                }
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
    }

    static func fill(for level: CalendarExecutionLevel) -> Color {
        CalendarExecutionPalette.fill(for: level)
    }
}

private struct CalendarMonthSection: View {
    var monthStart: Date
    var selectedDay: Date
    var dayInfo: (Date) -> CalendarDayInfo
    var onSelect: (Date) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(monthStart.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 20, weight: .bold))

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Array(ScheduleDateHelper.monthGridDates(for: monthStart).enumerated()), id: \.offset) { _, day in
                    if let day {
                        CalendarMonthDayCell(
                            date: day,
                            info: dayInfo(day),
                            isSelected: Calendar.current.isDate(day, inSameDayAs: selectedDay),
                            onSelect: { onSelect(day) }
                        )
                    } else {
                        Color.clear
                            .aspectRatio(0.84, contentMode: .fit)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }
}

private struct CalendarMonthDayCell: View {
    var date: Date
    var info: CalendarDayInfo
    var isSelected: Bool
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 4) {
                Text(date.formatted(.dateTime.day()))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(numberColor)

                HStack(spacing: 3) {
                    ForEach(visibleActivityKinds, id: \.self) { kind in
                        Image(systemName: kind.symbol)
                            .font(.system(size: visibleActivityKinds.count > 1 ? 10 : 12, weight: .bold))
                    }
                }
                .foregroundStyle(iconColor)
                .frame(height: 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(0.84, contentMode: .fit)
            .background(cellFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                if Calendar.current.isDateInToday(date) || isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(
                            ReconTheme.warmWhite.opacity(Calendar.current.isDateInToday(date) ? 0.92 : 0.48),
                            lineWidth: 2
                        )
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var visibleActivityKinds: [CalendarActivityKind] {
        info.activityKinds.filter { $0 != .nutrition }
    }

    private var cellFill: Color {
        CalendarExecutionPalette.fill(for: info.executionLevel)
    }

    private var numberColor: Color {
        info.executionLevel == .none || info.executionLevel == .rest
            ? ReconTheme.warmWhite.opacity(0.82)
            : .white
    }

    private var iconColor: Color {
        if info.activityKinds.contains(.recovery) {
            return ReconTheme.warmWhite.opacity(0.86)
        }
        return info.executionLevel == .none || info.executionLevel == .rest
            ? ReconTheme.warmWhite.opacity(0.58)
            : .white.opacity(0.9)
    }

    private var accessibilityLabel: String {
        let activities = info.activityKinds.map(\.title).joined(separator: " and ")
        let activityDescription = activities.isEmpty ? info.label : activities
        return "\(date.formatted(.dateTime.weekday(.wide).month(.wide).day())), \(activityDescription), \(info.executionLevel.accessibilityLabel)"
    }
}

private struct CalendarActivityRow: View {
    var event: ScheduleEvent

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ReconTheme.warmWhite)
                Text(event.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(ScheduleDateHelper.decimalHourText(event.startHour))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private var icon: String {
        switch event.kind {
        case .food: "fork.knife"
        case .weight: "scalemass"
        case .completion: "checkmark.circle.fill"
        case .nutrition: "chart.pie.fill"
        case .workout: "figure.strengthtraining.traditional"
        case .healthWorkout: "applewatch"
        }
    }

    private var tint: Color {
        event.kind == .completion ? .green : event.color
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
    var kind: ScheduleEventKind
}

private enum ScheduleEventKind: Equatable {
    case nutrition
    case workout
    case healthWorkout
    case food
    case weight
    case completion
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
        .background(ReconTheme.canvas)
    }
}

private enum ScheduleEventFactory {
    static func events(
        for days: [Date],
        profile: ProfileSnapshot,
        foodEntries: [FoodEntry],
        completions: [WorkoutCompletion],
        weightLogs: [WeightLog],
        healthWorkouts: [HealthWorkoutRecord],
        activitySummaries: [DailyActivitySummary],
        workoutProgram: GeneratedWorkoutProgram? = nil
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
                    color: ReconTheme.accentBright,
                    isAllDay: true,
                    kind: .nutrition
                )
            )

            let prescription = WorkoutPlanner.prescription(
                for: day,
                profile: profile,
                context: WorkoutPlanner.adaptationContext(from: activitySummaries, on: day),
                program: workoutProgram
            )
            let isRecovery = prescription.title.localizedCaseInsensitiveContains("Recovery")
            events.append(
                ScheduleEvent(
                    id: "workout-\(prescription.id)-\(day.timeIntervalSince1970)",
                    date: day,
                    startHour: isRecovery ? 18.0 : 7.5,
                    durationHours: max(Double(prescription.items.reduce(0) { $0 + $1.estimatedMinutes }) / 60.0, 0.75),
                    title: prescription.title,
                    subtitle: prescription.focus,
                    color: isRecovery ? ReconTheme.warmWhite : ReconTheme.accent,
                    isAllDay: false,
                    kind: .workout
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
                color: ReconTheme.mutedRed,
                isAllDay: false,
                kind: .food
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
                color: ReconTheme.warmWhite,
                isAllDay: false,
                kind: .weight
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
                color: completion.status == .done ? .green : ReconTheme.accentBright,
                isAllDay: false,
                kind: .completion
            )
        }

        events += healthWorkouts
            .filter { workout in days.contains { Calendar.current.isDate($0, inSameDayAs: workout.startDate) } }
            .map { workout in
                ScheduleEvent(
                    id: "health-workout-\(workout.externalID)",
                    date: workout.startDate,
                    startHour: Double(Calendar.current.component(.hour, from: workout.startDate))
                        + Double(Calendar.current.component(.minute, from: workout.startDate)) / 60,
                    durationHours: max(workout.durationMinutes / 60, 0.25),
                    title: workout.title,
                    subtitle: "\(Int(workout.durationMinutes.rounded())) min - \(workout.sourceName)",
                    color: ReconTheme.accentBright,
                    isAllDay: false,
                    kind: .healthWorkout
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

enum ScheduleDateHelper {
    static let weekdaySymbolsMondayFirst = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

    static func startOfMonth(for date: Date, calendar: Calendar = .current) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    static func startOfWeekMonday(for date: Date, calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: startOfDay)
        let daysFromMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysFromMonday, to: startOfDay) ?? startOfDay
    }

    static func monthGridDates(for month: Date, calendar: Calendar = .current) -> [Date?] {
        let start = startOfMonth(for: month, calendar: calendar)
        guard let dayRange = calendar.range(of: .day, in: .month, for: start) else { return [] }

        let weekday = calendar.component(.weekday, from: start)
        let leadingBlankCount = (weekday + 5) % 7
        var dates = Array<Date?>(repeating: nil, count: leadingBlankCount)
        dates += dayRange.compactMap { day in
            calendar.date(byAdding: .day, value: day - 1, to: start)
        }
        while !dates.count.isMultiple(of: 7) {
            dates.append(nil)
        }
        return dates
    }

    static func days(starting startDate: Date, count: Int, calendar: Calendar = .current) -> [Date] {
        guard count > 0 else { return [] }
        let start = calendar.startOfDay(for: startDate)
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    static func rangeTitle(_ dates: [Date], calendar: Calendar = .current) -> String {
        guard let first = dates.first, let last = dates.last else { return "" }
        if calendar.isDate(first, inSameDayAs: last) {
            return formatted(first, template: "MMMM d y", calendar: calendar)
        }
        let sameMonth = calendar.component(.month, from: first) == calendar.component(.month, from: last)
            && calendar.component(.year, from: first) == calendar.component(.year, from: last)
        if sameMonth {
            return "\(formatted(first, template: "MMMM", calendar: calendar)) \(formatted(first, template: "d", calendar: calendar))-\(formatted(last, template: "d", calendar: calendar))"
        }
        return "\(formatted(first, template: "MMM d", calendar: calendar)) - \(formatted(last, template: "MMM d", calendar: calendar))"
    }

    static func shortPlanLabel(_ title: String, isTrainingDay: Bool) -> String {
        guard isTrainingDay else { return "Rest" }
        let lowercased = title.lowercased()
        if lowercased.contains("upper") { return "Upper" }
        if lowercased.contains("lower") { return "Lower" }
        if lowercased.contains("full body") { return "Full body" }
        if lowercased.contains("push") { return "Push" }
        if lowercased.contains("pull") { return "Pull" }
        if lowercased.contains("leg") { return "Legs" }
        return title.split(separator: " ").prefix(2).joined(separator: " ")
    }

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
            return "\(formatted(start, template: "MMM", calendar: calendar)) \(formatted(start, template: "d", calendar: calendar))-\(formatted(end, template: "d", calendar: calendar))"
        }
        return "\(formatted(start, template: "MMM d", calendar: calendar)) - \(formatted(end, template: "MMM d", calendar: calendar))"
    }

    private static func formatted(_ date: Date, template: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = .current
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    fileprivate static func timeRangeText(for event: ScheduleEvent) -> String {
        let startText = decimalHourText(event.startHour)
        let endText = decimalHourText(event.startHour + event.durationHours)
        return "\(startText) - \(endText)"
    }

    static func decimalHourText(_ value: Double) -> String {
        let hour = Int(value.rounded(.down))
        let minute = Int(((value - Double(hour)) * 60).rounded())
        let suffix = hour >= 12 ? "PM" : "AM"
        let displayHour = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour)
        return "\(displayHour):\(String(format: "%02d", minute)) \(suffix)"
    }
}
