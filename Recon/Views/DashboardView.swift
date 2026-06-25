import SwiftData
import SwiftUI

struct DashboardView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FoodEntry.date, order: .reverse) private var foodEntries: [FoodEntry]
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \WeightLog.date, order: .reverse) private var weightLogs: [WeightLog]

    @State private var weightInput = ""

    private var target: NutritionTarget {
        NutritionCalculator.target(for: profile.snapshot)
    }

    private var plan: CutBulkPlan {
        NutritionCalculator.plan(for: profile.snapshot)
    }

    private var totals: DailyMacroTotals {
        NutritionCalculator.totals(for: foodEntries)
    }

    private var prescription: WorkoutPrescription {
        WorkoutPlanner.prescription(profile: profile.snapshot)
    }

    private var upcomingPrescriptions: [WorkoutPrescription] {
        (1...3).compactMap { offset in
            Calendar.current.date(byAdding: .day, value: offset, to: .now)
        }
        .map { WorkoutPlanner.prescription(for: $0, profile: profile.snapshot) }
    }

    private var todaysCompletedCount: Int {
        completions.filter {
            DateHelpers.isSameDay($0.date, prescription.date) && $0.status == .done
        }.count
    }

    private var weightProgressText: String {
        "\(profile.currentWeightPounds.formatted(.number.precision(.fractionLength(1)))) -> \(plan.timeline.targetWeightPounds.formatted(.number.precision(.fractionLength(1)))) lb"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.snapshot.goal.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        Text("Home")
                            .font(.largeTitle.bold())
                    }

                    progressCard

                    workoutSection
                }
                .padding(16)
            }
            .navigationTitle("Recon")
        }
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Progress")
                        .font(.headline)
                    Text(plan.timeline.summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Text("W\(plan.timeline.currentWeek)")
                    .font(.title2.bold())
                Text("/ \(plan.timeline.effectiveWeeks)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                ProgressStat(title: "Weight", value: weightProgressText)
                ProgressStat(title: "Calories", value: "\(totals.calories)/\(target.macros.calories)")
                ProgressStat(title: "Workout", value: "\(todaysCompletedCount)/\(prescription.items.count)")
            }

            MacroBar(label: "Calories", current: Double(totals.calories), target: Double(target.macros.calories), unit: "kcal", tint: .blue)
            MacroBar(label: "Protein", current: totals.proteinGrams, target: Double(target.macros.proteinGrams), unit: "g", tint: .green)

            HStack(spacing: 8) {
                TextField("Log weight", text: $weightInput)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                Button {
                    saveWeight()
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel("Save weight")
            }
            if let latest = weightLogs.first {
                Text("Latest: \(latest.weightPounds, specifier: "%.1f") lb")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var workoutSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Workouts")
                    .font(.title3.bold())
                Text("Tap a movement for the demo and instructions.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(prescription.title)
                            .font(.headline)
                        Text(prescription.focus)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Text("Today")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.blue.opacity(0.12), in: Capsule())
                        .foregroundStyle(.blue)
                }

                WorkoutChecklist(prescription: prescription, completions: completions, profile: profile.snapshot)
            }
            .padding(16)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                Text("Next up")
                    .font(.headline)
                ForEach(upcomingPrescriptions) { upcoming in
                    UpcomingWorkoutRow(prescription: upcoming)
                }
            }
            .padding(16)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func saveWeight() {
        guard let value = Double(weightInput), value > 0 else { return }
        profile.currentWeightPounds = value
        modelContext.insert(WeightLog(weightPounds: value))
        weightInput = ""
    }
}

private struct ProgressStat: View {
    var title: String
    var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct UpcomingWorkoutRow: View {
    var prescription: WorkoutPrescription

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(prescription.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(prescription.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(prescription.focus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Label("\(prescription.items.count)", systemImage: "checklist")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
