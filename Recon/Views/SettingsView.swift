import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var auth: AuthSessionStore
    @Query private var programRecords: [WorkoutProgramRecord]
    @Query private var sessions: [WorkoutSessionLog]
    @Query private var exerciseLogs: [ExercisePerformanceLog]
    @Query private var setLogs: [WorkoutSetLog]
    @Query private var reviews: [WeeklyProgressReview]
    @Query private var goalCycles: [GoalCycle]
    @State private var showsPlanEditor = false
    @State private var draftIntent: LiftingGoalIntent = .generalStrength
    @State private var draftTimeline = 8
    @State private var draftTarget = 0.0
    @State private var isGenerating = false
    @State private var editError: String?
    @Bindable var profile: UserProfile
    @Query private var profiles: [UserProfile]
    @Query private var foods: [FoodEntry]
    @Query private var completions: [WorkoutCompletion]
    @Query private var weights: [WeightLog]
    @Query private var checkIns: [DailyCheckIn]
    @Query private var revisions: [PlanRevision]
    @State private var originalSnapshot: ProfileSnapshot?

    var body: some View {
        NavigationStack {
            Form {
                Section("Goal") {
                    LabeledContent("Training goal", value: currentIntent.title)
                    if let program = activeProgram {
                        LabeledContent("Program", value: program.programID.displayName)
                    }
                    Button(activeProgram.map { Calendar.current.startOfDay(for: .now) >= $0.endDateExclusive } == true
                           ? "Plan your next block" : "Change goal or plan length") {
                        draftIntent = currentIntent
                        draftTimeline = min(max(profile.desiredTimelineWeeks ?? 8, 2), 52)
                        draftTarget = profile.targetWeightPounds ?? profile.currentWeightPounds
                        normalizeTarget()
                        showsPlanEditor = true
                    }
                }

                Section("Profile") {
                    Stepper("Age \(profile.age)", value: $profile.age, in: 18...90)
                    TextField("Weight", value: $profile.currentWeightPounds, format: .number.precision(.fractionLength(1)))
                        .keyboardType(.decimalPad)
                    Picker("Activity", selection: activityBinding) {
                        ForEach(ActivityLevel.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    Picker("Experience", selection: experienceBinding) {
                        ForEach(TrainingExperience.allCases) { level in
                            Text(level.title).tag(level)
                        }
                    }
                }

                Section("Training plan") {
                    Stepper(
                        "Gym sessions \(profile.gymSessionMinutes) min",
                        value: $profile.gymSessionMinutes,
                        in: 30...90,
                        step: 15
                    )
                    Toggle("Add conditioning when useful", isOn: $profile.wantsCardio)
                    ForEach(ConditioningActivity.optionalExtraCases) { activity in
                        Toggle(isOn: conditioningBinding(for: activity)) {
                            Label(activity.title, systemImage: activity.systemImage)
                        }
                    }
                    Toggle("Suggest other activities", isOn: $profile.openToConditioningSuggestions)

                    let plan = WorkoutPlanner.trainingPlan(for: profile.snapshot)
                    Text("\(plan.splitName) · \(plan.gymWeekdays.count)x gym · \(plan.dailyStepTarget.formatted()) steps daily")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button(role: .destructive) {
                        resetAllData()
                    } label: {
                        Label("Reset local data", systemImage: "trash")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .reconScreenBackground()
            .navigationTitle("Settings")
            .onAppear {
                originalSnapshot = profile.snapshot
            }
            .onDisappear {
                preservePlanRevisionIfNeeded()
            }
            .sheet(isPresented: $showsPlanEditor) { planEditor }
        }
    }

    private var currentIntent: LiftingGoalIntent {
        profile.snapshot.trainingGoalIntent ?? (profile.goalRaw == GoalType.cut.rawValue ? .cut : .bulk)
    }

    private var activeProgram: GeneratedWorkoutProgram? {
        programRecords.first { $0.isActive && $0.profileID == profile.id }?.program
    }

    private var draftProgramID: TrainingProgramID {
        if draftIntent == currentIntent, let program = activeProgram, !program.hasFixedDates { return program.programID }
        return switch draftIntent {
        case .cut: .leanStrength
        case .bulk: .controlledBuild
        case .buildMuscle: .hypertrophyBuilder
        case .liftHeavier: .strengthBase
        case .returnToGym: .returnToLifting
        case .generalStrength: .foundations
        }
    }

    private var draftSnapshot: ProfileSnapshot {
        var snapshot = profile.snapshot
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        snapshot.planStartDate = sessions.contains { calendar.isDate($0.date, inSameDayAs: today) }
            ? (calendar.date(byAdding: .day, value: 1, to: today) ?? today) : today
        snapshot.startingWeightPounds = snapshot.currentWeightPounds
        snapshot.trainingGoalIntent = draftIntent
        snapshot.goal = draftIntent.nutritionGoal
        snapshot.targetWeightPounds = draftIntent.usesExplicitWeightTarget ? draftTarget
            : snapshot.currentWeightPounds * (draftIntent == .buildMuscle ? 1.025 : 1)
        snapshot.desiredTimelineWeeks = draftTimeline
        snapshot.paceDifficulty = nil
        return snapshot
    }

    private var validDraftTarget: Bool {
        guard draftIntent.usesExplicitWeightTarget else { return true }
        return draftTarget.isFinite && draftTarget > 0
            && (draftIntent == .cut ? draftTarget < profile.currentWeightPounds : draftTarget > profile.currentWeightPounds)
    }

    private var planEditor: some View {
        let draft = draftSnapshot
        let timeline = NutritionCalculator.goalTimeline(for: draft, on: draft.planStartDate)
        let macros = NutritionCalculator.target(for: draft, on: draft.planStartDate).macros
        return NavigationStack {
            Form {
                Section("New training block") {
                    Picker("Goal", selection: $draftIntent) {
                        ForEach(LiftingGoalIntent.allCases) { Text($0.title).tag($0) }
                    }
                    if draftIntent.usesExplicitWeightTarget {
                        TextField("Target weight (lb)", value: $draftTarget, format: .number.precision(.fractionLength(1)))
                            .keyboardType(.decimalPad)
                    }
                    Stepper("Requested length · \(draftTimeline) weeks", value: $draftTimeline, in: 2...52)
                }
                Section("Preview") {
                    LabeledContent("Program", value: draftProgramID.displayName)
                    LabeledContent("Start", value: draft.planStartDate.formatted(.dateTime.weekday().month().day()))
                    LabeledContent("Nutrition · start day", value: "\(macros.calories) kcal · \(macros.proteinGrams) g protein")
                    if draftIntent.usesExplicitWeightTarget { Text(timeline.summary).foregroundStyle(.secondary) }
                }
                if let editError {
                    Text(editError).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Plan your next block")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showsPlanEditor = false }.disabled(isGenerating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isGenerating ? "Building…" : "Build plan") { Task { await installPlan() } }
                        .disabled(isGenerating || !validDraftTarget || timeline.safetyStatus == .unsafe)
                }
            }
            .interactiveDismissDisabled(isGenerating)
            .onChange(of: draftIntent) { _, _ in normalizeTarget() }
        }
    }

    private func normalizeTarget() {
        guard draftIntent.usesExplicitWeightTarget, !validDraftTarget else { return }
        draftTarget = draftIntent == .cut ? max(profile.currentWeightPounds - 15, 1) : profile.currentWeightPounds + 12
    }

    @MainActor
    private func installPlan() async {
        guard !isGenerating, validDraftTarget else { return }
        isGenerating = true
        editError = nil
        defer { isGenerating = false }
        var snapshot = draftSnapshot
        let previous = profile.snapshot
        let previousProgramID = activeProgram?.id
        do {
            let blueprint = PlanBlueprintBuilder.make(for: snapshot, on: snapshot.planStartDate,
                programID: draftProgramID, recentLifts: StartingLoadPolicy.references(
                    sessions: sessions, exercises: exerciseLogs, sets: setLogs))
            let hash = try PlanBlueprintBuilder.requestHash(profileID: profile.id, blueprint: blueprint)
            let request = PlanGenerationRequest(requestID: UUID(), profileID: profile.id, requestHash: hash,
                                                blueprint: blueprint, useFallbackModel: false)
            let selection = try await AIPlanServiceFactory.make(client: auth.client).generatePlanWithRetry(for: request)
            let catalog = ExerciseCatalogService.loadCatalog()
            let program = try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint,
                profileID: profile.id, requestHash: hash, catalog: catalog, effectiveDate: snapshot.planStartDate)
            try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: catalog)
            try Task.checkCancellation()
            guard profile.snapshot == previous, activeProgram?.id == previousProgramID,
                  snapshot.planStartDate == draftSnapshot.planStartDate else {
                editError = "Your plan or training log changed while this was building. Review the preview and try again."
                return
            }
            let replacement = try WorkoutProgramRecord(program: program)
            snapshot.desiredTimelineWeeks = program.durationWeeks
            snapshot.preferredTrainingWeekdays = Set(program.trainingWeekdays)
            try modelContext.transaction {
                for record in programRecords where record.profileID == profile.id && record.isActive {
                    record.isActive = false
                }
                modelContext.insert(replacement)
                profile.apply(snapshot: snapshot)
                profile.startingWeightPounds = snapshot.currentWeightPounds
                if let goal = goalCycles.first(where: { $0.profileID == profile.id && $0.status == .active }) {
                    goal.goalRaw = snapshot.goal.rawValue
                    goal.difficultyRaw = nil
                    goal.startingWeightPounds = snapshot.currentWeightPounds
                    goal.targetWeightPounds = snapshot.targetWeightPounds ?? snapshot.currentWeightPounds
                    goal.planStartDate = snapshot.planStartDate
                    goal.desiredTimelineWeeks = program.durationWeeks
                    goal.effectiveTimelineWeeks = program.durationWeeks
                    goal.completedAt = nil
                    goal.updatedAt = .now
                }
                let revision = ProgressEngine.makeInitialRevision(profile: snapshot, on: snapshot.planStartDate)
                revision.sourceRaw = PlanRevisionSource.manual.rawValue
                revision.rationale = "Started a new training block"
                modelContext.insert(revision)
                for review in reviews where review.decision == .pending { review.decide(.dismissed) }
                try modelContext.save()
            }
            originalSnapshot = profile.snapshot
            showsPlanEditor = false
        } catch {
            modelContext.rollback()
            editError = error.localizedDescription
        }
    }

    private var activityBinding: Binding<ActivityLevel> {
        Binding(
            get: { ActivityLevel(rawValue: profile.activityLevelRaw) ?? .moderate },
            set: { profile.activityLevelRaw = $0.rawValue }
        )
    }

    private var experienceBinding: Binding<TrainingExperience> {
        Binding(
            get: { TrainingExperience(rawValue: profile.experienceRaw) ?? .beginner },
            set: { profile.experienceRaw = $0.rawValue }
        )
    }

    private func conditioningBinding(for activity: ConditioningActivity) -> Binding<Bool> {
        Binding(
            get: {
                Set(profile.preferredConditioningRaw.split(separator: ",").compactMap {
                    ConditioningActivity(rawValue: String($0))
                }).contains(activity)
            },
            set: { isSelected in
                var selected = Set(profile.preferredConditioningRaw.split(separator: ",").compactMap {
                    ConditioningActivity(rawValue: String($0))
                })
                if isSelected {
                    selected.insert(activity)
                } else {
                    selected.remove(activity)
                }
                profile.preferredConditioningRaw = selected.map(\.rawValue).sorted().joined(separator: ",")
            }
        )
    }

    private func resetAllData() {
        try? modelContext.delete(model: FoodEntry.self)
        try? modelContext.delete(model: WorkoutCompletion.self)
        try? modelContext.delete(model: WeightLog.self)
        try? modelContext.delete(model: BodyProgressPhoto.self)
        try? modelContext.delete(model: BodyProgressCheckIn.self)
        try? modelContext.delete(model: DailyCheckIn.self)
        try? modelContext.delete(model: NutritionDayLog.self)
        try? modelContext.delete(model: PlanRevision.self)
        try? modelContext.delete(model: WeeklyProgressReview.self)
        try? modelContext.delete(model: WorkoutSessionLog.self)
        try? modelContext.delete(model: ExercisePerformanceLog.self)
        try? modelContext.delete(model: WorkoutSetLog.self)
        try? modelContext.delete(model: ExerciseSubstitutionPreference.self)
        try? modelContext.delete(model: WorkoutExerciseSwap.self)
        try? modelContext.delete(model: TrainingPlanAdjustment.self)
        try? modelContext.delete(model: DailyActivitySummary.self)
        try? modelContext.delete(model: HealthBodyMeasurement.self)
        try? modelContext.delete(model: HealthWorkoutRecord.self)
        try? modelContext.delete(model: HealthRecoverySummary.self)
        try? modelContext.delete(model: HealthNutritionSummary.self)
        try? modelContext.delete(model: AppleHealthConnection.self)
        try? modelContext.delete(model: ProgressScoreRecord.self)
        try? modelContext.delete(model: ProgressAchievement.self)
        try? modelContext.delete(model: AnatomyRegionPriority.self)
        try? modelContext.delete(model: AnatomyGoal.self)
        try? modelContext.delete(model: BodyScanMeasurement.self)
        try? modelContext.delete(model: BodyScanRecord.self)
        try? modelContext.delete(model: UserProfile.self)
        OnboardingDraftStore.clear()
    }

    private func preservePlanRevisionIfNeeded() {
        guard let originalSnapshot, originalSnapshot != profile.snapshot else { return }
        let tomorrow = Calendar.current.date(
            byAdding: .day,
            value: 1,
            to: Calendar.current.startOfDay(for: .now)
        ) ?? .now
        let revision = ProgressEngine.makeInitialRevision(profile: profile.snapshot, on: tomorrow)
        revision.effectiveDate = tomorrow
        revision.sourceRaw = PlanRevisionSource.manual.rawValue
        revision.rationale = "Plan and profile updated"
        do {
            try modelContext.transaction {
                if originalSnapshot.gymSessionMinutes != profile.gymSessionMinutes,
                   let record = programRecords.first(where: { $0.profileID == profile.id && $0.isActive }),
                   let program = record.program, !program.hasFixedDates, !program.blocks.isEmpty {
                    try record.updateSessionBudget(profile.gymSessionMinutes, effectiveDate: tomorrow)
                }
                modelContext.insert(revision)
                try modelContext.save()
            }
        } catch {
            modelContext.rollback()
        }
    }
}
