import SwiftData
import SwiftUI

struct OnboardingView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var goal: GoalType = .cut
    @State private var sex: BiologicalSex = .male
    @State private var age = 28
    @State private var feet = 5
    @State private var inches = 10
    @State private var weight = 185.0
    @State private var targetWeight = 170.0
    @State private var desiredWeeks = 0
    @State private var activityLevel: ActivityLevel = .moderate
    @State private var experience: TrainingExperience = .beginner
    @State private var equipment: Set<EquipmentAccess> = [.fullGym]
    @State private var trainingDays: Set<Int> = [2, 4, 6]
    @State private var wantsCardio = true

    private var previewProfile: ProfileSnapshot {
        ProfileSnapshot(
            goal: goal,
            sex: sex,
            age: age,
            heightInches: Double(feet * 12 + inches),
            currentWeightPounds: weight,
            targetWeightPounds: targetWeight,
            planStartDate: .now,
            desiredTimelineWeeks: desiredWeeks > 0 ? desiredWeeks : nil,
            activityLevel: activityLevel,
            experience: experience,
            equipment: equipment.isEmpty ? [.bodyweight] : equipment,
            preferredTrainingWeekdays: trainingDays,
            wantsCardio: wantsCardio
        )
    }

    private var timelinePreview: GoalTimelinePlan {
        NutritionCalculator.goalTimeline(for: previewProfile)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Recon")
                                .font(.largeTitle.bold())
                            Text("Set up the cut or bulk feedback loop.")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }

                        section("Goal") {
                            Picker("Goal", selection: $goal) {
                                ForEach(GoalType.allCases) { goal in
                                    Text(goal.title).tag(goal)
                                }
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: goal) { _, newGoal in
                                targetWeight = newGoal == .cut ? max(weight - 15, 1) : weight + 12
                            }
                        }

                        section("Body") {
                            Picker("Sex", selection: $sex) {
                                ForEach(BiologicalSex.allCases) { sex in
                                    Text(sex.rawValue.capitalized).tag(sex)
                                }
                            }
                            .pickerStyle(.segmented)

                            Stepper("Age \(age)", value: $age, in: 13...90)
                            Stepper("Height \(feet) ft", value: $feet, in: 4...7)
                            Stepper("Extra inches \(inches)", value: $inches, in: 0...11)

                            HStack {
                                Text("Weight")
                                Spacer()
                                TextField("Weight", value: $weight, format: .number.precision(.fractionLength(1)))
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                                Text("lb")
                                    .foregroundStyle(.secondary)
                            }
                            .onChange(of: weight) { _, newWeight in
                                if goal == .cut, targetWeight >= newWeight {
                                    targetWeight = max(newWeight - 15, 1)
                                } else if goal == .bulk, targetWeight <= newWeight {
                                    targetWeight = newWeight + 12
                                }
                            }
                        }

                        section("Target") {
                            HStack {
                                Text("Target weight")
                                Spacer()
                                TextField("Target", value: $targetWeight, format: .number.precision(.fractionLength(1)))
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 100)
                                Text("lb")
                                    .foregroundStyle(.secondary)
                            }

                            Stepper(
                                desiredWeeks > 0 ? "Desired timeline \(desiredWeeks) weeks" : "Use Recon timeline",
                                value: $desiredWeeks,
                                in: 0...52
                            )

                            VStack(alignment: .leading, spacing: 8) {
                                Label(timelinePreview.summary, systemImage: "calendar.badge.clock")
                                Label(timelinePreview.safetyNote, systemImage: safetyIcon(for: timelinePreview.safetyStatus))
                            }
                            .font(.footnote)
                            .foregroundStyle(timelinePreview.safetyStatus == .unsafe ? .red : .secondary)
                        }

                        section("Training") {
                            Picker("Activity", selection: $activityLevel) {
                                ForEach(ActivityLevel.allCases) { level in
                                    Text(level.title).tag(level)
                                }
                            }

                            Picker("Experience", selection: $experience) {
                                ForEach(TrainingExperience.allCases) { level in
                                    Text(level.title).tag(level)
                                }
                            }

                            VStack(alignment: .leading, spacing: 12) {
                                Text("Equipment")
                                    .font(.subheadline.weight(.medium))
                                ForEach(EquipmentAccess.allCases) { item in
                                    Toggle(item.title, isOn: binding(for: item))
                                }
                            }

                            VStack(alignment: .leading, spacing: 12) {
                                Text("Training days")
                                    .font(.subheadline.weight(.medium))
                                WeekdayPicker(selection: $trainingDays)
                            }

                            Toggle("Include cardio and steps when useful", isOn: $wantsCardio)
                        }

                        Button {
                            saveProfile()
                        } label: {
                            Label("Start Recon", systemImage: "arrow.right.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                    .frame(width: max(0, proxy.size.width - 40), alignment: .leading)
                    .padding(20)
                }
            }
            .navigationTitle("Setup")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func binding(for item: EquipmentAccess) -> Binding<Bool> {
        Binding(
            get: { equipment.contains(item) },
            set: { isOn in
                if isOn {
                    equipment.insert(item)
                } else {
                    equipment.remove(item)
                }
            }
        )
    }

    private func saveProfile() {
        let height = Double(feet * 12 + inches)
        let selectedEquipment = equipment.isEmpty ? Set([EquipmentAccess.bodyweight]) : equipment
        let profile = UserProfile(
            goal: goal,
            sex: sex,
            age: age,
            heightInches: height,
            startingWeightPounds: weight,
            currentWeightPounds: weight,
            targetWeightPounds: targetWeight,
            planStartDate: .now,
            desiredTimelineWeeks: desiredWeeks > 0 ? desiredWeeks : nil,
            activityLevel: activityLevel,
            experience: experience,
            equipment: selectedEquipment,
            preferredTrainingWeekdays: trainingDays,
            wantsCardio: wantsCardio
        )
        modelContext.insert(profile)
    }

    private func safetyIcon(for status: PlanSafetyStatus) -> String {
        switch status {
        case .recommended: "checkmark.seal"
        case .intensified: "flame"
        case .maxSafe: "exclamationmark.triangle"
        case .unsafe: "xmark.octagon"
        }
    }
}

struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    private let days = [
        (1, "S"),
        (2, "M"),
        (3, "T"),
        (4, "W"),
        (5, "T"),
        (6, "F"),
        (7, "S")
    ]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(days, id: \.0) { day in
                Button {
                    if selection.contains(day.0) {
                        selection.remove(day.0)
                    } else {
                        selection.insert(day.0)
                    }
                } label: {
                    Text(day.1)
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.bordered)
                .tint(selection.contains(day.0) ? .primary : .secondary)
                .accessibilityLabel("Training day \(day.1)")
            }
        }
    }
}
