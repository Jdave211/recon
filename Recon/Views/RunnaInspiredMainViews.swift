import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

enum ReconMainChrome {
    static let canvas = Color(red: 24.0 / 255.0, green: 27.0 / 255.0, blue: 33.0 / 255.0)
    static let card = Color(red: 37.0 / 255.0, green: 43.0 / 255.0, blue: 52.0 / 255.0)
    // Pixel-matched to the Runna Today/calendar surface from the 1170 × 2532 reference.
    static let header = Color(red: 36.0 / 255.0, green: 43.0 / 255.0, blue: 53.0 / 255.0)
    static let secondary = Color(red: 148.0 / 255.0, green: 163.0 / 255.0, blue: 184.0 / 255.0)
    static let subdued = Color(red: 68.0 / 255.0, green: 79.0 / 255.0, blue: 95.0 / 255.0)
    static let border = Color(red: 68.0 / 255.0, green: 79.0 / 255.0, blue: 95.0 / 255.0)
    static let primary = Color(red: 226.0 / 255.0, green: 232.0 / 255.0, blue: 240.0 / 255.0)
    static let info = Color(red: 75.0 / 255.0, green: 139.0 / 255.0, blue: 225.0 / 255.0)
    static let cardio = Color(red: 53.0 / 255.0, green: 190.0 / 255.0, blue: 199.0 / 255.0)
    static let success = Color(red: 104.0 / 255.0, green: 194.0 / 255.0, blue: 91.0 / 255.0)
}

private struct ReconTodayAnnouncement: Identifiable {
    let id: String
    let title: String
    let message: String
    let actionTitle: String
    let systemImage: String
    let tint: Color
}

private struct ReconTodayPlanState {
    let prescription: WorkoutPrescription
    let strengthItems: [WorkoutItem]
    let completedCount: Int

    var primaryItems: [WorkoutItem] { WorkoutDayPlan(prescription: prescription).primaryItems }
    var isRestDay: Bool { primaryItems.isEmpty }
    var isComplete: Bool { !primaryItems.isEmpty && completedCount == primaryItems.count }
}

private struct ReconElevatedCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .offset(y: configuration.isPressed ? 2 : 0)
            .shadow(
                color: .black.opacity(configuration.isPressed ? 0.22 : 0.42),
                radius: configuration.isPressed ? 4 : 10,
                y: configuration.isPressed ? 2 : 7
            )
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct ReconTodayContentBackdrop: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Color(red: 46.0 / 255.0, green: 44.0 / 255.0, blue: 41.0 / 255.0), location: 0.00),
                .init(color: Color(red: 42.0 / 255.0, green: 41.0 / 255.0, blue: 40.0 / 255.0), location: 0.13),
                .init(color: Color(red: 31.0 / 255.0, green: 32.0 / 255.0, blue: 34.0 / 255.0), location: 0.40),
                .init(color: ReconMainChrome.canvas, location: 0.62),
                .init(color: ReconMainChrome.canvas, location: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct ReconHeartEyesIcon: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 1.0, green: 0.78, blue: 0.10))

            HStack(spacing: 2) {
                Image(systemName: "heart.fill")
                Image(systemName: "heart.fill")
            }
            .font(.system(size: 6, weight: .black))
            .foregroundStyle(Color(red: 0.93, green: 0.08, blue: 0.18))
            .offset(y: -3)

            Path { path in
                path.move(to: CGPoint(x: 2, y: 1))
                path.addQuadCurve(to: CGPoint(x: 12, y: 1), control: CGPoint(x: 7, y: 7))
            }
            .stroke(Color(red: 0.34, green: 0.16, blue: 0.06), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .frame(width: 14, height: 6)
            .offset(y: 4)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

private struct ReconRestDayBackdrop: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: Color(red: 22.0 / 255.0, green: 78.0 / 255.0, blue: 143.0 / 255.0), location: 0.00),
                .init(color: Color(red: 20.0 / 255.0, green: 57.0 / 255.0, blue: 105.0 / 255.0), location: 0.30),
                .init(color: Color(red: 21.0 / 255.0, green: 35.0 / 255.0, blue: 57.0 / 255.0), location: 0.58),
                .init(color: ReconMainChrome.canvas, location: 0.88),
                .init(color: ReconMainChrome.canvas, location: 1.00)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

struct ReconTodayView: View {
    @Bindable var profile: UserProfile
    var openFood: () -> Void
    var openProgress: () -> Void
    var openPlan: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Query private var activitySummaries: [DailyActivitySummary]
    @Query private var adjustments: [TrainingPlanAdjustment]
    @Query private var reviews: [WeeklyProgressReview]
    @Query private var substitutions: [ExerciseSubstitutionPreference]
    @Query private var swaps: [WorkoutExerciseSwap]
    @Query private var exerciseLogs: [ExercisePerformanceLog]
    @Query private var setLogs: [WorkoutSetLog]
    @State private var showsMoveWorkout = false
    @State private var moveDestination: Date?
    @State private var moveError: String?

    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var workoutSessions: [WorkoutSessionLog]
    @Query(sort: \WorkoutProgramRecord.effectiveDate, order: .reverse) private var programRecords: [WorkoutProgramRecord]
    @State private var selectedDate = Calendar.current.startOfDay(for: .now)
    @State private var showsWorkout = false
    @State private var didOpenDebugWorkout = false
    @State private var showsSettings = false
    @State private var showsWeekPicker = false
    @State private var showsTrainingCalendar = false
    @State private var showsCardioSetup = false
    @State private var showsCompletionBanner = false
    @State private var workoutWasCompleteWhenOpened = false
    @AppStorage("recon.today.dismissedAnnouncementIDs") private var dismissedAnnouncementIDsStorage = ""
    private let collapsedHeaderLayoutHeight: CGFloat = 141

    private var program: GeneratedWorkoutProgram? {
        programRecords.first { $0.profileID == profile.id && $0.isActive }?.program
    }

    private var currentPlanState: ReconTodayPlanState {
        let datedProgram = WorkoutProgramRecord.program(on: selectedDate, profileID: profile.id, records: programRecords)
        let prescription = WorkoutPlanner.resolvedWorkout(on: selectedDate, profile: profile.snapshot, profileID: profile.id,
            program: datedProgram, activity: activitySummaries, adjustments: adjustments,
            substitutions: substitutions, swaps: swaps, sessions: workoutSessions,
            exerciseLogs: exerciseLogs, setLogs: setLogs).prescription
        let strengthItems = prescription.items.filter(\.supportsSetLogging)
        let primaryItems = WorkoutDayPlan(prescription: prescription).primaryItems
        let completedIDs = Set(completions.lazy.filter {
            $0.status == .done && Calendar.current.isDate($0.date, inSameDayAs: selectedDate)
        }.map(\.itemID))
        let resolvedCompletedCount = primaryItems.lazy.filter { completedIDs.contains($0.id) }.count
#if DEBUG
        let completedCount = ProcessInfo.processInfo.arguments.contains("-reconCompletedWorkout")
            ? strengthItems.count
            : resolvedCompletedCount
#else
        let completedCount = resolvedCompletedCount
#endif
        return ReconTodayPlanState(
            prescription: prescription,
            strengthItems: strengthItems,
            completedCount: completedCount
        )
    }

    var body: some View {
        let planState = currentPlanState

        NavigationStack {
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: collapsedHeaderLayoutHeight)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if planState.isRestDay {
                            restDayContent(planState)
                        } else {
                            if !visibleAnnouncements.isEmpty {
                                announcementCard
                            }

                            workoutSection(planState)
                            weekOverview(planState)
                            trainingInsights(planState)
                        }
                        nextActions(planState)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, planState.isRestDay ? 0 : 28)
                    .padding(.bottom, 112)
                }
                .scrollIndicators(.hidden)
                .background {
                    if planState.isRestDay {
                        ReconRestDayBackdrop()
                    } else {
                        ReconTodayContentBackdrop()
                    }
                }
            }
            .overlay(alignment: .top) {
                ReconWeekHeader(
                    profile: profile,
                    program: program,
                    selectedDate: $selectedDate,
                    openProfile: { showsSettings = true },
                    openNotifications: { requestReminderAuthorization() },
                    openWeekPicker: { showsWeekPicker = true },
                    openCalendar: { showsTrainingCalendar = true }
                )
                .zIndex(2)
            }
            .overlay(alignment: .top) {
                if showsCompletionBanner {
                    completionBanner
                        .padding(.horizontal, 16)
                        .safeAreaPadding(.top, 20)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                        .zIndex(3)
                }
            }
            .background {
                ZStack(alignment: .top) {
                    ReconMainChrome.canvas
                    ReconMainChrome.header
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                        .ignoresSafeArea(edges: .top)
                }
                .ignoresSafeArea()
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .bottom) {
                if !planState.isRestDay {
                    primaryAction(planState)
                        .zIndex(4)
                }
            }
            .fullScreenCover(isPresented: $showsWorkout, onDismiss: handleWorkoutDismissal) {
                WorkoutView(profile: profile, date: selectedDate, showsCloseButton: true)
            }
            .sheet(isPresented: $showsMoveWorkout) {
                NavigationStack {
                    List(moveDestinations, id: \.self) { date in
                        Button {
                            moveDestination = date
                        } label: {
                            HStack {
                                Text(date.formatted(.dateTime.weekday(.wide).month().day()))
                                Spacer()
                                if moveDestination == date { Image(systemName: "checkmark") }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .navigationTitle("Move workout")
                    .navigationBarTitleDisplayMode(.inline)
                    .safeAreaInset(edge: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(planState.prescription.title).font(.headline)
                            Text("Originally \(selectedDate.formatted(.dateTime.weekday(.wide).month().day()))")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(.thinMaterial)
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showsMoveWorkout = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Move") { moveSelectedWorkout() }
                                .disabled(moveDestination == nil)
                        }
                    }
                    .alert("Couldn't move the workout", isPresented: Binding(
                        get: { moveError != nil }, set: { if !$0 { moveError = nil } }
                    )) {
                        Button("OK", role: .cancel) { moveError = nil }
                    } message: { Text(moveError ?? "") }
                }
            }
            .sheet(isPresented: $showsSettings) {
                MoreView(profile: profile)
            }
            .sheet(isPresented: $showsCardioSetup) {
                SettingsView(profile: profile)
            }
            .sheet(isPresented: $showsWeekPicker) {
                ReconWeekPickerSheet(profile: profile, selectedDate: $selectedDate)
            }
            .fullScreenCover(isPresented: $showsTrainingCalendar) {
                if let program, program.hasFixedDates {
                    FixedDateTrainingCalendarView(profile: profile, program: program)
                } else {
                    ReconTrainingCalendarView(profile: profile)
                }
            }
            .task(id: showsCompletionBanner) {
                guard showsCompletionBanner else { return }
#if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-reconCompletionBanner") { return }
#endif
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    showsCompletionBanner = false
                }
            }
            .task {
#if DEBUG
                let arguments = ProcessInfo.processInfo.arguments
                if arguments.contains("-reconRestDay") {
                    let trainingWeekdays = WorkoutPlanner.resolvedTrainingWeekdays(
                        profile: profile.snapshot,
                        program: program
                    )
                    selectedDate = (0...6)
                        .compactMap { Calendar.current.date(byAdding: .day, value: $0, to: .now) }
                        .map { Calendar.current.startOfDay(for: $0) }
                        .first { !trainingWeekdays.contains(Calendar.current.component(.weekday, from: $0)) }
                        ?? selectedDate
                }

                if arguments.contains("-reconWorkout"), !didOpenDebugWorkout {
                    didOpenDebugWorkout = true
                    // Use the normal Today presentation so Back always has a destination.
                    if let index = arguments.firstIndex(of: "-reconWorkoutDate"),
                       arguments.indices.contains(index + 1) {
                        let formatter = DateFormatter()
                        formatter.locale = Locale(identifier: "en_US_POSIX")
                        formatter.timeZone = .current
                        formatter.dateFormat = "yyyy-MM-dd"
                        if let date = formatter.date(from: arguments[index + 1]) {
                            selectedDate = date
                        }
                    }
                    await Task.yield()
                    openWorkout()
                }

                if arguments.contains("-reconCompletionBanner") {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation(.snappy(duration: 0.28)) {
                        showsCompletionBanner = true
                    }
                }
#endif
            }
        }
    }

    private var moveDestinations: [Date] {
        guard let program else { return [] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        return (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
            .filter {
                WorkoutProgramRecord.canMoveWorkout(from: selectedDate, to: $0, in: program,
                    profile: profile.snapshot, sessions: workoutSessions, completions: completions)
            }
    }

    private func moveSelectedWorkout() {
        guard let target = moveDestination,
              let record = programRecords.first(where: { $0.profileID == profile.id && $0.isActive }) else { return }
        do {
            try record.moveWorkout(from: selectedDate, to: target, profile: profile.snapshot,
                                   sessions: workoutSessions, completions: completions)
            try modelContext.save()
            selectedDate = target
            showsMoveWorkout = false
        } catch {
            modelContext.rollback()
            moveError = error.localizedDescription
        }
    }

    private func nextActions(_ state: ReconTodayPlanState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let program, Calendar.current.startOfDay(for: .now) >= program.endDateExclusive {
                Button(action: openPlan) {
                    Label("Review your finished training block", systemImage: "flag.checkered")
                }
                .buttonStyle(.borderedProminent)
            } else if !state.isRestDay && !state.isComplete && !moveDestinations.isEmpty {
                Button {
                    moveDestination = nil
                    showsMoveWorkout = true
                } label: {
                    Label("Move this workout", systemImage: "calendar.badge.clock")
                }
                .buttonStyle(.bordered)
            }

            let reviewAvailable = reviews.contains { $0.decision == .pending }
                || WeeklyReviewEngine.isDue(profile: profile.snapshot, reviews: reviews)
            Button(action: openProgress) {
                Label(reviewAvailable ? "Review your week" : "View progress and check-ins",
                      systemImage: "chart.line.uptrend.xyaxis")
            }
            .buttonStyle(.bordered)

            Button(action: openFood) {
                Label("Log food", systemImage: "fork.knife")
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dismissedAnnouncementIDs: Set<String> {
        Set(dismissedAnnouncementIDsStorage.split(separator: "|").map(String.init))
    }

    private var announcementCard: some View {
        Group {
            if let announcement = visibleAnnouncements.first {
                announcementPage(announcement)
                    .frame(height: 132)
                    .padding(.vertical, 5)
                    .id(announcement.id)
                    .transition(.opacity)
            }
        }
    }

    private var visibleAnnouncements: [ReconTodayAnnouncement] {
        announcements.filter { !dismissedAnnouncementIDs.contains($0.id) }
    }

    private var announcements: [ReconTodayAnnouncement] {
        [
            ReconTodayAnnouncement(
                id: "reminders",
                title: "Stay on track with reminders",
                message: "Turn on workout reminders so your plan stays easy to follow.",
                actionTitle: "TURN ON REMINDERS",
                systemImage: "bell",
                tint: ReconMainChrome.info
            ),
            ReconTodayAnnouncement(
                id: "cardio",
                title: "Add cardio training",
                message: "Build conditioning without compromising your lifting progress.",
                actionTitle: "SET UP NOW",
                systemImage: "figure.run",
                tint: ReconMainChrome.cardio
            ),
            ReconTodayAnnouncement(
                id: "explained",
                title: "Your training, explained",
                message: "See how your plan adapts to the work you log.",
                actionTitle: "LEARN MORE",
                systemImage: "chart.line.uptrend.xyaxis",
                tint: ReconMainChrome.success
            )
        ]
    }

    private func announcementPage(_ announcement: ReconTodayAnnouncement) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(announcement.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ReconMainChrome.primary)
                    .lineLimit(1)
                Text(announcement.message)
                    .font(.system(size: 13))
                    .foregroundStyle(ReconMainChrome.primary.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(2)
                Button {
                    handleAnnouncement(announcement)
                } label: {
                    Text(announcement.actionTitle)
                        .font(.system(size: 11, weight: .black))
                        .foregroundStyle(announcement.tint)
                        .padding(.top, 3)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: announcement.systemImage)
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(announcement.tint)
                .frame(width: 50)
                .padding(.trailing, 3)
                .padding(.top, 18)
        }
        .frame(maxHeight: .infinity)
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 8, y: 5)
        .overlay(alignment: .topTrailing) {
            Button {
                dismissAnnouncement(announcement.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ReconMainChrome.canvas)
                    .frame(width: 24, height: 24)
                    .background(ReconMainChrome.primary, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(8)
        }
    }

    private func handleAnnouncement(_ announcement: ReconTodayAnnouncement) {
        switch announcement.id {
        case "reminders":
            requestReminderAuthorization()
        case "cardio":
            profile.wantsCardio = true
            showsCardioSetup = true
        default:
            showsTrainingCalendar = true
        }
    }

    private func requestReminderAuthorization() {
        Task {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
            await MainActor.run {
                UINotificationFeedbackGenerator().notificationOccurred(granted ? .success : .warning)
            }
        }
    }

    private func dismissAnnouncement(_ id: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            var dismissedIDs = dismissedAnnouncementIDs
            dismissedIDs.insert(id)
            dismissedAnnouncementIDsStorage = dismissedIDs.sorted().joined(separator: "|")
        }
    }

    private func workoutSection(_ planState: ReconTodayPlanState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Workouts")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(ReconMainChrome.primary)

            Button {
                openWorkout()
            } label: {
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(ReconWorkoutIntensityScale.gradient(0.5))
                        .frame(width: 12)

                    VStack(alignment: .leading, spacing: 7) {
                        Text(planState.prescription.title)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(ReconMainChrome.primary)
                        Text(selectedDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.system(size: 14))
                            .foregroundStyle(ReconMainChrome.secondary)
                        Text(workoutDetail(planState))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ReconMainChrome.primary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 16)
                    .padding(.trailing, 56)
                    .padding(.vertical, 18)
                }
                .frame(minHeight: 118)
                .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(ReconMainChrome.border, lineWidth: 1)
                }
                .overlay(alignment: .topTrailing) {
                    workoutCompletionIndicator(planState)
                        .padding(16)
                }
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(ReconElevatedCardButtonStyle())
        }
    }

    private func workoutDetail(_ planState: ReconTodayPlanState) -> String {
        if WorkoutDayPlan(prescription: planState.prescription).kind == .conditioning {
            return planState.prescription.focus
        }
        guard !planState.strengthItems.isEmpty else { return "Next session is already scheduled" }
        return "\(planState.strengthItems.count) exercises"
    }

    @ViewBuilder
    private func workoutCompletionIndicator(_ planState: ReconTodayPlanState) -> some View {
        let isComplete = planState.isComplete

        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isComplete ? ReconMainChrome.primary : .clear)
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isComplete ? ReconMainChrome.primary : ReconMainChrome.border, lineWidth: 2)
                }

            if isComplete {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .black))
                    .foregroundStyle(ReconMainChrome.canvas)
            }
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
    }

    private func weekOverview(_ planState: ReconTodayPlanState) -> some View {
        let snapshot = profile.snapshot
        let days = ReconPlanCalendar.daysInWeek(containing: selectedDate)
        let trainingDays = days.filter { day in
            WorkoutPlanner.hasPlannedSession(on: day, profile: snapshot,
                program: WorkoutProgramRecord.program(on: day, profileID: profile.id, records: programRecords))
        }
        let completedDays = trainingDays.filter { day in
            workoutSessions.contains {
                $0.completedAt != nil && Calendar.current.isDate($0.date, inSameDayAs: day)
            } || (
                Calendar.current.isDate(day, inSameDayAs: selectedDate)
                    && planState.isComplete
            )
        }

        return Button {
            showsTrainingCalendar = true
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Week \(ReconPlanCalendar.weekNumber(for: selectedDate, start: snapshot.planStartDate)) Overview")
                        .font(.system(size: 15, weight: .bold))

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ReconMainChrome.primary)
                }

                HStack(spacing: 8) {
                    ForEach(trainingDays, id: \.self) { day in
                        let isComplete = completedDays.contains {
                            Calendar.current.isDate($0, inSameDayAs: day)
                        }
                        Capsule()
                            .fill(isComplete ? ReconMainChrome.primary : ReconMainChrome.border)
                            .frame(height: 7)
                    }
                }

                HStack(alignment: .firstTextBaseline) {
                    overviewMetric(
                        label: "Workouts",
                        value: "\(completedDays.count)/\(trainingDays.count)"
                    )

                    Spacer()

                    overviewMetric(
                        label: planState.strengthItems.isEmpty ? "Activities" : "Exercises",
                        value: "\(planState.completedCount)/\(planState.primaryItems.count)"
                    )
                }
            }
            .padding(15)
            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(ReconMainChrome.border, lineWidth: 1)
            }
        }
        .buttonStyle(ReconElevatedCardButtonStyle())
        .accessibilityLabel("Week \(ReconPlanCalendar.weekNumber(for: selectedDate, start: snapshot.planStartDate)) overview, \(completedDays.count) of \(trainingDays.count) workouts complete")
    }

    private func overviewMetric(label: String, value: String) -> some View {
        HStack(spacing: 0) {
            Text("\(label): ")
                .foregroundStyle(ReconMainChrome.secondary)
            Text(value)
                .fontWeight(.bold)
                .foregroundStyle(ReconMainChrome.primary)
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
    }

    private func trainingInsights(_ planState: ReconTodayPlanState) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(ReconMainChrome.border.opacity(0.75))
                .frame(height: 1)
                .padding(.top, 14)

            HStack(alignment: .firstTextBaseline) {
                Text("My insights")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ReconMainChrome.primary)

                Spacer()

                Button {
                    openWorkout()
                } label: {
                    HStack(spacing: 7) {
                        Text("EXPAND")
                            .font(.system(size: 12, weight: .bold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(ReconMainChrome.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 20)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)
                ],
                spacing: 12
            ) {
                ReconRecoveryInsightCard(
                    title: "Today's focus",
                    detail: planState.prescription.focus.isEmpty
                        ? planState.prescription.splitName
                        : planState.prescription.focus,
                    systemImage: "scope"
                )

                ReconRecoveryInsightCard(
                    title: "Session target",
                    detail: planState.strengthItems.isEmpty
                        ? "Follow the Runna session"
                        : "Complete all \(planState.strengthItems.count) exercises",
                    systemImage: "checkmark.circle"
                )
            }
            .padding(.top, 12)
        }
    }

    private func restDayContent(_ planState: ReconTodayPlanState) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 18) {
                ReconRestDayEmblem()
                    .frame(width: 120, height: 120)

                Text("Rest up")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(ReconMainChrome.primary)

                Text("Recovery fuels progress, so enjoy the gift of a rest day.")
                    .font(.system(size: 14))
                    .foregroundStyle(ReconMainChrome.primary.opacity(0.48))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .padding(.horizontal, 20)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 52)
            .padding(.bottom, 28)

            weekOverview(planState)

            Rectangle()
                .fill(ReconMainChrome.border.opacity(0.75))
                .frame(height: 1)
                .padding(.top, 24)

            HStack(alignment: .firstTextBaseline) {
                Text("My insights")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ReconMainChrome.primary)

                Spacer()

                Text(selectedDate.formatted(.dateTime.weekday(.wide)))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .textCase(.uppercase)
            }
            .padding(.top, 20)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)
                ],
                spacing: 12
            ) {
                ReconRecoveryInsightCard(
                    title: planState.prescription.items.first?.title ?? "Daily steps",
                    detail: planState.prescription.items.first?.detail ?? "Keep moving gently across the day",
                    systemImage: "figure.walk"
                )

                if let recoveryItem = planState.prescription.items.dropFirst().first {
                    ReconRecoveryInsightCard(
                        title: recoveryItem.title,
                        detail: recoveryItem.detail,
                        systemImage: recoveryItem.category == "Cardio" ? "heart.fill" : "figure.cooldown"
                    )
                } else {
                    ReconRecoveryInsightCard(
                        title: "Keep it easy",
                        detail: "Save your energy and arrive fresh for the next session",
                        systemImage: "sparkles"
                    )
                }
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 20)
    }

    private var completionBanner: some View {
        HStack(spacing: 10) {
            ReconHeartEyesIcon()

            VStack(alignment: .leading, spacing: 2) {
                Text("Workout complete").font(.headline)
                if completedSetCount > 0 {
                    Text("\(completedSetCount) sets logged").font(.caption)
                }
            }

            Spacer(minLength: 0)
        }
        .foregroundStyle(ReconMainChrome.canvas)
        .padding(.horizontal, 20)
        .frame(height: 48)
        .background(ReconMainChrome.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 12, y: 5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Workout complete. Well done!")
    }

    private func openWorkout() {
        workoutWasCompleteWhenOpened = currentPlanState.isComplete
        showsWorkout = true
    }

    private var completedSetCount: Int {
        let prescription = currentPlanState.prescription
        let ids = Set(workoutSessions.filter {
            $0.prescriptionID == prescription.id && Calendar.current.isDate($0.date, inSameDayAs: selectedDate)
        }.map(\.id))
        let exerciseIDs = Set(exerciseLogs.filter { ids.contains($0.sessionID) }.map(\.id))
        return setLogs.count { exerciseIDs.contains($0.exerciseLogID) }
    }

    private func handleWorkoutDismissal() {
        Task { @MainActor in
            await Task.yield()
            guard !workoutWasCompleteWhenOpened, currentPlanState.isComplete else { return }

            withAnimation(.snappy(duration: 0.28)) {
                showsCompletionBanner = true
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            UIAccessibility.post(notification: .announcement, argument: "Workout complete. Well done!")
        }
    }

    private func primaryAction(_ state: ReconTodayPlanState) -> some View {
        Button {
            openWorkout()
        } label: {
            Label(state.isComplete || !WorkoutLoggingWindow.contains(selectedDate)
                    ? "View workout" : state.completedCount > 0 ? "Resume workout" : "Start workout",
                  systemImage: state.isComplete ? "checkmark.circle" : "play.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(ReconMainChrome.canvas)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(ReconMainChrome.primary, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .shadow(color: .black.opacity(0.34), radius: 12, y: 6)
    }

}

struct ReconPlanView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var auth: AuthSessionStore
    @EnvironmentObject private var syncEngine: SyncEngine
    @Bindable var profile: UserProfile
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var workoutSessions: [WorkoutSessionLog]
    @Query(sort: \TrainingPlanAdjustment.createdAt, order: .reverse) private var trainingAdjustments: [TrainingPlanAdjustment]
    @Query(sort: \WorkoutProgramRecord.effectiveDate, order: .reverse) private var programRecords: [WorkoutProgramRecord]
    @State private var workoutDate: Date?
    @State private var showsCalendar = false
    @State private var showsPlanOverview = false
    @State private var didOpenDebugCalendar = false
    @State private var didOpenDebugPlanOverview = false
    @State private var showsHealth = false
    @State private var showsManagePlan = false
    @State private var adjustmentSaveError: String?
    @State private var showsPlanImporter = false
    @State private var confirmsPlanImport = false
    @State private var pendingPlanImport: GeneratedWorkoutProgram?
    @State private var planImportError: String?

    private var program: GeneratedWorkoutProgram? {
        programRecords.first { $0.profileID == profile.id && $0.isActive }?.program
    }

    private var durationWeeks: Int { program?.durationWeeks ?? min(max(profile.snapshot.desiredTimelineWeeks ?? 8, 2), 52) }
    private var planStart: Date { Calendar.current.startOfDay(for: program?.effectiveDate ?? profile.snapshot.planStartDate) }
    private var planEnd: Date { Calendar.current.date(byAdding: .day, value: durationWeeks * 7 - 1, to: planStart) ?? planStart }
    private var currentWeek: Int { min(max(ReconPlanCalendar.weekNumber(for: .now, start: planStart), 1), durationWeeks) }
    private var blockFinished: Bool {
        guard let program else { return false }
        return Calendar.current.startOfDay(for: .now) >= program.endDateExclusive
    }

    private var weeklyAdjustment: TrainingAdaptationProposal? {
        if blockFinished || program?.hasFixedDates == true { return nil }
        guard let proposal = TrainingAdaptationEngine.proposal(
            profile: profile.snapshot,
            sessions: workoutSessions,
            completions: completions,
            existingAdjustments: trainingAdjustments,
            program: program
        ) else { return nil }
        if let program, let budget = proposal.proposedSessionMinutes,
           shortenedSessionPreview(program: program, budget: budget).isEmpty { return nil }
        return proposal
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    planHeader
                    if blockFinished, let program {
                        blockRecap(program)
                    } else {
                        summaryCard
                    }
                    quickActions
                    datedPlanAction
                    if let weeklyAdjustment {
                        weeklyAdjustmentCard(weeklyAdjustment)
                    }
                    Divider().overlay(ReconMainChrome.border)
                    weeks
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 34)
            }
            .scrollIndicators(.hidden)
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: Binding(
                get: { workoutDate != nil },
                set: { if !$0 { workoutDate = nil } }
            )) {
                WorkoutView(profile: profile, date: workoutDate ?? .now, showsCloseButton: true)
            }
            .fullScreenCover(isPresented: $showsCalendar) {
                if let program, program.hasFixedDates {
                    FixedDateTrainingCalendarView(profile: profile, program: program)
                } else {
                    ReconTrainingCalendarView(profile: profile)
                }
            }
            .fullScreenCover(isPresented: $showsPlanOverview) {
                ReconPlanOverviewView(
                    profile: profile.snapshot,
                    program: program,
                    planTitle: planTitle,
                    shieldCode: shieldCode
                )
            }
            .sheet(isPresented: $showsHealth) { NavigationStack { AppleHealthConnectionScreen() } }
            .sheet(isPresented: $showsManagePlan) { SettingsView(profile: profile) }
            .fileImporter(isPresented: $showsPlanImporter, allowedContentTypes: [.json]) { result in
                preparePlanImport(result)
            }
            .confirmationDialog("Use this dated plan?", isPresented: $confirmsPlanImport, titleVisibility: .visible) {
                Button("Use \(pendingPlanImport?.splitName ?? "plan")") { installPlanImport() }
                Button("Cancel", role: .cancel) { pendingPlanImport = nil }
            } message: {
                Text("Its workouts and run references will appear on their fixed dates. Your current plan and completed workouts stay saved.")
            }
            .alert("Could not import the plan", isPresented: Binding(
                get: { planImportError != nil },
                set: { if !$0 { planImportError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(planImportError ?? "Try again.")
            }
            .alert("Could not update your plan", isPresented: Binding(
                get: { adjustmentSaveError != nil },
                set: { if !$0 { adjustmentSaveError = nil } }
            )) {
                Button("OK", role: .cancel) { adjustmentSaveError = nil }
            } message: {
                Text(adjustmentSaveError ?? "Try again.")
            }
            .task {
#if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-reconCalendar"), !didOpenDebugCalendar {
                    didOpenDebugCalendar = true
                    await Task.yield()
                    showsCalendar = true
                }
                if ProcessInfo.processInfo.arguments.contains("-reconPlanOverview"), !didOpenDebugPlanOverview {
                    didOpenDebugPlanOverview = true
                    await Task.yield()
                    showsPlanOverview = true
                }
#endif
            }
        }
    }

    private var planHeader: some View {
        ZStack {
            HStack(spacing: 5) {
                Circle()
                    .fill(ReconTheme.accentSoft)
                    .frame(width: 38, height: 38)
                    .overlay {
                        Text(profileInitial)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(ReconTheme.accentBright)
                    }
                Image(systemName: "bell")
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 40, height: 40)
                Spacer()
                Button { showsCalendar = true } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
            }

            Text("Your Plan")
                .font(.system(size: 16, weight: .bold))
        }
        .foregroundStyle(ReconMainChrome.primary)
        .padding(.top, 4)
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(planTitle)
                        .font(.system(size: 18, weight: .bold))
                        .lineLimit(2)
                    Text("Your end date: \(planEnd.formatted(.dateTime.month(.abbreviated).day().year()))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ReconMainChrome.secondary)
                }
                Spacer(minLength: 12)
                ReconCompactPlanShield(code: shieldCode)
                    .frame(width: 44, height: 50)
            }

            HStack(spacing: 7) {
                ForEach(0..<durationWeeks, id: \.self) { index in
                    Capsule()
                        .fill(index < currentWeek - 1 ? ReconTheme.accent : ReconMainChrome.border)
                        .frame(height: 6)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("TOTAL WEEKS")
                    .font(.system(size: 9, weight: .black))
                    .foregroundStyle(ReconMainChrome.secondary)
                Text("\(max(currentWeek - 1, 0))/\(durationWeeks)")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
            }
        }
        .padding(15)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }

    private func blockRecap(_ program: GeneratedWorkoutProgram) -> some View {
        let completedDays = Set(workoutSessions.filter {
            $0.completedAt != nil && $0.date >= planStart && $0.date < program.endDateExclusive
                && WorkoutPlanner.hasPlannedSession(on: $0.date, profile: profile.snapshot, program: program)
        }.map { PlanCalendarDay.string($0.date) })
        return VStack(alignment: .leading, spacing: 10) {
            Label("Training block finished", systemImage: "flag.checkered")
                .font(.headline)
            Text("\(completedDays.count) scheduled workout days logged across \(program.durationWeeks) weeks")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Plan your next block") { showsManagePlan = true }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var quickActions: some View {
        HStack(alignment: .top, spacing: 4) {
            PlanQuickAction(title: "Plan\nOverview", icon: "list.clipboard") { showsPlanOverview = true }
            PlanQuickAction(title: program?.hasFixedDates == true ? "View\nCalendar" : "Rearrange\nWorkouts", icon: "calendar.badge.clock") { showsCalendar = true }
            PlanQuickAction(title: "Connected\nApps", icon: "square.grid.2x2") { showsHealth = true }
            PlanQuickAction(title: "Manage\nPlan", icon: "slider.horizontal.3") { showsManagePlan = true }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }

    private var datedPlanAction: some View {
        Button { showsPlanImporter = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(ReconTheme.accentBright)
                VStack(alignment: .leading, spacing: 3) {
                    Text(program?.hasFixedDates == true ? "Update dated training plan" : "Add a dated training plan")
                        .font(.system(size: 14, weight: .bold))
                    Text("Put strength sessions beside fixed runs and other training.")
                        .font(.system(size: 11))
                        .foregroundStyle(ReconMainChrome.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ReconMainChrome.secondary)
            }
            .foregroundStyle(ReconMainChrome.primary)
            .padding(15)
            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func preparePlanImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let imported = try FixedDatePlanImporter.program(from: data, profileID: profile.id)
            guard !programRecords.contains(where: { $0.id == imported.id && $0.isActive }) else {
                planImportError = "This plan is already active."
                return
            }
            pendingPlanImport = imported
            confirmsPlanImport = true
        } catch {
            planImportError = error.localizedDescription
        }
    }

    private func installPlanImport() {
        guard let imported = pendingPlanImport else { return }
        do {
            try FixedDatePlanInstaller.install(imported, for: profile, records: programRecords, in: modelContext)
            pendingPlanImport = nil
            if case let .authenticated(userID, email) = auth.state, let client = auth.client {
                Task { await syncEngine.sync(userID: userID, email: email, client: client, modelContext: modelContext) }
            }
        } catch {
            modelContext.rollback()
            planImportError = error.localizedDescription
        }
    }

    private func shortenedSessionPreview(program: GeneratedWorkoutProgram, budget: Int) -> [String] {
        let profile = profile.snapshot
        return ReconPlanCalendar.daysInWeek(containing: nextWeekStart).compactMap { date in
            guard let scheduled = WorkoutPlanner.scheduledProgramSession(for: date, program: program, profile: profile) else { return nil }
            let currentBudget = program.blocks.first?.sessionBudgets?.last { $0.effectiveDay <= PlanCalendarDay.string(date) }
            let original = currentBudget.map { WorkoutPlanner.exercises(scheduled.session.exercises, fitting: $0.minutes) }
                ?? scheduled.session.exercises
            let updated = WorkoutPlanner.exercises(scheduled.session.exercises, fitting: budget)
            let removed = original.filter { exercise in !updated.contains { $0.slotID == exercise.slotID } }
            let oldSets = original.reduce(0) { $0 + $1.prescribedSets }
            let newSets = updated.reduce(0) { $0 + $1.prescribedSets }
            guard newSets < oldSets else { return nil }
            let details = removed.isEmpty
                ? "\(oldSets) → \(newSets) working sets"
                : "Remove \(removed.map(\.title).joined(separator: ", ")) · \(oldSets) → \(newSets) working sets"
            return "\(scheduled.session.title) · \(details)"
        }
    }

    private func weeklyAdjustmentCard(_ proposal: TrainingAdaptationProposal) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Label("Weekly adjustment", systemImage: "slider.horizontal.3")
                .font(.system(size: 10, weight: .black))
                .foregroundStyle(ReconTheme.accentBright)
                .textCase(.uppercase)

            Text(proposal.title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(ReconMainChrome.primary)
            Text(proposal.evidence)
                .font(.system(size: 12))
                .foregroundStyle(ReconMainChrome.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(proposal.proposedChange)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text("Effective \(nextWeekStart.formatted(.dateTime.weekday(.wide).month().day()))")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let program, let budget = proposal.proposedSessionMinutes {
                ForEach(shortenedSessionPreview(program: program, budget: budget), id: \.self) { change in
                    Text(change).font(.caption).foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Button("Not now") { decide(proposal, as: .dismissed) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ReconMainChrome.primary)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(ReconMainChrome.border, lineWidth: 1)
                    }

                Button("Use this change") { decide(proposal, as: .accepted) }
                    .accessibilityHint("Takes effect on \(nextWeekStart.formatted(.dateTime.weekday().month().day()))")
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ReconMainChrome.canvas)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(ReconMainChrome.primary, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
        .padding(15)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(ReconMainChrome.border.opacity(0.72), lineWidth: 1)
        }
    }

    private func decide(_ proposal: TrainingAdaptationProposal, as decision: TrainingAdjustmentDecision) {
        let effectiveDate = nextWeekStart
        modelContext.insert(
            TrainingPlanAdjustment(
                signature: proposal.signature,
                effectiveDate: effectiveDate,
                kind: proposal.kind,
                decision: decision,
                title: proposal.title,
                evidence: proposal.evidence,
                proposedChange: proposal.proposedChange,
                currentSessionMinutes: proposal.currentSessionMinutes,
                proposedSessionMinutes: proposal.proposedSessionMinutes,
                fromWeekday: proposal.fromWeekday,
                toWeekday: proposal.toWeekday
            )
        )
        do {
            try modelContext.save()
            UISelectionFeedbackGenerator().selectionChanged()
        } catch {
            adjustmentSaveError = "Your decision was not saved. Try again before leaving your plan."
        }
    }

    private var nextWeekStart: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today)
        let daysUntilMonday = (9 - weekday) % 7
        let offset = daysUntilMonday == 0 ? 7 : daysUntilMonday
        return calendar.date(byAdding: .day, value: offset, to: today) ?? today
    }

    private var weeks: some View {
        LazyVStack(spacing: 16) {
            ForEach(1...durationWeeks, id: \.self) { week in
                PlanWeekCard(
                    week: week,
                    startDate: Calendar.current.date(byAdding: .day, value: (week - 1) * 7, to: planStart) ?? planStart,
                    program: program,
                    profile: profile.snapshot,
                    completions: completions,
                    isCurrent: week == currentWeek,
                    openWorkout: { workoutDate = $0 }
                )
            }
        }
    }

    private var planTitle: String {
        if let program { return program.hasFixedDates ? program.splitName : program.programID.displayName }
        return switch (profile.snapshot.goal, profile.snapshot.experience) {
        case (.cut, .advanced): "Lean Strength — Experienced"
        case (.cut, _): "Lean Strength Plan"
        case (.bulk, .advanced): "Controlled Bulk — Experienced"
        case (.bulk, _): "Controlled Bulk Plan"
        }
    }

    private var shieldCode: String { program?.programID.badgeCode ?? (profile.snapshot.goal == .cut ? "LS" : "CB") }
    private var profileInitial: String { "R" }
}

private struct ReconWeekPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var profile: UserProfile
    @Binding var selectedDate: Date

    private var totalWeeks: Int { min(max(profile.snapshot.desiredTimelineWeeks ?? 8, 2), 52) }
    private var selectedWeek: Int { ReconPlanCalendar.weekNumber(for: selectedDate, start: profile.snapshot.planStartDate) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(1...totalWeeks, id: \.self) { week in
                        Button {
                            selectedDate = Calendar.current.date(
                                byAdding: .day,
                                value: (week - 1) * 7,
                                to: Calendar.current.startOfDay(for: profile.snapshot.planStartDate)
                            ) ?? selectedDate
                            dismiss()
                        } label: {
                            HStack {
                                Text("Week \(week)")
                                    .font(.system(size: 15))
                                    .foregroundStyle(ReconMainChrome.primary)
                                Spacer()
                                ZStack {
                                    Circle().stroke(ReconMainChrome.border, lineWidth: 2)
                                    if week == selectedWeek {
                                        Circle().fill(ReconMainChrome.primary).padding(3)
                                        Circle().fill(ReconMainChrome.header).frame(width: 7, height: 7)
                                    }
                                }
                                .frame(width: 24, height: 24)
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if week < totalWeeks {
                            Divider().overlay(ReconMainChrome.border)
                        }
                    }
                }
                .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16)
                .padding(.top, 16)
            }
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .navigationTitle("Choose week")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

private enum ReconPlanOverviewTab: String, CaseIterable, Identifiable {
    case structure = "Structure"
    case methodology = "Methodology"

    var id: Self { self }
}

private struct ReconPlanOverviewDetail: Identifiable {
    let id: String
    let title: String
    let summary: String
    let bullets: [String]
    let symbol: String
}

private struct ReconPlanOverviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var workoutHistory: [WorkoutSessionLog]
    @Query private var exerciseHistory: [ExercisePerformanceLog]
    @Query private var setHistory: [WorkoutSetLog]
    @AppStorage("recon.weightUnit") private var weightUnitRaw = "us"
    let profile: ProfileSnapshot
    let program: GeneratedWorkoutProgram?
    let planTitle: String
    let shieldCode: String

    @State private var selectedTab: ReconPlanOverviewTab = .structure
    @State private var selectedDetail: ReconPlanOverviewDetail?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                tabPicker

                ScrollView {
                    Group {
                        switch selectedTab {
                        case .structure:
                            structureContent
                        case .methodology:
                            methodologyContent
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)
            }
            .foregroundStyle(ReconMainChrome.primary)
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedDetail) { detail in
                ReconPlanOverviewDetailSheet(detail: detail)
            }
        }
    }

    private var header: some View {
        ZStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")

                Spacer()

                Color.clear.frame(width: 44, height: 44)
            }

            Text("Plan overview")
                .font(.system(size: 17, weight: .bold))
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
        .background(ReconMainChrome.canvas)
    }

    private var tabPicker: some View {
        HStack(spacing: 0) {
            ForEach(ReconPlanOverviewTab.allCases) { tab in
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(selectedTab == tab ? ReconMainChrome.primary : ReconMainChrome.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 60)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(selectedTab == tab ? ReconMainChrome.primary : .clear)
                                .frame(height: 3)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
            }
        }
        .background(ReconMainChrome.canvas)
        .overlay(alignment: .bottom) {
            Rectangle().fill(ReconMainChrome.border.opacity(0.65)).frame(height: 1)
        }
    }

    private var structureContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Learn about your plan")
                    .font(.system(size: 22, weight: .bold))
                Text("See how your training week is built and what each workout is designed to do.")
                    .font(.system(size: 15))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let program {
                    Text(program.hasFixedDates
                         ? "\(program.splitName) keeps \(program.blocks.flatMap(\.sessions).count) gym sessions beside \(program.blocks.flatMap { $0.externalActivities ?? [] }.count) fixed outside activities. Tap a date to see its exact target."
                         : "\(program.splitName) across \(program.trainingWeekdays.count) training days. Main lifts repeat so you can measure progress; supporting work and targets change between phases.")
                        .font(.footnote)
                        .foregroundStyle(ReconMainChrome.secondary)
                }
            }

            Divider().overlay(ReconMainChrome.border)

            if let program, !program.blocks.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Your \(program.durationWeeks)-week roadmap")
                        .font(.system(size: 18, weight: .bold))
                    Text(program.hasFixedDates
                         ? "Each date has its own sets, reps and starting loads. Outside activities stay on their original dates; log your actual lifting and adjust only when a target feels too hard."
                         : "Your weekly weights, sets and reps are planned from the start. Weights marked ‘planned’ follow your personalized progression forecast, including lighter recovery weeks. Completed workouts refine the targets as you go.")
                        .font(.footnote)
                        .foregroundStyle(ReconMainChrome.secondary)

                    ForEach(program.blocks) { block in
                        Button {
                            selectedDetail = blockDetail(block)
                        } label: {
                            HStack(alignment: .top, spacing: 13) {
                                Circle()
                                    .fill(block.isRecovery ? ReconTheme.success : ReconTheme.accent)
                                    .frame(width: 10, height: 10)
                                    .padding(.top, 5)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(block.title)
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(ReconMainChrome.primary)
                                    Text(weekRange(block))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(ReconTheme.accentBright)
                                    Text(block.doseSummary)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(ReconMainChrome.primary)
                                    Text(block.focus)
                                        .font(.system(size: 12))
                                        .foregroundStyle(ReconMainChrome.secondary)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(ReconMainChrome.secondary)
                                    .padding(.top, 5)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .stroke(ReconMainChrome.border.opacity(0.72), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().overlay(ReconMainChrome.border)
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("Your workout types")
                    .font(.system(size: 18, weight: .bold))

                ForEach(sessionDetails) { detail in
                    Button { selectedDetail = detail } label: {
                        HStack(spacing: 14) {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(ReconWorkoutIntensityScale.gradient(0.55))
                                .frame(width: 22, height: 22)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(detail.title)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(ReconMainChrome.primary)
                                    .lineLimit(1)
                                Text(detail.summary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(ReconMainChrome.secondary)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(ReconMainChrome.secondary)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 70)
                        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(ReconMainChrome.border.opacity(0.72), lineWidth: 1)
                        }
                    }
                    .buttonStyle(ReconElevatedCardButtonStyle())
                    .accessibilityHint("Shows the exercises in this workout")
                }
            }
        }
    }

    private var methodologyContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .center, spacing: 16) {
                ReconCompactPlanShield(code: shieldCode)
                    .frame(width: 72, height: 82)

                Text("Getting the most from your plan")
                    .font(.system(size: 22, weight: .bold))
                    .multilineTextAlignment(.center)

                Text("Training will not always go exactly to plan. Recon keeps the structure clear while giving you room to adjust without losing the purpose of the week.")
                    .font(.system(size: 15))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(ReconMainChrome.border.opacity(0.75), lineWidth: 1)
            }

            VStack(spacing: 0) {
                ForEach(Array(methodologyDetails.enumerated()), id: \.element.id) { index, detail in
                    Button { selectedDetail = detail } label: {
                        HStack(spacing: 14) {
                            Image(systemName: detail.symbol)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(ReconMainChrome.primary)
                                .frame(width: 26)

                            Text(detail.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(ReconMainChrome.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(ReconMainChrome.secondary)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 68)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < methodologyDetails.count - 1 {
                        Divider().overlay(ReconMainChrome.border.opacity(0.72)).padding(.leading, 56)
                    }
                }
            }
            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(ReconMainChrome.border.opacity(0.75), lineWidth: 1)
            }

            VStack(alignment: .leading, spacing: 7) {
                Text(planTitle)
                    .font(.system(size: 15, weight: .bold))
                Text(programRationale)
                    .font(.system(size: 13))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ReconMainChrome.card.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var sessionDetails: [ReconPlanOverviewDetail] {
        let currentWeek = program?.weekNumber(on: .now) ?? 1
        let sessions = program?.sessions(forWeek: currentWeek) ?? []
        guard !sessions.isEmpty else {
            let trainingPlan = WorkoutPlanner.trainingPlan(for: profile)
            let weekDays = ReconPlanCalendar.daysInWeek(containing: profile.planStartDate)
            let details = weekDays.compactMap { date -> ReconPlanOverviewDetail? in
                guard ReconPlanCalendar.isTrainingDay(
                    date,
                    weekdays: trainingPlan.gymWeekdays,
                    startingOn: profile.planStartDate
                ) else { return nil }
                let prescription = WorkoutPlanner.prescription(for: date, profile: profile)
                let exercises = prescription.items.filter(\.supportsSetLogging)
                return ReconPlanOverviewDetail(
                    id: prescription.id,
                    title: prescription.title,
                    summary: "\(exercises.count) exercises",
                    bullets: exercises.map { exercise in
                        let sets = exercise.prescribedSets ?? 0
                        return "\(exercise.title) · \(sets) × \(exercise.prescribedReps ?? 0) reps"
                    },
                    symbol: "dumbbell.fill"
                )
            }
            return details.isEmpty ? [defaultSessionDetail] : details
        }

        return sessions.map { session in
            ReconPlanOverviewDetail(
                id: session.id,
                title: session.title,
                summary: "\(session.exercises.count) exercises",
                bullets: session.exercises.map { exercise in
                    let item = program?.hasFixedDates == true
                        ? exercise.workoutItem
                        : TrainingProgressionEngine.prescribedItem(exercise.workoutItem, sessions: workoutHistory,
                                                                   exercises: exerciseHistory, sets: setHistory, on: .now)
                    return "\(exercise.title) · \(item.prescriptionSummary(unit: WorkoutWeightUnit(rawValue: weightUnitRaw) ?? .pounds))"
                },
                symbol: "dumbbell.fill"
            )
        }
    }

    private func weekRange(_ block: GeneratedProgramBlock) -> String {
        block.weekStart == block.weekEnd
            ? "Week \(block.weekStart)"
            : "Weeks \(block.weekStart)–\(block.weekEnd)"
    }

    private func blockDetail(_ block: GeneratedProgramBlock) -> ReconPlanOverviewDetail {
        ReconPlanOverviewDetail(
            id: block.id,
            title: block.title,
            summary: "\(weekRange(block)) · \(block.isRecovery ? "Recovery" : "Progression")",
            bullets: [block.focus] + block.sessions.map { session in
                let setCount = session.exercises.reduce(0) { $0 + $1.prescribedSets }
                return "\(session.title): \(session.exercises.count) exercises, \(setCount) working sets"
            } + (block.externalActivities ?? []).map { "\($0.title): \($0.sourceName) reference on \($0.scheduledDay)" },
            symbol: block.isRecovery ? "heart.text.square" : "chart.line.uptrend.xyaxis"
        )
    }

    private var methodologyDetails: [ReconPlanOverviewDetail] {
        [
            ReconPlanOverviewDetail(
                id: "rearranging",
                title: program?.hasFixedDates == true ? "Fixed schedule" : "Rearranging workouts",
                summary: program?.hasFixedDates == true ? "Follow your dated training calendar" : "Move training without losing the week",
                bullets: program?.hasFixedDates == true
                    ? ["Outside activities keep their original dates", "Open each gym date for its exact sets, reps and load", "If you miss a gym session, continue with the next dated session"]
                    : ["Keep a recovery day between demanding sessions when possible", "Avoid stacking missed sessions back-to-back", "Use the training calendar to review the whole week"],
                symbol: "calendar"
            ),
            ReconPlanOverviewDetail(
                id: "skipping",
                title: "Skipping workouts",
                summary: "Missing one session does not ruin a plan",
                bullets: ["Resume with the next scheduled workout", "Do not double your next session", "Consistency across weeks matters more than one perfect week"],
                symbol: "arrowshape.turn.up.forward"
            ),
            ReconPlanOverviewDetail(
                id: "difficulty",
                title: "Adjusting difficulty",
                summary: "Let performance guide progression",
                bullets: ["Complete the prescribed reps with good form", "Keep the target reps in reserve", "Reduce load when technique or recovery drops"],
                symbol: "slider.horizontal.3"
            ),
            ReconPlanOverviewDetail(
                id: "recovery",
                title: "Training around recovery",
                summary: "Hard work only pays off when you recover",
                bullets: ["Use rest days for light movement", "Prioritize sleep and regular meals", "Repeat or reduce a week when fatigue stays high"],
                symbol: "heart.text.square"
            ),
            ReconPlanOverviewDetail(
                id: "pause",
                title: "Pausing or rebuilding your plan",
                summary: "Your plan can change when life does",
                bullets: ["Pause when you cannot train for an extended period", "Update Manage Plan when equipment or availability changes", "Rebuild after a major goal or schedule change"],
                symbol: "pause.rectangle"
            )
        ]
    }

    private var defaultSessionDetail: ReconPlanOverviewDetail {
        ReconPlanOverviewDetail(
            id: "strength-session",
            title: "Strength session",
            summary: "Your scheduled workout",
            bullets: ["Follow the exercises in order", "Use controlled reps and the prescribed effort", "Log each completed set so progression stays accurate"],
            symbol: "dumbbell.fill"
        )
    }

    private var programRationale: String {
        guard let rationale = program?.rationale.trimmingCharacters(in: .whitespacesAndNewlines),
              !rationale.isEmpty else {
            return "Built around your goal, experience, available equipment and preferred training days."
        }
        return rationale
    }
}

private struct ReconPlanOverviewDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let detail: ReconPlanOverviewDetail

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image(systemName: detail.symbol)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(ReconTheme.accentBright)
                        .frame(width: 52, height: 52)
                        .background(ReconTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        Text(detail.title)
                            .font(.system(size: 24, weight: .bold))
                        Text(detail.summary)
                            .font(.system(size: 15))
                            .foregroundStyle(ReconMainChrome.secondary)
                    }

                    VStack(spacing: 0) {
                        ForEach(Array(detail.bullets.enumerated()), id: \.offset) { index, bullet in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(ReconTheme.accentBright)
                                    .padding(.top, 1)
                                Text(bullet)
                                    .font(.system(size: 15))
                                    .foregroundStyle(ReconMainChrome.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, 14)

                            if index < detail.bullets.count - 1 {
                                Divider().overlay(ReconMainChrome.border)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .padding(20)
            }
            .foregroundStyle(ReconMainChrome.primary)
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.bold)
                        .foregroundStyle(ReconTheme.accentBright)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct FixedDateTrainingCalendarView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var profile: UserProfile
    let program: GeneratedWorkoutProgram
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @State private var workoutDate: Date?

    private struct Entry: Identifiable {
        var id: String
        var day: String
        var title: String
        var detail: String
        var isRun: Bool
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(program.blocks) { block in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(block.title)
                                .font(.headline)
                                .padding(.horizontal, 16)
                                .padding(.top, 14)

                            ForEach(entries(in: block)) { entry in
                                if let date = PlanCalendarDay.date(entry.day, in: .current) {
                                    Button { workoutDate = date } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: entry.isRun ? "figure.run" : "dumbbell.fill")
                                                .foregroundStyle(entry.isRun ? ReconMainChrome.cardio : ReconTheme.accentBright)
                                                .frame(width: 24)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(entry.title)
                                                    .font(.subheadline.weight(.semibold))
                                                Text("\(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) · \(entry.detail)")
                                                    .font(.caption)
                                                    .foregroundStyle(ReconMainChrome.secondary)
                                            }
                                            Spacer()
                                            if isCompleted(date) {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .foregroundStyle(ReconMainChrome.success)
                                            } else {
                                                Image(systemName: "chevron.right")
                                                    .foregroundStyle(ReconMainChrome.secondary)
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .foregroundStyle(ReconMainChrome.primary)
                        .padding(.bottom, 10)
                        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding(16)
            }
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .navigationTitle(program.splitName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { workoutDate != nil },
                set: { if !$0 { workoutDate = nil } }
            )) {
                WorkoutView(profile: profile, date: workoutDate ?? .now, showsCloseButton: true)
            }
        }
    }

    private func entries(in block: GeneratedProgramBlock) -> [Entry] {
        let activities = block.externalActivities ?? []
        let activitiesByDay = Dictionary(activities.map { ($0.scheduledDay, $0) }, uniquingKeysWith: { first, _ in first })
        let workouts = program.blocks.lazy.flatMap(\.sessions).compactMap { session -> Entry? in
            guard let source = session.scheduledDay else { return nil }
            let day = program.blocks.first?.movedWorkoutDays?[source] ?? source
            guard let date = PlanCalendarDay.date(day, in: .current), block.contains(week: program.weekNumber(on: date)) else { return nil }
            let outside = activitiesByDay[day]
            return Entry(id: session.id, day: day,
                         title: outside.map { "\(session.title) + \($0.title)" } ?? session.title,
                         detail: outside.map { "\(session.exercises.count) exercises + \($0.sourceName)" }
                            ?? "\(session.exercises.count) exercises", isRun: false)
        }
        let workoutDays = Set(workouts.map(\.day))
        let runs = activities.filter { !workoutDays.contains($0.scheduledDay) }.map { activity in
            Entry(id: activity.id, day: activity.scheduledDay, title: activity.title,
                  detail: activity.distanceKilometers.map { distance in
                      "\(distance.formatted(.number.precision(.fractionLength(0...1)))) km · \(activity.sourceName) reference"
                  } ?? "\(activity.sourceName) reference", isRun: true)
        }
        return (Array(workouts) + runs).sorted { $0.day < $1.day }
    }

    private func isCompleted(_ date: Date) -> Bool {
        let prescription = WorkoutPlanner.prescription(for: date, profile: profile.snapshot, program: program)
        let items = WorkoutDayPlan(prescription: prescription).primaryItems
        return !items.isEmpty && items.allSatisfy { item in
            completions.contains {
                $0.status == .done && $0.itemID == item.id && Calendar.current.isDate($0.date, inSameDayAs: date)
            }
        }
    }
}

struct ReconTrainingCalendarView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var profile: UserProfile
    @Query(sort: \WorkoutProgramRecord.effectiveDate, order: .reverse) private var programRecords: [WorkoutProgramRecord]
    @State private var workoutDate: Date?
    @State private var draftWeekdays: Set<Int> = []
    @State private var originalWeekdays: Set<Int> = []
    @State private var didLoadSchedule = false
    @State private var saveError: String?
    @State private var pendingTargetWeekday: Int?

    private var program: GeneratedWorkoutProgram? {
        programRecords.first { $0.profileID == profile.id && $0.isActive }?.program
    }

    private var activeProgramRecord: WorkoutProgramRecord? {
        programRecords.first { $0.profileID == profile.id && $0.isActive }
    }

    private var planStart: Date { Calendar.current.startOfDay(for: program?.effectiveDate ?? profile.snapshot.planStartDate) }
    private var durationWeeks: Int { program?.durationWeeks ?? min(max(profile.snapshot.desiredTimelineWeeks ?? 8, 2), 52) }
    private var savedWeekdays: Set<Int> {
        WorkoutPlanner.resolvedTrainingWeekdays(profile: profile.snapshot, program: program)
    }
    private var weekdays: Set<Int> { didLoadSchedule ? draftWeekdays : savedWeekdays }
    private var currentWeek: Int { min(max(ReconPlanCalendar.weekNumber(for: .now, start: planStart), 1), durationWeeks) }
    private var hasScheduleChanges: Bool { didLoadSchedule && draftWeekdays != originalWeekdays }
    private var canSaveSchedule: Bool { draftWeekdays.count == originalWeekdays.count && !draftWeekdays.isEmpty }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                calendarHeader

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            ForEach(1...durationWeeks, id: \.self) { week in
                                weekEditor(week)
                                    .id(week)
                            }
                        }
                        .padding(.horizontal, 0)
                        .padding(.vertical, 14)
                    }
                    .scrollIndicators(.hidden)
                    .safeAreaInset(edge: .bottom) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.28)) {
                                proxy.scrollTo(currentWeek, anchor: .top)
                            }
                        } label: {
                            Label("Go to this week", systemImage: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .textCase(.uppercase)
                                .foregroundStyle(ReconMainChrome.canvas)
                                .padding(.horizontal, 22)
                                .frame(height: 44)
                                .background(ReconMainChrome.primary, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 8)
                        .background(ReconMainChrome.canvas.opacity(0.96))
                    }
                    .task {
                        loadScheduleIfNeeded()
                        await Task.yield()
                        proxy.scrollTo(currentWeek, anchor: .top)
                    }
                }
            }
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: Binding(
                get: { workoutDate != nil },
                set: { if !$0 { workoutDate = nil } }
            )) {
                WorkoutView(profile: profile, date: workoutDate ?? .now, showsCloseButton: true)
            }
            .alert("Could not save schedule", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "Try again.")
            }
            .confirmationDialog(
                "Move a workout",
                isPresented: Binding(
                    get: { pendingTargetWeekday != nil },
                    set: { if !$0 { pendingTargetWeekday = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = pendingTargetWeekday {
                    ForEach(sortedWeekdays(draftWeekdays), id: \.self) { source in
                        Button("Move \(weekdayName(source)) to \(weekdayName(target))") {
                            moveTrainingDay(from: source, to: target)
                        }
                    }
                }
                Button("Cancel", role: .cancel) { pendingTargetWeekday = nil }
            } message: {
                Text("Your plan keeps \(originalWeekdays.count) strength workouts per week. Choose the one to move.")
            }
        }
    }

    private var calendarHeader: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button { saveSchedule() } label: {
                        Text("Save")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(hasScheduleChanges && canSaveSchedule ? ReconTheme.accentBright : ReconMainChrome.primary)
                            .frame(width: 52, height: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(hasScheduleChanges && !canSaveSchedule)
                }

                Text("Training calendar")
                    .font(.system(size: 16, weight: .bold))
            }
            .foregroundStyle(ReconMainChrome.primary)
            .padding(.horizontal, 8)
            .padding(.bottom, 6)

            HStack(spacing: 12) {
                Text(Calendar.current.component(.weekday, from: .now).weekdayAbbreviation)
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(ReconMainChrome.secondary)
                Text(todayLabel)
                    .font(.system(size: 14))
                    .foregroundStyle(ReconMainChrome.secondary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(height: 36)
            .background(ReconMainChrome.card)
        }
        .background(ReconMainChrome.canvas)
        .overlay(alignment: .bottom) {
            Rectangle().fill(ReconMainChrome.border).frame(height: 1)
        }
    }

    private func weekEditor(_ week: Int) -> some View {
        let start = Calendar.current.date(byAdding: .day, value: (week - 1) * 7, to: planStart) ?? planStart
        let days = ReconPlanCalendar.daysInWeek(containing: start)
        let trainingDays = days.filter { day in
            if hasScheduleChanges && day >= ReconPlanCalendar.nextWeekStart() {
                return ReconPlanCalendar.isTrainingDay(day, weekdays: weekdays, startingOn: planStart)
            }
            return WorkoutPlanner.hasPlannedSession(on: day, profile: profile.snapshot, program: program)
        }

        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 9) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(weekRange(days))
                            .font(.system(size: 14, weight: .bold))
                        Text("WEEK \(week)")
                            .font(.system(size: 10, weight: .black))
                            .foregroundStyle(ReconMainChrome.header)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(ReconMainChrome.primary, in: Capsule())
                    }
                    Text("Total: \(trainingDays.count) workouts")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ReconMainChrome.secondary)
                }
                Spacer()
                Button { resetSchedule() } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(hasScheduleChanges ? ReconMainChrome.primary : ReconMainChrome.secondary)
                        .padding(.horizontal, 9)
                        .frame(height: 30)
                        .overlay { RoundedRectangle(cornerRadius: 5).stroke(ReconMainChrome.border, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                .disabled(!hasScheduleChanges)
            }
            .padding(12)

            Divider().overlay(ReconMainChrome.border)

            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                dayRow(day, sessionIndex: trainingDays.firstIndex(where: { Calendar.current.isDate($0, inSameDayAs: day) }))
                if index < days.count - 1 {
                    Divider().overlay(ReconMainChrome.border)
                }
            }
        }
        .background(ReconMainChrome.canvas)
        .overlay {
            RoundedRectangle(cornerRadius: 3)
                .stroke(week == currentWeek ? ReconMainChrome.primary : ReconMainChrome.border, lineWidth: week == currentWeek ? 1.5 : 1)
        }
    }

    private func dayRow(_ day: Date, sessionIndex: Int?) -> some View {
        HStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(ReconMainChrome.secondary)
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ReconMainChrome.primary)
            }
            .frame(width: 42)

            if let sessionIndex {
                Button { workoutDate = day } label: {
                    HStack(spacing: 0) {
                        Rectangle().fill(ReconTheme.accent).frame(width: 5)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hasScheduleChanges
                                ? sessionTitle(sessionIndex, on: day)
                                : WorkoutPlanner.prescription(for: day, profile: profile.snapshot, program: program).title)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(ReconMainChrome.primary)
                                .lineLimit(1)
                            Text("Strength")
                                .font(.system(size: 10))
                                .foregroundStyle(ReconMainChrome.secondary)
                        }
                        .padding(.horizontal, 9)
                    }
                    .frame(width: 168, height: 48, alignment: .leading)
                    .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 5))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        removeTrainingDay(day)
                    } label: {
                        Label("Remove recurring weekday", systemImage: "calendar.badge.minus")
                    }
                }
            }

            Spacer(minLength: 0)

            if sessionIndex == nil {
                Button { addTrainingDay(day) } label: {
                    Label("Add", systemImage: "plus")
                        .font(.system(size: 12))
                        .foregroundStyle(ReconMainChrome.secondary)
                        .frame(minWidth: 58, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add workout on \(day.formatted(.dateTime.weekday(.wide)))")
            } else {
                Menu {
                    Button(role: .destructive) {
                        removeTrainingDay(day)
                    } label: {
                        Label("Remove recurring weekday", systemImage: "calendar.badge.minus")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(ReconMainChrome.secondary)
                        .frame(width: 44, height: 44)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 66)
    }

    private func sessionTitle(_ index: Int, on date: Date) -> String {
        guard let sessions = program?.sessions, !sessions.isEmpty else {
            return WorkoutPlanner.prescription(for: date, profile: profile.snapshot).title
        }
        return sessions[index % sessions.count].title
    }

    private func weekRange(_ days: [Date]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        return "\(first.formatted(.dateTime.month(.abbreviated).day())) – \(last.formatted(.dateTime.month(.abbreviated).day()))"
    }

    private var todayLabel: String {
        ReconPlanCalendar.isTrainingDay(.now, weekdays: weekdays, startingOn: planStart) ? "Training day" : "Rest day"
    }

    private func loadScheduleIfNeeded() {
        guard !didLoadSchedule else { return }
        originalWeekdays = savedWeekdays
        draftWeekdays = savedWeekdays
        didLoadSchedule = true
    }

    private func addTrainingDay(_ date: Date) {
        loadScheduleIfNeeded()
        let target = Calendar.current.component(.weekday, from: date)
        guard !draftWeekdays.contains(target) else { return }
        if draftWeekdays.count >= originalWeekdays.count {
            pendingTargetWeekday = target
            return
        }
        draftWeekdays.insert(target)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func moveTrainingDay(from source: Int, to target: Int) {
        draftWeekdays.remove(source)
        draftWeekdays.insert(target)
        pendingTargetWeekday = nil
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func removeTrainingDay(_ date: Date) {
        loadScheduleIfNeeded()
        guard draftWeekdays.count > 1 else { return }
        draftWeekdays.remove(Calendar.current.component(.weekday, from: date))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func resetSchedule() {
        draftWeekdays = originalWeekdays
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func saveSchedule() {
        guard hasScheduleChanges else {
            dismiss()
            return
        }
        guard canSaveSchedule else { return }

        do {
            if let record = activeProgramRecord {
                try record.updateSchedule(draftWeekdays, baseline: originalWeekdays,
                                          effectiveDate: ReconPlanCalendar.nextWeekStart())
            }
            var snapshot = profile.snapshot
            snapshot.preferredTrainingWeekdays = draftWeekdays
            profile.apply(snapshot: snapshot)
            try modelContext.save()
            originalWeekdays = draftWeekdays
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } catch {
            modelContext.rollback()
            saveError = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func sortedWeekdays(_ weekdays: Set<Int>) -> [Int] {
        [2, 3, 4, 5, 6, 7, 1].filter(weekdays.contains)
    }

    private func weekdayName(_ weekday: Int) -> String {
        let symbols = Calendar.current.weekdaySymbols
        guard (1...symbols.count).contains(weekday) else { return "Workout" }
        return symbols[weekday - 1]
    }
}

private extension Int {
    var weekdayAbbreviation: String {
        let symbols = Calendar.current.shortWeekdaySymbols
        guard (1...symbols.count).contains(self) else { return "" }
        return symbols[self - 1].uppercased()
    }
}

struct ReconActivitiesView: View {
    @Bindable var profile: UserProfile
    var openReview: () -> Void
    @Query private var programs: [WorkoutProgramRecord]
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var sessions: [WorkoutSessionLog]
    @Query(sort: \HealthWorkoutRecord.startDate, order: .reverse) private var healthWorkouts: [HealthWorkoutRecord]
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \DailyActivitySummary.date, order: .reverse) private var activitySummaries: [DailyActivitySummary]
    @Query(sort: \PlanRevision.effectiveDate, order: .forward) private var planRevisions: [PlanRevision]
    @State private var showsWorkout = false
    @State private var selectedActivityDetail: ActivityDetailDestination?
    private let minimumTrackedSteps = 1_000

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    activitiesHeader

                    Button(action: openReview) {
                        Label("Weekly review and check-ins", systemImage: "chart.line.uptrend.xyaxis")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        selectedActivityDetail = .training
                    } label: {
                        ActivityContributionCard(
                            title: "Workouts",
                            subtitle: "Your last 20 weeks",
                            dailyActivity: dailyActivity,
                            accentColor: ReconTheme.accentBright,
                            highlightText: weeklyPlanSummary,
                            highlightIcon: "calendar.badge.checkmark",
                            primaryValue: "\(trainingActiveDays)",
                            primaryLabel: "ACTIVE DAYS",
                            secondaryValue: "\(trainingCount)",
                            secondaryLabel: "WORKOUTS"
                        )
                    }
                    .buttonStyle(ReconElevatedCardButtonStyle())
                    .accessibilityHint("Opens training history")

                    Button {
                        selectedActivityDetail = .steps
                    } label: {
                        ActivityContributionCard(
                            title: "Steps",
                            subtitle: "Your last 20 weeks",
                            dailyActivity: dailyStepLevels,
                            accentColor: Color(red: 0.93, green: 0.08, blue: 0.18),
                            highlightText: stepAverageText,
                            highlightIcon: "figure.walk",
                            primaryValue: "\(trackedStepDays)",
                            primaryLabel: "DAYS TRACKED",
                            secondaryValue: "\(stepGoalDays)",
                            secondaryLabel: "GOAL DAYS"
                        )
                    }
                    .buttonStyle(ReconElevatedCardButtonStyle())
                    .accessibilityHint("Opens step history")

                    if recentActivities.isEmpty {
                        ContentUnavailableView {
                            Label("No activities yet", systemImage: "dumbbell")
                        } description: {
                            Text("Completed Recon workouts and Apple Health sessions will appear here.")
                        } actions: {
                            Button("Start a workout") { showsWorkout = true }
                                .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    } else {
                        Text("Recent training")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ReconMainChrome.primary)
                            .padding(.top, 2)

                        VStack(spacing: 0) {
                            ForEach(Array(recentActivities.prefix(12).enumerated()), id: \.element.id) { index, activity in
                                ActivityHistoryRow(activity: activity)
                                if index < min(recentActivities.count, 12) - 1 {
                                    Divider()
                                        .overlay(ReconMainChrome.border.opacity(0.7))
                                        .padding(.leading, 58)
                                }
                            }
                        }
                        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 34)
            }
            .scrollIndicators(.hidden)
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: $showsWorkout) {
                WorkoutView(profile: profile, date: .now, showsCloseButton: true)
            }
            .sheet(item: $selectedActivityDetail) { destination in
                ActivityDetailSheet(
                    destination: destination,
                    recentActivities: recentActivities,
                    dailySteps: dailySteps,
                    dailyStepTarget: dailyStepTarget,
                    minimumTrackedSteps: minimumTrackedSteps
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var activitiesHeader: some View {
        ZStack {
            HStack(spacing: 5) {
                Spacer()
                Button { showsWorkout = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
            }

            Text("Progress")
                .font(.headline)
        }
        .foregroundStyle(ReconMainChrome.primary)
    }

    private var dailyActivity: [Date: Int] {
        let calendar = Calendar.current
        var values: [Date: Int] = [:]

        for session in sessions where session.completedAt != nil {
            values[calendar.startOfDay(for: session.date), default: 0] += 3
        }
        for workout in healthWorkouts {
            values[calendar.startOfDay(for: workout.startDate), default: 0] += 2
        }

        let completionDays = Dictionary(grouping: completions.filter { $0.status == .done }) {
            calendar.startOfDay(for: $0.date)
        }
        for (day, records) in completionDays where values[day] == nil {
            values[day] = min(max(records.count, 1), 4)
        }
#if DEBUG
        for (day, level) in sampleDailyActivity(calendar: calendar) where values[day] == nil {
            values[day] = level
        }
#endif
        return values
    }

    private func sampleDailyActivity(calendar: Calendar) -> [Date: Int] {
        let today = calendar.startOfDay(for: .now)
        let samples: [(daysAgo: Int, level: Int)] = [
            (0, 4), (1, 2), (2, 3), (4, 1), (7, 3), (10, 2),
            (14, 4), (18, 2), (21, 3), (25, 1), (29, 4), (34, 2),
            (39, 3), (45, 1), (51, 4), (58, 2), (64, 3), (72, 1),
            (79, 4), (87, 2), (96, 3), (106, 1), (117, 4), (129, 2)
        ]

        return Dictionary(uniqueKeysWithValues: samples.compactMap { sample in
            calendar.date(byAdding: .day, value: -sample.daysAgo, to: today).map {
                (calendar.startOfDay(for: $0), sample.level)
            }
        })
    }

    private var dailySteps: [Date: Int] {
        let calendar = Calendar.current
        var values: [Date: Int] = [:]
        for summary in activitySummaries where summary.hasStepData {
            let day = calendar.startOfDay(for: summary.date)
            values[day] = max(values[day] ?? 0, summary.steps)
        }
#if DEBUG
        for (day, steps) in sampleDailySteps(calendar: calendar) where values[day] == nil {
            values[day] = steps
        }
#endif
        return values
    }

    private var dailyStepLevels: [Date: Int] {
        let fallbackTarget = defaultDailyStepTarget
        return dailySteps.reduce(into: [Date: Int]()) { levels, entry in
            let (date, steps) = entry
            guard steps >= minimumTrackedSteps else { return }
            let target = stepTarget(on: date, fallback: fallbackTarget)
            let progress = Double(steps) / Double(target)
            levels[date] = switch progress {
            case 1...: 4
            case 0.75..<1: 3
            case 0.5..<0.75: 2
            default: 1
            }
        }
    }

    private var dailyStepTarget: Int {
        stepTarget(on: .now, fallback: defaultDailyStepTarget)
    }

    private var defaultDailyStepTarget: Int {
        max(WorkoutPlanner.trainingPlan(for: profile.snapshot).dailyStepTarget, 1)
    }

    private func stepTarget(on date: Date, fallback: Int) -> Int {
        guard let revision = ProgressEngine.activeRevision(on: date, revisions: planRevisions),
              revision.dailyStepTarget > 0 else {
            return max(fallback, 1)
        }
        return revision.dailyStepTarget
    }

    private func sampleDailySteps(calendar: Calendar) -> [Date: Int] {
        let today = calendar.startOfDay(for: .now)
        let samples: [(daysAgo: Int, steps: Int)] = [
            (0, 8_740), (1, 10_320), (2, 6_880), (3, 9_410), (5, 7_260), (6, 11_540),
            (8, 5_940), (10, 8_110), (12, 10_870), (15, 7_760), (18, 9_980), (21, 6_430),
            (25, 8_660), (29, 11_210), (34, 7_020), (39, 9_340), (45, 5_880), (51, 10_490),
            (58, 8_240), (66, 6_760), (74, 9_770), (83, 11_060), (93, 7_490), (104, 8_930),
            (116, 6_210), (129, 10_140), (145, 7_870), (162, 9_560), (181, 5_740), (203, 8_390),
            (226, 10_760), (251, 6_950), (278, 9_120), (307, 7_580), (336, 11_330), (360, 8_020)
        ]

        return Dictionary(uniqueKeysWithValues: samples.compactMap { sample in
            calendar.date(byAdding: .day, value: -sample.daysAgo, to: today).map {
                (calendar.startOfDay(for: $0), sample.steps)
            }
        })
    }

    private var rangeStart: Date {
        Calendar.current.date(
            byAdding: .day,
            value: -139,
            to: Calendar.current.startOfDay(for: .now)
        ) ?? .distantPast
    }

    private var trainingActiveDays: Int {
        dailyActivity.filter { $0.key >= rangeStart && $0.value > 0 }.count
    }

    private var trainingCount: Int {
        sessions.filter { $0.completedAt != nil && $0.date >= rangeStart }.count
            + healthWorkouts.filter { $0.startDate >= rangeStart }.count
    }

    private var visibleSteps: [Int] {
        dailySteps.filter { $0.key >= rangeStart && $0.value >= minimumTrackedSteps }.map(\.value)
    }

    private var trackedStepDays: Int {
        visibleSteps.count
    }

    private var stepGoalDays: Int {
        visibleSteps.filter { $0 >= dailyStepTarget }.count
    }

    private var stepAverageText: String {
        guard !visibleSteps.isEmpty else { return "No data" }
        let average = visibleSteps.reduce(0, +) / visibleSteps.count
        return String(format: "%.1fK avg", Double(average) / 1_000)
    }

    private var weeklyPlanSummary: String {
        let calendar = Calendar.current
        let dates = ReconPlanCalendar.daysInWeek(containing: .now)
        let planned = dates.filter { date in
            WorkoutPlanner.hasPlannedSession(on: date, profile: profile.snapshot,
                program: WorkoutProgramRecord.program(on: date, profileID: profile.id, records: programs))
        }
        let completed = planned.filter { date in
            sessions.contains { $0.completedAt != nil && calendar.isDate($0.date, inSameDayAs: date) }
        }.count
        return planned.isEmpty ? "No sessions planned" : "\(completed) of \(planned.count) planned this week"
    }

    private var recentActivities: [ActivityHistoryItem] {
        let recon = sessions.map { session in
            let duration = session.completedAt.map {
                max(Int($0.timeIntervalSince(session.startedAt) / 60), 1)
            }
            return ActivityHistoryItem(
                id: "recon-\(session.id.uuidString)",
                date: session.date,
                title: session.title,
                detail: session.completedAt == nil ? "In progress" : "Recon workout",
                duration: duration,
                isComplete: session.completedAt != nil,
                source: "Recon"
            )
        }
        let health = healthWorkouts.map {
            ActivityHistoryItem(
                id: "health-\($0.id.uuidString)",
                date: $0.startDate,
                title: $0.title,
                detail: $0.sourceName,
                duration: Int($0.durationMinutes.rounded()),
                isComplete: true,
                source: "Apple Health"
            )
        }
        return Array((recon + health).sorted { $0.date > $1.date }.prefix(80))
    }
}

private struct ActivityHistoryItem: Identifiable {
    var id: String
    var date: Date
    var title: String
    var detail: String
    var duration: Int?
    var isComplete: Bool
    var source: String
}

private enum ActivityDetailDestination: String, Identifiable {
    case training
    case steps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .training: "Workout history"
        case .steps: "Step history"
        }
    }
}

private struct ActivityDetailSheet: View {
    @Environment(\.dismiss) private var dismiss

    let destination: ActivityDetailDestination
    let recentActivities: [ActivityHistoryItem]
    let dailySteps: [Date: Int]
    let dailyStepTarget: Int
    let minimumTrackedSteps: Int

    private var stepDays: [(date: Date, steps: Int)] {
        dailySteps
            .filter { $0.value >= minimumTrackedSteps }
            .map { (date: $0.key, steps: $0.value) }
            .sorted { $0.date > $1.date }
    }

    private var completedActivities: [ActivityHistoryItem] {
        recentActivities.filter(\.isComplete)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    explanation

                    Text(destination == .training ? "Recent workouts" : "Recent days")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(ReconMainChrome.primary)

                    if destination == .training {
                        trainingHistory
                    } else {
                        stepHistory
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(ReconMainChrome.canvas.ignoresSafeArea())
            .navigationTitle(destination.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ReconTheme.accentBright)
                }
            }
        }
    }

    private var explanation: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: destination == .training ? "dumbbell.fill" : "figure.walk")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(destination == .training ? ReconTheme.accentBright : Color(red: 0.93, green: 0.08, blue: 0.18))
                .frame(width: 34, height: 34)
                .background(ReconMainChrome.canvas.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(destination == .training ? "Workouts only" : "Daily movement")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ReconMainChrome.primary)
                Text(explanationText)
                    .font(.system(size: 12))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(ReconMainChrome.border.opacity(0.8), lineWidth: 1)
        }
    }

    private var explanationText: String {
        switch destination {
        case .training:
            "Completed Recon and Apple Health workouts appear here. Weekly adherence counts completed sessions on your Recon schedule."
        case .steps:
            "A day appears after \(minimumTrackedSteps.formatted()) steps. The red deepens as you approach your \(dailyStepTarget.formatted())-step goal. Steps stay separate from training credit."
        }
    }

    @ViewBuilder
    private var trainingHistory: some View {
        if completedActivities.isEmpty {
            ContentUnavailableView("No workouts yet", systemImage: "dumbbell")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(completedActivities.prefix(20).enumerated()), id: \.element.id) { index, activity in
                    ActivityHistoryRow(activity: activity)
                    if index < min(completedActivities.count, 20) - 1 {
                        Divider()
                            .overlay(ReconMainChrome.border.opacity(0.7))
                            .padding(.leading, 58)
                    }
                }
            }
            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    @ViewBuilder
    private var stepHistory: some View {
        if stepDays.isEmpty {
            ContentUnavailableView("No tracked days yet", systemImage: "figure.walk")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(stepDays.prefix(30).enumerated()), id: \.element.date) { index, day in
                    StepHistoryRow(date: day.date, steps: day.steps, target: dailyStepTarget)
                    if index < min(stepDays.count, 30) - 1 {
                        Divider()
                            .overlay(ReconMainChrome.border.opacity(0.7))
                            .padding(.leading, 52)
                    }
                }
            }
            .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

private struct StepHistoryRow: View {
    let date: Date
    let steps: Int
    let target: Int

    private var progress: Double {
        min(max(Double(steps) / Double(max(target, 1)), 0), 1)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                Text(date, format: .dateTime.month(.abbreviated))
                    .font(.system(size: 9, weight: .black))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .textCase(.uppercase)
                Text(date, format: .dateTime.day())
                    .font(.system(size: 17, weight: .bold).monospacedDigit())
                    .foregroundStyle(ReconMainChrome.primary)
            }
            .frame(width: 40)

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("\(steps.formatted()) steps")
                        .font(.system(size: 14, weight: .bold).monospacedDigit())
                        .foregroundStyle(ReconMainChrome.primary)
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(ReconMainChrome.secondary)
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(ReconMainChrome.border.opacity(0.65))
                        Capsule()
                            .fill(Color(red: 0.93, green: 0.08, blue: 0.18))
                            .frame(width: proxy.size.width * progress)
                    }
                }
                .frame(height: 5)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 68)
    }
}

private struct ActivityContributionCard: View {
    let title: String
    let subtitle: String
    let dailyActivity: [Date: Int]
    let accentColor: Color
    let highlightText: String
    let highlightIcon: String
    let primaryValue: String
    let primaryLabel: String
    let secondaryValue: String
    let secondaryLabel: String

    private let calendar = Calendar.current
    private let weekCount = 20
    private let cellSpacing: CGFloat = 3

    private var currentWeekStart: Date {
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today)
        let daysSinceMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
    }

    private var weekStarts: [Date] {
        (0..<weekCount).compactMap {
            calendar.date(byAdding: .weekOfYear, value: $0 - (weekCount - 1), to: currentWeekStart)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(ReconMainChrome.secondary)
                }
                Spacer()
                HStack(spacing: 7) {
                    Label(highlightText, systemImage: highlightIcon)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(accentColor)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ReconMainChrome.secondary)
                }
            }

            monthLabels
            contributionGrid

            HStack(spacing: 0) {
                metric(value: primaryValue, label: primaryLabel)
                Divider().frame(height: 30).overlay(ReconMainChrome.border)
                metric(value: secondaryValue, label: secondaryLabel)
                Divider().frame(height: 30).overlay(ReconMainChrome.border)
                intensityLegend
            }
        }
        .foregroundStyle(ReconMainChrome.primary)
        .padding(16)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(ReconMainChrome.border.opacity(0.85), lineWidth: 1)
        }
    }

    private var monthLabels: some View {
        HStack {
            Text(weekStarts.first ?? .now, format: .dateTime.month(.abbreviated))
            Spacer()
            Text(weekStarts[weekCount / 2], format: .dateTime.month(.abbreviated))
            Spacer()
            Text(weekStarts.last ?? .now, format: .dateTime.month(.abbreviated))
        }
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(ReconMainChrome.secondary)
        .padding(.leading, 17)
    }

    private var contributionGrid: some View {
        GeometryReader { proxy in
            let labelsWidth: CGFloat = 12
            let labelsToGridSpacing: CGFloat = 5
            let available = max(
                proxy.size.width
                    - labelsWidth
                    - labelsToGridSpacing
                    - (CGFloat(weekCount - 1) * cellSpacing),
                0
            )
            let cell = floor(available / CGFloat(weekCount))
            let contentWidth = labelsWidth
                + labelsToGridSpacing
                + (CGFloat(weekCount) * cell)
                + (CGFloat(weekCount - 1) * cellSpacing)

            HStack(alignment: .top, spacing: labelsToGridSpacing) {
                VStack(alignment: .leading, spacing: cellSpacing) {
                    dayLabel("M", cell: cell)
                    dayLabel("T", cell: cell)
                    dayLabel("W", cell: cell)
                    dayLabel("T", cell: cell)
                    dayLabel("F", cell: cell)
                    dayLabel("S", cell: cell)
                    dayLabel("S", cell: cell)
                }
                .frame(width: labelsWidth, alignment: .leading)

                HStack(spacing: cellSpacing) {
                    ForEach(weekStarts, id: \.self) { weekStart in
                        VStack(spacing: cellSpacing) {
                            ForEach(0..<7, id: \.self) { offset in
                                let day = calendar.date(byAdding: .day, value: offset, to: weekStart) ?? weekStart
                                contributionCell(for: day, size: cell)
                            }
                        }
                    }
                }
            }
            .frame(width: contentWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 132)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) activity calendar, \(primaryValue) \(primaryLabel.lowercased())")
    }

    private func dayLabel(_ text: String, cell: CGFloat) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(ReconMainChrome.secondary)
            .frame(height: cell)
    }

    private func contributionCell(for date: Date, size: CGFloat) -> some View {
        let day = calendar.startOfDay(for: date)
        let level = dailyActivity[day] ?? 0
        let isFuture = day > calendar.startOfDay(for: .now)
        return RoundedRectangle(cornerRadius: 2.5)
            .fill(fillColor(level: isFuture ? 0 : level))
            .frame(width: size, height: size)
            .overlay {
                if calendar.isDateInToday(day) {
                    RoundedRectangle(cornerRadius: 2.5)
                        .stroke(ReconMainChrome.primary.opacity(0.85), lineWidth: 1)
                }
            }
    }

    private func fillColor(level: Int) -> Color {
        switch level {
        case 1: accentColor.opacity(0.28)
        case 2: accentColor.opacity(0.48)
        case 3: accentColor.opacity(0.70)
        case 4...: accentColor
        default: ReconMainChrome.border.opacity(0.52)
        }
    }

    private func metric(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .bold).monospacedDigit())
            Text(label)
                .font(.system(size: 8, weight: .black))
                .foregroundStyle(ReconMainChrome.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var intensityLegend: some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(fillColor(level: level))
                        .frame(width: 9, height: 9)
                }
            }
            Text("INTENSITY")
                .font(.system(size: 8, weight: .black))
                .foregroundStyle(ReconMainChrome.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ActivityHistoryRow: View {
    let activity: ActivityHistoryItem

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(activity.date, format: .dateTime.month(.abbreviated))
                    .font(.system(size: 9, weight: .black))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .textCase(.uppercase)
                Text(activity.date, format: .dateTime.day())
                    .font(.system(size: 17, weight: .bold).monospacedDigit())
            }
            .frame(width: 40)

            Rectangle()
                .fill(activity.isComplete ? ReconTheme.accent : ReconMainChrome.secondary)
                .frame(width: 3, height: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(activity.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ReconMainChrome.primary)
                Text([activity.detail, activity.duration.map { "\($0) min" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(ReconMainChrome.secondary)
            }
            Spacer()
            Image(systemName: activity.isComplete ? "checkmark.circle.fill" : "clock.fill")
                .font(.system(size: 16))
                .foregroundStyle(activity.isComplete ? ReconTheme.success : ReconMainChrome.secondary)
        }
        .padding(.horizontal, 12)
        .frame(height: 66)
    }
}

private struct ReconWeekHeader: View {
    @Binding var selectedDate: Date
    var openProfile: () -> Void
    var openNotifications: () -> Void
    var openWeekPicker: () -> Void
    var openCalendar: () -> Void
    @State private var weekAnchorDate: Date
    @State private var visibleWeekOffset: Int
    @State private var isMonthExpanded: Bool
    @State private var displayedMonthStart: Date
    @State private var cachedMonthWeeks: [[Date]]
    private let profileSnapshot: ProfileSnapshot
    private let planStartDate: Date
    private let totalWeeks: Int
    private let trainingWeekdays: Set<Int>
    private let workoutIntensities: [Int: Double]
    private let program: GeneratedWorkoutProgram?

    private var isShowingToday: Bool { Calendar.current.isDateInToday(selectedDate) }
    private let collapsedCalendarHeight: CGFloat = 88
    private let monthWeekRowHeight: CGFloat = 57
    private static let weekdaySymbols = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

    init(
        profile: UserProfile,
        program: GeneratedWorkoutProgram?,
        selectedDate: Binding<Date>,
        openProfile: @escaping () -> Void,
        openNotifications: @escaping () -> Void,
        openWeekPicker: @escaping () -> Void,
        openCalendar: @escaping () -> Void
    ) {
        self._selectedDate = selectedDate
        self.openProfile = openProfile
        self.openNotifications = openNotifications
        self.openWeekPicker = openWeekPicker
        self.openCalendar = openCalendar

        let snapshot = profile.snapshot
        self.profileSnapshot = snapshot
        let trainingWeekdays = WorkoutPlanner.resolvedTrainingWeekdays(profile: snapshot, program: program)
        self.planStartDate = program?.effectiveDate ?? snapshot.planStartDate
        self.totalWeeks = program?.durationWeeks ?? min(max(snapshot.desiredTimelineWeeks ?? 8, 2), 52)
        self.trainingWeekdays = trainingWeekdays
        self.program = program
        self.workoutIntensities = Self.makeWorkoutIntensities(
            program: program,
            trainingWeekdays: trainingWeekdays
        )

        let initialDate = Calendar.current.startOfDay(for: selectedDate.wrappedValue)
        let initialWeek = ReconPlanCalendar.daysInWeek(containing: initialDate).first ?? initialDate
        let initialMonthStart = Self.monthStart(containing: initialDate)
        self._weekAnchorDate = State(initialValue: initialWeek)
        self._visibleWeekOffset = State(initialValue: 0)
        self._displayedMonthStart = State(initialValue: initialMonthStart)
        self._cachedMonthWeeks = State(initialValue: Self.makeMonthWeeks(containing: initialDate))
#if DEBUG
        self._isMonthExpanded = State(initialValue: ProcessInfo.processInfo.arguments.contains("-reconExpandedMonth"))
#else
        self._isMonthExpanded = State(initialValue: false)
#endif
    }

    var body: some View {
        ZStack(alignment: .top) {
            headerSurface

            calendarPullHandle
                .offset(y: headerSurfaceHeight - 5)
        }
        .frame(maxWidth: .infinity)
        .frame(height: headerSurfaceHeight + 27, alignment: .top)
        .foregroundStyle(ReconMainChrome.primary)
    }

    private var headerSurface: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 0) {
                    Button(action: openProfile) {
                        ReconProfileOutlineIcon()
                            .frame(width: 36, height: 44)
                    }
                    .buttonStyle(.plain)

                    Button(action: openNotifications) {
                        Image(systemName: "bell")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 36, height: 44)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if isShowingToday {
                        Color.clear
                            .frame(width: 32, height: 44)
                            .accessibilityHidden(true)
                    } else {
                        Button {
                            selectedDate = Calendar.current.startOfDay(for: .now)
                        } label: {
                            ReconTodayCalendarIcon(day: Calendar.current.component(.day, from: .now))
                                .frame(width: 32, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Go to today")
                    }

                    Button(action: openCalendar) {
                        Image(systemName: "calendar")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(ReconMainChrome.primary)
                            .frame(width: 32, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open training calendar")
                }
                .padding(.horizontal, -8)

                Button(action: openWeekPicker) {
                    HStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .stroke(ReconMainChrome.border, lineWidth: 3.5)
                            Circle()
                                .trim(from: 0, to: weekProgress)
                                .stroke(ReconTheme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 20, height: 20)

                        Text("Week \(weekNumber)/\(totalWeeks)")
                            .font(.system(size: 14, weight: .bold))
                            .fixedSize()

                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .black))
                            .foregroundStyle(ReconMainChrome.secondary)
                    }
                    .frame(width: 132, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Week \(weekNumber) of \(totalWeeks)")
            }

            Group {
                if isMonthExpanded {
                    fullMonthCalendar
                } else {
                    compactWeekCalendar
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: currentCalendarHeight, alignment: .top)
            .clipped()
            .onChange(of: selectedDate) { _, newDate in
                refreshMonthCache(ifNeededFor: newDate)
                let destination = weekOffset(containing: newDate)
                guard destination != visibleWeekOffset else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if (-26...26).contains(destination) {
                        visibleWeekOffset = destination
                    } else {
                        weekAnchorDate = ReconPlanCalendar.daysInWeek(containing: newDate).first ?? newDate
                        visibleWeekOffset = 0
                    }
                }
            }
        }
        .foregroundStyle(ReconMainChrome.primary)
        .padding(.horizontal, 16)
        .padding(.top, 1)
        .padding(.bottom, 8)
        .background(ReconMainChrome.header)
        .clipShape(.rect(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
        .frame(height: headerSurfaceHeight, alignment: .top)
        .clipped()
    }

    private var weekNumber: Int { ReconPlanCalendar.weekNumber(for: selectedDate, start: planStartDate) }
    private var weekProgress: Double { min(Double(max(weekNumber, 0)) / Double(totalWeeks), 1) }

    private var expandedCalendarHeight: CGFloat {
        45
            + 32
            + CGFloat(monthWeeks.count) * monthWeekRowHeight
            + CGFloat(max(monthWeeks.count - 1, 0))
    }

    private var headerSurfaceHeight: CGFloat {
        53 + currentCalendarHeight
    }

    private var currentCalendarHeight: CGFloat {
        isMonthExpanded ? expandedCalendarHeight : collapsedCalendarHeight
    }

    private var calendarPullHandle: some View {
        ZStack(alignment: .top) {
            ReconWeekHeaderTabShape()
                .fill(ReconMainChrome.header)
                .frame(width: 92, height: 13)

            Capsule()
                .fill(ReconMainChrome.secondary.opacity(0.72))
                .frame(width: 50, height: 4)
                .padding(.top, 3)
        }
        .frame(width: 124, height: 32, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture {
            setMonthExpanded(!isMonthExpanded)
        }
        .gesture(calendarPullGesture)
        .accessibilityElement()
        .accessibilityLabel(isMonthExpanded ? "Collapse month calendar" : "Expand month calendar")
        .accessibilityHint("Tap or drag vertically")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            setMonthExpanded(!isMonthExpanded)
        }
    }

    private var calendarPullGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .local)
            .onEnded { value in
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                let projectedDistance = abs(value.predictedEndTranslation.height) > abs(value.translation.height)
                    ? value.predictedEndTranslation.height
                    : value.translation.height
                guard abs(projectedDistance) >= 24 else { return }
                setMonthExpanded(projectedDistance > 0)
            }
    }

    private func setMonthExpanded(_ expanded: Bool) {
        guard expanded != isMonthExpanded else { return }
        withAnimation(.easeOut(duration: 0.18)) {
            isMonthExpanded = expanded
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private var compactWeekCalendar: some View {
        VStack(spacing: 7) {
            fixedWeekdayHeader
            weekPager
        }
        .padding(.horizontal, -16)
        .padding(.top, 8)
        .frame(height: collapsedCalendarHeight, alignment: .top)
        .accessibilityHint("Swipe the date numbers left or right to change week")
    }

    private var fixedWeekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(Self.weekdaySymbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(ReconMainChrome.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 12)
            }
        }
        .accessibilityHidden(true)
    }

    private var weekPager: some View {
        TabView(selection: $visibleWeekOffset) {
            ForEach(-26...26, id: \.self) { offset in
                // Keep paging identities stable, but only calculate/render the visible
                // week and its neighbours rather than 371 date cells on every drag.
                Group {
                    if abs(offset - visibleWeekOffset) <= 1 {
                        weekDateRow(for: offset)
                    } else {
                        Color.clear
                    }
                }
                .tag(offset)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: 52)
        .onChange(of: visibleWeekOffset) { oldValue, newValue in
            guard oldValue != newValue else { return }
            commitVisibleWeek()
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private var fullMonthCalendar: some View {
        VStack(spacing: 0) {
            Text(displayedMonthStart.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 15, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 45, alignment: .center)

            HStack(spacing: 0) {
                ForEach(Self.weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ReconMainChrome.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                }
            }
            .padding(.horizontal, -16)
            .accessibilityHidden(true)

            ForEach(Array(monthWeeks.enumerated()), id: \.element) { index, week in
                HStack(spacing: 0) {
                    ForEach(week, id: \.self) { day in
                        monthDayCell(day)
                    }
                }
                .frame(height: monthWeekRowHeight)
                .padding(.horizontal, -16)

                if index < monthWeeks.count - 1 {
                    Rectangle()
                        .fill(ReconMainChrome.border.opacity(0.62))
                        .frame(height: 1)
                }
            }
        }
        .frame(height: expandedCalendarHeight, alignment: .top)
    }

    private var monthWeeks: [[Date]] {
        cachedMonthWeeks
    }

    private static func monthStart(containing date: Date) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }

    private static func makeMonthWeeks(containing date: Date) -> [[Date]] {
        let calendar = Calendar.current
        let monthStart = monthStart(containing: date)
        guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart),
              let monthEnd = calendar.date(byAdding: .day, value: -1, to: nextMonth) else { return [] }
        let gridStart = ReconPlanCalendar.daysInWeek(containing: monthStart).first ?? monthStart
        let gridEnd = ReconPlanCalendar.daysInWeek(containing: monthEnd).last ?? monthEnd
        let dayCount = (calendar.dateComponents([.day], from: gridStart, to: gridEnd).day ?? 0) + 1
        let days = (0..<dayCount).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: gridStart)
        }
        return stride(from: 0, to: days.count, by: 7).map { start in
            Array(days[start..<min(start + 7, days.count)])
        }
    }

    private func refreshMonthCache(ifNeededFor date: Date) {
        let nextMonthStart = Self.monthStart(containing: date)
        guard nextMonthStart != displayedMonthStart else { return }
        displayedMonthStart = nextMonthStart
        cachedMonthWeeks = Self.makeMonthWeeks(containing: date)
    }

    private func dayNumber(_ date: Date) -> String {
        String(Calendar.current.component(.day, from: date))
    }

    private func monthDayCell(_ day: Date) -> some View {
        let isSelected = Calendar.current.isDate(day, inSameDayAs: selectedDate)
        let isToday = Calendar.current.isDateInToday(day)
        let isCurrentMonth = Calendar.current.isDate(day, equalTo: displayedMonthStart, toGranularity: .month)
        let hasWorkout = workoutIntensity(for: day) != nil

        return Button {
            selectedDate = Calendar.current.startOfDay(for: day)
        } label: {
            VStack(spacing: 3) {
                Text(dayNumber(day))
                    .font(.system(size: 14.5, weight: isSelected || isToday ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(isSelected ? ReconMainChrome.header : ReconMainChrome.primary.opacity(isCurrentMonth ? 1 : 0.36))
                    .frame(width: 28, height: 28)
                    .background {
                        if isSelected {
                            Circle().fill(ReconMainChrome.primary)
                        } else if isToday {
                            Circle().fill(ReconMainChrome.secondary.opacity(0.42))
                        }
                    }
                    .offset(y: -3)

                if hasWorkout {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(ReconWorkoutIntensityScale.gradient(0.5))
                        .frame(width: 8, height: 6)
                        .opacity(isCurrentMonth ? 1 : 0.35)
                } else {
                    Color.clear.frame(width: 8, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: monthWeekRowHeight)
        }
        .buttonStyle(.plain)
    }

    private func weekDateRow(for offset: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(days(inWeekAt: offset), id: \.self) { day in
                let intensity = workoutIntensity(for: day)
                Button {
                    selectedDate = Calendar.current.startOfDay(for: day)
                } label: {
                    VStack(spacing: 5) {
                        Text(day.formatted(.dateTime.day()))
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Calendar.current.isDate(day, inSameDayAs: selectedDate) ? ReconMainChrome.header : ReconMainChrome.primary)
                            .frame(width: 32, height: 32)
                            .background(Calendar.current.isDate(day, inSameDayAs: selectedDate) ? ReconMainChrome.primary : .clear, in: Circle())
                        if let intensity {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(ReconWorkoutIntensityScale.gradient(intensity))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                stops: [
                                                    .init(color: .white.opacity(0.34), location: 0),
                                                    .init(color: .white.opacity(0.08), location: 0.34),
                                                    .init(color: .clear, location: 0.62),
                                                    .init(color: .black.opacity(0.20), location: 1)
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                }
                                .shadow(color: ReconWorkoutIntensityScale.color(intensity).opacity(0.22), radius: 1, y: 0.5)
                                .frame(width: 8, height: 7)
                                .accessibilityLabel(ReconWorkoutIntensityScale.label(intensity))
                        } else {
                            Color.clear
                                .frame(width: 8, height: 7)
                                .accessibilityLabel("No scheduled workout")
                        }
                    }
                    .frame(height: 51, alignment: .top)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            }
        }
    }

    private func days(inWeekAt offset: Int) -> [Date] {
        guard let weekStart = Calendar.current.date(byAdding: .day, value: offset * 7, to: weekAnchorDate) else {
            return []
        }
        return (0..<7).compactMap { dayOffset in
            Calendar.current.date(byAdding: .day, value: dayOffset, to: weekStart)
        }
    }

    private func weekOffset(containing date: Date) -> Int {
        let weekStart = ReconPlanCalendar.daysInWeek(containing: date).first ?? date
        let dayDifference = Calendar.current.dateComponents([.day], from: weekAnchorDate, to: weekStart).day ?? 0
        return dayDifference / 7
    }

    private func commitVisibleWeek() {
        selectMatchingDay(inWeekAt: visibleWeekOffset)
    }

    private func selectMatchingDay(inWeekAt offset: Int) {
        let currentWeek = ReconPlanCalendar.daysInWeek(containing: selectedDate)
        let weekdayIndex = currentWeek.firstIndex {
            Calendar.current.isDate($0, inSameDayAs: selectedDate)
        } ?? 0
        let destinationWeek = days(inWeekAt: offset)
        guard destinationWeek.indices.contains(weekdayIndex) else { return }

        let destination = Calendar.current.startOfDay(for: destinationWeek[weekdayIndex])
        guard !Calendar.current.isDate(destination, inSameDayAs: selectedDate) else { return }
        selectedDate = destination
    }

    /// Scores the generated session directly. This stays accurate to the plan without rebuilding
    /// an entire workout prescription for every off-screen calendar cell during a drag.
    private func workoutIntensity(for day: Date) -> Double? {
        if let program {
            if let scheduled = WorkoutPlanner.scheduledProgramSession(for: day, program: program, profile: profileSnapshot) {
                return Self.workoutIntensity(for: scheduled.session.exercises)
            }
            return program.externalActivity(on: PlanCalendarDay.string(day)) == nil ? nil : 0.4
        }
        let weekday = Calendar.current.component(.weekday, from: day)
        guard ReconPlanCalendar.isTrainingDay(
            day,
            weekdays: trainingWeekdays,
            startingOn: planStartDate
        ) else { return nil }
        return workoutIntensities[weekday] ?? 0.46
    }

    private static func makeWorkoutIntensities(
        program: GeneratedWorkoutProgram?,
        trainingWeekdays: Set<Int>
    ) -> [Int: Double] {
        guard let program, !program.sessions.isEmpty else {
            return Dictionary(uniqueKeysWithValues: trainingWeekdays.map { ($0, 0.46) })
        }
        let orderedWeekdays = trainingWeekdays.sorted { lhs, rhs in
            (lhs == 1 ? 7 : lhs - 1) < (rhs == 1 ? 7 : rhs - 1)
        }

        return Dictionary(uniqueKeysWithValues: orderedWeekdays.enumerated().map { index, weekday in
            let exercises = program.sessions[index % program.sessions.count].exercises
            return (weekday, workoutIntensity(for: exercises))
        })
    }

    private static func workoutIntensity(for exercises: [GeneratedProgramExercise]) -> Double {
        guard !exercises.isEmpty else { return 0.36 }
        let totalSets = exercises.reduce(0) { $0 + $1.prescribedSets }
        let setLoad = min(max((Double(totalSets) - 8) / 14, 0), 1)
        let rirValues = exercises.compactMap(\.targetRepsInReserve)
        let averageRIR = rirValues.isEmpty
            ? 2.5
            : Double(rirValues.reduce(0, +)) / Double(rirValues.count)
        let effort = min(max((4 - averageRIR) / 4, 0), 1)
        let heavyFraction = Double(exercises.filter { $0.minimumReps <= 6 }.count) / Double(exercises.count)
        let plannedMinutes = exercises.reduce(0) { $0 + $1.estimatedMinutes }
        let duration = min(max(Double(plannedMinutes) / 75, 0), 1)
        return min(max(0.18 + setLoad * 0.34 + effort * 0.24 + heavyFraction * 0.14 + duration * 0.10, 0), 1)
    }
}

private struct ReconWeekHeaderTabShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let shoulder: CGFloat = 11
        let slope: CGFloat = 9

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + shoulder, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.minX + shoulder + slope, y: rect.maxY),
            control1: CGPoint(x: rect.minX + shoulder + 4, y: rect.minY),
            control2: CGPoint(x: rect.minX + shoulder + slope - 3, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - shoulder - slope, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.maxX - shoulder, y: rect.minY),
            control1: CGPoint(x: rect.maxX - shoulder - slope + 3, y: rect.maxY),
            control2: CGPoint(x: rect.maxX - shoulder - 4, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

private struct ReconProfileOutlineIcon: View {
    var body: some View {
        ZStack {
            Circle()
                .stroke(ReconMainChrome.primary, lineWidth: 1.5)
                .frame(width: 7, height: 7)
                .offset(y: -5.5)

            Capsule(style: .continuous)
                .stroke(ReconMainChrome.primary, lineWidth: 1.5)
                .frame(width: 16, height: 8)
                .offset(y: 5.5)
        }
        .frame(width: 20, height: 21)
    }
}

private struct ReconTodayCalendarIcon: View {
    let day: Int

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(ReconMainChrome.primary, lineWidth: 1.5)
                .frame(width: 20, height: 21)

            Rectangle()
                .fill(ReconMainChrome.primary)
                .frame(width: 17, height: 1.5)
                .offset(y: -5.5)

            Text("\(day)")
                .font(.system(size: 8, weight: .black).monospacedDigit())
                .foregroundStyle(ReconTheme.accentBright)
                .offset(y: 2.5)
        }
    }
}

private struct ReconRestDayEmblem: View {
    var body: some View {
        ZStack {
            Image(systemName: "hexagon.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color(red: 92.0 / 255.0, green: 141.0 / 255.0, blue: 216.0 / 255.0).opacity(0.16))

            Image(systemName: "hexagon.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color(red: 91.0 / 255.0, green: 140.0 / 255.0, blue: 219.0 / 255.0).opacity(0.25))
                .padding(16)

            Image(systemName: "hexagon.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color(red: 99.0 / 255.0, green: 143.0 / 255.0, blue: 225.0 / 255.0).opacity(0.68))
                .padding(34)

            Circle()
                .fill(Color(red: 111.0 / 255.0, green: 153.0 / 255.0, blue: 232.0 / 255.0).opacity(0.75))
                .frame(width: 18, height: 18)
        }
        .accessibilityHidden(true)
    }
}

private struct ReconRecoveryInsightCard: View {
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(ReconTheme.accentBright)
                .frame(width: 36, height: 36)
                .background(ReconTheme.accent.opacity(0.14), in: Circle())

            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(ReconMainChrome.primary)

            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(ReconMainChrome.secondary)
                .lineLimit(3)
                .lineSpacing(1)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 142, alignment: .topLeading)
        .padding(15)
        .background(ReconMainChrome.card.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(ReconMainChrome.border.opacity(0.85), lineWidth: 1)
        }
    }
}

private enum ReconWorkoutIntensityScale {
    private typealias RGB = (red: Double, green: Double, blue: Double)

    private static let workoutGreen: RGB = (105 / 255, 198 / 255, 82 / 255)

    static func color(_: Double) -> Color {
        color(from: workoutGreen)
    }

    static func gradient(_: Double) -> LinearGradient {
        let base = workoutGreen
        return LinearGradient(
            stops: [
                .init(color: color(from: mix(base, with: (1, 1, 1), amount: 0.22)), location: 0),
                .init(color: color(from: base), location: 0.48),
                .init(color: color(from: mix(base, with: (0, 0, 0), amount: 0.24)), location: 1)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func label(_ intensity: Double) -> String {
        switch intensity {
        case ..<0.25: "Easy workout"
        case ..<0.50: "Moderate workout"
        case ..<0.75: "Hard workout"
        default: "Very hard workout"
        }
    }

    private static func interpolate(from: RGB, to: RGB, progress: Double) -> RGB {
        let amount = min(max(progress, 0), 1)
        return (
            red: from.red + (to.red - from.red) * amount,
            green: from.green + (to.green - from.green) * amount,
            blue: from.blue + (to.blue - from.blue) * amount
        )
    }

    private static func mix(_ from: RGB, with to: RGB, amount: Double) -> RGB {
        interpolate(from: from, to: to, progress: amount)
    }

    private static func color(from rgb: RGB) -> Color {
        Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}

private extension Collection where Element == Int {
    var average: Double? {
        guard !isEmpty else { return nil }
        return Double(reduce(0, +)) / Double(count)
    }
}

private struct PlanQuickAction: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .overlay { Circle().stroke(ReconMainChrome.secondary, lineWidth: 1.5) }
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(ReconMainChrome.primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ReconPlanQuickActionButtonStyle())
    }
}

private struct ReconPlanQuickActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct PlanWeekCard: View {
    let week: Int
    let startDate: Date
    let program: GeneratedWorkoutProgram?
    let profile: ProfileSnapshot
    let completions: [WorkoutCompletion]
    let isCurrent: Bool
    let openWorkout: (Date) -> Void

    private var endDate: Date { Calendar.current.date(byAdding: .day, value: 6, to: startDate) ?? startDate }
    private var trainingDates: [Date] {
        if let program, program.hasFixedDates {
            return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: startDate) }
                .filter { day in
                    let key = PlanCalendarDay.string(day)
                    return program.fixedSession(on: key) != nil || program.externalActivity(on: key) != nil
                }
        }
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: startDate) }
            .filter { WorkoutPlanner.hasPlannedSession(on: $0, profile: profile, program: program) }
    }

    private var block: GeneratedProgramBlock? { program?.block(forWeek: week) }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("\(startDate.formatted(.dateTime.month(.abbreviated).day())) – \(endDate.formatted(.dateTime.month(.abbreviated).day()))")
                .font(.system(size: 10, weight: .black))
                .foregroundStyle(ReconMainChrome.secondary)
                .textCase(.uppercase)
            HStack(alignment: .firstTextBaseline) {
                Text("Week \(week)")
                    .font(.system(size: 21, weight: .bold))
                Spacer()
                if let block {
                    Text(block.title.uppercased())
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(block.isRecovery ? ReconTheme.success : ReconTheme.accentBright)
                }
            }

            HStack(spacing: 8) {
                ForEach(trainingDates, id: \.self) { date in
                    Capsule()
                        .fill(isCompleted(date) ? ReconTheme.accent : ReconMainChrome.border)
                        .frame(height: 7)
                }
            }

            Text(program?.hasFixedDates == true ? "Planned sessions: \(trainingDates.count)" : "Total Workouts: \(trainingDates.count)")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ReconMainChrome.secondary)

            if let block {
                Text(block.doseSummary)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ReconMainChrome.secondary)
            }

            ForEach(Array(trainingDates.enumerated()), id: \.offset) { index, date in
                Button { openWorkout(date) } label: {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(program?.externalActivity(on: PlanCalendarDay.string(date)) == nil
                                  ? ReconTheme.accent : ReconMainChrome.cardio)
                            .frame(width: 16, height: 16)
                        Text(date.formatted(.dateTime.weekday(.abbreviated)))
                            .foregroundStyle(ReconMainChrome.secondary)
                            .font(.system(size: 12))
                            .frame(width: 42, alignment: .leading)
                        Text(sessionTitle(index, on: date))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ReconMainChrome.primary)
                        Spacer()
                        if isCompleted(date) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(ReconTheme.success)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(isCurrent ? ReconMainChrome.primary : ReconMainChrome.border, lineWidth: isCurrent ? 2 : 1)
        }
    }

    private func sessionTitle(_ index: Int, on date: Date) -> String {
        guard let program else {
            return WorkoutPlanner.prescription(for: date, profile: profile).title
        }
        if program.hasFixedDates {
            let key = PlanCalendarDay.string(date)
            let gym = program.fixedSession(on: key)?.title
            let outside = program.externalActivity(on: key)?.title
            if let gym, let outside { return "\(gym) + \(outside)" }
            return gym ?? outside ?? "Rest"
        }
        // Titles do not depend on projected loads; don't calculate a whole training
        // week for each label while the plan list scrolls.
        let sessions = program.block(forWeek: week)?.sessions ?? program.sessions
        guard !sessions.isEmpty else { return WorkoutPlanner.prescription(for: date, profile: profile).title }
        return sessions[index % sessions.count].title
    }

    private func isCompleted(_ date: Date) -> Bool {
        completions.contains { $0.status == .done && Calendar.current.isDate($0.date, inSameDayAs: date) }
    }
}

private struct ReconCompactPlanShield: View {
    let code: String

    var body: some View {
        ZStack {
            ShieldShape()
                .fill(LinearGradient(colors: [ReconTheme.accent, Color.black], startPoint: .top, endPoint: .bottom))
                .overlay { ShieldShape().stroke(ReconTheme.accentBright, lineWidth: 3) }
            Text(code)
                .font(.system(size: code.count > 2 ? 19 : 23, weight: .black))
                .foregroundStyle(.white)
        }
    }

    private struct ShieldShape: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.18))
            path.addLine(to: CGPoint(x: rect.maxX * 0.92, y: rect.height * 0.68))
            path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.width * 0.76, y: rect.height * 0.94))
            path.addQuadCurve(to: CGPoint(x: rect.width * 0.08, y: rect.height * 0.68), control: CGPoint(x: rect.width * 0.24, y: rect.height * 0.94))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.18))
            path.closeSubpath()
            return path
        }
    }
}

private enum ReconPlanCalendar {
    static func daysInWeek(containing date: Date) -> [Date] {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: date)
        let daysFromMonday = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -daysFromMonday, to: calendar.startOfDay(for: date)) ?? date
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    static func nextWeekStart(from date: Date = .now) -> Date {
        let monday = daysInWeek(containing: date).first ?? date
        return Calendar.current.date(byAdding: .day, value: 7, to: monday) ?? date
    }

    static func weekNumber(for date: Date, start: Date) -> Int {
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: start),
            to: Calendar.current.startOfDay(for: date)
        ).day ?? 0
        return max(days / 7 + 1, 1)
    }

    static func isTrainingDay(_ date: Date, weekdays: Set<Int>, startingOn planStartDate: Date) -> Bool {
        WorkoutPlanner.isScheduledTrainingDay(date, weekdays: weekdays, startingOn: planStartDate)
    }
}
