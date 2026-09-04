import Foundation

enum NutritionCalculator {
    private static let policy = PlanningPolicy.current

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
        let calorieDelta = calorieDelta(for: profile, weeklyChangePounds: targetRate)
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
        let totalChange = targetWeight - currentWeight
        let recommendedWeeklyChange = recommendedWeeklyRate(for: profile)
        let safeMaxWeeklyChange = safeMaxWeeklyRate(for: profile)
        let recommendedWeeks = weeksNeeded(for: totalChange, weeklyChange: recommendedWeeklyChange)
        let requestedWeeks = profile.paceDifficulty.map { timelineWeeks(for: $0, profile: profile) }
            ?? profile.desiredTimelineWeeks.flatMap { $0 > 0 ? min($0, policy.maximumRequestedTimelineWeeks) : nil }

        let effectiveWeeks: Int
        let safetyStatus: PlanSafetyStatus

        if let requestedWeeks {
            let requestedWeeklyChange = totalChange / Double(max(requestedWeeks, 1))
            let requestedIntensity = abs(requestedWeeklyChange)
            let safeIntensity = abs(safeMaxWeeklyChange)
            let recommendedIntensity = abs(recommendedWeeklyChange)

            if requestedIntensity > safeIntensity {
                effectiveWeeks = weeksNeeded(for: totalChange, weeklyChange: safeMaxWeeklyChange)
                safetyStatus = .unsafe
            } else {
                effectiveWeeks = max(requestedWeeks, 1)
                if requestedIntensity >= safeIntensity * 0.9 {
                    safetyStatus = .maxSafe
                } else if requestedIntensity > recommendedIntensity * 1.05 {
                    safetyStatus = .intensified
                } else {
                    safetyStatus = .recommended
                }
            }
        } else {
            effectiveWeeks = recommendedWeeks
            safetyStatus = .recommended
        }

        let weeklyChange = totalChange / Double(max(effectiveWeeks, 1))
        let weeklyPercent = abs(weeklyChange) / currentWeight
        let startDate = profile.planStartDate
        let currentWeek = currentWeekIndex(startDate: startDate, currentDate: date, totalWeeks: effectiveWeeks)
        let completionDate = Calendar.current.date(byAdding: .day, value: effectiveWeeks * 7, to: startDate) ?? date

        return GoalTimelinePlan(
            goal: profile.goal,
            currentWeightPounds: currentWeight,
            targetWeightPounds: targetWeight,
            totalWeightChangePounds: totalChange,
            recommendedWeeks: recommendedWeeks,
            requestedWeeks: requestedWeeks,
            effectiveWeeks: effectiveWeeks,
            weeklyWeightChangePounds: weeklyChange,
            weeklyWeightChangePercent: weeklyPercent,
            safetyStatus: safetyStatus,
            currentWeek: currentWeek,
            estimatedCompletionDate: completionDate,
            phases: phases(for: profile, totalWeeks: effectiveWeeks, safetyStatus: safetyStatus),
            summary: timelineSummary(goal: profile.goal, recommendedWeeks: recommendedWeeks, requestedWeeks: requestedWeeks, effectiveWeeks: effectiveWeeks, safetyStatus: safetyStatus),
            safetyNote: safetyNote(for: profile, status: safetyStatus, requestedWeeks: requestedWeeks, effectiveWeeks: effectiveWeeks)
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
        switch profile.goal {
        case .cut:
            let basePercent: Double
            switch profile.experience {
            case .beginner: basePercent = 0.007
            case .intermediate: basePercent = 0.006
            case .advanced: basePercent = 0.005
            }
            let cardioAdjustment = profile.wantsCardio ? 0.001 : 0
            let weeklyLoss = min(bodyWeight * (basePercent + cardioAdjustment), 1.75)
            return -max(weeklyLoss, 0.5)
        case .bulk:
            let percent: Double
            switch profile.experience {
            case .beginner: percent = 0.004
            case .intermediate: percent = 0.003
            case .advanced: percent = 0.002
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
        let estimatedDailyEnergy = weeklyChangePounds * 3500 / 7
        let rounded = Int((estimatedDailyEnergy / 25).rounded()) * 25

        switch profile.goal {
        case .cut:
            return max(rounded, -800)
        case .bulk:
            return min(max(rounded, 150), 500)
        }
    }

    private static func boundedTargetCalories(_ calories: Int, profile: ProfileSnapshot, maintenance: Int) -> Int {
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
        let clampedTrainingDays = min(max(trainingDays, 1), 6)
        let restDays = max(7 - clampedTrainingDays, 1)
        let swing = profile.goal == .cut ? policy.cutTrainingDayCalorieSwing : policy.bulkTrainingDayCalorieSwing
        let trainingCalories = weeklyAverage.calories + swing
        let restCalories = max(
            (weeklyAverage.calories * 7 - trainingCalories * clampedTrainingDays) / restDays,
            policy.calorieFloor(for: profile.sex)
        )

        return (
            macroTarget(for: profile, targetCalories: trainingCalories),
            macroTarget(for: profile, targetCalories: restCalories)
        )
    }

    private static func macroTarget(for profile: ProfileSnapshot, targetCalories: Int) -> MacroTarget {
        let proteinRange = proteinRange(for: profile)
        let fatRange = fatRange(for: profile)
        let protein = profile.goal == .cut ? proteinRange.upperBound : proteinRange.lowerBound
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

    private static func proteinRange(for profile: ProfileSnapshot) -> ClosedRange<Int> {
        let lowerMultiplier = profile.goal == .cut ? 0.9 : 0.75
        let upperMultiplier = profile.goal == .cut ? 1.1 : 0.95
        let lower = Int((profile.currentWeightPounds * lowerMultiplier).rounded())
        let upper = Int((profile.currentWeightPounds * upperMultiplier).rounded())
        return max(lower, 80)...max(upper, max(lower, 80))
    }

    private static func fatRange(for profile: ProfileSnapshot) -> ClosedRange<Int> {
        let lower = Int((profile.currentWeightPounds * 0.25).rounded())
        let upper = Int((profile.currentWeightPounds * 0.4).rounded())
        return max(lower, 45)...max(upper, max(lower, 45))
    }

    private static func summary(for profile: ProfileSnapshot, timeline: GoalTimelinePlan, calorieDelta: Int) -> String {
        let direction = profile.goal == .cut ? "loss" : "gain"
        let pace = abs(timeline.weeklyWeightChangePounds).formatted(.number.precision(.fractionLength(1)))
        let delta = calorieDelta > 0 ? "+\(calorieDelta)" : "\(calorieDelta)"
        return "\(timeline.summary) \(delta) kcal from estimated maintenance, about \(pace) lb/week of scale \(direction)."
    }

    private static func nutritionGuidance(for profile: ProfileSnapshot, macros: MacroTarget, proteinRange: ClosedRange<Int>, fatRange: ClosedRange<Int>, timeline: GoalTimelinePlan) -> [String] {
        var guidance = [
            "Hit \(proteinRange.lowerBound)-\(proteinRange.upperBound)g protein before worrying about perfect carb/fat splits.",
            "Keep fats around \(fatRange.lowerBound)-\(fatRange.upperBound)g; let carbs fill the rest for training performance.",
            "Treat \(macros.calories) kcal as the weekly average. Training days can run higher and rest days lower."
        ]

        if timeline.safetyStatus == .unsafe {
            guidance.append("The requested timeline is beyond Recon's safety cap, so the plan uses the fastest safe pace instead.")
        } else if timeline.safetyStatus == .intensified || timeline.safetyStatus == .maxSafe {
            guidance.append("This is an intensified timeline. Keep sleep, steps, and weigh-ins consistent before cutting calories further.")
        }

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
                timeline.safetyStatus == .recommended ? "Keep cardio easy enough that it does not interfere with hard sets." : "The faster timeline increases volume before adding a large surplus."
            ]
        }
    }

    private static func resolvedTrainingDays(for profile: ProfileSnapshot) -> Set<Int> {
        profile.preferredTrainingWeekdays.isEmpty ? WorkoutPlanner.defaultTrainingDays(for: profile) : profile.preferredTrainingWeekdays
    }

    private static func isTrainingDay(_ date: Date, profile: ProfileSnapshot) -> Bool {
        resolvedTrainingDays(for: profile).contains(DateHelpers.weekday(for: date))
    }

    private static func timelineSummary(goal: GoalType, recommendedWeeks: Int, requestedWeeks: Int?, effectiveWeeks: Int, safetyStatus: PlanSafetyStatus) -> String {
        if let requestedWeeks {
            switch safetyStatus {
            case .unsafe:
                return "Recommended: \(recommendedWeeks) weeks. \(requestedWeeks) weeks is too aggressive, so Recon caps this at \(effectiveWeeks) weeks."
            case .maxSafe:
                return "Recommended: \(recommendedWeeks) weeks. \(requestedWeeks) weeks is right at the safe intensity cap."
            case .intensified:
                return "Recommended: \(recommendedWeeks) weeks. \(requestedWeeks) weeks is achievable with higher plan intensity."
            case .recommended:
                return "This looks achievable in \(requestedWeeks) weeks."
            }
        }
        return "This looks achievable in about \(recommendedWeeks) weeks."
    }

    private static func safetyNote(for profile: ProfileSnapshot, status: PlanSafetyStatus, requestedWeeks: Int?, effectiveWeeks: Int) -> String {
        switch status {
        case .recommended:
            return "Recommended pace keeps the plan conservative and easier to adhere to."
        case .intensified:
            return profile.goal == .cut ? "Recon increases steps/cardio and uses a larger deficit before hitting safety limits." : "Recon raises training volume and uses a controlled surplus before pushing scale gain further."
        case .maxSafe:
            return "This is the highest intensity Recon will plan without medical supervision."
        case .unsafe:
            let requested = requestedWeeks.map { "\($0) weeks" } ?? "that timeline"
            return "\(requested) is beyond Recon's safety rules, so the active plan is capped at \(effectiveWeeks) weeks."
        }
    }

    private static func phases(for profile: ProfileSnapshot, totalWeeks: Int, safetyStatus: PlanSafetyStatus) -> [GoalPlanPhase] {
        let totalWeeks = max(totalWeeks, 1)
        var phases: [GoalPlanPhase] = []
        var start = 1

        while start <= totalWeeks {
            let end = min(start + 3, totalWeeks)
            let block = ((start - 1) / 4) + 1
            let isDeload = block > 1 && start % 4 == 1
            let intensityBump = safetyStatus == .recommended ? 0 : (profile.goal == .cut ? -75 : 75)
            let title = isDeload ? "Reassess" : (block == 1 ? "Base" : "Build \(block)")
            let calorieAdjustment = isDeload ? 0 : intensityBump
            let trainingFocus: String
            let cardioFocus: String

            switch profile.goal {
            case .cut:
                trainingFocus = isDeload ? "Hold loads and reduce accessory volume." : "Keep main lifts heavy and volume recoverable."
                cardioFocus = safetyStatus == .recommended ? "Steady steps." : "Add easy cardio before deeper calorie cuts."
            case .bulk:
                trainingFocus = isDeload ? "Back off volume, keep movement quality high." : "Progress reps or load on priority lifts."
                cardioFocus = "Keep easy cardio low enough to preserve lifting performance."
            }

            phases.append(
                GoalPlanPhase(
                    id: "phase-\(start)-\(end)",
                    weekStart: start,
                    weekEnd: end,
                    title: title,
                    calorieAdjustment: calorieAdjustment,
                    trainingFocus: trainingFocus,
                    cardioFocus: cardioFocus
                )
            )
            start += 4
        }

        return phases
    }
}
