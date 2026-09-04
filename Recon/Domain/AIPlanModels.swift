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

struct PlanMovementSlot: Identifiable, Equatable, Codable {
    var id: String
    var legacySlotID: String
    var acceptedPatterns: [ExerciseMovementPattern]
    var targetMuscles: [String]
    var prescribedSets: Int
    var minimumReps: Int
    var maximumReps: Int
    var targetRepsInReserve: Int?
    var loadBasis: WorkoutLoadBasis
    var progressionIncrementPounds: Double
    var estimatedMinutes: Int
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
}

struct PlanBlueprint: Equatable, Codable {
    var policyVersion: Int
    var catalogVersion: String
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
    var requiredMovementPatterns: [ExerciseMovementPattern]
    var maximumExercisesPerSession: Int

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
    var loadBasis: WorkoutLoadBasis
    var progressionIncrementPounds: Double
    var substitutionIDs: [String]
    var selectionReason: String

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
            progressionIncrementPounds: progressionIncrementPounds
        )
    }
}

struct GeneratedProgramSession: Identifiable, Equatable, Codable {
    var id: String
    var title: String
    var exercises: [GeneratedProgramExercise]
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
    var splitID: String
    var splitName: String
    var trainingWeekdays: [Int]
    var sessions: [GeneratedProgramSession]
    var rationale: String
    var sourceIDs: [String]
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
        case .sessionTooLong(let id): "Session exceeds the available time: \(id)."
        }
    }
}
