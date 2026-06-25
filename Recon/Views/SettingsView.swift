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
                    Stepper("Age \(profile.age)", value: $profile.age, in: 13...90)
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
                    Toggle("Include cardio and steps", isOn: $profile.wantsCardio)
                }

                Section("Planned") {
                    Label("Apple Sign In will be added when backend auth is ready.", systemImage: "person.crop.circle.badge.plus")
                    Label("Supabase food estimation and barcode lookup plug into the existing service protocol.", systemImage: "server.rack")
                }

                Section {
                    Button(role: .destructive) {
                        resetAllData()
                    } label: {
                        Label("Reset local data", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Settings")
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
            set: { profile.desiredTimelineWeeks = $0 > 0 ? $0 : nil }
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

    private func resetAllData() {
        foods.forEach(modelContext.delete)
        completions.forEach(modelContext.delete)
        weights.forEach(modelContext.delete)
        checkIns.forEach(modelContext.delete)
        profiles.forEach(modelContext.delete)
    }
}
