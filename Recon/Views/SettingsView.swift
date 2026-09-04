import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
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
                    Picker("Goal", selection: goalBinding) {
                        ForEach(GoalType.allCases) { goal in
                            Text(goal.title).tag(goal)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField("Target weight", value: targetWeightBinding, format: .number.precision(.fractionLength(1)))
                        .keyboardType(.decimalPad)

                    Stepper(
                        profile.desiredTimelineWeeks.map { "Desired timeline \($0) weeks" } ?? "Use Recon timeline",
                        value: desiredTimelineBinding,
                        in: 0...52
                    )

                    let timeline = NutritionCalculator.goalTimeline(for: profile.snapshot)
                    Text(timeline.summary)
                        .font(.footnote)
                        .foregroundStyle(timeline.safetyStatus == .unsafe ? .red : .secondary)
                    Text(timeline.safetyNote)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
        }
    }

    private var goalBinding: Binding<GoalType> {
        Binding(
            get: { GoalType(rawValue: profile.goalRaw) ?? .cut },
            set: { newGoal in
                profile.goalRaw = newGoal.rawValue
                if newGoal == .cut, (profile.targetWeightPounds ?? profile.currentWeightPounds) >= profile.currentWeightPounds {
                    profile.targetWeightPounds = max(profile.currentWeightPounds - 15, 1)
                } else if newGoal == .bulk, (profile.targetWeightPounds ?? profile.currentWeightPounds) <= profile.currentWeightPounds {
                    profile.targetWeightPounds = profile.currentWeightPounds + 12
                }
            }
        )
    }

    private var targetWeightBinding: Binding<Double> {
        Binding(
            get: {
                if let target = profile.targetWeightPounds, target > 0 {
                    return target
                }
                return (GoalType(rawValue: profile.goalRaw) ?? .cut) == .cut ? max(profile.currentWeightPounds - 15, 1) : profile.currentWeightPounds + 12
            },
            set: { profile.targetWeightPounds = max($0, 1) }
        )
    }

    private var desiredTimelineBinding: Binding<Int> {
        Binding(
            get: { profile.desiredTimelineWeeks ?? 0 },
            set: { weeks in
                profile.desiredTimelineWeeks = weeks > 0 ? weeks : nil
                profile.paceDifficultyRaw = nil
            }
        )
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
        modelContext.insert(revision)
    }
}
