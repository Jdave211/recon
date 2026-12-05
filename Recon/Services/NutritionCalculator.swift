import Foundation

enum NutritionCalculator {
    private static let policy = PlanningPolicy.current

    /// A scale-weight target and its lifting calendar share one attainable duration.
    /// Non-weight goals retain their chosen review block.
    static func programWeeks(for profile: ProfileSnapshot, requested: Int) -> Int {
        guard profile.trainingGoalIntent?.usesExplicitWeightTarget == true else { return requested }
        var bounded = profile
        bounded.desiredTimelineWeeks = requested
        bounded.paceDifficulty = nil
        return min(max(goalTimeline(for: bounded).effectiveWeeks, 2), 52)
    }

    static func target(for profile: ProfileSnapshot) -> NutritionTarget {
        target(for: profile, on: .now)
    }

    static func target(for profile: ProfileSnapshot, on date: Date) -> NutritionTarget {
        let plan = plan(for: profile, on: date)
        let macros = isTrainingDay(date, profile: profile) ? plan.trainingDayMacros : plan.restDayMacros
        return NutritionTarget(
            maintenanceCalories: plan.maintenanceCalories,
            macros: macros
        )
    }

    static func plan(for profile: ProfileSnapshot) -> CutBulkPlan {
        plan(for: profile, on: .now)
    }

    static func plan(for profile: ProfileSnapshot, on date: Date) -> CutBulkPlan {
        let bmr = Int(basalMetabolicRate(for: profile).rounded())
        let maintenance = maintenanceCalories(for: profile)
        let timeline = goalTimeline(for: profile, on: date)
        let targetRate = timeline.weeklyWeightChangePounds
        let calorieDelta = Int((targetRate * 500).rounded())
        let rawTargetCalories = maintenance + calorieDelta
        let targetCalories = boundedTargetCalories(rawTargetCalories, profile: profile, maintenance: maintenance)
        let averageMacros = macroTarget(for: profile, targetCalories: targetCalories)
        let trainingDays = resolvedTrainingDays(for: profile).count
        let (trainingMacros, restMacros) = dayTypeMacros(for: profile, weeklyAverage: averageMacros, trainingDays: trainingDays)
        let proteinRange = proteinRange(for: profile)
        let fatRange = fatRange(for: profile)
        let weeklyPercent = profile.currentWeightPounds > 0 ? abs(targetRate) / profile.currentWeightPounds : 0

        return CutBulkPlan(
            goal: profile.goal,
            bmrCalories: bmr,
            maintenanceCalories: maintenance,
            targetMacros: averageMacros,
            trainingDayMacros: trainingMacros,
            restDayMacros: restMacros,
            weeklyAverageMacros: averageMacros,
            calorieDelta: targetCalories - maintenance,
            weeklyWeightChangePounds: targetRate,
            weeklyWeightChangePercent: weeklyPercent,
            timeline: timeline,
            proteinRange: proteinRange,
            fatRange: fatRange,
            adjustmentWindowDays: policy.adjustmentWindowDays,
            summary: summary(for: profile, timeline: timeline, calorieDelta: targetCalories - maintenance),
            nutritionGuidance: nutritionGuidance(for: profile, macros: averageMacros, proteinRange: proteinRange, fatRange: fatRange, timeline: timeline),
            trainingGuidance: trainingGuidance(for: profile, timeline: timeline)
        )
    }

    static func goalTimeline(for profile: ProfileSnapshot, on date: Date = .now) -> GoalTimelinePlan {
        let currentWeight = max(profile.currentWeightPounds, 1)
        let targetWeight = resolvedTargetWeight(for: profile)
        let rawChange = targetWeight - currentWeight
        let totalChange = profile.maintainsWeight ? 0 : (profile.goal == .cut ? min(rawChange, 0) : max(rawChange, 0))
        let maintenance = maintenanceCalories(for: profile)
        func deliverableRate(_ rate: Double) -> Double {
            let calories = boundedTargetCalories(maintenance + calorieDelta(for: profile, weeklyChangePounds: rate),
                                                profile: profile, maintenance: maintenance)
            let delivered = Double(calories - maintenance) / 500
            return profile.goal == .cut ? min(delivered, 0) : max(delivered, 0)
        }
        if profile.trainingGoalIntent?.usesExplicitWeightTarget == false {
            let reviewWeeks = min(max(profile.desiredTimelineWeeks ?? 12, 2), 52)
            let rate = profile.maintainsWeight ? 0 : deliverableRate(recommendedWeeklyRate(for: profile))
            let completionDate = Calendar.current.date(byAdding: .day, value: reviewWeeks * 7, to: date) ?? date
            return GoalTimelinePlan(goal: profile.goal, currentWeightPounds: currentWeight, targetWeightPounds: currentWeight,
                totalWeightChangePounds: 0, recommendedWeeks: 12, requestedWeeks: profile.desiredTimelineWeeks,
                effectiveWeeks: reviewWeeks, weeklyWeightChangePounds: rate, weeklyWeightChangePercent: abs(rate) / currentWeight,
                safetyStatus: .recommended, currentWeek: currentWeekIndex(startDate: profile.planStartDate, currentDate: date, totalWeeks: reviewWeeks),
                estimatedCompletionDate: completionDate, phases: phases(for: profile, totalWeeks: reviewWeeks, safetyStatus: .recommended),
                summary: "Review training after \(reviewWeeks) weeks. " + (profile.maintainsWeight ? "Start at estimated maintenance." : "Start with a modest calorie surplus and review your weight trend and lifting progress."),
                safetyNote: "This is a training review date, not a deadline for muscle gain or scale weight.")
        }
        let recommendedRate = deliverableRate(recommendedWeeklyRate(for: profile))
        let recommendedWeeks = weeksNeeded(for: totalChange, weeklyChange: recommendedRate)
        // A hypertrophy/strength block length is not a deadline for scale weight.
        let requestedWeeks = profile.trainingGoalIntent?.usesExplicitWeightTarget == false ? nil :
            (profile.paceDifficulty.map { timelineWeeks(for: $0, profile: profile) }
             ?? profile.desiredTimelineWeeks.flatMap { $0 > 0 ? min($0, policy.maximumRequestedTimelineWeeks) : nil })
        let requestedRate = requestedWeeks.map { totalChange / Double($0) } ?? recommendedWeeklyRate(for: profile)
        let limit = abs(safeMaxWeeklyRate(for: profile))
        let cappedRate = min(abs(requestedRate), limit) * (profile.goal == .cut ? -1 : 1)
        let actualRate = abs(totalChange) <= 0.05 ? 0 : deliverableRate(cappedRate)
        let limited = abs(actualRate) + 0.051 < abs(requestedRate)
        let safetyStatus: PlanSafetyStatus = requestedWeeks != nil && limited ? .unsafe :
            (abs(actualRate) > abs(recommendedRate) * 1.05 ? .intensified : .recommended)
        let effectiveWeeks = profile.maintainsWeight
            ? min(max(profile.desiredTimelineWeeks ?? 12, 2), 52)
            : weeksNeeded(for: totalChange, weeklyChange: actualRate)
        let completionDate = Calendar.current.date(byAdding: .day, value: effectiveWeeks * 7, to: date) ?? date
        let summary: String
        if profile.maintainsWeight {
            summary = "Maintain weight while progressing your lifts. Review training after \(effectiveWeeks) weeks."
        } else if abs(totalChange) <= 0.05 {
            summary = "Weight target reached. Start with estimated maintenance and review your next goal."
        } else if abs(actualRate) < 0.05 {
            summary = "The calorie guardrails leave no planned deficit. Review your target and activity before setting a finish date."
        } else {
            summary = "Starting estimate: about \(effectiveWeeks) weeks at the prescribed calories. Reassess after 14 days of reliable logs."
        }
        return GoalTimelinePlan(
            goal: profile.goal, currentWeightPounds: currentWeight, targetWeightPounds: targetWeight,
            totalWeightChangePounds: totalChange, recommendedWeeks: recommendedWeeks, requestedWeeks: requestedWeeks,
            effectiveWeeks: effectiveWeeks, weeklyWeightChangePounds: actualRate,
            weeklyWeightChangePercent: abs(actualRate) / currentWeight, safetyStatus: safetyStatus,
            currentWeek: currentWeekIndex(startDate: profile.planStartDate, currentDate: date, totalWeeks: effectiveWeeks),
            estimatedCompletionDate: completionDate,
            phases: phases(for: profile, totalWeeks: effectiveWeeks, safetyStatus: safetyStatus), summary: summary,
            safetyNote: "Calories start from an estimate, not a measured metabolism. Weight change is not linear; the date is provisional. " +
                (limited ? "The requested pace was reduced to fit the calorie and rate limits." : "Adjust only after reviewing weight trend, food logging and recovery.")
        )
    }

    static func timelineWeeks(for difficulty: GoalPaceDifficulty, profile: ProfileSnapshot) -> Int {
        let currentWeight = max(profile.currentWeightPounds, 1)
        let totalChange = abs(resolvedTargetWeight(for: profile) - currentWeight)
        guard totalChange > 0.05 else { return 1 }

        let selectedRate = presetWeeklyRate(for: difficulty, profile: profile)
        return min(
            policy.maximumRequestedTimelineWeeks,
            weeksNeeded(for: totalChange, weeklyChange: selectedRate)
        )
    }

    static func basalMetabolicRate(for profile: ProfileSnapshot) -> Double {
        let weightKg = profile.currentWeightPounds * 0.45359237
        let heightCm = profile.heightInches * 2.54
        let sexAdjustment = switch profile.sex {
        case .male: 5.0
        case .female: -161.0
        case .nonBinary, .preferNotToSay: -78.0
        }
        return 10.0 * weightKg + 6.25 * heightCm - 5.0 * Double(profile.age) + sexAdjustment
    }

    static func maintenanceCalories(for profile: ProfileSnapshot) -> Int {
        Int((basalMetabolicRate(for: profile) * profile.activityLevel.multiplier).rounded())
    }

    static func targetWeightBounds(for profile: ProfileSnapshot) -> TargetWeightBounds {
        let currentWeight = max(profile.currentWeightPounds, 1)
        let meaningfulChange = max(currentWeight * 0.01, 1)
        let height = max(profile.heightInches, 1)
        let healthyMinimum = roundedUpToHalf(weightPounds(forBMI: 18.5, heightInches: height))
        let healthyMaximum = roundedDownToHalf(weightPounds(forBMI: 24.9, heightInches: height))

        switch profile.goal {
        case .cut:
            let minimum = healthyMinimum
            let maximum = roundedDownToHalf(currentWeight - meaningfulChange)
            guard minimum <= maximum else {
                return TargetWeightBounds(
                    minimumPounds: roundedDownToHalf(currentWeight),
                    maximumPounds: roundedDownToHalf(currentWeight),
                    suggestedPounds: roundedDownToHalf(currentWeight),
                    healthyMinimumPounds: healthyMinimum,
                    healthyMaximumPounds: healthyMaximum,
                    requiresBodyCompositionReview: false,
                    isFeasible: false
                )
            }

            let suggested = currentWeight > healthyMaximum
                ? healthyMaximum
                : roundedToHalf(max(healthyMinimum, currentWeight * 0.95))
            return TargetWeightBounds(
                minimumPounds: minimum,
                maximumPounds: maximum,
                suggestedPounds: min(max(suggested, minimum), maximum),
                healthyMinimumPounds: healthyMinimum,
                healthyMaximumPounds: healthyMaximum,
                requiresBodyCompositionReview: false,
                isFeasible: true
            )
        case .bulk:
            let minimum = roundedUpToHalf(currentWeight + meaningfulChange)
            let currentBMI = currentWeight * 703 / (height * height)
            let controlledGainCeiling = max(currentWeight * 1.15, healthyMinimum)
            let maximum = roundedDownToHalf(controlledGainCeiling)
            guard currentBMI < 40, minimum <= maximum else {
                return TargetWeightBounds(
                    minimumPounds: roundedUpToHalf(currentWeight),
                    maximumPounds: roundedUpToHalf(currentWeight),
                    suggestedPounds: roundedUpToHalf(currentWeight),
                    healthyMinimumPounds: healthyMinimum,
                    healthyMaximumPounds: healthyMaximum,
                    requiresBodyCompositionReview: true,
                    isFeasible: false
                )
            }

            let suggested = currentWeight < healthyMinimum
                ? healthyMinimum
                : roundedToHalf(currentWeight * 1.05)
            return TargetWeightBounds(
                minimumPounds: minimum,
                maximumPounds: maximum,
                suggestedPounds: min(max(suggested, minimum), maximum),
                healthyMinimumPounds: healthyMinimum,
                healthyMaximumPounds: healthyMaximum,
                requiresBodyCompositionReview: currentBMI >= 30,
                isFeasible: true
            )
        }
    }

    static func safeAdjustedCalories(
        currentCalories: Int,
        requestedDelta: Int,
        profile: ProfileSnapshot
    ) -> Int {
        boundedTargetCalories(
            currentCalories + min(max(requestedDelta, -policy.maximumWeeklyCalorieAdjustment), policy.maximumWeeklyCalorieAdjustment),
            profile: profile,
            maintenance: maintenanceCalories(for: profile)
        )
    }

    static func totals(for entries: [FoodEntry], on date: Date = .now) -> DailyMacroTotals {
        entries
            .filter { DateHelpers.isSameDay($0.date, date) }
            .reduce(.zero) { partial, entry in
                DailyMacroTotals(
                    calories: partial.calories + entry.calories,
                    proteinGrams: partial.proteinGrams + entry.proteinGrams,
                    carbsGrams: partial.carbsGrams + entry.carbsGrams,
                    fatGrams: partial.fatGrams + entry.fatGrams
                )
            }
    }

    static func goalProgress(startingWeight: Double, currentWeight: Double, targetWeight: Double) -> Double {
        let totalDistance = abs(targetWeight - startingWeight)
        guard totalDistance > 0.05 else { return 1 }

        let direction = targetWeight >= startingWeight ? 1.0 : -1.0
        let progress = (currentWeight - startingWeight) * direction / totalDistance
        return min(max(progress, 0), 1)
    }

    private static func resolvedTargetWeight(for profile: ProfileSnapshot) -> Double {
        let current = max(profile.currentWeightPounds, 1)
        if profile.maintainsWeight { return profile.startingWeightPounds ?? current }
        let planStart = max(profile.startingWeightPounds ?? current, 1)
        if let target = profile.targetWeightPounds, target > 0 {
            switch profile.goal {
            case .cut where target < planStart:
                return target
            case .bulk where target > planStart:
                return target
            default:
                break
            }
        }

        switch profile.goal {
        case .cut:
            return max(current * 0.9, current - 20)
        case .bulk:
            return min(current * 1.08, current + 16)
        }
    }

    private static func recommendedWeeklyRate(for profile: ProfileSnapshot) -> Double {
        let bodyWeight = max(profile.currentWeightPounds, 1)
        if profile.maintainsWeight { return 0 }
        if profile.trainingGoalIntent == .buildMuscle {
            return bodyWeight * (profile.experience == .advanced ? 0.001 : 0.0015)
        }
        switch profile.goal {
        case .cut:
            let basePercent: Double
            switch profile.experience {
            case .beginner: basePercent = 0.007
            case .intermediate: basePercent = 0.006
            case .advanced: basePercent = 0.005
            }
            let weeklyLoss = min(bodyWeight * basePercent, 1.5)
            return -weeklyLoss
        case .bulk:
            let percent: Double
            switch profile.experience {
            case .beginner: percent = 0.0025
            case .intermediate: percent = 0.002
            case .advanced: percent = 0.001
            }
            let weeklyGain = min(bodyWeight * percent, 0.9)
            return max(weeklyGain, 0.15)
        }
    }

    private static func safeMaxWeeklyRate(for profile: ProfileSnapshot) -> Double {
        let bodyWeight = max(profile.currentWeightPounds, 1)
        switch profile.goal {
        case .cut:
            let weeklyLoss = min(max(bodyWeight * 0.01, 0.5), 2.0)
            return -weeklyLoss
        case .bulk:
            let percent: Double
            switch profile.experience {
            case .beginner: percent = 0.005
            case .intermediate: percent = 0.005
            case .advanced: percent = 0.0035
            }
            return min(max(bodyWeight * percent, 0.15), 1.0)
        }
    }

    private static func presetWeeklyRate(
        for difficulty: GoalPaceDifficulty,
        profile: ProfileSnapshot
    ) -> Double {
        let bodyWeight = max(profile.currentWeightPounds, 1)
        switch profile.goal {
        case .cut:
            let percent: Double
            let poundsCap: Double
            switch difficulty {
            case .easy:
                percent = 0.0045
                poundsCap = 1.0
            case .medium:
                percent = 0.006
                poundsCap = 1.5
            case .hard:
                percent = 0.008
                poundsCap = 1.75
            case .elite:
                percent = 0.01
                poundsCap = 2.0
            }
            return min(max(bodyWeight * percent, 0.5), poundsCap)
        case .bulk:
            let percent: Double
            switch (profile.experience, difficulty) {
            case (.beginner, .easy): percent = 0.0025
            case (.beginner, .medium): percent = 0.0035
            case (.beginner, .hard): percent = 0.00425
            case (.beginner, .elite): percent = 0.005
            case (.intermediate, .easy): percent = 0.002
            case (.intermediate, .medium): percent = 0.003
            case (.intermediate, .hard): percent = 0.00375
            case (.intermediate, .elite): percent = 0.0045
            case (.advanced, .easy): percent = 0.0015
            case (.advanced, .medium): percent = 0.002
            case (.advanced, .hard): percent = 0.00275
            case (.advanced, .elite): percent = 0.0035
            }
            return min(max(bodyWeight * percent, 0.15), 1.0)
        }
    }

    private static func weeksNeeded(for totalChange: Double, weeklyChange: Double) -> Int {
        guard abs(totalChange) > 0.05, abs(weeklyChange) > 0.05 else { return 1 }
        return max(1, Int(ceil(abs(totalChange) / abs(weeklyChange))))
    }

    private static func roundedUpToHalf(_ value: Double) -> Double {
        ceil(value * 2) / 2
    }

    private static func roundedDownToHalf(_ value: Double) -> Double {
        floor(value * 2) / 2
    }

    private static func roundedToHalf(_ value: Double) -> Double {
        (value * 2).rounded() / 2
    }

    private static func weightPounds(forBMI bmi: Double, heightInches: Double) -> Double {
        bmi * heightInches * heightInches / 703
    }

    private static func currentWeekIndex(startDate: Date, currentDate: Date, totalWeeks: Int) -> Int {
        let days = Calendar.current.dateComponents([.day], from: startDate, to: currentDate).day ?? 0
        return min(max(days / 7 + 1, 1), max(totalWeeks, 1))
    }

    private static func calorieDelta(for profile: ProfileSnapshot, weeklyChangePounds: Double) -> Int {
        guard abs(weeklyChangePounds) > 0.001, !profile.maintainsWeight else { return 0 }
        // Initial approximation only (NIDDK uses a dynamic model); calibrate from logs.
        let estimatedDailyEnergy = weeklyChangePounds * 3500 / 7
        // Round the requested energy change away from zero by at most one calorie.
        // Rounding a 588.24 kcal deficit down to 588 can otherwise turn a 17-week
        // target into 18 weeks when the chosen duration is evaluated again.
        let rounded = Int(estimatedDailyEnergy.rounded(.awayFromZero))

        switch profile.goal {
        case .cut:
            return max(rounded, -600)
        case .bulk:
            return min(max(rounded, 0), profile.trainingGoalIntent == .buildMuscle ? 200 : policy.maximumBulkSurplusCalories)
        }
    }

    private static func boundedTargetCalories(_ calories: Int, profile: ProfileSnapshot, maintenance: Int) -> Int {
        if profile.maintainsWeight { return max(calories, policy.calorieFloor(for: profile.sex)) }
        switch profile.goal {
        case .cut:
            let floor = policy.calorieFloor(for: profile.sex)
            let deficitCap = Int(Double(maintenance) * (1 - policy.maximumDeficitFraction))
            return max(calories, max(floor, deficitCap))
        case .bulk:
            return min(calories, maintenance + policy.maximumBulkSurplusCalories)
        }
    }

    private static func dayTypeMacros(for profile: ProfileSnapshot, weeklyAverage: MacroTarget, trainingDays: Int) -> (MacroTarget, MacroTarget) {
        let count = min(max(trainingDays, 0), 7)
        guard count > 0, count < 7 else { return (weeklyAverage, weeklyAverage) }
        let restDays = 7 - count
        let minimum = max(policy.calorieFloor(for: profile.sex),
                          profile.goal == .cut ? Int(ceil(Double(maintenanceCalories(for: profile)) * (1 - policy.maximumDeficitFraction))) : 0)
        let desiredSwing = profile.goal == .cut ? policy.cutTrainingDayCalorieSwing : policy.bulkTrainingDayCalorieSwing
        let affordableSwing = max((weeklyAverage.calories - minimum) * restDays / count, 0)
        // A multiple of restDays makes the 7-day calorie sum exact in integer kcal.
        let swing = min(desiredSwing, affordableSwing) / restDays * restDays
        let trainingCalories = weeklyAverage.calories + swing
        let restCalories = weeklyAverage.calories - swing * count / restDays
        return (macroTarget(for: profile, targetCalories: trainingCalories),
                macroTarget(for: profile, targetCalories: restCalories))
    }

    private static func macroTarget(for profile: ProfileSnapshot, targetCalories: Int) -> MacroTarget {
        let proteinRange = proteinRange(for: profile)
        let fatRange = fatRange(for: profile)
        let protein = min((proteinRange.lowerBound + proteinRange.upperBound) / 2, Int(Double(targetCalories) * 0.40 / 4))
        let fat = min(max(Int(Double(targetCalories) * 0.25 / 9), fatRange.lowerBound), fatRange.upperBound)
        let usedCalories = protein * 4 + fat * 9
        let carbs = max((targetCalories - usedCalories) / 4, 0)

        return MacroTarget(
            calories: targetCalories,
            proteinGrams: protein,
            carbsGrams: carbs,
            fatGrams: fat
        )
    }

    private static func macroReferenceWeight(for profile: ProfileSnapshot) -> Double {
        // Avoid scaling protein/fat indefinitely with adipose mass. This is a
        // transparent product heuristic, not a body-composition measurement.
        let upperReference = weightPounds(forBMI: 27.5, heightInches: profile.heightInches)
        return min(max(profile.currentWeightPounds, 1), max(upperReference, 1)) * 0.45359237
    }

    private static func proteinRange(for profile: ProfileSnapshot) -> ClosedRange<Int> {
        let kg = macroReferenceWeight(for: profile)
        let lower = Int((kg * (profile.goal == .cut ? 1.8 : 1.6)).rounded())
        let upper = Int((kg * 2.2).rounded())
        return max(lower, 60)...max(upper, max(lower, 60))
    }

    private static func fatRange(for profile: ProfileSnapshot) -> ClosedRange<Int> {
        let kg = macroReferenceWeight(for: profile)
        let lower = max(Int((kg * 0.6).rounded()), 40)
        return lower...max(Int((kg * 1.0).rounded()), lower)
    }

    private static func summary(for profile: ProfileSnapshot, timeline: GoalTimelinePlan, calorieDelta: Int) -> String {
        if abs(timeline.weeklyWeightChangePounds) < 0.001 { return timeline.summary }
        let direction = profile.goal == .cut ? "loss" : "gain"
        let pace = abs(timeline.weeklyWeightChangePounds).formatted(.number.precision(.fractionLength(1)))
        let delta = calorieDelta > 0 ? "+\(calorieDelta)" : "\(calorieDelta)"
        return "\(timeline.summary) \(delta) kcal from estimated maintenance, about \(pace) lb/week of scale \(direction)."
    }

    private static func nutritionGuidance(for profile: ProfileSnapshot, macros: MacroTarget, proteinRange: ClosedRange<Int>, fatRange: ClosedRange<Int>, timeline: GoalTimelinePlan) -> [String] {
        var guidance = [
            "Aim for \(macros.proteinGrams)g protein daily; spread it across 3–5 meals using foods you enjoy.",
            "Start with \(macros.fatGrams)g fat and \(macros.carbsGrams)g carbohydrate. Include vegetables, fruit, fibre-rich staples and varied protein sources.",
            "Treat \(macros.calories) kcal as the weekly average. Training days can run higher and rest days lower."
        ]

        if timeline.safetyStatus == .unsafe {
            guidance.append("The requested timeline is beyond Recon's safety cap, so the plan uses the fastest safe pace instead.")
        } else if timeline.safetyStatus == .intensified || timeline.safetyStatus == .maxSafe {
            guidance.append("This is an intensified timeline. Keep sleep, steps, and weigh-ins consistent before cutting calories further.")
        }

        guidance.append("Maintenance is estimated from body size and reported activity. Check a 14-day weight trend and complete food logs before adjusting by 100 kcal.")
        guidance.append("Do not add workout calories back automatically.")
        return guidance
    }

    private static func trainingGuidance(for profile: ProfileSnapshot, timeline: GoalTimelinePlan) -> [String] {
        let trainingDays = resolvedTrainingDays(for: profile).count
        switch profile.goal {
        case .cut:
            return [
                "Lift \(trainingDays)x/week to keep strength high while the deficit does the fat-loss work.",
                timeline.safetyStatus == .recommended ? "Keep daily steps steady so maintenance estimates stay useful." : "Use steps and easy cardio before pushing calories below the safe floor."
            ]
        case .bulk:
            return [
                "Lift \(trainingDays)x/week and push progressive overload before increasing calories.",
                timeline.safetyStatus == .recommended ? "Keep cardio easy enough that it does not interfere with hard sets." : "Keep training recoverable; a shorter timeline does not justify extra volume."
            ]
        }
    }

    private static func resolvedTrainingDays(for profile: ProfileSnapshot) -> Set<Int> {
        WorkoutPlanner.resolvedTrainingWeekdays(profile: profile, program: nil)
    }

    private static func isTrainingDay(_ date: Date, profile: ProfileSnapshot) -> Bool {
        resolvedTrainingDays(for: profile).contains(DateHelpers.weekday(for: date))
    }

    private static func phases(for profile: ProfileSnapshot, totalWeeks: Int, safetyStatus: PlanSafetyStatus) -> [GoalPlanPhase] {
        stride(from: 1, through: max(totalWeeks, 1), by: 4).map { start in
            let end = min(start + 3, max(totalWeeks, 1))
            return GoalPlanPhase(
                id: "phase-\(start)-\(end)", weekStart: start, weekEnd: end,
                title: start == 1 ? "Calibrate" : "Review \((start - 1) / 4 + 1)", calorieAdjustment: 0,
                trainingFocus: profile.goal == .cut ? "Keep main lifts challenging and volume recoverable." : "Progress reps or load while keeping technique repeatable.",
                cardioFocus: "Keep movement consistent; adjust from observed tolerance and recovery."
            )
        }
    }
}
