import Foundation
import SwiftData

enum ProgressEngine {
    static let baselineWeighInDays = 3
    static let reliableTrendWeighInDays = 7
    static let trendWindowDays = 28

    static func snapshot(
        profile: ProfileSnapshot,
        weightLogs: [WeightLog],
        foodEntries: [FoodEntry] = [],
        nutritionDays: [NutritionDayLog] = [],
        completions: [WorkoutCompletion] = [],
        activity: [DailyActivitySummary] = [],
        revisions: [PlanRevision] = [],
        sessions: [WorkoutSessionLog] = [],
        exerciseLogs: [ExercisePerformanceLog] = [],
        setLogs: [WorkoutSetLog] = [],
        healthWorkouts: [HealthWorkoutRecord] = [],
        workoutProgram: GeneratedWorkoutProgram? = nil,
        today: Date = .now,
        calendar: Calendar = .current
    ) -> ProgressSnapshot {
        let today = calendar.startOfDay(for: today)
        let plan = NutritionCalculator.plan(for: profile, on: today)
        let targetRate = activeRevision(on: today, revisions: revisions)?.targetWeeklyChangePounds
            ?? plan.weeklyWeightChangePounds
        let daily = dailyWeights(from: weightLogs, calendar: calendar)
        let recentStart = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: today)) ?? today
        let recentWeights = daily.filter { $0.date >= recentStart && $0.date <= today }
        let trendWeight = recentWeights.count >= baselineWeighInDays ? median(recentWeights.map(\.weight)) : nil
        let observedRate = robustWeeklyVelocity(dailyWeights: daily, today: today, calendar: calendar)
        let trendPoints = chartPoints(dailyWeights: daily, calendar: calendar)
        let expectedWeight = expectedWeight(
            profile: profile,
            targetWeeklyChange: targetRate,
            targetWeight: plan.timeline.targetWeightPounds,
            today: today,
            calendar: calendar
        )
        let physicalOutcomeProgress = trendWeight.map {
            NutritionCalculator.goalProgress(
                startingWeight: profile.currentPlanStartingWeight,
                currentWeight: $0,
                targetWeight: plan.timeline.targetWeightPounds
            )
        } ?? 0
        let isComplete = sustainedGoalCompletion(
            goal: profile.goal,
            targetWeight: plan.timeline.targetWeightPounds,
            dailyWeights: daily,
            today: today,
            calendar: calendar
        )
        let confidence = confidence(recentCount: recentWeights.count, hasVelocity: observedRate != nil)
        let execution = executionScore(
            profile: profile,
            weightLogs: weightLogs,
            foodEntries: foodEntries,
            nutritionDays: nutritionDays,
            completions: completions,
            activity: activity,
            revisions: revisions,
            sessions: sessions,
            exerciseLogs: exerciseLogs,
            setLogs: setLogs,
            healthWorkouts: healthWorkouts,
            workoutProgram: workoutProgram,
            today: today,
            calendar: calendar
        )
        let performance = performanceScore(
            profile: profile,
            sessions: sessions,
            exerciseLogs: exerciseLogs,
            setLogs: setLogs,
            trainingExecution: execution.breakdown.training,
            today: today,
            calendar: calendar
        )
        let state = state(
            profile: profile,
            trendWeight: trendWeight,
            expectedWeight: expectedWeight,
            observedRate: observedRate,
            targetRate: targetRate,
            isComplete: isComplete
        )
        let policy = ProgressScoringPolicy.current
        let scoreIsProvisional = recentWeights.count < baselineWeighInDays
        let combined = combinedProgress(
            physicalOutcome: physicalOutcomeProgress,
            execution: execution.score,
            performance: performance.score,
            hasBaseline: !scoreIsProvisional,
            isGoalComplete: isComplete,
            policy: policy
        )
        let totalPlanDays = max(plan.timeline.effectiveWeeks * 7, 1)
        let elapsedPlanDays = max(
            calendar.dateComponents([.day], from: profile.planStartDate, to: today).day ?? 0,
            0
        )
        let scheduleProgress = min(Double(elapsedPlanDays) / Double(totalPlanDays), 1)
        let scoreConfidence: ProgressConfidence = scoreIsProvisional
            ? .low
            : performance.isProvisional ? .medium : confidence

        return ProgressSnapshot(
            state: state,
            confidence: confidence,
            goalProgress: combined.score,
            trendWeightPounds: trendWeight,
            expectedWeightPounds: expectedWeight,
            observedWeeklyChangePounds: observedRate,
            targetWeeklyChangePounds: targetRate,
            projectedCompletionDate: projectedCompletionDate(
                trendWeight: trendWeight,
                targetWeight: plan.timeline.targetWeightPounds,
                observedWeeklyChange: observedRate,
                today: today,
                calendar: calendar
            ),
            uniqueRecentWeighInDays: recentWeights.count,
            weighInsNeededForBaseline: max(baselineWeighInDays - recentWeights.count, 0),
            hasReliableTrend: observedRate != nil,
            isGoalComplete: isComplete,
            nextAction: nextAction(for: state, weighInsNeeded: max(baselineWeighInDays - recentWeights.count, 0)),
            trendPoints: trendPoints,
            adherence: execution.adherence,
            physicalOutcomeProgress: isComplete ? 1 : physicalOutcomeProgress,
            executionProgress: execution.score,
            performanceProgress: performance.score,
            combinedProgress: combined.score,
            rawCombinedProgress: combined.raw,
            scheduleProgress: scheduleProgress,
            scoreIsProvisional: scoreIsProvisional,
            performanceIsProvisional: performance.isProvisional,
            scoreConfidence: scoreConfidence,
            scoreHeadline: scoreHeadline(
                profile: profile,
                trendWeight: trendWeight,
                isGoalComplete: isComplete,
                isProvisional: scoreIsProvisional
            ),
            scoringPolicyVersion: policy.policyVersion,
            executionBreakdown: execution.breakdown
        )
    }

    static func combinedProgress(
        physicalOutcome: Double,
        execution: Double,
        performance: Double,
        hasBaseline: Bool,
        isGoalComplete: Bool,
        policy: ProgressScoringPolicy = .current
    ) -> (raw: Double, score: Double) {
        let outcome = clamp(physicalOutcome)
        let execution = clamp(execution)
        let performance = clamp(performance)
        let raw = outcome * policy.outcomeWeight
            + execution * policy.executionWeight
            + performance * policy.performanceWeight
        if isGoalComplete { return (raw, 1) }
        if !hasBaseline {
            return (raw, min(execution * policy.provisionalMaximum, policy.provisionalMaximum))
        }
        return (
            raw,
            min(raw, outcome + policy.maximumLeadOverOutcome, policy.preCompletionMaximum)
        )
    }

    static func dailyWeights(
        from logs: [WeightLog],
        calendar: Calendar = .current
    ) -> [(date: Date, weight: Double)] {
        Dictionary(grouping: logs) { calendar.startOfDay(for: $0.date) }
            .map { day, entries in
                (date: day, weight: median(entries.map(\.weightPounds)))
            }
            .sorted { $0.date < $1.date }
    }

    static func robustWeeklyVelocity(
        weightLogs: [WeightLog],
        today: Date = .now,
        calendar: Calendar = .current
    ) -> Double? {
        robustWeeklyVelocity(
            dailyWeights: dailyWeights(from: weightLogs, calendar: calendar),
            today: today,
            calendar: calendar
        )
    }

    static func activeRevision(on date: Date, revisions: [PlanRevision]) -> PlanRevision? {
        revisions
            .filter { $0.effectiveDate <= date }
            .max { lhs, rhs in
                if lhs.effectiveDate != rhs.effectiveDate { return lhs.effectiveDate < rhs.effectiveDate }
                return lhs.createdAt < rhs.createdAt
            }
    }

    static func targetMacros(
        on date: Date,
        profile: ProfileSnapshot,
        revisions: [PlanRevision],
        calendar: Calendar = .current
    ) -> MacroTarget {
        let trainingDays = profile.preferredTrainingWeekdays.isEmpty
            ? WorkoutPlanner.defaultTrainingDays(for: profile)
            : profile.preferredTrainingWeekdays
        let isTrainingDay = trainingDays.contains(calendar.component(.weekday, from: date))
        if let revision = activeRevision(on: date, revisions: revisions) {
            return revision.macros(isTrainingDay: isTrainingDay)
        }
        return NutritionCalculator.target(for: profile, on: date).macros
    }

    static func makeInitialRevision(profile: ProfileSnapshot, on date: Date = .now) -> PlanRevision {
        let plan = NutritionCalculator.plan(for: profile, on: date)
        let trainingPlan = WorkoutPlanner.trainingPlan(for: profile, on: date)
        return PlanRevision(
            effectiveDate: profile.planStartDate,
            source: .initial,
            goal: profile.goal,
            trainingMacros: plan.trainingDayMacros,
            restMacros: plan.restDayMacros,
            targetWeeklyChangePounds: plan.weeklyWeightChangePounds,
            dailyStepTarget: trainingPlan.dailyStepTarget,
            weeklyCardioMinutes: trainingPlan.weeklyConditioningMinutes,
            rationale: "Initial target-weight plan"
        )
    }

    private static func robustWeeklyVelocity(
        dailyWeights: [(date: Date, weight: Double)],
        today: Date,
        calendar: Calendar
    ) -> Double? {
        let start = calendar.date(byAdding: .day, value: -(trendWindowDays - 1), to: calendar.startOfDay(for: today)) ?? today
        let values = dailyWeights.filter { $0.date >= start && $0.date <= today }
        guard values.count >= reliableTrendWeighInDays,
              let first = values.first,
              let last = values.last,
              calendar.dateComponents([.day], from: first.date, to: last.date).day ?? 0 >= 13 else {
            return nil
        }

        var slopes: [Double] = []
        for firstIndex in values.indices {
            for secondIndex in values.indices where secondIndex > firstIndex {
                let days = calendar.dateComponents(
                    [.day],
                    from: values[firstIndex].date,
                    to: values[secondIndex].date
                ).day ?? 0
                guard days > 0 else { continue }
                slopes.append((values[secondIndex].weight - values[firstIndex].weight) / Double(days))
            }
        }
        guard !slopes.isEmpty else { return nil }
        return median(slopes) * 7
    }

    private static func chartPoints(
        dailyWeights: [(date: Date, weight: Double)],
        calendar: Calendar
    ) -> [WeightTrendPoint] {
        dailyWeights.map { entry in
            let start = calendar.date(byAdding: .day, value: -6, to: entry.date) ?? entry.date
            let window = dailyWeights.filter { $0.date >= start && $0.date <= entry.date }
            return WeightTrendPoint(
                date: entry.date,
                rawWeightPounds: entry.weight,
                rollingMedianPounds: window.count >= baselineWeighInDays ? median(window.map(\.weight)) : nil
            )
        }
    }

    private static func expectedWeight(
        profile: ProfileSnapshot,
        targetWeeklyChange: Double,
        targetWeight: Double,
        today: Date,
        calendar: Calendar
    ) -> Double {
        let elapsedDays = max(calendar.dateComponents([.day], from: profile.planStartDate, to: today).day ?? 0, 0)
        let raw = profile.currentPlanStartingWeight + targetWeeklyChange * Double(elapsedDays) / 7
        switch profile.goal {
        case .cut: return max(raw, targetWeight)
        case .bulk: return min(raw, targetWeight)
        }
    }

    private static func sustainedGoalCompletion(
        goal: GoalType,
        targetWeight: Double,
        dailyWeights: [(date: Date, weight: Double)],
        today: Date,
        calendar: Calendar
    ) -> Bool {
        let finalWeekStart = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: today)) ?? today
        guard dailyWeights.filter({ $0.date >= finalWeekStart && $0.date <= today }).count >= baselineWeighInDays else {
            return false
        }

        let tolerance = targetWeight * 0.005
        for offset in stride(from: 6, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: today)),
                  let windowStart = calendar.date(byAdding: .day, value: -6, to: day) else { return false }
            let values = dailyWeights.filter { $0.date >= windowStart && $0.date <= day }.map(\.weight)
            guard values.count >= baselineWeighInDays else { return false }
            let trend = median(values)
            switch goal {
            case .cut where trend > targetWeight + tolerance: return false
            case .bulk where trend < targetWeight - tolerance: return false
            default: break
            }
        }
        return true
    }

    private static func projectedCompletionDate(
        trendWeight: Double?,
        targetWeight: Double,
        observedWeeklyChange: Double?,
        today: Date,
        calendar: Calendar
    ) -> Date? {
        guard let trendWeight, let rate = observedWeeklyChange, abs(rate) >= 0.05 else { return nil }
        let remaining = targetWeight - trendWeight
        guard remaining == 0 || remaining.sign == rate.sign else { return nil }
        let weeks = abs(remaining / rate)
        guard weeks.isFinite, weeks <= 104 else { return nil }
        return calendar.date(byAdding: .day, value: Int((weeks * 7).rounded()), to: today)
    }

    private static func confidence(recentCount: Int, hasVelocity: Bool) -> ProgressConfidence {
        if hasVelocity && recentCount >= 5 { return .high }
        if recentCount >= baselineWeighInDays { return .medium }
        return .low
    }

    private static func state(
        profile: ProfileSnapshot,
        trendWeight: Double?,
        expectedWeight: Double,
        observedRate: Double?,
        targetRate: Double,
        isComplete: Bool
    ) -> ProgressState {
        if isComplete { return .goalReached }
        guard let trendWeight else { return .collectingData }
        guard let observedRate, abs(targetRate) > 0.05 else { return .needsReview }

        let direction = targetRate >= 0 ? 1.0 : -1.0
        let alignedRate = observedRate * direction
        let targetIntensity = abs(targetRate)
        if alignedRate < targetIntensity * 0.6 { return .behind }
        if alignedRate > targetIntensity * 1.25 { return .needsReview }

        let expectedDelta = (trendWeight - expectedWeight) * direction
        return expectedDelta > max(abs(targetRate) * 0.5, 0.25) ? .ahead : .onPace
    }

    private static func nextAction(for state: ProgressState, weighInsNeeded: Int) -> String {
        switch state {
        case .collectingData: "Add \(weighInsNeeded) more weigh-in\(weighInsNeeded == 1 ? "" : "s") this week."
        case .onPace: "Keep this week's targets steady."
        case .ahead: "Stay consistent; faster is not automatically better."
        case .behind: "Finish logging before Recon changes your plan."
        case .needsReview: "Open your weekly review before changing targets."
        case .goalReached: "Hold the trend for a stable finish."
        }
    }

    private struct ExecutionResult {
        var score: Double
        var breakdown: ExecutionScoreBreakdown
        var adherence: AdherenceSummary
    }

    private struct PerformanceResult {
        var score: Double
        var isProvisional: Bool
    }

    private static func executionScore(
        profile: ProfileSnapshot,
        weightLogs: [WeightLog],
        foodEntries: [FoodEntry],
        nutritionDays: [NutritionDayLog],
        completions: [WorkoutCompletion],
        activity: [DailyActivitySummary],
        revisions: [PlanRevision],
        sessions: [WorkoutSessionLog],
        exerciseLogs: [ExercisePerformanceLog],
        setLogs: [WorkoutSetLog],
        healthWorkouts: [HealthWorkoutRecord],
        workoutProgram: GeneratedWorkoutProgram?,
        today: Date,
        calendar: Calendar
    ) -> ExecutionResult {
        let end = calendar.startOfDay(for: today)
        let rollingStart = calendar.date(byAdding: .day, value: -6, to: end) ?? end
        let planStart = min(calendar.startOfDay(for: profile.planStartDate), end)
        let start = max(rollingStart, planStart)
        let elapsedDays = max((calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1, 1)
        let days = (0..<elapsedDays).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let finishedDates = Set(
            nutritionDays
                .filter { $0.status == .finished && $0.date >= start && $0.date <= today }
                .map { calendar.startOfDay(for: $0.date) }
        )
        var dailyNutritionScores: [Double] = []
        var finishedCalorieScores: [Double] = []
        var finishedProteinScores: [Double] = []
        var hasSafetyViolation = false
        for day in days {
            guard finishedDates.contains(day) else {
                dailyNutritionScores.append(0)
                continue
            }
            let totals = NutritionCalculator.totals(for: foodEntries, on: day)
            let target = targetMacros(on: day, profile: profile, revisions: revisions, calendar: calendar)
            let violatesFloor = totals.calories < calorieSafetyFloor(for: profile)
            hasSafetyViolation = hasSafetyViolation || violatesFloor
            let calories = violatesFloor ? 0 : calorieAccuracy(actual: totals.calories, target: target.calories)
            let protein = proteinAccuracy(actual: totals.proteinGrams, target: target.proteinGrams)
            finishedCalorieScores.append(calories)
            finishedProteinScores.append(protein)
            dailyNutritionScores.append(violatesFloor ? 0 : calories * 0.65 + protein * 0.35)
        }
        let nutritionScore = average(dailyNutritionScores)

        let sessionDates = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.date) })
        var prescribedStrengthCount = 0
        var completedStrengthCount = 0
        var setLoggedStrengthCount = 0
        for day in days {
            let prescription = WorkoutPlanner.prescription(for: day, profile: profile, program: workoutProgram)
            let strengthItems = prescription.items.filter(\.supportsSetLogging)
            guard !strengthItems.isEmpty else { continue }
            prescribedStrengthCount += strengthItems.count
            let doneIDs = Set(
                completions
                    .filter { $0.status == .done && calendar.isDate($0.date, inSameDayAs: day) }
                    .map(\.itemID)
            )
            let hasImportedStrength = healthWorkouts.contains {
                calendar.isDate($0.startDate, inSameDayAs: day) && isStrengthWorkout($0)
            }
            completedStrengthCount += strengthItems.filter { doneIDs.contains($0.id) || hasImportedStrength }.count
            setLoggedStrengthCount += strengthItems.filter { item in
                hasCompleteWorkingSets(
                    for: item,
                    on: day,
                    sessionDates: sessionDates,
                    exerciseLogs: exerciseLogs,
                    setLogs: setLogs,
                    calendar: calendar
                )
            }.count
        }
        let strengthAttendance = prescribedStrengthCount == 0
            ? 1
            : Double(completedStrengthCount) / Double(prescribedStrengthCount)
        let setCoverage = prescribedStrengthCount == 0
            ? 1
            : Double(setLoggedStrengthCount) / Double(prescribedStrengthCount)
        let trainingScore = strengthAttendance * 0.80 + setCoverage * 0.20

        var dailyStepScores: [Double] = []
        var completedConditioningMinutes = 0.0
        var targetConditioningMinutes = 0.0
        for day in days {
            let revision = activeRevision(on: day, revisions: revisions)
            let trainingPlan = WorkoutPlanner.trainingPlan(for: profile, on: day)
            let stepTarget = revision?.dailyStepTarget ?? trainingPlan.dailyStepTarget
            let cardioTarget = revision?.weeklyCardioMinutes ?? trainingPlan.weeklyConditioningMinutes
            targetConditioningMinutes += Double(cardioTarget) / 7.0

            let prescription = WorkoutPlanner.prescription(for: day, profile: profile, program: workoutProgram)
            let doneIDs = Set(
                completions
                    .filter { $0.status == .done && calendar.isDate($0.date, inSameDayAs: day) }
                    .map(\.itemID)
            )
            let activitySummary = activity.last { calendar.isDate($0.date, inSameDayAs: day) }
            let stepItemDone = prescription.items.contains {
                isStepItem($0) && doneIDs.contains($0.id)
            }
            if let activitySummary, activitySummary.hasStepData {
                dailyStepScores.append(min(Double(activitySummary.steps) / Double(max(stepTarget, 1)), 1))
            } else {
                dailyStepScores.append(stepItemDone ? 1 : 0)
            }

            if let activitySummary, activitySummary.hasCardioData {
                completedConditioningMinutes += activitySummary.cardioMinutes
            } else {
                completedConditioningMinutes += Double(
                    prescription.items
                        .filter { isCardioItem($0) && doneIDs.contains($0.id) }
                        .reduce(0) { $0 + $1.estimatedMinutes }
                )
            }
        }
        let stepScore = average(dailyStepScores)
        let conditioningScore = targetConditioningMinutes > 0
            ? min(completedConditioningMinutes / targetConditioningMinutes, 1)
            : 1
        let activityScore = targetConditioningMinutes > 0
            ? stepScore * 0.75 + conditioningScore * 0.25
            : stepScore
        let uniqueWeighInDays = dailyWeights(from: weightLogs, calendar: calendar)
            .filter { $0.date >= start && $0.date <= end }
            .count

        let weights = ProgressScoringPolicy.current.executionWeights(for: profile.goal)
        let weighInScore = min(Double(uniqueWeighInDays) / 3, 1)
        let executionScore = nutritionScore * weights.nutrition
            + trainingScore * weights.training
            + activityScore * weights.activity
            + weighInScore * weights.weighIns

        let breakdown = ExecutionScoreBreakdown(
            nutrition: nutritionScore,
            training: trainingScore,
            activity: activityScore,
            weighIns: weighInScore,
            calorieAccuracy: average(finishedCalorieScores),
            proteinAccuracy: average(finishedProteinScores),
            loggingCoverage: Double(finishedDates.count) / Double(elapsedDays),
            strengthAttendance: strengthAttendance,
            setLoggingCoverage: setCoverage,
            stepCompletion: stepScore,
            conditioningCompletion: conditioningScore,
            hasCalorieSafetyViolation: hasSafetyViolation
        )

        return ExecutionResult(
            score: executionScore,
            breakdown: breakdown,
            adherence: AdherenceSummary(
                loggingCoverage: Double(finishedDates.count) / Double(elapsedDays),
                calorieAdherence: finishedCalorieScores.isEmpty ? nil : average(finishedCalorieScores),
                proteinAdherence: finishedProteinScores.isEmpty ? nil : average(finishedProteinScores),
                trainingAdherence: strengthAttendance,
                activityAdherence: activityScore
            )
        )
    }

    private static func performanceScore(
        profile: ProfileSnapshot,
        sessions: [WorkoutSessionLog],
        exerciseLogs: [ExercisePerformanceLog],
        setLogs: [WorkoutSetLog],
        trainingExecution: Double,
        today: Date,
        calendar: Calendar
    ) -> PerformanceResult {
        let sessionDates = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.date) })
        let recentStart = calendar.date(byAdding: .day, value: -27, to: calendar.startOfDay(for: today)) ?? today
        let grouped = Dictionary(grouping: exerciseLogs.filter { $0.status == .done }, by: \.itemID)
        var exerciseScores: [Double] = []

        for history in grouped.values {
            let ordered = history.sorted {
                (sessionDates[$0.sessionID] ?? .distantPast) < (sessionDates[$1.sessionID] ?? .distantPast)
            }
            let baselineMetrics = ordered.prefix(2).compactMap { performanceMetric(for: $0, setLogs: setLogs) }
            let recentMetrics = ordered
                .filter {
                    guard let date = sessionDates[$0.sessionID] else { return false }
                    return date >= recentStart && date <= today
                }
                .suffix(2)
                .compactMap { performanceMetric(for: $0, setLogs: setLogs) }
            guard baselineMetrics.count == 2, recentMetrics.count == 2 else { continue }
            let baseline = average(baselineMetrics)
            let current = average(recentMetrics)
            guard baseline > 0 else { continue }
            let ratio = current / baseline
            switch profile.goal {
            case .cut:
                exerciseScores.append(clamp((ratio - 0.85) / 0.15))
            case .bulk:
                exerciseScores.append(clamp((ratio - 0.95) / 0.10))
            }
        }

        guard exerciseScores.count >= 2 else {
            let availableScore = exerciseScores.isEmpty ? trainingExecution : average(exerciseScores)
            return PerformanceResult(score: min(availableScore, 0.5), isProvisional: true)
        }
        return PerformanceResult(score: average(exerciseScores), isProvisional: false)
    }

    private static func performanceMetric(
        for exercise: ExercisePerformanceLog,
        setLogs: [WorkoutSetLog]
    ) -> Double? {
        let sets = setLogs.filter { $0.exerciseLogID == exercise.id && $0.reps > 0 }
        guard !sets.isEmpty else { return nil }
        if exercise.loadBasis == .bodyweight {
            return Double(sets.map(\.reps).max() ?? 0)
        }
        guard exercise.loadBasis != .none else { return nil }
        return sets
            .filter { (1...12).contains($0.reps) && $0.loadPounds > 0 }
            .map { $0.loadPounds * (1 + Double($0.reps) / 30) }
            .max()
    }

    private static func hasCompleteWorkingSets(
        for item: WorkoutItem,
        on day: Date,
        sessionDates: [UUID: Date],
        exerciseLogs: [ExercisePerformanceLog],
        setLogs: [WorkoutSetLog],
        calendar: Calendar
    ) -> Bool {
        let requiredSets = max(item.prescribedSets ?? 1, 1)
        return exerciseLogs
            .filter {
                $0.itemID == item.id
                    && $0.status == .done
                    && sessionDates[$0.sessionID].map { calendar.isDate($0, inSameDayAs: day) } == true
            }
            .contains { exercise in
                setLogs.filter { $0.exerciseLogID == exercise.id && $0.reps > 0 }.count >= requiredSets
            }
    }

    private static func calorieAccuracy(actual: Int, target: Int) -> Double {
        guard target > 0 else { return 0 }
        let error = abs(Double(actual - target)) / Double(target)
        if error <= 0.10 { return 1 }
        if error >= 0.25 { return 0 }
        return 1 - (error - 0.10) / 0.15
    }

    private static func proteinAccuracy(actual: Double, target: Int) -> Double {
        guard target > 0 else { return 0 }
        return min(max(actual / (Double(target) * 0.90), 0), 1)
    }

    private static func calorieSafetyFloor(for profile: ProfileSnapshot) -> Int {
        switch profile.sex {
        case .female: 1_300
        case .male: 1_600
        case .nonBinary, .preferNotToSay: 1_300
        }
    }

    private static func isStepItem(_ item: WorkoutItem) -> Bool {
        item.id.localizedCaseInsensitiveContains("step")
            || item.title.localizedCaseInsensitiveContains("step")
    }

    private static func isCardioItem(_ item: WorkoutItem) -> Bool {
        item.category.localizedCaseInsensitiveContains("cardio")
            || item.id.localizedCaseInsensitiveContains("conditioning")
            || item.id.localizedCaseInsensitiveContains("zone2")
    }

    private static func isStrengthWorkout(_ workout: HealthWorkoutRecord) -> Bool {
        let title = workout.title.lowercased()
        return title.contains("strength") || title.contains("core") || title.contains("cross training")
    }

    private static func scoreHeadline(
        profile: ProfileSnapshot,
        trendWeight: Double?,
        isGoalComplete: Bool,
        isProvisional: Bool
    ) -> String {
        let startDate = profile.planStartDate.formatted(.dateTime.month(.abbreviated).day())
        let startingWeight = profile.currentPlanStartingWeight
        guard !isProvisional, let trendWeight else {
            let weight = startingWeight.formatted(.number.precision(.fractionLength(0...1)))
            return "Started \(startDate) at \(weight) lb"
        }
        let change = trendWeight - startingWeight
        if abs(change) < 0.05 {
            return "Holding steady since \(startDate)"
        }
        let amount = abs(change).formatted(.number.precision(.fractionLength(0...1)))
        let direction = change > 0 ? "gained" : "down"
        return "\(amount) lb \(direction) since \(startDate)" + (isGoalComplete ? " · Goal reached" : "")
    }

    private static func defaultStepTarget(profile: ProfileSnapshot, plan _: CutBulkPlan) -> Int {
        WorkoutPlanner.trainingPlan(for: profile).dailyStepTarget
    }

    private static func defaultCardioTarget(profile: ProfileSnapshot) -> Int {
        WorkoutPlanner.trainingPlan(for: profile).weeklyConditioningMinutes
    }

    private static func average(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }
}

@MainActor
enum ProgressScoreRecorder {
    static func upsert(
        snapshot: ProgressSnapshot,
        profile: ProfileSnapshot,
        revisions: [PlanRevision],
        on date: Date = .now,
        calendar: Calendar = .current,
        modelContext: ModelContext
    ) throws {
        let day = calendar.startOfDay(for: date)
        let key = dayKey(for: day, calendar: calendar)
        let planStart = min(calendar.startOfDay(for: profile.planStartDate), day)
        let evidenceStart = max(
            calendar.date(byAdding: .day, value: -6, to: day) ?? day,
            planStart
        )
        let revisionID = ProgressEngine.activeRevision(on: day, revisions: revisions)?.id
        let records = try modelContext.fetch(FetchDescriptor<ProgressScoreRecord>())
        if let record = records.first(where: { $0.dayKey == key }) {
            guard !record.matches(
                snapshot: snapshot,
                planRevisionID: revisionID,
                evidenceStartDate: evidenceStart,
                evidenceEndDate: day
            ) else { return }
            record.update(
                snapshot: snapshot,
                planRevisionID: revisionID,
                evidenceStartDate: evidenceStart,
                evidenceEndDate: day,
                at: date
            )
        } else {
            modelContext.insert(
                ProgressScoreRecord(
                    dayKey: key,
                    date: day,
                    policyVersion: snapshot.scoringPolicyVersion,
                    planRevisionID: revisionID,
                    evidenceStartDate: evidenceStart,
                    evidenceEndDate: day,
                    snapshot: snapshot
                )
            )
        }
        try modelContext.save()
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

enum WeeklyReviewEngine {
    static func reviewIfDue(
        snapshot: ProgressSnapshot,
        profile: ProfileSnapshot,
        reviews: [WeeklyProgressReview],
        today: Date = .now,
        calendar: Calendar = .current
    ) -> WeeklyProgressReview? {
        let planAge = calendar.dateComponents([.day], from: profile.planStartDate, to: today).day ?? 0
        guard planAge >= 14 else { return nil }

        let periodEnd = calendar.startOfDay(for: today)
        let periodStart = calendar.date(byAdding: .day, value: -6, to: periodEnd) ?? periodEnd
        if reviews.contains(where: { calendar.isDate($0.periodEnd, inSameDayAs: periodEnd) }) { return nil }
        if let latest = reviews.max(by: { $0.periodEnd < $1.periodEnd }),
           let nextDate = calendar.date(byAdding: .day, value: 7, to: latest.periodEnd),
           periodEnd < nextDate {
            return nil
        }

        let adherence = snapshot.adherence
        let logging = adherence.loggingCoverage ?? 0
        let calories = adherence.calorieAdherence ?? 0
        let protein = adherence.proteinAdherence ?? 0
        let training = adherence.trainingAdherence ?? 0
        let activity = adherence.activityAdherence

        guard snapshot.hasReliableTrend, logging >= 4.0 / 7.0, let observed = snapshot.observedWeeklyChangePounds else {
            return makeReview(
                periodStart: periodStart,
                periodEnd: periodEnd,
                snapshot: snapshot,
                recommendation: .improveLogging,
                title: "Build a cleaner signal",
                detail: "Finish at least four food days and keep weighing in before Recon changes your targets."
            )
        }

        let target = snapshot.targetWeeklyChangePounds
        let direction = target >= 0 ? 1.0 : -1.0
        let alignedObserved = observed * direction
        let targetIntensity = max(abs(target), 0.05)
        let rateRatio = alignedObserved / targetIntensity

        if rateRatio > 1.25 {
            let delta = profile.goal == .cut ? 100 : -100
            return makeReview(
                periodStart: periodStart,
                periodEnd: periodEnd,
                snapshot: snapshot,
                recommendation: delta > 0 ? .increaseCalories : .decreaseCalories,
                calorieDelta: delta,
                title: "Your pace is too fast",
                detail: "Recon recommends a conservative \(abs(delta))-calorie correction while keeping training steady."
            )
        }

        if snapshot.executionProgress < 0.80 {
            let breakdown = snapshot.executionBreakdown
            let weakest = [
                ("nutrition", breakdown.nutrition),
                ("training", breakdown.training),
                ("activity", breakdown.activity),
                ("weigh-ins", breakdown.weighIns)
            ].min { $0.1 < $1.1 }?.0
            switch weakest {
            case "training":
                return makeReview(
                    periodStart: periodStart,
                    periodEnd: periodEnd,
                    snapshot: snapshot,
                    recommendation: .improveTraining,
                    title: "Complete the current training plan",
                    detail: "Execution is below 80%. Resolve the prescribed strength work before Recon changes targets."
                )
            case "activity":
                return makeReview(
                    periodStart: periodStart,
                    periodEnd: periodEnd,
                    snapshot: snapshot,
                    recommendation: .improveActivity,
                    title: "Hit the current movement target",
                    detail: "Execution is below 80%. Improve steps and scheduled conditioning before Recon adds more."
                )
            default:
                return makeReview(
                    periodStart: periodStart,
                    periodEnd: periodEnd,
                    snapshot: snapshot,
                    recommendation: .improveLogging,
                    title: "Strengthen the current signal",
                    detail: "Execution is below 80%. Finish nutrition days and weigh-ins before Recon changes targets."
                )
            }
        }

        if rateRatio < 0.6 {
            if calories < 0.8 || protein < 0.8 {
                return makeReview(
                    periodStart: periodStart,
                    periodEnd: periodEnd,
                    snapshot: snapshot,
                    recommendation: .improveLogging,
                    title: "Hit the current targets first",
                    detail: "The trend is slow, but nutrition adherence is not high enough to justify a target change."
                )
            }
            if training < 0.75 {
                return makeReview(
                    periodStart: periodStart,
                    periodEnd: periodEnd,
                    snapshot: snapshot,
                    recommendation: .improveTraining,
                    title: "Training needs consistency",
                    detail: "Complete at least 75% of prescribed work before Recon changes calories."
                )
            }
            if profile.goal == .cut, let activity, activity < 0.9 {
                return makeReview(
                    periodStart: periodStart,
                    periodEnd: periodEnd,
                    snapshot: snapshot,
                    recommendation: .increaseSteps,
                    stepDelta: 1_000,
                    title: "Add a little movement",
                    detail: "Add 1,000 daily steps before pushing calories lower."
                )
            }

            let previousWasSlow = reviews
                .filter { $0.confidence != .low }
                .sorted { $0.periodEnd > $1.periodEnd }
                .first
                .map { [.hold, .increaseSteps].contains($0.recommendation) && ($0.observedWeeklyChangePounds ?? 0) * direction < targetIntensity * 0.6 }
                ?? false
            guard previousWasSlow else {
                return makeReview(
                    periodStart: periodStart,
                    periodEnd: periodEnd,
                    snapshot: snapshot,
                    recommendation: .hold,
                    title: "Watch one more week",
                    detail: "The signal is slow, but Recon needs a second valid review before increasing intensity."
                )
            }

            let delta = profile.goal == .cut ? -100 : 100
            return makeReview(
                periodStart: periodStart,
                periodEnd: periodEnd,
                snapshot: snapshot,
                recommendation: delta > 0 ? .increaseCalories : .decreaseCalories,
                calorieDelta: delta,
                title: profile.goal == .cut ? "Small calorie adjustment" : "Support the next build",
                detail: "Two valid reviews show a slow trend. Recon recommends changing the daily target by \(abs(delta)) calories."
            )
        }

        return makeReview(
            periodStart: periodStart,
            periodEnd: periodEnd,
            snapshot: snapshot,
            recommendation: .hold,
            title: "Keep the plan steady",
            detail: "Your observed pace is within the target range."
        )
    }

    static func appliedRevision(
        from review: WeeklyProgressReview,
        activeRevision: PlanRevision,
        profile: ProfileSnapshot,
        effectiveDate: Date
    ) -> PlanRevision {
        let training = adjustedMacros(
            activeRevision.macros(isTrainingDay: true),
            delta: review.proposedCalorieDelta,
            profile: profile
        )
        let rest = adjustedMacros(
            activeRevision.macros(isTrainingDay: false),
            delta: review.proposedCalorieDelta,
            profile: profile
        )
        return PlanRevision(
            effectiveDate: effectiveDate,
            source: .weeklyReview,
            goal: profile.goal,
            trainingMacros: training,
            restMacros: rest,
            targetWeeklyChangePounds: activeRevision.targetWeeklyChangePounds,
            dailyStepTarget: min(max(activeRevision.dailyStepTarget + review.proposedStepDelta, 4_000), 12_000),
            weeklyCardioMinutes: activeRevision.weeklyCardioMinutes,
            rationale: review.title
        )
    }

    private static func adjustedMacros(_ macros: MacroTarget, delta: Int, profile: ProfileSnapshot) -> MacroTarget {
        let safeCalories = NutritionCalculator.safeAdjustedCalories(
            currentCalories: macros.calories,
            requestedDelta: delta,
            profile: profile
        )
        let fixedCalories = macros.proteinGrams * 4 + macros.fatGrams * 9
        let carbs = max((safeCalories - fixedCalories) / 4, 0)
        return MacroTarget(
            calories: safeCalories,
            proteinGrams: macros.proteinGrams,
            carbsGrams: carbs,
            fatGrams: macros.fatGrams
        )
    }

    private static func makeReview(
        periodStart: Date,
        periodEnd: Date,
        snapshot: ProgressSnapshot,
        recommendation: ReviewRecommendationKind,
        calorieDelta: Int = 0,
        stepDelta: Int = 0,
        title: String,
        detail: String
    ) -> WeeklyProgressReview {
        WeeklyProgressReview(
            periodStart: periodStart,
            periodEnd: periodEnd,
            observedWeeklyChangePounds: snapshot.observedWeeklyChangePounds,
            targetWeeklyChangePounds: snapshot.targetWeeklyChangePounds,
            loggingCoverage: snapshot.adherence.loggingCoverage ?? 0,
            calorieAdherence: snapshot.adherence.calorieAdherence ?? 0,
            proteinAdherence: snapshot.adherence.proteinAdherence ?? 0,
            trainingAdherence: snapshot.adherence.trainingAdherence ?? 0,
            activityAdherence: snapshot.adherence.activityAdherence,
            confidence: snapshot.confidence,
            recommendation: recommendation,
            proposedCalorieDelta: calorieDelta,
            proposedStepDelta: stepDelta,
            title: title,
            detail: detail
        )
    }
}

enum TrainingProgressionEngine {
    static func suggestion(
        for item: WorkoutItem,
        sessions: [WorkoutSessionLog],
        exercises: [ExercisePerformanceLog],
        sets: [WorkoutSetLog]
    ) -> ProgressionSuggestion {
        let sessionDates = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.date) })
        let history = exercises
            .filter { $0.itemID == item.id && $0.status == .done }
            .sorted { (sessionDates[$0.sessionID] ?? .distantPast) > (sessionDates[$1.sessionID] ?? .distantPast) }

        guard let latest = history.first else {
            let effort = item.targetRepsInReserve.map { " Stop with about \($0) clean reps still available." } ?? ""
            return ProgressionSuggestion(
                kind: .establishBaseline,
                itemID: item.id,
                suggestedLoadPounds: nil,
                suggestedReps: item.minimumReps,
                title: "Set your baseline",
                detail: "Choose a load that lands inside the rep range with stable technique.\(effort) Log every working set so Recon can guide the next session."
            )
        }

        let latestSets = setsForExercise(latest.id, sets: sets)
        let latestLoad = latestSets.map(\.loadPounds).max() ?? 0
        guard history.count >= 2 else {
            return repeatSuggestion(item: item, load: latestLoad)
        }

        let previous = history[1]
        let previousSets = setsForExercise(previous.id, sets: sets)
        let previousLoad = previousSets.map(\.loadPounds).max() ?? 0
        let reachedTopTwice = allSets(latestSets, reached: item.maximumReps)
            && allSets(previousSets, reached: item.maximumReps)
            && abs(latestLoad - previousLoad) < 0.01
        if reachedTopTwice {
            if item.loadBasis == .bodyweight {
                return ProgressionSuggestion(
                    kind: .addReps,
                    itemID: item.id,
                    suggestedLoadPounds: 0,
                    suggestedReps: (item.maximumReps ?? 0) + 1,
                    title: "Add a rep",
                    detail: "You reached the top of the range twice. Add one rep per set."
                )
            }
            let nextLoad = latestLoad + item.progressionIncrementPounds
            return ProgressionSuggestion(
                kind: .addLoad,
                itemID: item.id,
                suggestedLoadPounds: nextLoad,
                suggestedReps: item.minimumReps,
                title: "Move up to \(formatLoad(nextLoad)) lb",
                detail: item.loadBasis == .perHand ? "Suggested load is per dumbbell." : "You owned the top of the rep range twice."
            )
        }

        let missedBottomTwice = belowMinimum(latestSets, minimum: item.minimumReps)
            && belowMinimum(previousSets, minimum: item.minimumReps)
        if missedBottomTwice, latestLoad > 0 {
            let deload = roundedToNearest2Point5(latestLoad * 0.925)
            return ProgressionSuggestion(
                kind: .deload,
                itemID: item.id,
                suggestedLoadPounds: deload,
                suggestedReps: item.minimumReps,
                title: "Reset to \(formatLoad(deload)) lb",
                detail: "Two sessions fell below the prescribed range. Reduce load by about 5–10%, rebuild clean reps, and keep the exercise familiar."
            )
        }

        return repeatSuggestion(item: item, load: latestLoad)
    }

    static func summary(
        items: [WorkoutItem],
        sessions: [WorkoutSessionLog],
        exercises: [ExercisePerformanceLog],
        sets: [WorkoutSetLog]
    ) -> TrainingPerformanceSummary {
        let suggestions = items.filter(\.supportsSetLogging).map {
            suggestion(for: $0, sessions: sessions, exercises: exercises, sets: sets)
        }
        let volume = sets.reduce(0) { $0 + Double($1.reps) * $1.loadPounds }
        return TrainingPerformanceSummary(
            completedSessions: sessions.filter { $0.completedAt != nil }.count,
            totalVolumePounds: volume,
            personalRecordCount: personalRecordCount(sessions: sessions, exercises: exercises, sets: sets),
            suggestions: suggestions
        )
    }

    static func estimatedOneRepMax(for set: WorkoutSetLog) -> Double? {
        guard set.loadPounds > 0, (1...12).contains(set.reps) else { return nil }
        return set.loadPounds * (1 + Double(set.reps) / 30)
    }

    private static func personalRecordCount(
        sessions: [WorkoutSessionLog],
        exercises: [ExercisePerformanceLog],
        sets: [WorkoutSetLog]
    ) -> Int {
        let sessionDates = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0.date) })
        let grouped = Dictionary(grouping: exercises.filter { $0.status == .done }, by: \.itemID)
        return grouped.values.reduce(0) { total, history in
            let ordered = history.sorted { (sessionDates[$0.sessionID] ?? .distantPast) < (sessionDates[$1.sessionID] ?? .distantPast) }
            var best = 0.0
            var records = 0
            for exercise in ordered {
                let estimate = setsForExercise(exercise.id, sets: sets)
                    .compactMap(estimatedOneRepMax)
                    .max() ?? 0
                if estimate > best + 0.01 {
                    best = estimate
                    records += 1
                }
            }
            return total + records
        }
    }

    private static func setsForExercise(_ id: UUID, sets: [WorkoutSetLog]) -> [WorkoutSetLog] {
        sets.filter { $0.exerciseLogID == id }.sorted { $0.setIndex < $1.setIndex }
    }

    private static func allSets(_ sets: [WorkoutSetLog], reached maximum: Int?) -> Bool {
        guard let maximum, !sets.isEmpty else { return false }
        return sets.allSatisfy { $0.reps >= maximum }
    }

    private static func belowMinimum(_ sets: [WorkoutSetLog], minimum: Int?) -> Bool {
        guard let minimum, !sets.isEmpty else { return false }
        return sets.contains { $0.reps < minimum }
    }

    private static func repeatSuggestion(item: WorkoutItem, load: Double) -> ProgressionSuggestion {
        ProgressionSuggestion(
            kind: .repeatLoad,
            itemID: item.id,
            suggestedLoadPounds: item.loadBasis == .bodyweight ? 0 : load,
            suggestedReps: item.minimumReps,
            title: load > 0 ? "Repeat \(formatLoad(load)) lb" : "Repeat the rep range",
            detail: "Keep the current target until every set is inside the prescribed range."
        )
    }

    private static func roundedToNearest2Point5(_ value: Double) -> Double {
        (value / 2.5).rounded() * 2.5
    }

    private static func formatLoad(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

private extension ProfileSnapshot {
    var currentPlanStartingWeight: Double {
        startingWeightPounds ?? currentWeightPounds
    }
}
