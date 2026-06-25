import Foundation

enum PlanAdvisor {
    static func recommendation(
        profile: ProfileSnapshot,
        foodEntries: [FoodEntry],
        weightLogs: [WeightLog],
        completions: [WorkoutCompletion],
        today: Date = .now
    ) -> PlanRecommendation {
        let recentWeights = weightLogs
            .filter { $0.date >= DateHelpers.daysAgo(14, from: today) }
            .sorted { $0.date < $1.date }

        guard recentWeights.count >= 2 else {
            return PlanRecommendation(
                severity: .steady,
                title: "Start the feedback loop",
                detail: "Log weight and macros for a few days so Recon can judge the trend.",
                calorieDelta: 0
            )
        }

        let first = recentWeights.prefix(max(1, recentWeights.count / 2)).map(\.weightPounds).average
        let second = recentWeights.suffix(max(1, recentWeights.count / 2)).map(\.weightPounds).average
        let weeklyChange = second - first
        let completionRate = workoutCompletionRate(completions: completions, today: today)

        switch profile.goal {
        case .cut:
            if weeklyChange < -1.8 {
                return PlanRecommendation(severity: .adjust, title: "Cut is moving fast", detail: "Consider adding 100-200 calories or easing cardio if training performance is dropping.", calorieDelta: 150)
            }
            if weeklyChange > -0.3 {
                let detail = completionRate < 0.7 ? "Weight is not moving much and workout completion is low. Tighten adherence before cutting calories harder." : "Weight is barely moving. If macros were consistent, trim 100-200 calories."
                return PlanRecommendation(severity: .adjust, title: "Cut needs a nudge", detail: detail, calorieDelta: completionRate < 0.7 ? 0 : -150)
            }
            return PlanRecommendation(severity: .steady, title: "Cut is on track", detail: "Keep calories steady and keep lifting performance as high as possible.", calorieDelta: 0)
        case .bulk:
            if weeklyChange > 1.2 {
                return PlanRecommendation(severity: .adjust, title: "Bulk is moving fast", detail: "Reduce 100-200 calories to keep the surplus cleaner.", calorieDelta: -150)
            }
            if weeklyChange < 0.2 {
                let detail = completionRate < 0.7 ? "Weight is flat and training consistency is low. Complete the prescribed work before adding food." : "Weight is flat. Add 100-200 calories if performance is not climbing."
                return PlanRecommendation(severity: .adjust, title: "Bulk needs more signal", detail: detail, calorieDelta: completionRate < 0.7 ? 0 : 150)
            }
            return PlanRecommendation(severity: .steady, title: "Bulk is on track", detail: "Keep progressing lifts and avoid chasing scale jumps.", calorieDelta: 0)
        }
    }

    private static func workoutCompletionRate(completions: [WorkoutCompletion], today: Date) -> Double {
        let recent = completions.filter { $0.date >= DateHelpers.daysAgo(7, from: today) }
        guard !recent.isEmpty else { return 1 }
        let done = recent.filter { $0.status == .done }.count
        return Double(done) / Double(recent.count)
    }
}

private extension Array where Element == Double {
    var average: Double {
        guard !isEmpty else { return 0 }
        return reduce(0, +) / Double(count)
    }
}
