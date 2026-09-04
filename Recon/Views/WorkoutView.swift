import SwiftData
import SwiftUI

struct WorkoutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var profile: UserProfile
    var date: Date = .now
    var showsCloseButton = false
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \DailyActivitySummary.date, order: .reverse) private var activity: [DailyActivitySummary]
    @Query(sort: \HealthWorkoutRecord.startDate, order: .reverse) private var healthWorkouts: [HealthWorkoutRecord]
    @Query private var substitutions: [ExerciseSubstitutionPreference]
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var sessions: [WorkoutSessionLog]
    @Query(sort: \TrainingPlanAdjustment.effectiveDate) private var trainingAdjustments: [TrainingPlanAdjustment]
    @Query(sort: \WorkoutProgramRecord.effectiveDate, order: .reverse) private var workoutPrograms: [WorkoutProgramRecord]
    @State private var hasStartedWorkout = false
    @State private var saveErrorMessage: String?

    private var activeWorkoutProgram: GeneratedWorkoutProgram? {
        workoutPrograms.first { $0.profileID == profile.id && $0.isActive }?.program
    }

    private var effectiveProfile: ProfileSnapshot {
        TrainingAdaptationEngine.effectiveProfile(
            base: profile.snapshot,
            adjustments: trainingAdjustments,
            on: date
        )
    }

    private var prescription: WorkoutPrescription {
        WorkoutPlanner.prescription(
            for: date,
            profile: effectiveProfile,
            context: WorkoutPlanner.adaptationContext(from: activity, on: date),
            substitutions: Dictionary(uniqueKeysWithValues: substitutions.map { ($0.originalExerciseID, $0.replacementExerciseID) }),
            program: activeWorkoutProgram
        )
    }

    private var dayPlan: WorkoutDayPlan {
        WorkoutDayPlan(prescription: prescription)
    }

    private var primaryPrescription: WorkoutPrescription {
        var copy = prescription
        copy.title = dayPlan.displayTitle
        copy.focus = dayPlan.friendlyFocus(goal: profile.snapshot.goal)
        copy.items = dayPlan.primaryItems
        copy.plannedSessionMinutes = dayPlan.primaryMinutes
        return copy
    }

    private var completedItemCount: Int {
        let doneIDs = completions
            .filter { $0.status == .done && DateHelpers.isSameDay($0.date, date) }
            .map(\.itemID)
        return dayPlan.primaryItemIDs.intersection(Set(doneIDs)).count
    }

    private var hasMatchingHealthWorkout: Bool {
        healthWorkouts.contains {
            DateHelpers.isSameDay($0.startDate, date)
                && dayPlan.isComparableHealthWorkout(title: $0.title, durationMinutes: $0.durationMinutes)
        }
    }

    private var sessionProgress: Double {
        if hasMatchingHealthWorkout { return 1 }
        return dayPlan.progress(completedItemIDs: Set(
            completions
                .filter { $0.status == .done && DateHelpers.isSameDay($0.date, date) }
                .map(\.itemID)
        ))
    }

    private var totalMinutes: Int {
        dayPlan.primaryMinutes
    }

    private var allowsLogging: Bool {
        dayPlan.kind != .rest && WorkoutLoggingWindow.contains(date)
    }

    private var dayActivity: DailyActivitySummary? {
        activity.first { DateHelpers.isSameDay($0.date, date) }
    }

    private var currentSession: WorkoutSessionLog? {
        sessions.first {
            $0.prescriptionID == prescription.id && DateHelpers.isSameDay($0.date, date)
        } ?? sessions.first { DateHelpers.isSameDay($0.date, date) }
    }

    private var stepTarget: Int {
        prescription.dailyStepTarget > 0
            ? prescription.dailyStepTarget
            : (profile.snapshot.goal == .cut ? 8_000 : 7_000)
    }

    private var stepProgress: Double {
        guard let dayActivity, dayActivity.hasStepData else { return 0 }
        return min(Double(dayActivity.steps) / Double(max(stepTarget, 1)), 1)
    }

    private var navigationTitle: String {
        switch dayPlan.kind {
        case .strength: "Workout"
        case .conditioning: "Activity"
        case .rest: "Rest"
        }
    }

    private var showsActiveWorkout: Bool {
        hasStartedWorkout || currentSession != nil || sessionProgress > 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    workoutNavigationHeader
                    sessionHeader
                    if dayPlan.kind == .rest {
                        restDayContent
                    } else if showsActiveWorkout {
                        WorkoutChecklist(
                            prescription: primaryPrescription,
                            completions: completions,
                            profile: profile.snapshot,
                            isReadOnly: !allowsLogging
                        )
                    } else {
                        workoutBriefing
                    }
                    dailyMovementContent
                    if showsActiveWorkout || dayPlan.kind == .rest {
                        optionalRecoveryContent
                    }
                }
                .padding(16)
            }
            .background(ReconWorkoutBackdrop())
            .safeAreaPadding(.bottom, showsStartButton ? 76 : 20)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                if showsStartButton {
                    Button(action: beginWorkout) {
                        Label(startButtonTitle, systemImage: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(ReconMainChrome.canvas)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(ReconMainChrome.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(ReconMainChrome.canvas.opacity(0.98))
                }
            }
            .alert("Could not start workout", isPresented: Binding(
                get: { saveErrorMessage != nil },
                set: { if !$0 { saveErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { saveErrorMessage = nil }
            } message: {
                Text(saveErrorMessage ?? "Try again.")
            }
        }
    }

    private var workoutNavigationHeader: some View {
        ZStack {
            HStack {
                if showsCloseButton {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close workout")
                }
                Spacer()
                HStack(spacing: 2) {
                    Button(action: {}) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 44, height: 44)
                    }
                    Button(action: {}) {
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(ReconTheme.stroke, lineWidth: 2)
                            .frame(width: 22, height: 22)
                            .frame(width: 44, height: 44)
                    }
                }
                .buttonStyle(.plain)
            }

            Text(dayPlan.displayTitle)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, 92)
        }
        .foregroundStyle(ReconMainChrome.primary)
    }

    private var showsStartButton: Bool {
        dayPlan.kind != .rest && !showsActiveWorkout && allowsLogging
    }

    private var startButtonTitle: String {
        Calendar.current.isDateInToday(date) ? "Start workout" : "Log workout"
    }

    private func beginWorkout() {
        guard allowsLogging else { return }
        if currentSession == nil {
            modelContext.insert(
                WorkoutSessionLog(
                    date: Calendar.current.startOfDay(for: date),
                    prescriptionID: prescription.id,
                    title: prescription.title
                )
            )
        }
        do {
            try modelContext.save()
            withAnimation(.snappy(duration: 0.32)) {
                hasStartedWorkout = true
            }
        } catch {
            saveErrorMessage = "Your session could not be created. Check your connection and try again."
        }
    }

    private var sessionHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(dayPlan.displayTitle)
                    .font(.system(size: 24, weight: .bold))
                Text(dayPlan.friendlyFocus(goal: profile.snapshot.goal))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if dayPlan.kind == .strength, !prescription.splitName.isEmpty {
                    Text(prescription.splitName.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ReconTheme.accentBright)
                }
            }

            if dayPlan.kind != .rest {
                if let currentSession {
                    HStack(spacing: 8) {
                        Image(systemName: currentSession.completedAt == nil ? "timer" : "checkmark.circle.fill")
                            .foregroundStyle(currentSession.completedAt == nil ? ReconTheme.accentBright : Color.green)
                        Text(currentSession.completedAt == nil ? "Elapsed" : "Completed in")
                            .foregroundStyle(.secondary)
                        if let completedAt = currentSession.completedAt {
                            Text(sessionDuration(from: currentSession.startedAt, to: completedAt))
                                .monospacedDigit()
                        } else {
                            Text(currentSession.startedAt, style: .timer)
                                .monospacedDigit()
                        }
                    }
                    .font(.system(size: 13, weight: .bold))
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(ReconMainChrome.border)
                        Capsule()
                            .fill(sessionProgress >= 1 ? ReconMainChrome.primary : ReconTheme.accentBright)
                            .frame(width: proxy.size.width * sessionProgress)
                    }
                }
                .frame(height: 6)

                HStack {
                    Label(
                        "\(hasMatchingHealthWorkout ? dayPlan.primaryItems.count : completedItemCount) of \(dayPlan.primaryItems.count) complete",
                        systemImage: "checkmark.circle.fill"
                    )
                    Spacer()
                    if totalMinutes > 0 {
                        Label("\(totalMinutes) min", systemImage: "clock")
                    }
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            }

            if !allowsLogging, sessionProgress < 1 {
                Label(
                    date > Date.now
                        ? "Logging opens on the scheduled day."
                        : "The \(WorkoutLoggingWindow.calendarDayCount)-day logging window has closed.",
                    systemImage: "lock.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }
        }
    }

    private var workoutBriefing: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 0) {
                BriefingStat(value: "\(dayPlan.primaryItems.count)", label: "Exercises")
                Divider().frame(height: 34)
                BriefingStat(value: "\(max(totalMinutes, 1))", label: "Minutes")
                Divider().frame(height: 34)
                BriefingStat(value: "\(totalWorkingSets)", label: "Working sets")
            }
            .padding(.vertical, 14)
            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                Text("SESSION BRIEFING")
                    .font(.caption.weight(.black))
                    .foregroundStyle(ReconTheme.accentBright)

                ForEach(Array(dayPlan.primaryItems.enumerated()), id: \.element.id) { index, item in
                    WorkoutBriefingRow(
                        number: index + 1,
                        item: item,
                        exercise: item.supportsSetLogging
                            ? ExerciseCatalogService.displayExercise(for: item, profile: profile.snapshot)
                            : nil
                    )
                    if item.id != dayPlan.primaryItems.last?.id {
                        Divider().overlay(ReconTheme.stroke)
                    }
                }
            }
        }
    }

    private var totalWorkingSets: Int {
        dayPlan.primaryItems.reduce(0) { $0 + ($1.prescribedSets ?? 0) }
    }

    private func sessionDuration(from start: Date, to end: Date) -> String {
        let seconds = max(Int(end.timeIntervalSince(start)), 0)
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        let remainder = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }

    private var restDayContent: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "moon.fill")
                .font(.title2)
                .foregroundStyle(ReconTheme.accentBright)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text("Rest is part of the plan")
                    .font(.headline)
                Text("There is nothing to complete or log today. Your next gym session remains scheduled.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var dailyMovementContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Daily movement", systemImage: "figure.walk")
                    .font(.headline)
                Spacer()
                Text(dayActivity?.hasStepData == true
                    ? "\((dayActivity?.steps ?? 0).formatted()) / \(stepTarget.formatted())"
                    : "\(stepTarget.formatted()) target")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.secondary)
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
            Text("Steps are tracked separately and never reduce workout completion.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var optionalRecoveryContent: some View {
        if !dayPlan.optionalRecoveryItems.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Optional recovery")
                    .font(.headline)
                ForEach(dayPlan.optionalRecoveryItems) { item in
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                            Text(item.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "figure.cooldown")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

private struct BriefingStat: View {
    var value: String
    var label: String

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.title3.monospacedDigit().weight(.bold))
                .foregroundStyle(ReconMainChrome.primary)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WorkoutBriefingRow: View {
    var number: Int
    var item: WorkoutItem
    var exercise: CatalogExercise?

    var body: some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.caption.monospacedDigit().weight(.black))
                .foregroundStyle(.secondary)
                .frame(width: 20)

            if let exercise {
                ExerciseImageView(exercise: exercise)
                    .frame(width: 68, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: "figure.run")
                    .font(.title3)
                    .foregroundStyle(ReconTheme.accentBright)
                    .frame(width: 68, height: 58)
                    .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReconMainChrome.primary)
                    .lineLimit(2)
                Text(briefDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
    }

    private var briefDetail: String {
        if let sets = item.prescribedSets,
           let minimum = item.minimumReps,
           let maximum = item.maximumReps {
            return "\(sets) sets · \(minimum)–\(maximum) reps"
        }
        return item.detail
    }
}

private struct ReconWorkoutBackdrop: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            ReconMainChrome.canvas

            LinearGradient(
                stops: [
                    .init(color: Color(red: 55.0 / 255.0, green: 27.0 / 255.0, blue: 35.0 / 255.0), location: 0),
                    .init(color: Color(red: 42.0 / 255.0, green: 27.0 / 255.0, blue: 33.0 / 255.0), location: 0.22),
                    .init(color: ReconMainChrome.canvas, location: 0.38),
                    .init(color: ReconMainChrome.canvas, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            ForEach(0..<4, id: \.self) { index in
                Ellipse()
                    .stroke(ReconTheme.accent.opacity(0.055), lineWidth: 10)
                    .frame(
                        width: 430 + CGFloat(index * 72),
                        height: 190 + CGFloat(index * 58)
                    )
                    .offset(x: -185 - CGFloat(index * 18), y: -115 - CGFloat(index * 10))
            }
        }
        .ignoresSafeArea()
    }
}
