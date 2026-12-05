import CryptoKit
import Foundation

protocol NormalizedSyncRow: Codable {
    static var table: String { get }
    static var isImmutable: Bool { get }
    var id: UUID { get set }
    var userID: UUID { get set }
    var createdAt: Date { get set }
    var updatedAt: Date { get set }
    var serverUpdatedAt: Date? { get set }
    var deletedAt: Date? { get set }
    var schemaVersion: Int { get set }
}

extension NormalizedSyncRow {
    static var isImmutable: Bool { false }
}

struct ProfileRow: NormalizedSyncRow {
    static let table = "profiles"
    var id: UUID; var userID: UUID
    var biologicalSex: String; var ageYears: Int; var heightInches: Double
    var trainingExperience: String; var baselineActivityLevel: String; var preferredSessionMinutes: Int
    var wantsCardio: Bool; var allowsConditioningSuggestions: Bool
    var trainingGoalIntent: String? = nil
    var unitSystem: String; var timeZone: String
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct GoalCycleRow: NormalizedSyncRow {
    static let table = "goal_cycles"
    var id: UUID; var userID: UUID; var profileID: UUID
    var goalType: String; var status: String; var difficulty: String?
    var startingWeightPounds: Double; var targetWeightPounds: Double
    var planStartDate: String; var desiredTimelineWeeks: Int?; var effectiveTimelineWeeks: Int?; var completedAt: Date?
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct TrainingDayRow: NormalizedSyncRow {
    static let table = "profile_training_days"
    var id: UUID; var userID: UUID; var profileID: UUID; var weekday: Int
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct EquipmentRow: NormalizedSyncRow {
    static let table = "profile_equipment"
    var id: UUID; var userID: UUID; var profileID: UUID; var equipment: String
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct ActivityPreferenceRow: NormalizedSyncRow {
    static let table = "profile_activity_preferences"
    var id: UUID; var userID: UUID; var profileID: UUID; var preferenceKind: String; var preferenceValue: String
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct MusclePriorityRow: NormalizedSyncRow {
    static let table = "goal_muscle_priorities"
    var id: UUID; var userID: UUID; var goalCycleID: UUID; var muscleRegion: String; var priority: String
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct PlanRevisionRow: NormalizedSyncRow {
    static let table = "plan_revisions"; static let isImmutable = true
    var id: UUID; var userID: UUID; var goalCycleID: UUID; var source: String; var effectiveDate: String; var goalType: String
    var trainingCalories: Int; var trainingProteinGrams: Int; var trainingCarbsGrams: Int; var trainingFatGrams: Int
    var restCalories: Int; var restProteinGrams: Int; var restCarbsGrams: Int; var restFatGrams: Int
    var targetWeeklyChangePounds: Double; var dailyStepTarget: Int; var weeklyCardioMinutes: Int; var rationale: String; var policyVersion: Int
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct NutritionDayRow: NormalizedSyncRow {
    static let table = "nutrition_days"
    var id: UUID; var userID: UUID; var goalCycleID: UUID?; var localDay: String; var timeZone: String
    var status: String; var finishedAt: Date?
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct FoodEntrySyncRow: NormalizedSyncRow {
    static let table = "food_entries"
    var id: UUID; var userID: UUID; var nutritionDayID: UUID?; var loggedAt: Date; var localDay: String; var timeZone: String
    var name: String; var source: String; var calories: Int; var proteinGrams: Double; var carbsGrams: Double; var fatGrams: Double
    var servingAmount: Double?; var servingUnit: String?; var servingDescription: String; var notes: String
    var providerID: String?; var providerName: String?; var wasConfirmed: Bool
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct WeightLogRow: NormalizedSyncRow {
    static let table = "weight_logs"
    var id: UUID; var userID: UUID; var goalCycleID: UUID?; var measuredAt: Date; var localDay: String; var timeZone: String
    var weightPounds: Double; var sourceName: String?
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct BodyCheckinRow: NormalizedSyncRow {
    static let table = "body_checkins"
    var id: UUID; var userID: UUID; var goalCycleID: UUID?; var weightLogID: UUID?
    var checkedInAt: Date; var localDay: String; var timeZone: String; var weightPounds: Double?; var notes: String
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct BodyMeasurementRow: NormalizedSyncRow {
    static let table = "body_measurements"
    var id: UUID; var userID: UUID; var bodyCheckinID: UUID; var measurementKind: String; var valueInches: Double
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct DailyCheckinRow: NormalizedSyncRow {
    static let table = "daily_checkins"
    var id: UUID; var userID: UUID; var goalCycleID: UUID?; var localDay: String; var timeZone: String; var energyLevel: Int; var note: String
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct WorkoutCompletionRow: NormalizedSyncRow {
    static let table = "workout_item_completions"
    var id: UUID; var userID: UUID; var goalCycleID: UUID; var workoutSessionID: UUID?
    var localDay: String; var timeZone: String; var itemKey: String; var workoutTitle: String; var itemTitle: String; var status: String; var completedAt: Date
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct WorkoutSessionRow: NormalizedSyncRow {
    static let table = "workout_sessions"
    var id: UUID; var userID: UUID; var goalCycleID: UUID; var scheduleItemID: UUID?; var programSessionID: UUID?
    var localDay: String; var timeZone: String; var title: String; var loggingMode: String; var startedAt: Date; var completedAt: Date?
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct WorkoutExerciseRow: NormalizedSyncRow {
    static let table = "workout_exercise_logs"
    var id: UUID; var userID: UUID; var workoutSessionID: UUID; var programExerciseID: UUID?; var catalogExerciseID: String?
    var itemKey: String; var title: String; var exerciseOrder: Int; var prescribedSets: Int; var minimumReps: Int; var maximumReps: Int
    var loadBasis: String; var progressionIncrementPounds: Double; var status: String
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
    var reportedRepsInReserve: Int? = nil
}

struct WorkoutSetRow: NormalizedSyncRow {
    static let table = "workout_set_logs"
    var id: UUID; var userID: UUID; var exerciseLogID: UUID; var setIndex: Int; var reps: Int; var loadPounds: Double
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct SubstitutionPreferenceRow: NormalizedSyncRow {
    static let table = "exercise_substitution_preferences"
    var id: UUID; var userID: UUID; var originalExerciseID: String; var replacementExerciseID: String; var useCount: Int
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct ManualActivityRow: NormalizedSyncRow {
    static let table = "manual_activity_logs"
    var id: UUID; var userID: UUID; var goalCycleID: UUID?; var localDay: String; var timeZone: String
    var activityType: String; var steps: Int?; var minutes: Double?; var distanceMiles: Double?
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct WeeklyReviewRow: NormalizedSyncRow {
    static let table = "weekly_reviews"
    var id: UUID; var userID: UUID; var goalCycleID: UUID; var periodStart: String; var periodEnd: String
    var observedWeeklyChangePounds: Double?; var targetWeeklyChangePounds: Double
    var loggingCoverage: Double; var calorieAdherence: Double; var proteinAdherence: Double; var trainingAdherence: Double; var activityAdherence: Double?
    var confidence: String; var recommendation: String; var decision: String; var proposedCalorieDelta: Int; var proposedStepDelta: Int
    var title: String; var detail: String; var decidedAt: Date?; var appliedRevisionID: UUID?
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct PlanAdjustmentRow: NormalizedSyncRow {
    static let table = "plan_adjustments"
    var id: UUID; var userID: UUID; var goalCycleID: UUID; var signature: String; var effectiveDate: String; var appliedAt: Date?
    var adjustmentKind: String; var decision: String; var title: String; var evidence: String; var proposedChange: String
    var currentSessionMinutes: Int?; var proposedSessionMinutes: Int?; var fromWeekday: Int?; var toWeekday: Int?
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct ProgressScoreRow: NormalizedSyncRow {
    static let table = "progress_scores"
    var id: UUID; var userID: UUID; var goalCycleID: UUID; var planRevisionID: UUID?; var sourceDeviceID: UUID?
    var localDay: String; var timeZone: String; var policyVersion: Int; var evidenceStartDate: String; var evidenceEndDate: String
    var physicalOutcomeProgress: Double; var executionProgress: Double; var performanceProgress: Double
    var rawCombinedProgress: Double; var combinedProgress: Double; var isProvisional: Bool; var confidence: String; var hasDeviceOnlyEvidence: Bool
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct AchievementRow: NormalizedSyncRow {
    static let table = "achievements"; static let isImmutable = true
    var id: UUID; var userID: UUID; var goalCycleID: UUID?; var achievementKey: String; var awardedAt: Date; var points: Int
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct WorkoutProgramRow: NormalizedSyncRow {
    static let table = "workout_programs"; static let isImmutable = true
    var id: UUID; var userID: UUID; var goalCycleID: UUID; var profileID: UUID; var effectiveDate: String
    var policyVersion: Int; var catalogVersion: String; var modelName: String; var providerRequestID: String?; var requestHash: String
    var programKey: String; var durationWeeks: Int; var blockPayload: String
    var splitID: String; var splitName: String; var rationale: String; var sourceIDs: [String]; var trainingWeekdays: [Int]; var isActive: Bool
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct ProgramSessionRow: NormalizedSyncRow {
    static let table = "workout_program_sessions"; static let isImmutable = true
    var id: UUID; var userID: UUID; var programID: UUID; var localKey: String; var title: String; var sessionOrder: Int
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct ProgramExerciseRow: NormalizedSyncRow {
    static let table = "workout_program_exercises"; static let isImmutable = true
    var id: UUID; var userID: UUID; var programSessionID: UUID; var slotID: String; var catalogExerciseID: String
    var title: String; var category: String; var detail: String; var exerciseOrder: Int; var estimatedMinutes: Int
    var prescribedSets: Int; var minimumReps: Int; var maximumReps: Int; var targetRepsInReserve: Int?; var exerciseRole: String; var loadBasis: String
    var progressionIncrementPounds: Double; var selectionReason: String
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct ProgramSubstitutionRow: NormalizedSyncRow {
    static let table = "workout_program_substitutions"; static let isImmutable = true
    var id: UUID; var userID: UUID; var programExerciseID: UUID; var catalogExerciseID: String; var substitutionOrder: Int
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct ScheduleItemRow: NormalizedSyncRow {
    static let table = "schedule_items"
    var id: UUID; var userID: UUID; var goalCycleID: UUID
    var programSessionID: UUID?; var planRevisionID: UUID?
    var localDay: String; var timeZone: String; var itemType: String; var title: String
    var targetValue: Double?; var targetUnit: String?
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct AppDeviceRow: NormalizedSyncRow {
    static let table = "app_devices"
    var id: UUID; var userID: UUID; var installationID: UUID; var platform: String; var appVersion: String
    var syncCursors: [String: String]; var lastSeenAt: Date
    var createdAt: Date; var updatedAt: Date; var serverUpdatedAt: Date?; var deletedAt: Date?; var schemaVersion: Int
}

struct SyncDeletePatch: Encodable {
    var updatedAt: Date
    var deletedAt: Date
}

enum DatabaseDay {
    static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func string(_ date: Date) -> String { formatter.string(from: date) }
    static func date(_ value: String) -> Date { formatter.date(from: value) ?? .distantPast }
}

enum StableSyncID {
    static func make(_ components: String...) -> UUID {
        let digest = Insecure.MD5.hash(data: Data(components.joined(separator: ":").utf8))
        let bytes = Array(digest)
        return UUID(uuid: (bytes[0],bytes[1],bytes[2],bytes[3],bytes[4],bytes[5],bytes[6],bytes[7],bytes[8],bytes[9],bytes[10],bytes[11],bytes[12],bytes[13],bytes[14],bytes[15]))
    }
}
