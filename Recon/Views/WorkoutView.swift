import SwiftData
import SwiftUI
import UIKit

struct WorkoutView: View {
    @Bindable var profile: UserProfile
    var date: Date = .now
    var showsCloseButton = false
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \DailyActivitySummary.date, order: .reverse) private var activity: [DailyActivitySummary]
    @Query private var substitutions: [ExerciseSubstitutionPreference]
    @Query private var exerciseSwaps: [WorkoutExerciseSwap]
    @Query(sort: \WorkoutSessionLog.date, order: .reverse) private var sessions: [WorkoutSessionLog]
    @Query private var exerciseLogs: [ExercisePerformanceLog]
    @Query private var setLogs: [WorkoutSetLog]
    @Query(sort: \TrainingPlanAdjustment.effectiveDate) private var trainingAdjustments: [TrainingPlanAdjustment]
    @Query(sort: \WorkoutProgramRecord.effectiveDate, order: .reverse) private var workoutPrograms: [WorkoutProgramRecord]

    var body: some View {
        // Observe the actual model inputs once. Scrolling, showing a sheet or ticking the
        // rest timer in the child must not rebuild the training plan and progression.
        let program = WorkoutProgramRecord.program(on: date, profileID: profile.id, records: workoutPrograms)
        let workout = WorkoutPlanner.resolvedWorkout(on: date, profile: profile.snapshot, profileID: profile.id, program: program,
            activity: activity, adjustments: trainingAdjustments, substitutions: substitutions, swaps: exerciseSwaps,
            sessions: sessions, exerciseLogs: exerciseLogs, setLogs: setLogs)
        return WorkoutScreen(profile: profile, date: date, showsCloseButton: showsCloseButton,
            activeWorkoutProgram: program, basePrescription: workout.base, prescription: workout.prescription,
            completions: completions, sessions: sessions, exerciseLogs: exerciseLogs, setLogs: setLogs)
    }
}

private struct WorkoutScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var profile: UserProfile
    let date: Date
    let showsCloseButton: Bool
    let activeWorkoutProgram: GeneratedWorkoutProgram?
    let basePrescription: WorkoutPrescription
    let prescription: WorkoutPrescription
    let completions: [WorkoutCompletion]
    let sessions: [WorkoutSessionLog]
    let exerciseLogs: [ExercisePerformanceLog]
    let setLogs: [WorkoutSetLog]
    @State private var mode: WorkoutDisplayMode = .overview
    @State private var saveErrorMessage: String?
    @State private var showsSessionNotes = false
    @State private var showsExerciseGuide = false
    @State private var showsSchedule = false
    @State private var heroIsCollapsed = false
    @State private var swapItem: WorkoutItem?
    @State private var didOpenDebugSwap = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption2) private var actionLabelSize = 10
    @ScaledMetric(relativeTo: .title2) private var heroTitleSize = 24

    private var workoutShareText: String {
        let unit = WorkoutWeightUnit(rawValue: UserDefaults.standard.string(forKey: "recon.weightUnit") ?? "us") ?? .pounds
        return ([dayPlan.displayTitle] + dayPlan.primaryItems.map {
            "\($0.title): \($0.prescriptionSummary(unit: unit))"
        }).joined(separator: "\n")
    }

    private func swapSource(for item: WorkoutItem) -> WorkoutItem {
        basePrescription.items.first { $0.id == (item.originalExerciseID ?? item.id) } ?? item
    }

    private func swapUnavailableReason(for item: WorkoutItem) -> String? {
        if Calendar.current.startOfDay(for: date) < Calendar.current.startOfDay(for: .now) {
            return "Past workouts can't be changed."
        }
        if !item.supportsSetLogging { return "Swaps are available for lifting exercises. This activity keeps its own target." }
        let sessionIDs = Set(sessions.filter {
            $0.prescriptionID == prescription.id && DateHelpers.isSameDay($0.date, date)
        }.map(\.id))
        let logIDs = Set(exerciseLogs.filter { sessionIDs.contains($0.sessionID) && $0.itemID == item.id }.map(\.id))
        if completedIDs.contains(item.id) || setLogs.contains(where: { logIDs.contains($0.exerciseLogID) }) {
            return "This exercise already has recorded work. Its history is kept unchanged."
        }
        return nil
    }

    private func preparedSwap(_ exercise: CatalogExercise, source: WorkoutItem, knownLoads: [String: Double]) -> WorkoutItem {
        let replacement = WorkoutSubstitutionEngine.replacement(exercise, for: source, profile: profile.snapshot, knownLoad: knownLoads[exercise.id])
        return TrainingProgressionEngine.prescribedItem(replacement, sessions: sessions, exercises: exerciseLogs, sets: setLogs, on: date)
    }

    private var dayPlan: WorkoutDayPlan { WorkoutDayPlan(prescription: prescription) }
    private var primaryPrescription: WorkoutPrescription {
        var result = prescription
        result.items = dayPlan.primaryItems
        return result
    }
    private var completedIDs: Set<String> {
        Set(completions.filter { $0.status == .done && DateHelpers.isSameDay($0.date, date) }.map(\.itemID))
    }
    private var allComplete: Bool {
        !dayPlan.primaryItems.isEmpty && dayPlan.primaryItems.allSatisfy { completedIDs.contains($0.id) }
    }
    private var allowsLogging: Bool { dayPlan.kind != .rest && WorkoutLoggingWindow.contains(date) }
    private var hasRecordedWork: Bool {
        sessions.contains { $0.prescriptionID == prescription.id && DateHelpers.isSameDay($0.date, date) }
    }
    private var usesHero: Bool { mode == .overview && dayPlan.kind != .rest }
    private var programWeek: Int {
        activeWorkoutProgram?.weekNumber(on: date)
            ?? NutritionCalculator.goalTimeline(for: profile.snapshot, on: date).currentWeek
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                navigationHeader
                if !usesHero || heroIsCollapsed { sectionDivider }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if usesHero { workoutHero }
                        workoutContents
                            .background(ReconMainChrome.canvas)
                    }
                    .padding(.bottom, 16)
                }
                .coordinateSpace(name: "workout.scroll")
                .onPreferenceChange(WorkoutHeroOffsetKey.self) { offset in
                    heroIsCollapsed = offset < -100
                }
                .id(mode)
                .scrollIndicators(.hidden)
            }
            .foregroundStyle(ReconMainChrome.primary)
            .background {
                ZStack(alignment: .top) {
                    ReconMainChrome.canvas
                    if usesHero {
                        WorkoutHeroBackdrop().frame(height: 300)
                    }
                }
                .ignoresSafeArea()
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if mode == .overview && dayPlan.kind != .rest && !allComplete {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { mode = .guided }
                    } label: {
                        Label(!allowsLogging ? "Preview Workout" : hasRecordedWork ? "Continue Workout" : "Start Workout", systemImage: "play.fill")
                            .font(.title3.bold())
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(WorkoutPrimaryButtonStyle())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(ReconMainChrome.canvas)
                    .accessibilityIdentifier("workout.start")
                }
            }
            .alert("Couldn't save your change", isPresented: Binding(
                get: { saveErrorMessage != nil }, set: { if !$0 { saveErrorMessage = nil } }
            )) {
                Button("Try again", role: .cancel) { saveErrorMessage = nil }
            } message: { Text(saveErrorMessage ?? "") }
            .sheet(isPresented: $showsExerciseGuide) {
                WorkoutExerciseGuide(items: dayPlan.primaryItems, profile: profile.snapshot)
            }
            .sheet(item: $swapItem) { current in
                let source = swapSource(for: current)
                let knownLoads = (activeWorkoutProgram?.sessions(forWeek: programWeek) ?? [])
                    .flatMap(\.exercises).reduce(into: [String: Double]()) {
                        $0.merge($1.startingLoadsPounds ?? [:], uniquingKeysWith: min)
                    }
                WorkoutSwapSheet(source: source, current: current, prescription: primaryPrescription,
                    profile: profile.snapshot, unavailableReason: swapUnavailableReason(for: current),
                    prepare: { preparedSwap($0, source: source, knownLoads: knownLoads) },
                    save: { replacement in
                        try WorkoutSessionRecorder(context: modelContext).saveSwap(source: source, current: current,
                            replacement: replacement, profileID: profile.id, profile: profile.snapshot, in: primaryPrescription)
                    })
            }
            .fullScreenCover(isPresented: $showsSchedule) {
                ReconTrainingCalendarView(profile: profile)
            }
            .task(id: primaryPrescription.id) {
#if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-reconSwapExercise"), !didOpenDebugSwap,
                   let first = primaryPrescription.items.first(where: \.supportsSetLogging) {
                    // Wait for the parent full-screen presentation before presenting a test sheet.
                    try? await Task.sleep(for: .milliseconds(700))
                    guard !Task.isCancelled else { return }
                    didOpenDebugSwap = true
                    swapItem = first
                }
                if ProcessInfo.processInfo.arguments.contains("-reconGuidedWorkout") { mode = .guided }
#endif
            }
        }
    }

    private var workoutContents: some View {
        VStack(alignment: .leading, spacing: 0) {
            if dayPlan.kind == .rest {
                restDayContent.padding(20)
            } else {
                if mode == .overview {
                    sessionNotes
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 20)
                    sectionDivider
                    workoutActions
                    sectionDivider
                }
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 10) {
                        Image(systemName: mode == .overview ? "rectangle.on.rectangle" : "play.circle")
                            .foregroundStyle(ReconMainChrome.secondary)
                        Text(mode == .overview ? "Description" : "In workout")
                            .font(.system(.headline))
                        Spacer()
                        if mode == .guided {
                            Button("Overview") { mode = .overview }
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("workout.overview")
                        }
                    }
                    if mode == .overview {
                        WorkoutChecklist(prescription: primaryPrescription, completions: completions,
                            profile: profile.snapshot, isReadOnly: !allowsLogging, showSwap: { swapItem = $0 })
                        if allComplete { completionMessage }
                    } else {
                        WorkoutGuidedSessionView(prescription: primaryPrescription, profile: profile.snapshot,
                            storageScope: profile.id.uuidString, isReadOnly: !allowsLogging, showSwap: { swapItem = $0 })
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
            }
        }
    }

    private var workoutHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { heroDate; scheduleButton }
                    .padding(.vertical, -10)
                VStack(alignment: .leading, spacing: 4) { heroDate; scheduleButton }
            }
            Text(dayPlan.displayTitle)
                .font(.system(size: heroTitleSize, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(dayPlan.kind == .strength ? "Strength training" : "Conditioning")
                .font(.subheadline)
                .foregroundStyle(ReconMainChrome.primary.opacity(0.9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 36)
        .padding(.bottom, 28)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: WorkoutHeroOffsetKey.self,
                    value: geometry.frame(in: .named("workout.scroll")).minY)
            }
        }
    }

    private var heroDate: some View {
        Text(date, format: .dateTime.month(.abbreviated).day().year())
            .textCase(.uppercase)
            .font(.caption.weight(.bold))
    }

    private var scheduleButton: some View {
        Button { showsSchedule = true } label: {
            Label("SCHEDULE", systemImage: "calendar.badge.clock")
                .font(.caption.weight(.bold))
                .foregroundStyle(ReconTheme.accentBright)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open training schedule")
        .accessibilityIdentifier("workout.schedule")
    }

    private var navigationHeader: some View {
        HStack(spacing: 0) {
            if showsCloseButton {
                Button {
                    if mode == .guided { mode = .overview } else { dismiss() }
                } label: {
                    Image(systemName: "chevron.left").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(mode == .guided ? "Back to overview" : "Back to Today")
                .accessibilityIdentifier("workout.back")
            }
            Text(usesHero && !heroIsCollapsed ? "Week \(programWeek)" : dayPlan.displayTitle)
                .font(.headline)
                .lineLimit(1)
                .padding(.leading, 4)
            Spacer()
            if dayPlan.kind != .rest {
                ShareLink(item: workoutShareText) {
                    Image(systemName: "square.and.arrow.up").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Share workout")
                Button(action: toggleCompletion) {
                    Image(systemName: allComplete ? "checkmark.square.fill" : "square")
                        .font(.system(size: 25, weight: .regular))
                        .foregroundStyle(allComplete ? ReconTheme.accentBright : ReconMainChrome.secondary)
                        .frame(width: 44, height: 44)
                }
                .disabled(!allowsLogging)
                .accessibilityLabel(allComplete ? "Undo workout completion" : "Complete workout")
                .accessibilityValue(allComplete ? "Checked" : "Unchecked")
                .accessibilityIdentifier("workout.complete")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .buttonStyle(.plain)
        .background {
            if !usesHero || heroIsCollapsed {
                ReconMainChrome.canvas.ignoresSafeArea(edges: .top)
            }
        }
    }

    private var sectionDivider: some View {
        Rectangle().fill(ReconMainChrome.border.opacity(0.65)).frame(height: 1)
    }

    private var sessionNotes: some View {
        Button(action: toggleSessionNotes) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(ReconMainChrome.primary)
                    .frame(width: 34, height: 34)
                    .background {
                        Circle().fill(LinearGradient(
                            colors: [ReconTheme.accent, ReconMainChrome.canvas],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    Text(dayPlan.primaryItems.first.map { "Start with \($0.title)." } ?? "Your session is ready.")
                        .font(.subheadline)
                        .lineLimit(showsSessionNotes ? nil : 2)
                    if showsSessionNotes {
                        Text("Follow the exercises in order. Each block shows your reps, weight and rest. Tap an exercise for its demonstration and instructions.")
                            .font(.subheadline)
                            .foregroundStyle(ReconMainChrome.primary.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: showsSessionNotes ? "chevron.up" : "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 24, height: 34)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityLabel("Session notes")
        .accessibilityValue(showsSessionNotes ? "Expanded" : "Collapsed")
        .accessibilityHint("Double tap to \(showsSessionNotes ? "hide" : "show") session instructions")
        .accessibilityIdentifier("workout.sessionNotes")
    }

    private var workoutActions: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: toggleSessionNotes) {
                workoutActionLabel("SESSION\nNOTES", symbol: "text.bubble")
            }
            .accessibilityLabel("Toggle session notes")
            Button { showsExerciseGuide = true } label: {
                workoutActionLabel("EXERCISE\nGUIDE", symbol: "figure.strengthtraining.traditional")
            }
            .accessibilityLabel("Open exercise guide")
            .accessibilityIdentifier("workout.exerciseGuide")
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { mode = .guided }
            } label: {
                workoutActionLabel("IN\nWORKOUT", symbol: "play.fill")
            }
            .accessibilityLabel(allowsLogging ? "Enter in-workout view" : "Preview in-workout view")
            .accessibilityIdentifier("workout.guided")
            ShareLink(item: workoutShareText) {
                workoutActionLabel("SHARE\nWORKOUT", symbol: "square.and.arrow.up")
            }
            .accessibilityLabel("Share workout")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private func workoutActionLabel(_ title: String, symbol: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(ReconMainChrome.primary)
                .frame(width: 40, height: 40)
                .overlay { Circle().stroke(ReconMainChrome.secondary, lineWidth: 1) }
                .frame(width: 44, height: 44)
            Text(title)
                .font(.system(size: actionLabelSize, weight: .bold))
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .foregroundStyle(ReconMainChrome.primary.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private func toggleSessionNotes() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            showsSessionNotes.toggle()
        }
    }

    private var completionMessage: some View {
        Label("Workout complete. Nicely done.", systemImage: "checkmark.seal.fill")
            .font(.headline)
            .foregroundStyle(ReconTheme.accentBright)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 14)
    }

    private var restDayContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("No workout to tick off today.")
                .font(.title3.weight(.semibold))
            Text("Rest, recover, and come back for your next session.")
                .font(.subheadline).foregroundStyle(.secondary)
            if !dayPlan.optionalRecoveryItems.isEmpty {
                DisclosureGroup("Optional recovery") {
                    ForEach(dayPlan.optionalRecoveryItems) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.headline)
                            Text(item.detail).font(.subheadline).foregroundStyle(.secondary)
                        }.padding(.vertical, 8)
                    }
                }
                .tint(ReconTheme.accentBright)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ReconMainChrome.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func toggleCompletion() {
        do {
            try WorkoutSessionRecorder(context: modelContext).setCompletion(
                dayPlan.primaryItems, complete: !allComplete, in: primaryPrescription)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            saveErrorMessage = "Your workout couldn't be saved. Tap the checkbox again to retry."
        }
    }
}

private struct WorkoutHeroOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct WorkoutHeroBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: ReconTheme.accent.opacity(0.65), location: 0),
                .init(color: ReconTheme.accent.opacity(0.28), location: 0.42),
                .init(color: ReconMainChrome.canvas, location: 0.80)
            ], startPoint: .top, endPoint: .bottom)
            GeometryReader { geometry in
                Path { path in
                    let width = geometry.size.width
                    let height = geometry.size.height
                    for lane in 0..<4 {
                        let shift = CGFloat(lane) * width * 0.11
                        path.move(to: CGPoint(x: width * 0.34 + shift, y: -height * 0.2))
                        path.addCurve(to: CGPoint(x: -width * 0.1 + shift, y: height * 0.73),
                            control1: CGPoint(x: width * 0.55 + shift, y: height * 0.5),
                            control2: CGPoint(x: width * 0.32 + shift, y: height * 0.85))
                    }
                }
                .stroke(.white.opacity(0.055), lineWidth: 6)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WorkoutExerciseGuide: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedItem: WorkoutItem?
    let items: [WorkoutItem]
    let profile: ProfileSnapshot

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Button { selectedItem = item } label: {
                        HStack(spacing: 12) {
                            Text("\(index + 1)").foregroundStyle(ReconTheme.accentBright)
                                .frame(minWidth: 24)
                            Text(item.title).frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ReconMainChrome.primary)
                        .padding(.vertical, 8)
                    }
                    .listRowBackground(ReconMainChrome.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ReconMainChrome.canvas)
            .navigationTitle("Exercise guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $selectedItem) {
                WorkoutExerciseDetailSheet(item: $0, profile: profile)
            }
        }
        .presentationDragIndicator(.visible)
    }
}

private enum WorkoutDisplayMode: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case guided = "In workout"
    var id: String { rawValue }
}

struct WorkoutPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ReconMainChrome.canvas)
            .background(ReconMainChrome.primary, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
