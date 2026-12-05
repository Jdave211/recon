import Foundation

enum WorkoutPlanner {
    static func resolvedTrainingDemand(for profile: ProfileSnapshot) -> TrainingDemandProfile {
        // ACSM 2026; see docs/research/goal-planning/report.md.
        // A faster diet deadline does not create more training capacity.
        let base = switch profile.experience {
        case .beginner: GoalPaceDifficulty.easy.trainingDemand
        case .intermediate: GoalPaceDifficulty.medium.trainingDemand
        case .advanced: GoalPaceDifficulty.hard.trainingDemand
        }

        let focusLoad = profile.anatomyPriorities.values.reduce(0) { partial, priority in
            partial + priority.extraWeeklySets
        }
        let optionalMovement = profile.preferredConditioning.subtracting([.walking])
        let movementRecoveryLoad = optionalMovement.reduce(0) { $0 + $1.recoveryCost }
            + (profile.preferredSports.count > 1 ? 1 : 0)
        let experienceCap = PlanningPolicy.current.maximumStrengthDays(for: profile.experience)

        var days = min(base.recommendedStrengthDays, experienceCap)
        var maximumDays = min(base.maximumStrengthDays, experienceCap)
        var sessionMinutes = base.sessionMinutes
        var weeklySets = base.weeklySetsPerMuscle

        if focusLoad >= 2 {
            weeklySets += 1
        }

        if movementRecoveryLoad >= 3, days > PlanningPolicy.current.minimumStrengthDays {
            days -= 1
            maximumDays = max(days, maximumDays - 1)
        }

        if profile.goal == .bulk, focusLoad >= 3, days == maximumDays, movementRecoveryLoad > 1 {
            sessionMinutes = min(sessionMinutes + 15, 75)
        }

        if profile.goal == .cut {
            weeklySets = min(weeklySets, 10)
        }

        return TrainingDemandProfile(
            recommendedStrengthDays: max(days, PlanningPolicy.current.minimumStrengthDays),
            maximumStrengthDays: max(maximumDays, days),
            sessionMinutes: min(max(sessionMinutes, 45), 75),
            weeklySetsPerMuscle: min(max(weeklySets, 6), 12),
            perExerciseSetAdjustment: base.perExerciseSetAdjustment
        )
    }

    static func recommendedTrainingPlan(
        for profile: ProfileSnapshot,
        on date: Date = .now
    ) -> AdaptiveTrainingPlan {
        var recommendationProfile = profile
        recommendationProfile.preferredTrainingWeekdays = []
        recommendationProfile.gymSessionMinutes = recommendedSessionMinutes(for: profile)
        return trainingPlan(for: recommendationProfile, on: date)
    }

    static func adaptationContext(
        from activity: [DailyActivitySummary],
        on date: Date = .now,
        calendar: Calendar = .current
    ) -> TrainingAdaptationContext {
        let today = calendar.startOfDay(for: date)
        let stepStart = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        let cardioStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let stepDays = activity.filter {
            $0.hasStepData && $0.date >= stepStart && $0.date <= today
        }
        let averageSteps = stepDays.isEmpty
            ? nil
            : stepDays.reduce(0) { $0 + $1.steps } / stepDays.count
        let conditioningMinutes = Int(activity
            .filter { $0.hasCardioData && $0.date >= cardioStart && $0.date <= today }
            .reduce(0) { $0 + $1.cardioMinutes }
            .rounded())

        return TrainingAdaptationContext(
            recentAverageSteps: averageSteps,
            strengthAdherence: nil,
            weeklyConditioningMinutes: conditioningMinutes > 0 ? conditioningMinutes : nil,
            recoveryIsLimited: false
        )
    }

    static func trainingPlan(
        for profile: ProfileSnapshot,
        on date: Date = .now,
        context: TrainingAdaptationContext = .empty
    ) -> AdaptiveTrainingPlan {
        let timeline = NutritionCalculator.goalTimeline(for: profile, on: date)
        // Onboarding offers 2–5 sessions. A six/seven-day set is legacy "availability"
        // data and should still be narrowed to the recommendation.
        let hasExplicitSchedule = !profile.preferredTrainingWeekdays.isEmpty
            && profile.preferredTrainingWeekdays.count <= 5
        let availableDays = hasExplicitSchedule
            ? profile.preferredTrainingWeekdays
            : defaultTrainingDays(for: profile)

        // Onboarding has already reconciled the requested frequency with the days the user
        // can train. Once that explicit schedule exists, it is the source of truth rather
        // than another input to cap against a generic recommendation.
        var gymDayCount = hasExplicitSchedule
            ? availableDays.count
            : min(availableDays.count, recommendedGymDayCount(for: profile))
        if context.recoveryIsLimited || (context.strengthAdherence ?? 1) < 0.6 {
            gymDayCount = max(min(gymDayCount - 1, availableDays.count), min(2, availableDays.count))
        }
        if profile.goal == .cut, timeline.safetyStatus == .maxSafe || timeline.safetyStatus == .unsafe {
            gymDayCount = min(gymDayCount, max(min(4, availableDays.count), min(2, availableDays.count)))
        }

        let gymWeekdays = selectSpacedDays(from: availableDays, count: max(gymDayCount, 1))
        let conditioningActivities = preferredConditioningActivities(for: profile)
        let conditioningActivity = conditioningActivities.first ?? .walking
        let weeklyConditioningMinutes = conditioningDose(
            profile: profile,
            timeline: timeline,
            context: context
        )
        let conditioningSessions = max(conditioningSessionCount(
            weeklyMinutes: weeklyConditioningMinutes,
            activity: conditioningActivity
        ), min(conditioningActivities.count, weeklyConditioningMinutes / 15))
        let conditioningWeekdays = selectConditioningDays(
            gymWeekdays: gymWeekdays,
            count: conditioningSessions,
            maximumRecoveryCost: conditioningActivities.map(\.recoveryCost).max() ?? 0
        )
        let conditioningSchedule = makeConditioningSchedule(
            weekdays: conditioningWeekdays,
            activities: conditioningActivities
        )
        let sessionMinutes = resolvedSessionMinutes(profile: profile, context: context)
        let stepTarget = dailyStepTarget(profile: profile, timeline: timeline, context: context)
        let weeklySets = targetWeeklySets(profile: profile, timeline: timeline)

        var rationale = [
            "Train every major muscle group at least twice each week.",
            "Keep gym sessions near \(sessionMinutes) minutes so the plan fits your schedule.",
            "Use \(stepTarget.formatted()) daily steps as a consistent activity target."
        ]
        if weeklyConditioningMinutes > 0 {
            let activityNames = conditioningActivities.map { $0.title.lowercased() }.joined(separator: ", ")
            rationale.append("Add \(weeklyConditioningMinutes) weekly minutes across \(activityNames) without replacing strength work.")
        } else {
            rationale.append("No structured cardio is required; daily movement remains part of the plan.")
        }

        return AdaptiveTrainingPlan(
            gymWeekdays: gymWeekdays,
            conditioningWeekdays: conditioningWeekdays,
            conditioningSchedule: conditioningSchedule,
            splitName: splitName(for: gymWeekdays.count),
            sessionMinutes: sessionMinutes,
            dailyStepTarget: stepTarget,
            weeklyConditioningMinutes: weeklyConditioningMinutes,
            conditioningSessions: conditioningSessions,
            conditioningActivity: conditioningActivity,
            targetWeeklySetsPerMuscle: weeklySets,
            rationale: rationale
        )
    }

    @MainActor
    static func resolvedWorkout(
        on date: Date, profile: ProfileSnapshot, profileID: UUID, program: GeneratedWorkoutProgram?,
        activity: [DailyActivitySummary], adjustments: [TrainingPlanAdjustment],
        substitutions: [ExerciseSubstitutionPreference], swaps: [WorkoutExerciseSwap],
        sessions: [WorkoutSessionLog], exerciseLogs: [ExercisePerformanceLog], setLogs: [WorkoutSetLog]
    ) -> (base: WorkoutPrescription, prescription: WorkoutPrescription) {
        let effectiveProfile = TrainingAdaptationEngine.effectiveProfile(base: profile, adjustments: adjustments, on: date)
        let base = prescription(for: date, profile: effectiveProfile,
            context: adaptationContext(from: activity, on: date),
            substitutions: Dictionary(substitutions.map { ($0.originalExerciseID, $0.replacementExerciseID) },
                                       uniquingKeysWith: { first, _ in first }), program: program)
        var resolved = WorkoutSubstitutionEngine.applying(swaps, to: base, profileID: profileID)
        if program?.hasFixedDates != true {
            resolved.items = resolved.items.map {
                TrainingProgressionEngine.prescribedItem($0, sessions: sessions, exercises: exerciseLogs, sets: setLogs, on: date)
            }
        }
        return (base, resolved)
    }

    static func programDate(for date: Date, in program: GeneratedWorkoutProgram) -> Date? {
        let day = Calendar.current.startOfDay(for: date)
        guard day >= Calendar.current.startOfDay(for: program.effectiveDate),
              day < program.endDateExclusive else { return nil }
        let key = PlanCalendarDay.string(day)
        let moves = program.blocks.first?.movedWorkoutDays ?? [:]
        if let source = moves.first(where: { $0.value == key })?.key {
            return PlanCalendarDay.date(source, in: .current).map { Calendar.current.startOfDay(for: $0) }
        }
        return moves[key] == nil ? day : nil
    }

    static func scheduledProgramSession(for date: Date, program: GeneratedWorkoutProgram,
                                        profile: ProfileSnapshot) -> (date: Date, session: GeneratedProgramSession)? {
        guard let source = programDate(for: date, in: program) else { return nil }
        if program.hasFixedDates {
            return program.fixedSession(on: PlanCalendarDay.string(source)).map { (source, $0) }
        }

        let weekdays = programWeekdays(on: source, program: program, profile: profile)
        let sessions = program.sessions(forWeek: program.weekNumber(on: source))
        guard let index = mondayFirst(weekdays).firstIndex(of: DateHelpers.weekday(for: source)),
              !sessions.isEmpty else { return nil }
        return (source, sessions[index % sessions.count])
    }

    static func hasPlannedSession(on date: Date, profile: ProfileSnapshot,
                                  program: GeneratedWorkoutProgram?) -> Bool {
        guard let program else {
            let weekdays = resolvedTrainingWeekdays(profile: profile, program: nil)
            return isScheduledTrainingDay(date, weekdays: weekdays, startingOn: profile.planStartDate)
        }
        if program.externalActivity(on: PlanCalendarDay.string(date)) != nil { return true }
        guard let source = programDate(for: date, in: program) else { return false }
        if program.hasFixedDates { return program.fixedSession(on: PlanCalendarDay.string(source)) != nil }
        return programWeekdays(on: source, program: program, profile: profile).contains(DateHelpers.weekday(for: source))
    }

    static func programWeekdays(on source: Date, program: GeneratedWorkoutProgram, profile: ProfileSnapshot) -> Set<Int> {
        let day = PlanCalendarDay.string(source)
        let changes = program.blocks.first?.scheduleChanges ?? []
        if let change = changes.last(where: { $0.effectiveDay <= day }) { return Set(change.weekdays) }
        return changes.isEmpty ? resolvedTrainingWeekdays(profile: profile, program: program) : Set(program.trainingWeekdays)
    }

    static func exercises(_ source: [GeneratedProgramExercise], fitting budget: Int) -> [GeneratedProgramExercise] {
        var result = source
        while result.count > 3, result.reduce(5, { $0 + $1.estimatedMinutes }) > budget,
              let index = result.indices.reversed().first(where: { result[$0].role != .anchor }) {
            result.remove(at: index)
        }
        return WorkoutProgramValidator.fit(result, sessionMinutes: budget)
    }

    static func prescription(
        for date: Date = .now,
        profile: ProfileSnapshot,
        context: TrainingAdaptationContext = .empty,
        substitutions: [String: String] = [:],
        program: GeneratedWorkoutProgram? = nil
    ) -> WorkoutPrescription {
        let plan = trainingPlan(for: profile, on: date, context: context)
        let timeline = NutritionCalculator.goalTimeline(for: profile, on: date)
        let phase = timeline.phases.first { timeline.currentWeek >= $0.weekStart && timeline.currentWeek <= $0.weekEnd }

        // Fixed-date imports own their calendar. Do not synthesize a gym session on
        // another Thursday/Sunday or replace a Runna day with a generic workout.
        if let program, program.hasFixedDates {
            let day = PlanCalendarDay.string(date)
            let activity = program.externalActivity(on: day)
            let gym = scheduledProgramSession(for: date, program: program, profile: profile).map { scheduled in
                generatedGymPrescription(
                    for: date, sourceDate: scheduled.date, session: scheduled.session,
                    profile: profile, plan: plan, timeline: timeline,
                    phase: phase, substitutions: substitutions, program: program
                )
            }
            if let activity, let gym {
                let outside = externalActivityPrescription(activity, on: date, profile: profile, plan: plan)
                var combined = gym
                combined.id += "+\(outside.id)"
                combined.title += " + \(activity.title)"
                combined.focus += " · \(outside.focus)"
                combined.items += outside.items
                combined.plannedSessionMinutes += outside.plannedSessionMinutes
                return combined
            }
            if let gym { return gym }
            if let activity { return externalActivityPrescription(activity, on: date, profile: profile, plan: plan) }
            return recoveryPrescription(for: date, profile: profile, plan: plan, timeline: timeline, phase: phase)
        }

        if let program {
            if let scheduled = scheduledProgramSession(for: date, program: program, profile: profile) {
                return generatedGymPrescription(
                    for: date, sourceDate: scheduled.date, session: scheduled.session,
                    profile: profile, plan: plan, timeline: timeline,
                    phase: phase, substitutions: substitutions, program: program
                )
            }
            return recoveryPrescription(for: date, profile: profile, plan: plan, timeline: timeline, phase: phase)
        }
        let gymWeekdays = resolvedTrainingWeekdays(profile: profile, program: nil, fallback: plan.gymWeekdays)
        guard isScheduledTrainingDay(date, weekdays: gymWeekdays, startingOn: profile.planStartDate) else {
            return recoveryPrescription(
                for: date,
                profile: profile,
                plan: plan,
                timeline: timeline,
                phase: phase
            )
        }

        return gymPrescription(
            for: date,
            profile: profile,
            plan: plan,
            timeline: timeline,
            phase: phase,
            substitutions: substitutions
        )
    }

    private static func generatedGymPrescription(
        for date: Date,
        sourceDate: Date,
        session: GeneratedProgramSession,
        profile: ProfileSnapshot,
        plan: AdaptiveTrainingPlan,
        timeline: GoalTimelinePlan,
        phase: GoalPlanPhase?,
        substitutions: [String: String],
        program: GeneratedWorkoutProgram
    ) -> WorkoutPrescription {
        let weekday = DateHelpers.weekday(for: sourceDate)
        let programWeek = program.weekNumber(on: sourceDate)
        let block = program.block(forWeek: programWeek)
        let budget = program.blocks.first?.sessionBudgets?.last { $0.effectiveDay <= PlanCalendarDay.string(date) }
        let exercises = budget.flatMap { program.hasFixedDates ? nil : $0 }.map {
            Self.exercises(session.exercises, fitting: $0.minutes)
        } ?? session.exercises
        let baseItems = exercises.map { exercise -> WorkoutItem in
            var item = exercise.workoutItem
            if item.forecastWeek != nil { item.forecastDate = date }
            return item
        }
        let knownLoads = session.exercises.reduce(into: [String: Double]()) { result, exercise in
            result.merge(exercise.startingLoadsPounds ?? [:], uniquingKeysWith: min)
        }
        var items = WorkoutSubstitutionEngine.applyingLegacyPreferences(substitutions, to: baseItems,
            profile: profile, knownLoads: knownLoads)
        // Anatomy priorities are already allocated within the compiled weekly budget.
        if !program.hasFixedDates { items.append(stepItem(target: plan.dailyStepTarget)) }

        let goalFocus = profile.goal == .cut
            ? "Keep strength and clean reps while body weight trends down."
            : "Add reps, then load, while body weight rises gradually."
        let blockFocus = session.contextNote ?? block?.focus ?? phaseFocus(defaultFocus: goalFocus, phase: phase)
        let estimatedMinutes = exercises.reduce(0) { $0 + $1.estimatedMinutes } + 5
        return WorkoutPrescription(
            id: "program-\(program.id.uuidString.lowercased())-week-\(programWeek)-\(session.id)-\(weekday)",
            date: date,
            title: session.title,
            focus: "Week \(programWeek)/\(program.durationWeeks) · \(block?.title ?? "Train") · \(blockFocus)",
            items: items,
            plannedSessionMinutes: program.hasFixedDates ? (block?.sessionMinutes ?? estimatedMinutes) : estimatedMinutes,
            dailyStepTarget: plan.dailyStepTarget,
            splitName: program.splitName
        )
    }

    private static func externalActivityPrescription(
        _ activity: ExternalPlanActivity,
        on date: Date,
        profile: ProfileSnapshot,
        plan: AdaptiveTrainingPlan
    ) -> WorkoutPrescription {
        let distance = activity.distanceKilometers.map {
            " · \($0.formatted(.number.precision(.fractionLength(0...1)))) km"
        } ?? ""
        return WorkoutPrescription(
            id: "external-\(activity.id)",
            date: date,
            title: activity.title,
            focus: "\(activity.sourceName) reference\(distance). Follow the original plan for pace and intervals.",
            items: [WorkoutItem(
                id: "external-\(activity.id)", title: activity.title,
                detail: "Open \(activity.sourceName) for the prescribed run\(distance).",
                category: "Cardio", estimatedMinutes: 45
            )],
            plannedSessionMinutes: 45,
            dailyStepTarget: plan.dailyStepTarget,
            splitName: "External run"
        )
    }

    static func resolvedTrainingWeekdays(
        profile: ProfileSnapshot,
        program: GeneratedWorkoutProgram?,
        fallback: Set<Int>? = nil
    ) -> Set<Int> {
        if let program,
           !program.trainingWeekdays.isEmpty,
           !program.sessions.isEmpty {
            if !profile.preferredTrainingWeekdays.isEmpty,
               profile.preferredTrainingWeekdays.count == program.sessions.count {
                return profile.preferredTrainingWeekdays
            }
            return Set(program.trainingWeekdays)
        }
        if !profile.preferredTrainingWeekdays.isEmpty,
           profile.preferredTrainingWeekdays.count <= 5 {
            return profile.preferredTrainingWeekdays
        }
        if let program, !program.trainingWeekdays.isEmpty {
            return Set(program.trainingWeekdays)
        }
        return fallback ?? trainingPlan(for: profile).gymWeekdays
    }

    static func isScheduledTrainingDay(
        _ date: Date,
        weekdays: Set<Int>,
        startingOn planStartDate: Date,
        calendar: Calendar = .current
    ) -> Bool {
        let day = calendar.startOfDay(for: date)
        let start = calendar.startOfDay(for: planStartDate)
        guard day >= start else { return false }
        return weekdays.contains(calendar.component(.weekday, from: day))
    }

    static func defaultTrainingDays(for profile: ProfileSnapshot) -> Set<Int> {
        let dayCount = recommendedGymDayCount(for: profile)
        return switch dayCount {
        case ...2: [2, 5]
        case 3: [2, 4, 6]
        case 4: [2, 3, 5, 7]
        default: [2, 3, 4, 6, 7]
        }
    }

    private static func gymPrescription(
        for date: Date,
        profile: ProfileSnapshot,
        plan: AdaptiveTrainingPlan,
        timeline: GoalTimelinePlan,
        phase: GoalPlanPhase?,
        substitutions: [String: String]
    ) -> WorkoutPrescription {
        let weekday = DateHelpers.weekday(for: date)
        let orderedDays = mondayFirst(plan.gymWeekdays)
        let trainingIndex = orderedDays.firstIndex(of: weekday) ?? 0
        let template = sessionTemplates(for: plan.gymWeekdays.count, equipment: profile.equipment)[trainingIndex % sessionTemplates(for: plan.gymWeekdays.count, equipment: profile.equipment).count]

        var selectedCatalogIDs = Set<String>()
        let builtItems = template.exerciseIDs.map { slotID in
            let defaultExercise = ExerciseCatalogService.selectedExercise(
                for: slotID,
                profile: profile,
                excluding: selectedCatalogIDs
            )
            let catalogExercise = defaultExercise
            if let catalogExercise { selectedCatalogIDs.insert(catalogExercise.id) }
            return exerciseItem(
                slotID: slotID,
                catalogExercise: catalogExercise,
                profile: profile,
                timeline: timeline,
                sessionMinutes: plan.sessionMinutes
            )
        }
        let fittedItems = fit(WorkoutSubstitutionEngine.applyingLegacyPreferences(substitutions,
            to: builtItems, profile: profile), into: plan.sessionMinutes)
        var items = AnatomyMorphEngine.applyingWeeklyPriorities(
            to: fittedItems,
            profile: profile,
            trainingIndex: trainingIndex,
            trainingDayCount: plan.gymWeekdays.count
        )
        items.append(stepItem(target: plan.dailyStepTarget))

        let weekLabel = "Week \(timeline.currentWeek)/\(timeline.effectiveWeeks)"
        let goalFocus = profile.goal == .cut
            ? "Keep strength and clean reps while body weight trends down."
            : "Add reps, then load, while body weight rises gradually."
        return WorkoutPrescription(
            id: "gym-\(weekday)-\(template.id)-\(profile.goal.rawValue)",
            date: date,
            title: template.title,
            focus: "\(weekLabel) · \(phaseFocus(defaultFocus: goalFocus, phase: phase))",
            items: items,
            plannedSessionMinutes: plan.sessionMinutes,
            dailyStepTarget: plan.dailyStepTarget,
            splitName: plan.splitName
        )
    }

    private static func recoveryPrescription(
        for date: Date,
        profile: ProfileSnapshot,
        plan: AdaptiveTrainingPlan,
        timeline: GoalTimelinePlan,
        phase: GoalPlanPhase?
    ) -> WorkoutPrescription {
        let weekday = DateHelpers.weekday(for: date)
        let hasConditioning = plan.conditioningWeekdays.contains(weekday) && plan.weeklyConditioningMinutes > 0
        let conditioningActivity = plan.conditioningSchedule[weekday] ?? plan.conditioningActivity
        let scheduledSport = selectedSport(for: weekday, from: profile.preferredSports)
        let conditioningMinutes = hasConditioning
            ? max(plan.weeklyConditioningMinutes / max(plan.conditioningSessions, 1), 20)
            : 0
        var items = [stepItem(target: plan.dailyStepTarget)]

        if hasConditioning {
            items.append(conditioningItem(
                activity: conditioningActivity,
                sport: scheduledSport,
                minutes: conditioningMinutes,
                goal: profile.goal
            ))
        }
        if followsGymDay(weekday, gymWeekdays: plan.gymWeekdays) {
            items.append(activityItem("mobility", "Mobility reset", "8–10 easy minutes for hips, upper back, and ankles", "Recovery", 10))
        }

        let conditioningTitle = conditioningActivity == .sport
            ? scheduledSport?.title ?? conditioningActivity.title
            : conditioningActivity.title
        let title = hasConditioning ? "\(conditioningTitle) + Recovery" : "Daily Movement"
        let focus = hasConditioning
            ? "Support fitness without turning recovery into another hard workout."
            : "Hit the movement target and arrive fresh for the next gym session."
        return WorkoutPrescription(
            id: "recovery-\(weekday)-\(profile.goal.rawValue)",
            date: date,
            title: title,
            focus: "Week \(timeline.currentWeek)/\(timeline.effectiveWeeks) · \(phaseFocus(defaultFocus: focus, phase: phase))",
            items: items,
            plannedSessionMinutes: conditioningMinutes,
            dailyStepTarget: plan.dailyStepTarget,
            splitName: plan.splitName
        )
    }

    private static func recommendedGymDayCount(for profile: ProfileSnapshot) -> Int {
        resolvedTrainingDemand(for: profile).recommendedStrengthDays
    }

    private static func recommendedSessionMinutes(for profile: ProfileSnapshot) -> Int {
        resolvedTrainingDemand(for: profile).sessionMinutes
    }

    private static func splitName(for count: Int) -> String {
        switch count {
        case ...1: "Full body"
        case 2: "Full body A/B"
        case 3: "Full body A/B/C"
        case 4: "Upper/Lower"
        default: "Push/Pull/Legs + Upper/Lower"
        }
    }

    private static func resolvedSessionMinutes(profile: ProfileSnapshot, context: TrainingAdaptationContext) -> Int {
        let requested = min(max(profile.gymSessionMinutes, 30), 90)
        let rounded = Int((Double(requested) / 15).rounded()) * 15
        return context.recoveryIsLimited ? min(rounded, 45) : rounded
    }

    private static func targetWeeklySets(profile: ProfileSnapshot, timeline: GoalTimelinePlan) -> Int {
        let base = resolvedTrainingDemand(for: profile).weeklySetsPerMuscle
        if profile.goal == .cut, timeline.safetyStatus != .recommended {
            return max(base - 2, 6)
        }
        return profile.goal == .bulk ? base : min(base, 10)
    }

    private static func dailyStepTarget(
        profile: ProfileSnapshot,
        timeline: GoalTimelinePlan,
        context: TrainingAdaptationContext
    ) -> Int {
        let activityBaseline: Int
        switch profile.activityLevel {
        case .sedentary: activityBaseline = 6_000
        case .light: activityBaseline = 7_000
        case .moderate: activityBaseline = 7_500
        case .active: activityBaseline = 8_000
        case .veryActive: activityBaseline = 8_500
        }

        let observedBaseline = context.recentAverageSteps.map { max($0, 0) }
        let baseline = observedBaseline ?? activityBaseline
        let increase = profile.goal == .cut && !context.recoveryIsLimited ? 500 : 0
        let ceiling = observedBaseline.map { $0 + PlanningPolicy.current.maximumStepIncreaseFromBaseline } ?? 10_000
        return min(Int((Double(baseline + increase) / 500).rounded()) * 500, ceiling)
    }

    private static func conditioningDose(
        profile: ProfileSnapshot,
        timeline: GoalTimelinePlan,
        context: TrainingAdaptationContext
    ) -> Int {
        guard profile.wantsCardio,
              !profile.preferredConditioning.isEmpty || profile.openToConditioningSuggestions else { return 0 }
        // An opening dose, not the complete public-health activity recommendation.
        // Progress from observed tolerance; never add cardio to satisfy a deadline.
        let openingDose = profile.experience == .beginner ? 40 : 60
        var target = context.weeklyConditioningMinutes.map { min(max($0, 0) + 15, 150) } ?? openingDose
        if context.recoveryIsLimited { target = min(target, 30) }
        return target
    }

    private static func conditioningSessionCount(weeklyMinutes: Int, activity: ConditioningActivity) -> Int {
        guard weeklyMinutes > 0 else { return 0 }
        let sessionLength = activity == .sport ? 45 : 30
        return min(max(Int(ceil(Double(weeklyMinutes) / Double(sessionLength))), 1), activity.recoveryCost == 2 ? 3 : 4)
    }

    private static func preferredConditioningActivities(for profile: ProfileSnapshot) -> [ConditioningActivity] {
        let selected = profile.preferredConditioning
        let order: [ConditioningActivity] = profile.goal == .cut
            ? [.walking, .cycling, .swimming, .running, .sport]
            : [.cycling, .walking, .swimming, .running, .sport]
        var matches = order.filter(selected.contains)
        if !matches.isEmpty {
            if profile.openToConditioningSuggestions,
               matches.allSatisfy({ $0.recoveryCost > 1 }) {
                matches.append(profile.goal == .cut ? .walking : .cycling)
            }
            return matches
        }
        return profile.openToConditioningSuggestions ? [.walking] : []
    }

    private static func selectSpacedDays(from available: Set<Int>, count: Int) -> Set<Int> {
        guard available.count > count else { return available }
        let preferredPatterns: [Int: [Int]] = [
            1: [2],
            2: [2, 5],
            3: [2, 4, 6],
            4: [2, 3, 5, 7],
            5: [2, 3, 4, 6, 7],
            6: [2, 3, 4, 5, 6, 7]
        ]
        var selected: [Int] = []
        for day in preferredPatterns[count] ?? mondayFirst(available) where available.contains(day) && selected.count < count {
            selected.append(day)
        }
        for day in mondayFirst(available) where !selected.contains(day) && selected.count < count {
            selected.append(day)
        }
        return Set(selected)
    }

    private static func selectConditioningDays(
        gymWeekdays: Set<Int>,
        count: Int,
        maximumRecoveryCost: Int
    ) -> Set<Int> {
        guard count > 0 else { return [] }
        var candidates = mondayFirst(Set(1...7).subtracting(gymWeekdays))
        if candidates.count < count, maximumRecoveryCost <= 1 {
            candidates += mondayFirst(gymWeekdays)
        }
        guard let first = maximumRecoveryCost > 1
            ? candidates.first(where: { !followsGymDay($0, gymWeekdays: gymWeekdays) }) ?? candidates.first
            : candidates.first else { return [] }

        var selected = [first]
        var remaining = candidates.filter { $0 != first }
        while selected.count < count, !remaining.isEmpty {
            let next = remaining.max { lhs, rhs in
                let lhsDistance = selected.map { circularWeekdayDistance(lhs, $0) }.min() ?? 0
                let rhsDistance = selected.map { circularWeekdayDistance(rhs, $0) }.min() ?? 0
                if lhsDistance == rhsDistance {
                    return (candidates.firstIndex(of: lhs) ?? 0) > (candidates.firstIndex(of: rhs) ?? 0)
                }
                return lhsDistance < rhsDistance
            }
            guard let next else { break }
            selected.append(next)
            remaining.removeAll { $0 == next }
        }
        return Set(selected)
    }

    private static func makeConditioningSchedule(
        weekdays: Set<Int>,
        activities: [ConditioningActivity]
    ) -> [Int: ConditioningActivity] {
        guard !activities.isEmpty else { return [:] }
        return Dictionary(uniqueKeysWithValues: mondayFirst(weekdays).enumerated().map { index, weekday in
            (weekday, activities[index % activities.count])
        })
    }

    private static func mondayFirst(_ days: Set<Int>) -> [Int] {
        [2, 3, 4, 5, 6, 7, 1].filter(days.contains)
    }

    private static func followsGymDay(_ weekday: Int, gymWeekdays: Set<Int>) -> Bool {
        let previous = weekday == 1 ? 7 : weekday - 1
        return gymWeekdays.contains(previous)
    }

    private static func circularWeekdayDistance(_ lhs: Int, _ rhs: Int) -> Int {
        let distance = abs(lhs - rhs)
        return min(distance, 7 - distance)
    }

    private static func sessionTemplates(for dayCount: Int, equipment: Set<EquipmentAccess>) -> [SessionTemplate] {
        if !equipment.contains(.fullGym) {
            return limitedEquipmentTemplates(dayCount: dayCount, equipment: equipment)
        }
        switch dayCount {
        case ...1:
            return [SessionTemplate(id: "full", title: "Full Body", exerciseIDs: ["squat", "bench", "row", "rdl", "pulldown", "cable-crunch"])]
        case 2:
            return [
                SessionTemplate(id: "full-a", title: "Full Body A", exerciseIDs: ["squat", "bench", "row", "rdl", "lateral-raise", "cable-crunch"]),
                SessionTemplate(id: "full-b", title: "Full Body B", exerciseIDs: ["deadlift", "incline-db", "pulldown", "bulgarian", "curl-triceps", "calf"])
            ]
        case 3:
            return [
                SessionTemplate(id: "full-a", title: "Full Body A", exerciseIDs: ["squat", "bench", "row", "rdl", "lateral-raise"]),
                SessionTemplate(id: "full-b", title: "Full Body B", exerciseIDs: ["deadlift", "incline-db", "pulldown", "bulgarian", "curl-triceps"]),
                SessionTemplate(id: "full-c", title: "Full Body C", exerciseIDs: ["leg-press", "ohp", "cable-row", "hamstring-curl", "calf", "cable-crunch"])
            ]
        case 4:
            return [
                SessionTemplate(id: "upper-a", title: "Upper A", exerciseIDs: ["bench", "row", "ohp", "pulldown", "curl-triceps"]),
                SessionTemplate(id: "lower-a", title: "Lower A", exerciseIDs: ["squat", "rdl", "leg-press", "calf", "cable-crunch"]),
                SessionTemplate(id: "upper-b", title: "Upper B", exerciseIDs: ["incline-db", "cable-row", "ohp", "pulldown", "lateral-raise", "curl-triceps"]),
                SessionTemplate(id: "lower-b", title: "Lower B", exerciseIDs: ["deadlift", "bulgarian", "hamstring-curl", "calf", "cable-crunch"])
            ]
        default:
            return [
                SessionTemplate(id: "push", title: "Push", exerciseIDs: ["bench", "ohp", "incline-db", "lateral-raise", "curl-triceps"]),
                SessionTemplate(id: "pull", title: "Pull", exerciseIDs: ["deadlift", "row", "pulldown", "cable-row", "curl-triceps"]),
                SessionTemplate(id: "legs", title: "Legs", exerciseIDs: ["squat", "rdl", "leg-press", "hamstring-curl", "calf"]),
                SessionTemplate(id: "upper", title: "Upper", exerciseIDs: ["incline-db", "row", "ohp", "pulldown", "lateral-raise", "curl-triceps"]),
                SessionTemplate(id: "lower", title: "Lower", exerciseIDs: ["deadlift", "bulgarian", "leg-press", "hamstring-curl", "calf", "cable-crunch"])
            ]
        }
    }

    private static func limitedEquipmentTemplates(dayCount: Int, equipment: Set<EquipmentAccess>) -> [SessionTemplate] {
        let hasDumbbells = equipment.contains(.dumbbells)
        let templates = hasDumbbells
            ? [
                SessionTemplate(id: "db-a", title: "Dumbbell Full Body A", exerciseIDs: ["goblet-squat", "db-press", "db-row", "rdl", "lateral-raise"]),
                SessionTemplate(id: "db-b", title: "Dumbbell Full Body B", exerciseIDs: ["bulgarian", "incline-db", "db-row", "rdl", "curl-triceps"]),
                SessionTemplate(id: "db-c", title: "Dumbbell Full Body C", exerciseIDs: ["goblet-squat", "ohp", "db-row", "split-squat", "plank"])
            ]
            : [
                SessionTemplate(id: "body-a", title: "Bodyweight Full Body A", exerciseIDs: ["pushup", "split-squat", "inverted-row", "plank"]),
                SessionTemplate(id: "body-b", title: "Bodyweight Full Body B", exerciseIDs: ["pushup", "bulgarian", "inverted-row", "plank"])
            ]
        return Array(templates.prefix(max(min(dayCount, templates.count), 1)))
    }

    private static func fit(_ items: [WorkoutItem], into sessionMinutes: Int) -> [WorkoutItem] {
        let workMinutes = max(sessionMinutes - (sessionMinutes <= 30 ? 4 : 7), 20)
        var selected: [WorkoutItem] = []
        var used = 0
        for item in items {
            if selected.count < 3 || used + item.estimatedMinutes <= workMinutes {
                selected.append(item)
                used += item.estimatedMinutes
            }
        }
        return selected
    }

    private static func exerciseItem(
        slotID: String,
        catalogExercise: CatalogExercise?,
        profile: ProfileSnapshot,
        timeline: GoalTimelinePlan,
        sessionMinutes: Int
    ) -> WorkoutItem {
        let definition = exerciseDefinition(for: slotID)
        let target = setTarget(for: slotID)
        var sets = target?.sets
        if let currentSets = sets {
            let adjustment = resolvedTrainingDemand(for: profile).perExerciseSetAdjustment
            if adjustment != 0 {
                let appliesToExercise = adjustment < 0 || definition.category != "Strength"
                if appliesToExercise {
                    sets = min(max(currentSets + adjustment, 2), 4)
                }
            } else if profile.experience == .beginner || sessionMinutes <= 45 {
                sets = max(currentSets - 1, 2)
            } else if profile.goal == .bulk, profile.experience == .advanced, definition.category != "Strength" {
                sets = min(currentSets + 1, 4)
            }
            if profile.goal == .cut, timeline.safetyStatus != .recommended, definition.category == "Accessory" {
                sets = max((sets ?? currentSets) - 1, 2)
            }
        }

        let detail: String
        if let sets, let target {
            let rest = target.minimumReps <= 6 ? "2–3 min rest" : "60–90 sec rest"
            detail = "\(sets) sets × \(target.maximumReps) reps · \(rest)"
        } else if slotID == "plank" {
            detail = "3 rounds × 30–60 seconds"
        } else {
            detail = definition.detail
        }
        let minutes = estimatedMinutes(sets: sets, minimumReps: target?.minimumReps, fallback: definition.minutes)
        return WorkoutItem(
            id: catalogExercise?.id ?? slotID,
            title: catalogExercise?.name ?? definition.title,
            detail: detail,
            category: definition.category,
            estimatedMinutes: minutes,
            prescribedSets: sets,
            minimumReps: target?.maximumReps,
            maximumReps: target?.maximumReps,
            loadBasis: target?.loadBasis ?? .none,
            progressionIncrementPounds: target?.incrementPounds ?? 0
        )
    }

    private static func estimatedMinutes(sets: Int?, minimumReps: Int?, fallback: Int) -> Int {
        guard let sets else { return fallback }
        let minutesPerSet = (minimumReps ?? 8) <= 6 ? 3.0 : 2.25
        return max(Int(ceil(Double(sets) * minutesPerSet)), 5)
    }

    private static func stepItem(target: Int) -> WorkoutItem {
        activityItem(
            "steps",
            "Daily steps",
            "Reach \(target.formatted()) total steps across the day",
            "Activity",
            0
        )
    }

    private static func conditioningItem(
        activity: ConditioningActivity,
        sport: PreferredSport?,
        minutes: Int,
        goal: GoalType
    ) -> WorkoutItem {
        let intensity = goal == .bulk || activity.recoveryCost > 1
            ? "Keep most of it easy enough to recover for lifting"
            : "Use a conversational, sustainable pace"
        let title: String
        switch activity {
        case .walking: title = "Brisk walk"
        case .running: title = "Easy run"
        case .cycling: title = "Easy ride"
        case .swimming: title = "Swim"
        case .sport: title = sport?.title ?? "Sport session"
        }
        return activityItem(
            "conditioning-\(activity.rawValue)",
            title,
            "\(minutes) minutes · \(intensity)",
            "Cardio",
            minutes
        )
    }

    private static func selectedSport(for weekday: Int, from sports: Set<PreferredSport>) -> PreferredSport? {
        let ordered = sports.sorted { $0.rawValue < $1.rawValue }
        guard !ordered.isEmpty else { return nil }
        return ordered[(max(weekday, 1) - 1) % ordered.count]
    }

    private static func activityItem(_ id: String, _ title: String, _ detail: String, _ category: String, _ minutes: Int) -> WorkoutItem {
        WorkoutItem(id: id, title: title, detail: detail, category: category, estimatedMinutes: minutes)
    }

    private static func phaseFocus(defaultFocus: String, phase: GoalPlanPhase?) -> String {
        guard let phase else { return defaultFocus }
        return "\(phase.title): \(defaultFocus)"
    }

    private static func exerciseDefinition(for id: String) -> ExerciseDefinition {
        let definitions: [String: ExerciseDefinition] = [
            "bench": ExerciseDefinition("Bench press", "Strength", 12),
            "row": ExerciseDefinition("Chest-supported row", "Strength", 11),
            "ohp": ExerciseDefinition("Overhead press", "Strength", 10),
            "pulldown": ExerciseDefinition("Lat pulldown", "Hypertrophy", 9),
            "squat": ExerciseDefinition("Back squat", "Strength", 13),
            "rdl": ExerciseDefinition("Romanian deadlift", "Strength", 11),
            "leg-press": ExerciseDefinition("Leg press", "Hypertrophy", 9),
            "calf": ExerciseDefinition("Standing calf raise", "Accessory", 7),
            "incline-db": ExerciseDefinition("Incline dumbbell press", "Hypertrophy", 9),
            "cable-row": ExerciseDefinition("Seated cable row", "Hypertrophy", 9),
            "lateral-raise": ExerciseDefinition("Lateral raise", "Accessory", 7),
            "curl-triceps": ExerciseDefinition("Curl + triceps pressdown", "Accessory", 8),
            "deadlift": ExerciseDefinition("Trap-bar deadlift", "Strength", 12),
            "bulgarian": ExerciseDefinition("Bulgarian split squat", "Hypertrophy", 9),
            "hamstring-curl": ExerciseDefinition("Hamstring curl", "Accessory", 7),
            "cable-crunch": ExerciseDefinition("Cable crunch", "Accessory", 6),
            "goblet-squat": ExerciseDefinition("Goblet squat", "Strength", 9),
            "db-press": ExerciseDefinition("Dumbbell press", "Strength", 9),
            "db-row": ExerciseDefinition("One-arm dumbbell row", "Strength", 9),
            "pushup": ExerciseDefinition("Push-ups", "Strength", 8),
            "split-squat": ExerciseDefinition("Split squats", "Strength", 8),
            "inverted-row": ExerciseDefinition("Inverted row", "Strength", 8),
            "plank": ExerciseDefinition("Plank", "Core", 6, detail: "3 controlled rounds")
        ]
        return definitions[id] ?? ExerciseDefinition(id.replacingOccurrences(of: "-", with: " ").capitalized, "Strength", 8)
    }

    private static func setTarget(for id: String) -> SetTarget? {
        switch id {
        case "bench": SetTarget(sets: 4, minimumReps: 4, maximumReps: 6, loadBasis: .total, incrementPounds: 5)
        case "row": SetTarget(sets: 4, minimumReps: 6, maximumReps: 8, loadBasis: .total, incrementPounds: 5)
        case "ohp": SetTarget(sets: 3, minimumReps: 6, maximumReps: 8, loadBasis: .total, incrementPounds: 5)
        case "pulldown": SetTarget(sets: 3, minimumReps: 8, maximumReps: 12, loadBasis: .total, incrementPounds: 5)
        case "squat": SetTarget(sets: 4, minimumReps: 4, maximumReps: 6, loadBasis: .total, incrementPounds: 10)
        case "rdl": SetTarget(sets: 3, minimumReps: 6, maximumReps: 8, loadBasis: .total, incrementPounds: 10)
        case "leg-press": SetTarget(sets: 3, minimumReps: 8, maximumReps: 12, loadBasis: .total, incrementPounds: 10)
        case "calf": SetTarget(sets: 3, minimumReps: 10, maximumReps: 15, loadBasis: .total, incrementPounds: 5)
        case "incline-db": SetTarget(sets: 3, minimumReps: 8, maximumReps: 12, loadBasis: .perHand, incrementPounds: 2.5)
        case "cable-row": SetTarget(sets: 3, minimumReps: 8, maximumReps: 12, loadBasis: .total, incrementPounds: 5)
        case "lateral-raise": SetTarget(sets: 3, minimumReps: 12, maximumReps: 20, loadBasis: .perHand, incrementPounds: 2.5)
        case "curl-triceps": SetTarget(sets: 3, minimumReps: 10, maximumReps: 15, loadBasis: .total, incrementPounds: 5)
        case "deadlift": SetTarget(sets: 3, minimumReps: 3, maximumReps: 5, loadBasis: .total, incrementPounds: 10)
        case "bulgarian": SetTarget(sets: 3, minimumReps: 8, maximumReps: 10, loadBasis: .perHand, incrementPounds: 2.5)
        case "hamstring-curl": SetTarget(sets: 3, minimumReps: 10, maximumReps: 15, loadBasis: .total, incrementPounds: 5)
        case "cable-crunch": SetTarget(sets: 3, minimumReps: 10, maximumReps: 15, loadBasis: .total, incrementPounds: 5)
        case "goblet-squat": SetTarget(sets: 3, minimumReps: 8, maximumReps: 12, loadBasis: .total, incrementPounds: 5)
        case "db-press": SetTarget(sets: 3, minimumReps: 8, maximumReps: 12, loadBasis: .perHand, incrementPounds: 2.5)
        case "db-row": SetTarget(sets: 3, minimumReps: 8, maximumReps: 12, loadBasis: .perHand, incrementPounds: 2.5)
        case "pushup": SetTarget(sets: 4, minimumReps: 6, maximumReps: 15, loadBasis: .bodyweight, incrementPounds: 0)
        case "split-squat": SetTarget(sets: 3, minimumReps: 10, maximumReps: 15, loadBasis: .bodyweight, incrementPounds: 0)
        case "inverted-row": SetTarget(sets: 4, minimumReps: 8, maximumReps: 12, loadBasis: .bodyweight, incrementPounds: 0)
        default: nil
        }
    }
}

private struct SessionTemplate {
    var id: String
    var title: String
    var exerciseIDs: [String]
}

private struct ExerciseDefinition {
    var title: String
    var category: String
    var minutes: Int
    var detail: String

    init(_ title: String, _ category: String, _ minutes: Int, detail: String = "Controlled working sets") {
        self.title = title
        self.category = category
        self.minutes = minutes
        self.detail = detail
    }
}

private struct SetTarget {
    var sets: Int
    var minimumReps: Int
    var maximumReps: Int
    var loadBasis: WorkoutLoadBasis
    var incrementPounds: Double
}
