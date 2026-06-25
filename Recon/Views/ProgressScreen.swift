import SwiftData
import SwiftUI

struct ProgressScreen: View {
    @Bindable var profile: UserProfile
    @Query(sort: \FoodEntry.date, order: .reverse) private var foodEntries: [FoodEntry]
    @Query(sort: \WorkoutCompletion.completedAt, order: .reverse) private var completions: [WorkoutCompletion]
    @Query(sort: \WeightLog.date, order: .reverse) private var weightLogs: [WeightLog]

    private var recommendation: PlanRecommendation {
        PlanAdvisor.recommendation(
            profile: profile.snapshot,
            foodEntries: foodEntries,
            weightLogs: weightLogs,
            completions: completions
        )
    }

    private var plan: CutBulkPlan {
        NutritionCalculator.plan(for: profile.snapshot)
    }

    private var completedCount: Int {
        completions.filter { $0.status == .done }.count
    }

    private var missedCount: Int {
        completions.filter { $0.status == .missed }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MetricCard(title: "Recommendation", value: recommendation.title, footnote: recommendation.detail) {
                        if recommendation.calorieDelta != 0 {
                            Text("\(recommendation.calorieDelta > 0 ? "+" : "")\(recommendation.calorieDelta) kcal suggested")
                                .font(.subheadline.weight(.semibold))
                        }
                    }

                    PlanOverviewCard(plan: plan)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Plan phases")
                            .font(.headline)
                        ForEach(plan.timeline.phases) { phase in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Weeks \(phase.weekStart)-\(phase.weekEnd)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(phase.title)
                                        .font(.subheadline.weight(.semibold))
                                }
                                Text(phase.trainingFocus)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Text(phase.cardioFocus)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(12)
                            .background(.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .padding(16)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    PlanGuidanceCard(title: "Nutrition guidance", items: plan.nutritionGuidance)
                    PlanGuidanceCard(title: "Training guidance", items: plan.trainingGuidance)

                    HStack(spacing: 12) {
                        MetricCard(title: "Completed", value: "\(completedCount)", footnote: "Workout items")
                        MetricCard(title: "Missed", value: "\(missedCount)", footnote: "Signals for adjustment")
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Weight trend")
                            .font(.headline)
                        if weightLogs.isEmpty {
                            EmptyState(systemImage: "scalemass", title: "No trend yet", message: "Log body weight several times per week.")
                        } else {
                            ForEach(weightLogs.prefix(10)) { log in
                                HStack {
                                    Text(log.date, style: .date)
                                    Spacer()
                                    Text("\(log.weightPounds, specifier: "%.1f") lb")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .font(.subheadline)
                            }
                        }
                    }
                    .padding(16)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .padding(16)
            }
            .navigationTitle("Progress")
        }
    }
}
