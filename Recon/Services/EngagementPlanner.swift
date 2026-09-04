import Foundation

enum DailyQuestKind: String, Identifiable {
    case showUp
    case nutrition
    case training

    var id: String { rawValue }
}

struct DailyQuest: Identifiable, Equatable {
    var kind: DailyQuestKind
    var title: String
    var detail: String
    var progress: Int
    var target: Int
    var rewardPoints: Int

    var id: String { kind.id }

    var isComplete: Bool {
        progress >= target
    }

    var progressFraction: Double {
        guard target > 0 else { return 0 }
        return min(Double(progress) / Double(target), 1)
    }
}

struct EngagementSnapshot: Equatable {
    var streakDays: Int
    var totalPoints: Int
    var todayPoints: Int
    var quests: [DailyQuest]

    var completedQuestCount: Int {
        quests.filter(\.isComplete).count
    }

    var isDailyPathComplete: Bool {
        !quests.isEmpty && completedQuestCount == quests.count
    }
}

enum EngagementPlanner {
    static func snapshot(
        on date: Date = .now,
        foodEntries: [FoodEntry],
        completions: [WorkoutCompletion],
        weightLogs: [WeightLog],
        prescription: WorkoutPrescription,
        profile: ProfileSnapshot? = nil,
        achievements: [ProgressAchievement] = [],
        calendar: Calendar = .current
    ) -> EngagementSnapshot {
        let today = calendar.startOfDay(for: date)
        let todaysFood = foodEntries.filter { calendar.isDate($0.date, inSameDayAs: today) }
        let todaysDoneItems = Set(
            completions
                .filter { $0.status == .done && calendar.isDate($0.date, inSameDayAs: today) }
                .map(\.itemID)
        )
        let hasWeight = weightLogs.contains { calendar.isDate($0.date, inSameDayAs: today) }
        let actionCount = todaysFood.count + todaysDoneItems.count + (hasWeight ? 1 : 0)

        let quests = [
            DailyQuest(
                kind: .showUp,
                title: actionCount > 0 ? "Streak secured" : "Show up",
                detail: "Complete any one Recon action",
                progress: min(actionCount, 1),
                target: 1,
                rewardPoints: 5
            ),
            DailyQuest(
                kind: .nutrition,
                title: "Log your fuel",
                detail: "Add one food entry",
                progress: min(todaysFood.count, 1),
                target: 1,
                rewardPoints: 10
            ),
            DailyQuest(
                kind: .training,
                title: "Finish today's plan",
                detail: prescription.title,
                progress: min(todaysDoneItems.count, prescription.items.count),
                target: max(prescription.items.count, 1),
                rewardPoints: 25
            )
        ]

        let todayBasePoints = min(todaysFood.count, 3) * 5 + todaysDoneItems.count * 10 + (hasWeight ? 5 : 0)
        let todayQuestPoints = quests.filter(\.isComplete).reduce(0) { $0 + $1.rewardPoints }
        let questPoints = lifetimeQuestPoints(
            through: date,
            foodEntries: foodEntries,
            completions: completions,
            weightLogs: weightLogs,
            currentPrescription: prescription,
            profile: profile,
            calendar: calendar
        )

        return EngagementSnapshot(
            streakDays: streakDays(
                through: date,
                foodEntries: foodEntries,
                completions: completions,
                weightLogs: weightLogs,
                calendar: calendar
            ),
            totalPoints: lifetimeBasePoints(
                foodEntries: foodEntries,
                completions: completions,
                weightLogs: weightLogs,
                calendar: calendar
            ) + questPoints + achievements.reduce(0) { $0 + $1.points },
            todayPoints: todayBasePoints + todayQuestPoints,
            quests: quests
        )
    }

    static func streakDays(
        through date: Date,
        foodEntries: [FoodEntry],
        completions: [WorkoutCompletion],
        weightLogs: [WeightLog],
        calendar: Calendar = .current
    ) -> Int {
        let activeDays = Set(
            foodEntries.map { calendar.startOfDay(for: $0.date) }
                + completions.filter { $0.status == .done }.map { calendar.startOfDay(for: $0.date) }
                + weightLogs.map { calendar.startOfDay(for: $0.date) }
        )

        var cursor = calendar.startOfDay(for: date)
        if !activeDays.contains(cursor) {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        var streak = 0
        while activeDays.contains(cursor) {
            streak += 1
            guard let previousDay = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previousDay
        }
        return streak
    }

    private static func lifetimeBasePoints(
        foodEntries: [FoodEntry],
        completions: [WorkoutCompletion],
        weightLogs: [WeightLog],
        calendar: Calendar
    ) -> Int {
        let foodDays = Dictionary(grouping: foodEntries) { calendar.startOfDay(for: $0.date) }
        let foodPoints = foodDays.values.reduce(0) { $0 + min($1.count, 3) * 5 }

        let completedItemKeys = Set(
            completions
                .filter { $0.status == .done }
                .map { "\(calendar.startOfDay(for: $0.date).timeIntervalSince1970)-\($0.itemID)" }
        )
        let workoutPoints = completedItemKeys.count * 10
        let weightPoints = Set(weightLogs.map { calendar.startOfDay(for: $0.date) }).count * 5
        return foodPoints + workoutPoints + weightPoints
    }

    private static func lifetimeQuestPoints(
        through date: Date,
        foodEntries: [FoodEntry],
        completions: [WorkoutCompletion],
        weightLogs: [WeightLog],
        currentPrescription: WorkoutPrescription,
        profile: ProfileSnapshot?,
        calendar: Calendar
    ) -> Int {
        let activeDays = Set(
            foodEntries.map { calendar.startOfDay(for: $0.date) }
                + completions.filter { $0.status == .done }.map { calendar.startOfDay(for: $0.date) }
                + weightLogs.map { calendar.startOfDay(for: $0.date) }
        )
        let nutritionDays = Set(foodEntries.map { calendar.startOfDay(for: $0.date) })

        var points = activeDays.count * 5 + nutritionDays.count * 10
        guard let profile else { return points }

        let today = calendar.startOfDay(for: date)
        let doneByDay = Dictionary(grouping: completions.filter { $0.status == .done }) {
            calendar.startOfDay(for: $0.date)
        }

        for (day, dayCompletions) in doneByDay {
            let dayPrescription = calendar.isDate(day, inSameDayAs: today)
                ? currentPrescription
                : WorkoutPlanner.prescription(for: day, profile: profile)
            let requiredIDs = Set(dayPrescription.items.map(\.id))
            let completedIDs = Set(dayCompletions.map(\.itemID))
            if !requiredIDs.isEmpty && requiredIDs.isSubset(of: completedIDs) {
                points += 25
            }
        }

        return points
    }
}
