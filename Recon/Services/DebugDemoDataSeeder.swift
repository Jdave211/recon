import Foundation
import SwiftData

#if DEBUG
@MainActor
enum DebugDemoDataSeeder {
    private static let markerPrefix = "recon-demo-v2"

    static func seedIfRequested(
        profile: UserProfile,
        modelContext: ModelContext,
        now: Date = .now,
        calendar: Calendar = .current
    ) {
        guard ProcessInfo.processInfo.arguments.contains("-reconSeedProgress") else { return }
        let existingWeights = (try? modelContext.fetch(FetchDescriptor<WeightLog>())) ?? []
        let today = calendar.startOfDay(for: now)
        let startingWeight = profile.startingWeightPounds
        let targetWeight = profile.targetWeightPounds
            ?? NutritionCalculator.plan(for: profile.snapshot, on: today).timeline.targetWeightPounds
        let totalChange = targetWeight - startingWeight
        let seededCurrentWeight = startingWeight + totalChange * 0.30
        profile.targetWeightPounds = targetWeight
        profile.currentWeightPounds = seededCurrentWeight
        clearPendingReviews(modelContext: modelContext)

        let demoWeights = existingWeights.filter { $0.externalID?.hasPrefix(markerPrefix) == true }
        if !demoWeights.isEmpty {
            repairWeights(
                demoWeights,
                startingWeight: startingWeight,
                totalChange: totalChange
            )
            try? modelContext.save()
            return
        }
        let snapshot = profile.snapshot

        seedWeights(
            startingWeight: startingWeight,
            totalChange: totalChange,
            today: today,
            calendar: calendar,
            modelContext: modelContext
        )
        seedNutrition(profile: snapshot, today: today, calendar: calendar, modelContext: modelContext)
        seedActivity(profile: snapshot, today: today, calendar: calendar, modelContext: modelContext)
        seedTraining(profile: snapshot, today: today, calendar: calendar, modelContext: modelContext)
        seedBodyCheckIns(
            startingWeight: startingWeight,
            currentWeight: seededCurrentWeight,
            today: today,
            calendar: calendar,
            modelContext: modelContext
        )
        try? modelContext.save()
    }

    private static func clearPendingReviews(modelContext: ModelContext) {
        let reviews = (try? modelContext.fetch(FetchDescriptor<WeeklyProgressReview>())) ?? []
        for review in reviews where review.decision == .pending {
            modelContext.delete(review)
        }
    }

    private static func repairWeights(
        _ weights: [WeightLog],
        startingWeight: Double,
        totalChange: Double
    ) {
        let noiseByOffset = Dictionary(uniqueKeysWithValues: zip(
            [27, 24, 21, 18, 15, 13, 11, 9, 7, 6, 4, 2, 1, 0],
            [0.2, -0.1, 0.25, -0.2, 0.1, -0.15, 0.15, -0.1, 0.2, -0.2, 0.1, -0.15, 0.05, 0.0]
        ))
        for weight in weights {
            guard let rawOffset = weight.externalID?.split(separator: "-").last,
                  let daysAgo = Int(rawOffset) else { continue }
            let elapsedFraction = Double(27 - daysAgo) / 27
            let goalFraction = 0.04 + elapsedFraction * 0.26
            weight.weightPounds = startingWeight + totalChange * goalFraction + (noiseByOffset[daysAgo] ?? 0)
        }
    }

    private static func seedWeights(
        startingWeight: Double,
        totalChange: Double,
        today: Date,
        calendar: Calendar,
        modelContext: ModelContext
    ) {
        let offsets = [27, 24, 21, 18, 15, 13, 11, 9, 7, 6, 4, 2, 1, 0]
        let noise = [0.2, -0.1, 0.25, -0.2, 0.1, -0.15, 0.15, -0.1, 0.2, -0.2, 0.1, -0.15, 0.05, 0.0]
        for (index, daysAgo) in offsets.enumerated() {
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let elapsedFraction = Double(27 - daysAgo) / 27
            let goalFraction = 0.04 + elapsedFraction * 0.26
            modelContext.insert(WeightLog(
                date: date,
                weightPounds: startingWeight + totalChange * goalFraction + noise[index],
                source: .manual,
                externalID: "\(markerPrefix)-weight-\(daysAgo)",
                sourceName: "Recon demo"
            ))
        }
    }

    private static func seedNutrition(
        profile: ProfileSnapshot,
        today: Date,
        calendar: Calendar,
        modelContext: ModelContext
    ) {
        for daysAgo in stride(from: 13, through: 0, by: -1) {
            guard daysAgo != 5,
                  let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let target = NutritionCalculator.target(for: profile, on: date).macros
            let calorieFactor = [0.97, 1.03, 1.06, 0.95][daysAgo % 4]
            modelContext.insert(FoodEntry(
                date: date,
                name: "Daily nutrition total",
                source: .manual,
                calories: Int((Double(target.calories) * calorieFactor).rounded()),
                proteinGrams: Double(target.proteinGrams) * 0.96,
                carbsGrams: Double(target.carbsGrams) * calorieFactor,
                fatGrams: Double(target.fatGrams) * calorieFactor,
                notes: "Seeded progress demo"
            ))
            modelContext.insert(NutritionDayLog(date: date, status: .finished, finishedAt: date))
        }
    }

    private static func seedActivity(
        profile: ProfileSnapshot,
        today: Date,
        calendar: Calendar,
        modelContext: ModelContext
    ) {
        for daysAgo in stride(from: 27, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let plan = WorkoutPlanner.trainingPlan(for: profile, on: date)
            let stepFactor = [0.86, 0.94, 1.02, 0.91][daysAgo % 4]
            let cardio = plan.weeklyConditioningMinutes > 0
                ? Double(plan.weeklyConditioningMinutes) / 7 * [0.8, 1.0, 1.1][daysAgo % 3]
                : 0
            modelContext.insert(DailyActivitySummary(
                date: date,
                steps: Int((Double(plan.dailyStepTarget) * stepFactor).rounded()),
                activeEnergyCalories: 410 + Double(daysAgo % 5) * 22,
                cardioMinutes: cardio,
                source: .reconFallback
            ))
        }
    }

    private static func seedTraining(
        profile: ProfileSnapshot,
        today: Date,
        calendar: Calendar,
        modelContext: ModelContext
    ) {
        for daysAgo in stride(from: 27, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { continue }
            let prescription = WorkoutPlanner.prescription(for: date, profile: profile)
            let strengthItems = prescription.items.filter(\.supportsSetLogging)
            guard !strengthItems.isEmpty else { continue }

            let session = WorkoutSessionLog(
                date: date,
                prescriptionID: prescription.id,
                title: prescription.title,
                startedAt: date,
                completedAt: calendar.date(byAdding: .minute, value: prescription.plannedSessionMinutes, to: date)
            )
            modelContext.insert(session)

            let trainingProgress = Double(27 - daysAgo) / 27
            for (itemIndex, item) in strengthItems.enumerated() {
                modelContext.insert(WorkoutCompletion(
                    date: date,
                    itemID: item.id,
                    workoutTitle: prescription.title,
                    itemTitle: item.title,
                    status: .done,
                    completedAt: date
                ))
                let exercise = ExercisePerformanceLog(
                    sessionID: session.id,
                    item: item,
                    itemOrder: itemIndex,
                    status: .done
                )
                modelContext.insert(exercise)

                let setCount = max(item.prescribedSets ?? 1, 1)
                for setIndex in 0..<setCount {
                    let reps: Int
                    let load: Double
                    if item.loadBasis == .bodyweight {
                        reps = min((item.minimumReps ?? 6) + Int((trainingProgress * 4).rounded()), item.maximumReps ?? 15)
                        load = 0
                    } else {
                        reps = max((item.minimumReps ?? 6) + (setIndex == 0 ? 1 : 0), 1)
                        load = demoLoad(for: item) * (1 + trainingProgress * 0.08)
                    }
                    modelContext.insert(WorkoutSetLog(
                        exerciseLogID: exercise.id,
                        setIndex: setIndex,
                        reps: reps,
                        loadPounds: (load * 2).rounded() / 2
                    ))
                }
            }
        }
    }

    private static func seedBodyCheckIns(
        startingWeight: Double,
        currentWeight: Double,
        today: Date,
        calendar: Calendar,
        modelContext: ModelContext
    ) {
        guard let baselineDate = calendar.date(byAdding: .day, value: -27, to: today) else { return }
        modelContext.insert(BodyProgressCheckIn(
            date: baselineDate,
            weightPounds: startingWeight,
            chestInches: 40.0,
            waistInches: 33.0,
            armInches: 14.2,
            thighInches: 22.5,
            notes: "Baseline"
        ))
        modelContext.insert(BodyProgressCheckIn(
            date: today,
            weightPounds: currentWeight,
            chestInches: 40.5,
            waistInches: 33.1,
            armInches: 14.5,
            thighInches: 22.8,
            notes: "Latest check-in"
        ))
    }

    private static func demoLoad(for item: WorkoutItem) -> Double {
        switch item.id {
        case let id where id.contains("deadlift"): 225
        case let id where id.contains("squat") || id.contains("leg-press"): 185
        case let id where id.contains("rdl"): 175
        case let id where id.contains("bench"): 135
        case let id where id.contains("row"): 120
        case let id where id.contains("pulldown"): 110
        case let id where id.contains("ohp") || id.contains("press"): 75
        case let id where id.contains("raise"): 20
        default: item.loadBasis == .perHand ? 35 : 80
        }
    }
}
#endif
