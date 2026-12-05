import Foundation

enum ExerciseMovementPattern: String, CaseIterable, Codable {
    case horizontalPush
    case horizontalPull
    case verticalPush
    case verticalPull
    case squat
    case hinge
    case singleLeg
    case kneeFlexion
    case calfRaise
    case core
    case armAccessory
    case shoulderAbduction
    case rearDelt
}

enum ExerciseReviewStatus: String, Codable {
    case unreviewed
    case reviewed
    case rejected
}

enum TrainingProgramArchetype: String, CaseIterable, Codable {
    case liftingFoundations
    case leanStrength
    case controlledBulk
    case muscleBuilder
    case strengthBuilder
    case returnToLifting
    case bodyRecomposition
    case consistency
}

/// The user-facing programme selected during onboarding. Every case owns a distinct
/// recipe even when several programmes share the same evidence-backed archetype.
enum TrainingProgramID: String, CaseIterable, Identifiable, Codable {
    case foundations
    case leanStrength
    case controlledBuild
    case hypertrophyBuilder
    case strengthBase
    case returnToLifting
    case bodyRecomp
    case consistency
    case powerbuilding
    case highVolumeHypertrophy
    case squatBuilder
    case benchBuilder
    case deadliftBuilder
    case pullUpProject
    case express30
    case weekendStrength
    case dumbbellOnly
    case homeStrength
    case machineConfidence
    case travelStrength
    case lowerBodyGlutes
    case upperBodyBuilder
    case backWidth
    case chestShouldersArms
    case athleticStrengthPower
    case strongForLife

    var id: String { rawValue }

    var archetype: TrainingProgramArchetype {
        switch self {
        case .foundations: .liftingFoundations
        case .leanStrength: .leanStrength
        case .controlledBuild: .controlledBulk
        case .hypertrophyBuilder, .highVolumeHypertrophy, .lowerBodyGlutes,
             .upperBodyBuilder, .backWidth, .chestShouldersArms:
            .muscleBuilder
        case .strengthBase, .powerbuilding, .squatBuilder, .benchBuilder,
             .deadliftBuilder, .pullUpProject, .athleticStrengthPower:
            .strengthBuilder
        case .returnToLifting: .returnToLifting
        case .bodyRecomp: .bodyRecomposition
        case .consistency, .express30, .weekendStrength, .dumbbellOnly,
             .homeStrength, .machineConfidence, .travelStrength, .strongForLife:
            .consistency
        }
    }

    var displayName: String {
        switch self {
        case .foundations: "Lifting Foundations Plan"
        case .leanStrength: "Lean Strength Plan"
        case .controlledBuild: "Controlled Bulk Plan"
        case .hypertrophyBuilder: "Balanced Muscle Plan"
        case .strengthBase: "Strength Builder Plan"
        case .returnToLifting: "Return To Lifting Plan"
        case .bodyRecomp: "Body Recomposition Plan"
        case .consistency: "Consistency Plan"
        case .powerbuilding: "Powerbuilding Plan"
        case .highVolumeHypertrophy: "High-Volume Hypertrophy Plan"
        case .squatBuilder: "Squat Builder Plan"
        case .benchBuilder: "Bench Builder Plan"
        case .deadliftBuilder: "Deadlift Builder Plan"
        case .pullUpProject: "Pull-Up Project"
        case .express30: "Express 30 Plan"
        case .weekendStrength: "Weekend Strength Plan"
        case .dumbbellOnly: "Dumbbell Only Plan"
        case .homeStrength: "Home Strength Plan"
        case .machineConfidence: "Machine Confidence Plan"
        case .travelStrength: "Travel Strength Plan"
        case .lowerBodyGlutes: "Lower Body & Glutes Plan"
        case .upperBodyBuilder: "Upper Body Builder Plan"
        case .backWidth: "Back & Width Plan"
        case .chestShouldersArms: "Chest, Shoulders & Arms Plan"
        case .athleticStrengthPower: "Athletic Strength & Power Plan"
        case .strongForLife: "Strong for Life Plan"
        }
    }

    var badgeCode: String {
        switch self {
        case .foundations: "LF"
        case .leanStrength: "LS"
        case .controlledBuild: "CB"
        case .hypertrophyBuilder: "MB"
        case .strengthBase: "SB"
        case .returnToLifting: "RTL"
        case .bodyRecomp: "BR"
        case .consistency: "CO"
        case .powerbuilding: "PB"
        case .highVolumeHypertrophy: "HVH"
        case .squatBuilder: "SQ"
        case .benchBuilder: "BP"
        case .deadliftBuilder: "DL"
        case .pullUpProject: "PU"
        case .express30: "E30"
        case .weekendStrength: "WS"
        case .dumbbellOnly: "DB"
        case .homeStrength: "HS"
        case .machineConfidence: "MC"
        case .travelStrength: "TS"
        case .lowerBodyGlutes: "LG"
        case .upperBodyBuilder: "UB"
        case .backWidth: "BW"
        case .chestShouldersArms: "CSA"
        case .athleticStrengthPower: "ASP"
        case .strongForLife: "SFL"
        }
    }
}

enum PlanExerciseRole: String, Codable, Equatable {
    case anchor
    case support
    case signature
}

enum ProgramBlockKind: String, Codable, Equatable {
    case onRamp
    case foundation
    case accumulation
    case intensification
    case recovery
    case realization
}

struct PlanBlockBlueprint: Identifiable, Equatable, Codable {
    var id: String
    var title: String
    var focus: String
    var kind: ProgramBlockKind
    var weekStart: Int
    var weekEnd: Int
    var anchorSetDelta: Int
    var supportSetDelta: Int
    var repDelta: Int
    var rirDelta: Int
    var rotatesSupportExercises: Bool
    var isRecovery: Bool

    func contains(week: Int) -> Bool {
        weekStart...weekEnd ~= week
    }
}

struct PlanMovementSlot: Identifiable, Equatable, Codable {
    var id: String
    var legacySlotID: String
    var acceptedPatterns: [ExerciseMovementPattern]
    var targetMuscles: [String]
    var prescribedSets: Int
    var minimumReps: Int
    var maximumReps: Int
    var targetRepsInReserve: Int?
    var role: PlanExerciseRole = .support
    var loadBasis: WorkoutLoadBasis
    var progressionIncrementPounds: Double
    var estimatedMinutes: Int
    var restSeconds: Int? = nil
}

struct PlanSessionBlueprint: Identifiable, Equatable, Codable {
    var id: String
    var title: String
    var slots: [PlanMovementSlot]
}

struct PlanSplitOption: Identifiable, Equatable, Codable {
    var id: String
    var title: String
    var sessions: [PlanSessionBlueprint]
    var designReason: String? = nil
}

/// Context for an explicitly estimated first working load, never a measured 1RM.
struct PlanLoadContext: Equatable, Codable {
    var bodyWeightPounds: Double
    var age: Int
    var experience: TrainingExperience
    var returningToTraining: Bool
    var heightInches: Double? = nil
    var liftingRecency: String? = nil
    var recentLifts: [PlanLiftReference]? = nil
    var forecastVersion: Int? = nil
    var startingLoadPolicyVersion: Int? = nil
    var calorieBalanceFraction: Double? = nil
}

struct PlanLiftReference: Equatable, Codable {
    var catalogExerciseID: String
    var loadPounds: Double
    var reps: Int
    var daysAgo: Int
}

/// AI chooses an exercise-specific envelope; the compiler owns all arithmetic.
/// These bounds are product guardrails, not validated predictions of strength gain.
struct LoadProgressionForecast: Equatable, Codable {
    var gainPercentPerExposure: Double
    var maximumGainPercent: Double
    var adaptationExposures: Int

    var isValid: Bool {
        gainPercentPerExposure.isFinite && (0...3).contains(gainPercentPerExposure)
            && maximumGainPercent.isFinite && (0...40).contains(maximumGainPercent)
            && (1...4).contains(adaptationExposures)
    }

    func multiplier(after exposures: Int) -> Double {
        1 + min(maximumGainPercent, Double(max(0, exposures - adaptationExposures)) * gainPercentPerExposure) / 100
    }
}

struct AIExerciseLoadEstimate: Equatable, Codable {
    var catalogExerciseID: String
    var loadPounds: Double
    var progression: LoadProgressionForecast? = nil
}

struct PlanBlueprint: Equatable, Codable {
    var policyVersion: Int
    var catalogVersion: String
    var programID: TrainingProgramID = .strengthBase
    var durationWeeks: Int = 8
    var goal: GoalType
    var trainingArchetype: TrainingProgramArchetype
    var experience: TrainingExperience
    var equipment: [EquipmentAccess]
    var trainingWeekdays: [Int]
    var sessionMinutes: Int
    var dailyStepTarget: Int
    var weeklyConditioningMinutes: Int
    var conditioningActivities: [ConditioningActivity]
    var targetWeeklySetsPerMuscle: Int
    var focusRegions: [MuscleRegion]
    var splitOptions: [PlanSplitOption]
    var blocks: [PlanBlockBlueprint] = []
    var requiredMovementPatterns: [ExerciseMovementPattern]
    var maximumExercisesPerSession: Int
    var excludedExerciseIDs: [String]? = nil
    var allowsExerciseReuseAcrossSessions: Bool? = nil
    var loadContext: PlanLoadContext? = nil

    var allSlots: [PlanMovementSlot] {
        splitOptions.flatMap(\.sessions).flatMap(\.slots)
    }
}

struct AIExerciseSelection: Equatable, Codable {
    var slotID: String
    var catalogExerciseID: String
    var substitutionIDs: [String]
    var selectionReason: String
}

struct AISessionSelection: Equatable, Codable {
    var sessionID: String
    var title: String
    var exercises: [AIExerciseSelection]
}

struct AIPlanSelection: Equatable, Codable {
    var selectedSplitID: String
    var sessions: [AISessionSelection]
    var rationale: String
    var sourceIDs: [String]
    var model: String
    var providerRequestID: String?
    var loadEstimates: [AIExerciseLoadEstimate]? = nil
}

struct GeneratedProgramExercise: Identifiable, Equatable, Codable {
    var id: String { catalogExerciseID }
    var slotID: String
    var catalogExerciseID: String
    var title: String
    var category: String
    var detail: String
    var estimatedMinutes: Int
    var prescribedSets: Int
    var minimumReps: Int
    var maximumReps: Int
    var targetRepsInReserve: Int?
    var role: PlanExerciseRole = .support
    var loadBasis: WorkoutLoadBasis
    var progressionIncrementPounds: Double
    var substitutionIDs: [String]
    var selectionReason: String
    var startingLoadsPounds: [String: Double]? = nil
    var loadForecasts: [String: LoadProgressionForecast]? = nil
    var forecastWeek: Int? = nil
    var forecastDate: Date? = nil
    var forecastWeeklyGainPercent: Double? = nil
    var forecastMaximumGainPercent: Double? = nil
    var forecastRecovery: Bool? = nil
    var restSeconds: Int? = nil

    var workoutItem: WorkoutItem {
        WorkoutItem(
            id: catalogExerciseID,
            title: title,
            detail: detail,
            category: category,
            estimatedMinutes: estimatedMinutes,
            prescribedSets: prescribedSets,
            minimumReps: minimumReps,
            maximumReps: maximumReps,
            targetRepsInReserve: targetRepsInReserve,
            loadBasis: loadBasis,
            progressionIncrementPounds: progressionIncrementPounds,
            startingLoadPounds: startingLoadsPounds?[catalogExerciseID],
            forecastWeek: forecastWeek,
            forecastDate: forecastDate,
            forecastWeeklyGainPercent: forecastWeeklyGainPercent,
            forecastMaximumGainPercent: forecastMaximumGainPercent,
            forecastRecovery: forecastRecovery,
            restSeconds: restSeconds
        )
    }
}

struct GeneratedProgramSession: Identifiable, Equatable, Codable {
    var id: String
    var title: String
    var exercises: [GeneratedProgramExercise]
    /// A fixed calendar day for imported plans. Nil keeps weekly-template behavior.
    var scheduledDay: String? = nil
    var sourceURL: URL? = nil
    var contextNote: String? = nil
}

/// A reference to an activity owned by another training app.
struct ExternalPlanActivity: Identifiable, Equatable, Codable {
    var id: String
    var scheduledDay: String
    var title: String
    var distanceKilometers: Double?
    var sourceName: String
    var sourceURL: URL? = nil
}

struct ProgramScheduleChange: Equatable, Codable {
    var effectiveDay: String
    var weekdays: [Int]
}

struct ProgramSessionBudget: Equatable, Codable {
    var effectiveDay: String
    var minutes: Int
}

struct GeneratedProgramBlock: Identifiable, Equatable, Codable {
    var id: String
    var title: String
    var focus: String
    var kind: ProgramBlockKind
    var weekStart: Int
    var weekEnd: Int
    var isRecovery: Bool
    var sessions: [GeneratedProgramSession]
    var sessionMinutes: Int? = nil
    var externalActivities: [ExternalPlanActivity]? = nil
    var scheduledWeekStartDay: String? = nil
    // Kept with the block payload so existing local and normalized sync can carry
    // the changes. Older payloads decode these optional fields as nil.
    var movedWorkoutDays: [String: String]? = nil
    var scheduleChanges: [ProgramScheduleChange]? = nil
    var sessionBudgets: [ProgramSessionBudget]? = nil

    var doseSummary: String {
        let exercises = sessions.flatMap(\.exercises)
        let sets = exercises.reduce(0) { $0 + $1.prescribedSets }
        let reps = exercises.map(\.maximumReps)
        guard let low = reps.min(), let high = reps.max() else { return "Recovery and review" }
        return "\(sets) working sets/week · \(low == high ? String(low) : "\(low)–\(high)") reps"
    }

    func contains(week: Int) -> Bool {
        weekStart...weekEnd ~= week
    }
}

struct GeneratedWorkoutProgram: Identifiable, Equatable, Codable {
    var id: UUID
    var profileID: UUID
    var createdAt: Date
    var effectiveDate: Date
    var policyVersion: Int
    var catalogVersion: String
    var model: String
    var providerRequestID: String?
    var requestHash: String
    var programID: TrainingProgramID = .strengthBase
    var durationWeeks: Int = 8
    var splitID: String
    var splitName: String
    var trainingWeekdays: [Int]
    var sessions: [GeneratedProgramSession]
    var blocks: [GeneratedProgramBlock] = []
    var rationale: String
    var sourceIDs: [String]

    var hasFixedDates: Bool {
        blocks.contains { $0.sessions.contains { $0.scheduledDay != nil } }
    }

    func fixedSession(on day: String) -> GeneratedProgramSession? {
        blocks.lazy.flatMap(\.sessions).first { $0.scheduledDay == day }
    }

    func externalActivity(on day: String) -> ExternalPlanActivity? {
        blocks.lazy.flatMap { $0.externalActivities ?? [] }.first { $0.scheduledDay == day }
    }

    var needsProgrammingUpdate: Bool {
        policyVersion < PlanningPolicy.current.version || sessions.flatMap(\.exercises).contains {
            $0.minimumReps != $0.maximumReps || $0.startingLoadsPounds?[$0.catalogExerciseID] == nil
        }
    }

    func block(forWeek week: Int) -> GeneratedProgramBlock? {
        blocks.first { $0.contains(week: week) }
            ?? blocks.last
    }

    func sessions(forWeek week: Int) -> [GeneratedProgramSession] {
        let targetWeek = min(max(week, 1), max(durationWeeks, 1))
        let block = self.block(forWeek: targetWeek)
        let currentSessions = block?.sessions ?? sessions
        // A dated plan contains the actual prescription for each week. Forecasting
        // or fitting it to a generic time budget would silently rewrite that plan.
        if hasFixedDates { return currentSessions }
        let currentExercises = currentSessions.flatMap(\.exercises)
        let openingBySlot = Dictionary((blocks.first?.sessions ?? sessions).flatMap(\.exercises)
            .map { ($0.slotID, $0) }, uniquingKeysWith: { first, _ in first })
        let frequencyByID = currentExercises.reduce(into: [String: Int]()) { $0[$1.catalogExerciseID, default: 0] += 1 }
        // Flatten historical weeks once, not once for every exercise and every alternative.
        let priorExercises = (1..<targetWeek).flatMap { week -> [GeneratedProgramExercise] in
            let phase = self.block(forWeek: week)
            return phase?.isRecovery == true ? [] : (phase?.sessions ?? sessions).flatMap(\.exercises)
        }
        var priorByID: [String: Int] = [:]
        var priorAlternativesBySlot: [String: [String: Int]] = [:]
        for previous in priorExercises {
            priorByID[previous.catalogExerciseID, default: 0] += 1
            for id in (previous.loadForecasts ?? [:]).keys where id != previous.catalogExerciseID {
                // Keep the original OR rule: a primary counts once, never again as
                // an alternative. Alternatives receive credit only within their slot.
                priorAlternativesBySlot[previous.slotID, default: [:]][id, default: 0] += 1
            }
        }
        let forecastDate = Calendar.current.date(byAdding: .day, value: (targetWeek - 1) * 7, to: effectiveDate)
        return currentSessions.map { session in
            var session = session
            session.exercises = session.exercises.map { source in
                var exercise = source
                guard let forecasts = source.loadForecasts else { return exercise }
                exercise.forecastWeek = targetWeek
                exercise.forecastDate = forecastDate
                exercise.forecastRecovery = block?.isRecovery ?? false
                var projected = source.startingLoadsPounds ?? [:]
                for (id, forecast) in forecasts where forecast.isValid {
                    guard let baseline = source.startingLoadsPounds?[id] else { continue }
                    // Count scheduled practice of this movement slot. Alternatives begin
                    // conservatively, sharing practice credit only within their own slot.
                    let exposures = 1 + priorByID[id, default: 0] + (priorAlternativesBySlot[source.slotID]?[id] ?? 0)
                    let opening = openingBySlot[source.slotID] ?? source
                    let repAdjustment = Double(30 + opening.maximumReps) / Double(30 + source.maximumReps)
                    let recovery = block?.isRecovery == true ? 0.9 : 1.0
                    let step = ExerciseCatalogService.exercise(id: id)?.equipment == "dumbbells" ? 2.5 : 5.0
                    projected[id] = baseline == 0 ? 0 : max(step, floor(baseline * forecast.multiplier(after: exposures) * min(1.1, repAdjustment) * recovery / step) * step)
                    if id == source.catalogExerciseID {
                        let frequency = frequencyByID[id, default: 0]
                        exercise.forecastWeeklyGainPercent = forecast.gainPercentPerExposure * Double(max(1, frequency))
                        exercise.forecastMaximumGainPercent = forecast.maximumGainPercent
                        if baseline == 0 && block?.isRecovery != true {
                            // With no added load, a strength block cannot become harder
                            // merely by lowering reps. Preserve the opening rep baseline.
                            let baselineReps = max(opening.maximumReps, source.maximumReps)
                            let extra = min(5, Int(Double(baselineReps) * (forecast.multiplier(after: exposures) - 1)))
                            exercise.minimumReps = baselineReps + extra
                            exercise.maximumReps = baselineReps + extra
                        }
                    }
                }
                exercise.startingLoadsPounds = projected
                if exercise.maximumReps != source.maximumReps {
                    let patterns = ExerciseCatalogService.exercise(id: exercise.catalogExerciseID)?.resolvedMovementPattern.map { [$0] } ?? []
                    exercise.restSeconds = TrainingRestPolicy.seconds(reps: exercise.maximumReps, patterns: patterns)
                    exercise.estimatedMinutes = TrainingRestPolicy.minutes(sets: exercise.prescribedSets, reps: exercise.maximumReps, patterns: patterns)
                    let effort = exercise.targetRepsInReserve.map { " · stop with \($0) reps in reserve" } ?? ""
                    exercise.detail = "\(exercise.prescribedSets) sets × \(exercise.maximumReps) reps\(effort)"
                }
                return exercise
            }
            if let budget = block?.sessionMinutes { session.exercises = WorkoutProgramValidator.fit(session.exercises, sessionMinutes: budget) }
            return session
        }
    }

    var endDateExclusive: Date {
        Calendar.current.date(byAdding: .day, value: max(durationWeeks, 1) * 7,
                              to: Calendar.current.startOfDay(for: effectiveDate)) ?? effectiveDate
    }

    func weekNumber(on date: Date, calendar: Calendar = .current) -> Int {
        let elapsedDays = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: effectiveDate),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        return min(max(elapsedDays / 7 + 1, 1), max(durationWeeks, 1))
    }
}

struct PlanGenerationRequest: Equatable, Codable {
    var requestID: UUID
    var profileID: UUID
    var requestHash: String
    var blueprint: PlanBlueprint
    var useFallbackModel: Bool
}

enum PlanGenerationFailure: Error, Equatable, LocalizedError {
    case offline
    case authenticationRequired
    case catalogUnavailable
    case providerBusy
    case invalidResult(String)
    case configurationMissing
    case unknown

    var errorDescription: String? {
        switch self {
        case .offline:
            "You're offline. Reconnect to keep building your plan."
        case .authenticationRequired:
            "Sign in again so Recon can finish your plan."
        case .catalogUnavailable:
            "The exercise catalog is being updated. Try again shortly."
        case .providerBusy:
            "Plan building is busy right now. Recon will keep your answers ready."
        case .invalidResult:
            "That plan did not pass Recon's checks. Try building it again."
        case .configurationMissing:
            "Plan building is not configured on this build."
        case .unknown:
            "Recon could not finish this plan. Try again."
        }
    }
}

enum WorkoutProgramValidationError: Error, Equatable, LocalizedError {
    case policyMismatch
    case catalogMismatch
    case splitNotAllowed
    case sessionMismatch
    case slotMismatch
    case unknownExercise(String)
    case exerciseNotReviewed(String)
    case incompatibleExercise(String)
    case movementMismatch(String)
    case duplicateExercise(String)
    case invalidSubstitution(String)
    case missingRationale
    case missingSources
    case invalidStartingLoad(String)
    case sessionTooLong(String)

    var errorDescription: String? {
        switch self {
        case .policyMismatch: "The plan uses an outdated planning policy."
        case .catalogMismatch: "The plan uses a different exercise catalog."
        case .splitNotAllowed: "The selected training split is not allowed."
        case .sessionMismatch: "The generated sessions do not match the selected split."
        case .slotMismatch: "The generated plan does not cover every required movement."
        case .unknownExercise(let id): "Unknown catalog exercise: \(id)."
        case .exerciseNotReviewed(let id): "Exercise is not reviewed for plans: \(id)."
        case .incompatibleExercise(let id): "Exercise is not compatible with this plan: \(id)."
        case .movementMismatch(let id): "Exercise does not match its movement slot: \(id)."
        case .duplicateExercise(let id): "Exercise is duplicated in the program: \(id)."
        case .invalidSubstitution(let id): "Substitution is not valid: \(id)."
        case .missingRationale: "The generated plan is missing its rationale."
        case .missingSources: "The generated plan is missing reviewed source references."
        case let .invalidStartingLoad(id): "The starting weight for \(id) could not be verified. Generate the plan again."
        case .sessionTooLong(let id): "Session exceeds the available time: \(id)."
        }
    }
}
