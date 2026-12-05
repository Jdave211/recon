import Foundation
import SwiftData

@Model
final class GoalCycle {
    var id: UUID
    var profileID: UUID
    var goalRaw: String
    var statusRaw: String
    var difficultyRaw: String?
    var startingWeightPounds: Double
    var targetWeightPounds: Double
    var planStartDate: Date
    var desiredTimelineWeeks: Int?
    var effectiveTimelineWeeks: Int?
    var completedAt: Date?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        profileID: UUID,
        goal: GoalType,
        status: GoalCycleStatus = .active,
        difficulty: GoalPaceDifficulty?,
        startingWeightPounds: Double,
        targetWeightPounds: Double,
        planStartDate: Date,
        desiredTimelineWeeks: Int?,
        effectiveTimelineWeeks: Int? = nil,
        completedAt: Date? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.profileID = profileID
        self.goalRaw = goal.rawValue
        self.statusRaw = status.rawValue
        self.difficultyRaw = difficulty?.rawValue
        self.startingWeightPounds = startingWeightPounds
        self.targetWeightPounds = targetWeightPounds
        self.planStartDate = planStartDate
        self.desiredTimelineWeeks = desiredTimelineWeeks
        self.effectiveTimelineWeeks = effectiveTimelineWeeks
        self.completedAt = completedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var goal: GoalType { GoalType(rawValue: goalRaw) ?? .cut }
    var status: GoalCycleStatus { GoalCycleStatus(rawValue: statusRaw) ?? .active }
}

enum GoalCycleStatus: String, Codable {
    case active
    case completed
    case abandoned
}

@Model
final class UserProfile {
    var id: UUID
    var createdAt: Date
    var goalRaw: String
    var sexRaw: String
    var age: Int
    var heightInches: Double
    var startingWeightPounds: Double
    var currentWeightPounds: Double
    var targetWeightPounds: Double?
    var planStartDate: Date?
    var desiredTimelineWeeks: Int?
    var paceDifficultyRaw: String?
    var trainingGoalIntentRaw: String? = nil
    var activityLevelRaw: String
    var experienceRaw: String
    var equipmentRaw: String
    var preferredTrainingWeekdaysRaw: String
    var wantsCardio: Bool
    var anatomyPrioritiesRaw: String = ""
    var gymSessionMinutes: Int = 60
    var preferredConditioningRaw: String = ConditioningActivity.walking.rawValue
    var preferredSportRaw: String = ""
    var openToConditioningSuggestions: Bool = true

    init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        goal: GoalType,
        sex: BiologicalSex,
        age: Int,
        heightInches: Double,
        startingWeightPounds: Double,
        currentWeightPounds: Double,
        targetWeightPounds: Double? = nil,
        planStartDate: Date = .now,
        desiredTimelineWeeks: Int? = nil,
        paceDifficulty: GoalPaceDifficulty? = nil,
        activityLevel: ActivityLevel,
        experience: TrainingExperience,
        equipment: Set<EquipmentAccess>,
        preferredTrainingWeekdays: Set<Int>,
        wantsCardio: Bool,
        anatomyPriorities: [MuscleRegion: AnatomyPriority] = [:],
        gymSessionMinutes: Int = 60,
        preferredConditioning: Set<ConditioningActivity> = [.walking],
        preferredSports: Set<PreferredSport> = [],
        openToConditioningSuggestions: Bool = true,
        trainingGoalIntent: LiftingGoalIntent? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.goalRaw = goal.rawValue
        self.sexRaw = sex.rawValue
        self.age = age
        self.heightInches = heightInches
        self.startingWeightPounds = startingWeightPounds
        self.currentWeightPounds = currentWeightPounds
        self.targetWeightPounds = targetWeightPounds
        self.planStartDate = planStartDate
        self.desiredTimelineWeeks = desiredTimelineWeeks
        self.paceDifficultyRaw = paceDifficulty?.rawValue
        self.activityLevelRaw = activityLevel.rawValue
        self.experienceRaw = experience.rawValue
        self.equipmentRaw = equipment.map(\.rawValue).sorted().joined(separator: ",")
        self.preferredTrainingWeekdaysRaw = preferredTrainingWeekdays.map(String.init).sorted().joined(separator: ",")
        self.wantsCardio = wantsCardio
        self.anatomyPrioritiesRaw = Self.encodeAnatomyPriorities(anatomyPriorities)
        self.gymSessionMinutes = gymSessionMinutes
        self.preferredConditioningRaw = preferredConditioning.map(\.rawValue).sorted().joined(separator: ",")
        self.preferredSportRaw = preferredSports.map(\.rawValue).sorted().joined(separator: ",")
        self.openToConditioningSuggestions = openToConditioningSuggestions
        self.trainingGoalIntentRaw = trainingGoalIntent?.rawValue
    }
}

extension UserProfile {
    var snapshot: ProfileSnapshot {
        ProfileSnapshot(
            goal: GoalType(rawValue: goalRaw) ?? .cut,
            sex: BiologicalSex(rawValue: sexRaw) ?? .male,
            age: age,
            heightInches: heightInches,
            currentWeightPounds: currentWeightPounds,
            startingWeightPounds: startingWeightPounds,
            targetWeightPounds: targetWeightPounds,
            planStartDate: planStartDate ?? createdAt,
            desiredTimelineWeeks: desiredTimelineWeeks,
            paceDifficulty: paceDifficultyRaw.flatMap(GoalPaceDifficulty.init(rawValue:)),
            activityLevel: ActivityLevel(rawValue: activityLevelRaw) ?? .moderate,
            experience: TrainingExperience(rawValue: experienceRaw) ?? .beginner,
            equipment: Set(equipmentRaw.split(separator: ",").compactMap { EquipmentAccess(rawValue: String($0)) }),
            preferredTrainingWeekdays: Set(preferredTrainingWeekdaysRaw.split(separator: ",").compactMap { Int($0) }),
            wantsCardio: wantsCardio,
            anatomyPriorities: Self.decodeAnatomyPriorities(anatomyPrioritiesRaw),
            gymSessionMinutes: min(max(gymSessionMinutes, 30), 90),
            preferredConditioning: Set(preferredConditioningRaw.split(separator: ",").compactMap { ConditioningActivity(rawValue: String($0)) }),
            preferredSports: Set(preferredSportRaw.split(separator: ",").compactMap { PreferredSport(rawValue: String($0)) }),
            openToConditioningSuggestions: openToConditioningSuggestions,
            trainingGoalIntent: trainingGoalIntentRaw.flatMap(LiftingGoalIntent.init(rawValue:))
        )
    }

    func apply(snapshot: ProfileSnapshot) {
        goalRaw = snapshot.goal.rawValue
        trainingGoalIntentRaw = snapshot.trainingGoalIntent?.rawValue
        sexRaw = snapshot.sex.rawValue
        age = snapshot.age
        heightInches = snapshot.heightInches
        currentWeightPounds = snapshot.currentWeightPounds
        targetWeightPounds = snapshot.targetWeightPounds
        planStartDate = snapshot.planStartDate
        desiredTimelineWeeks = snapshot.desiredTimelineWeeks
        paceDifficultyRaw = snapshot.paceDifficulty?.rawValue
        activityLevelRaw = snapshot.activityLevel.rawValue
        experienceRaw = snapshot.experience.rawValue
        equipmentRaw = snapshot.equipment.map(\.rawValue).sorted().joined(separator: ",")
        preferredTrainingWeekdaysRaw = snapshot.preferredTrainingWeekdays.map(String.init).sorted().joined(separator: ",")
        wantsCardio = snapshot.wantsCardio
        anatomyPrioritiesRaw = Self.encodeAnatomyPriorities(snapshot.anatomyPriorities)
        gymSessionMinutes = min(max(snapshot.gymSessionMinutes, 30), 90)
        preferredConditioningRaw = snapshot.preferredConditioning.map(\.rawValue).sorted().joined(separator: ",")
        preferredSportRaw = snapshot.preferredSports.map(\.rawValue).sorted().joined(separator: ",")
        openToConditioningSuggestions = snapshot.openToConditioningSuggestions
    }

    private static func encodeAnatomyPriorities(_ priorities: [MuscleRegion: AnatomyPriority]) -> String {
        priorities
            .filter { $0.value != .maintain }
            .map { "\($0.key.rawValue):\($0.value.rawValue)" }
            .sorted()
            .joined(separator: ",")
    }

    private static func decodeAnatomyPriorities(_ rawValue: String) -> [MuscleRegion: AnatomyPriority] {
        Dictionary(uniqueKeysWithValues: rawValue.split(separator: ",").compactMap { component in
            let pieces = component.split(separator: ":", maxSplits: 1).map(String.init)
            guard pieces.count == 2,
                  let region = MuscleRegion(rawValue: pieces[0]),
                  let priority = AnatomyPriority(rawValue: pieces[1]) else { return nil }
            return (region, priority)
        })
    }
}

@Model
final class FoodEntry {
    var id: UUID
    var date: Date
    var name: String
    var sourceRaw: String
    var calories: Int
    var proteinGrams: Double
    var carbsGrams: Double
    var fatGrams: Double
    var notes: String
    var servingDescription: String = ""
    var providerID: String?
    var providerName: String?
    var wasConfirmed: Bool = true

    init(
        id: UUID = UUID(),
        date: Date = .now,
        name: String,
        source: FoodEntrySource,
        calories: Int,
        proteinGrams: Double,
        carbsGrams: Double,
        fatGrams: Double,
        notes: String = "",
        servingDescription: String = "",
        providerID: String? = nil,
        providerName: String? = nil,
        wasConfirmed: Bool = true
    ) {
        self.id = id
        self.date = date
        self.name = name
        self.sourceRaw = source.rawValue
        self.calories = calories
        self.proteinGrams = proteinGrams
        self.carbsGrams = carbsGrams
        self.fatGrams = fatGrams
        self.notes = notes
        self.servingDescription = servingDescription
        self.providerID = providerID
        self.providerName = providerName
        self.wasConfirmed = wasConfirmed
    }
}

extension FoodEntry {
    var source: FoodEntrySource {
        FoodEntrySource(rawValue: sourceRaw) ?? .manual
    }
}

@Model
final class WorkoutCompletion {
    var id: UUID
    var date: Date
    var itemID: String
    var workoutTitle: String
    var itemTitle: String
    var statusRaw: String
    var completedAt: Date

    init(
        id: UUID = UUID(),
        date: Date = .now,
        itemID: String,
        workoutTitle: String,
        itemTitle: String,
        status: WorkoutCompletionStatus,
        completedAt: Date = .now
    ) {
        self.id = id
        self.date = date
        self.itemID = itemID
        self.workoutTitle = workoutTitle
        self.itemTitle = itemTitle
        self.statusRaw = status.rawValue
        self.completedAt = completedAt
    }
}

extension WorkoutCompletion {
    var status: WorkoutCompletionStatus {
        WorkoutCompletionStatus(rawValue: statusRaw) ?? .missed
    }
}

@Model
final class WeightLog {
    var id: UUID
    var date: Date
    var weightPounds: Double
    var sourceRaw: String = WeightDataSource.manual.rawValue
    var externalID: String?
    var sourceName: String?

    init(
        id: UUID = UUID(),
        date: Date = .now,
        weightPounds: Double,
        source: WeightDataSource = .manual,
        externalID: String? = nil,
        sourceName: String? = nil
    ) {
        self.id = id
        self.date = date
        self.weightPounds = weightPounds
        self.sourceRaw = source.rawValue
        self.externalID = externalID
        self.sourceName = sourceName
    }
}

extension WeightLog {
    var source: WeightDataSource {
        WeightDataSource(rawValue: sourceRaw) ?? .manual
    }
}

@Model
final class BodyProgressPhoto {
    var id: UUID
    var checkInID: UUID?
    var date: Date
    var weightPounds: Double
    var poseRaw: String
    @Attribute(.externalStorage) var imageData: Data

    init(
        id: UUID = UUID(),
        checkInID: UUID? = nil,
        date: Date = .now,
        weightPounds: Double,
        pose: BodyPhotoPose,
        imageData: Data
    ) {
        self.id = id
        self.checkInID = checkInID
        self.date = date
        self.weightPounds = weightPounds
        self.poseRaw = pose.rawValue
        self.imageData = imageData
    }
}

@Model
final class BodyProgressCheckIn {
    var id: UUID
    var weightLogID: UUID?
    var date: Date
    var weightPounds: Double
    var chestInches: Double?
    var waistInches: Double?
    var hipsInches: Double?
    var armInches: Double?
    var thighInches: Double?
    var notes: String

    init(
        id: UUID = UUID(),
        weightLogID: UUID? = nil,
        date: Date = .now,
        weightPounds: Double,
        chestInches: Double? = nil,
        waistInches: Double? = nil,
        hipsInches: Double? = nil,
        armInches: Double? = nil,
        thighInches: Double? = nil,
        notes: String = ""
    ) {
        self.id = id
        self.weightLogID = weightLogID
        self.date = date
        self.weightPounds = weightPounds
        self.chestInches = chestInches
        self.waistInches = waistInches
        self.hipsInches = hipsInches
        self.armInches = armInches
        self.thighInches = thighInches
        self.notes = notes
    }

    func measurement(for kind: BodyMeasurementKind) -> Double? {
        switch kind {
        case .chest: chestInches
        case .waist: waistInches
        case .hips: hipsInches
        case .arm: armInches
        case .thigh: thighInches
        }
    }
}

extension BodyProgressPhoto {
    var pose: BodyPhotoPose {
        BodyPhotoPose(rawValue: poseRaw) ?? .front
    }
}

@Model
final class DailyCheckIn {
    var id: UUID
    var date: Date
    var note: String
    var energyLevel: Int

    init(id: UUID = UUID(), date: Date = .now, note: String = "", energyLevel: Int = 3) {
        self.id = id
        self.date = date
        self.note = note
        self.energyLevel = energyLevel
    }
}

@Model
final class NutritionDayLog {
    var id: UUID
    var date: Date
    var statusRaw: String
    var finishedAt: Date?

    init(
        id: UUID = UUID(),
        date: Date = .now,
        status: NutritionDayStatus = .open,
        finishedAt: Date? = nil
    ) {
        self.id = id
        self.date = date
        self.statusRaw = status.rawValue
        self.finishedAt = finishedAt
    }
}

extension NutritionDayLog {
    var status: NutritionDayStatus {
        NutritionDayStatus(rawValue: statusRaw) ?? .open
    }

    func setFinished(_ isFinished: Bool, at date: Date = .now) {
        statusRaw = isFinished ? NutritionDayStatus.finished.rawValue : NutritionDayStatus.open.rawValue
        finishedAt = isFinished ? date : nil
    }
}

@Model
final class PlanRevision {
    var id: UUID
    var createdAt: Date
    var effectiveDate: Date
    var sourceRaw: String
    var goalRaw: String
    var trainingCalories: Int
    var trainingProteinGrams: Int
    var trainingCarbsGrams: Int
    var trainingFatGrams: Int
    var restCalories: Int
    var restProteinGrams: Int
    var restCarbsGrams: Int
    var restFatGrams: Int
    var targetWeeklyChangePounds: Double
    var dailyStepTarget: Int
    var weeklyCardioMinutes: Int
    var rationale: String

    init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        effectiveDate: Date,
        source: PlanRevisionSource,
        goal: GoalType,
        trainingMacros: MacroTarget,
        restMacros: MacroTarget,
        targetWeeklyChangePounds: Double,
        dailyStepTarget: Int,
        weeklyCardioMinutes: Int,
        rationale: String
    ) {
        self.id = id
        self.createdAt = createdAt
        self.effectiveDate = effectiveDate
        self.sourceRaw = source.rawValue
        self.goalRaw = goal.rawValue
        self.trainingCalories = trainingMacros.calories
        self.trainingProteinGrams = trainingMacros.proteinGrams
        self.trainingCarbsGrams = trainingMacros.carbsGrams
        self.trainingFatGrams = trainingMacros.fatGrams
        self.restCalories = restMacros.calories
        self.restProteinGrams = restMacros.proteinGrams
        self.restCarbsGrams = restMacros.carbsGrams
        self.restFatGrams = restMacros.fatGrams
        self.targetWeeklyChangePounds = targetWeeklyChangePounds
        self.dailyStepTarget = dailyStepTarget
        self.weeklyCardioMinutes = weeklyCardioMinutes
        self.rationale = rationale
    }
}

extension PlanRevision {
    var source: PlanRevisionSource {
        PlanRevisionSource(rawValue: sourceRaw) ?? .initial
    }

    func macros(isTrainingDay: Bool) -> MacroTarget {
        if isTrainingDay {
            return MacroTarget(
                calories: trainingCalories,
                proteinGrams: trainingProteinGrams,
                carbsGrams: trainingCarbsGrams,
                fatGrams: trainingFatGrams
            )
        }
        return MacroTarget(
            calories: restCalories,
            proteinGrams: restProteinGrams,
            carbsGrams: restCarbsGrams,
            fatGrams: restFatGrams
        )
    }
}

@Model
final class WeeklyProgressReview {
    var id: UUID
    var periodStart: Date
    var periodEnd: Date
    var createdAt: Date
    var observedWeeklyChangePounds: Double?
    var targetWeeklyChangePounds: Double
    var loggingCoverage: Double
    var calorieAdherence: Double
    var proteinAdherence: Double
    var trainingAdherence: Double
    var activityAdherence: Double?
    var confidenceRaw: String
    var recommendationRaw: String
    var decisionRaw: String
    var proposedCalorieDelta: Int
    var proposedStepDelta: Int
    var title: String
    var detail: String
    var decidedAt: Date?
    var appliedRevisionID: UUID?

    init(
        id: UUID = UUID(),
        periodStart: Date,
        periodEnd: Date,
        createdAt: Date = .now,
        observedWeeklyChangePounds: Double?,
        targetWeeklyChangePounds: Double,
        loggingCoverage: Double,
        calorieAdherence: Double,
        proteinAdherence: Double,
        trainingAdherence: Double,
        activityAdherence: Double?,
        confidence: ProgressConfidence,
        recommendation: ReviewRecommendationKind,
        decision: ReviewDecision = .pending,
        proposedCalorieDelta: Int = 0,
        proposedStepDelta: Int = 0,
        title: String,
        detail: String
    ) {
        self.id = id
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.createdAt = createdAt
        self.observedWeeklyChangePounds = observedWeeklyChangePounds
        self.targetWeeklyChangePounds = targetWeeklyChangePounds
        self.loggingCoverage = loggingCoverage
        self.calorieAdherence = calorieAdherence
        self.proteinAdherence = proteinAdherence
        self.trainingAdherence = trainingAdherence
        self.activityAdherence = activityAdherence
        self.confidenceRaw = confidence.rawValue
        self.recommendationRaw = recommendation.rawValue
        self.decisionRaw = decision.rawValue
        self.proposedCalorieDelta = proposedCalorieDelta
        self.proposedStepDelta = proposedStepDelta
        self.title = title
        self.detail = detail
    }
}

extension WeeklyProgressReview {
    var confidence: ProgressConfidence {
        ProgressConfidence(rawValue: confidenceRaw) ?? .low
    }

    var recommendation: ReviewRecommendationKind {
        ReviewRecommendationKind(rawValue: recommendationRaw) ?? .hold
    }

    var decision: ReviewDecision {
        ReviewDecision(rawValue: decisionRaw) ?? .pending
    }

    func decide(_ decision: ReviewDecision, at date: Date = .now, revisionID: UUID? = nil) {
        decisionRaw = decision.rawValue
        decidedAt = date
        appliedRevisionID = revisionID
    }
}

@Model
final class WorkoutSessionLog {
    var id: UUID
    var date: Date
    var prescriptionID: String
    var title: String
    var startedAt: Date
    var completedAt: Date?

    init(
        id: UUID = UUID(),
        date: Date,
        prescriptionID: String,
        title: String,
        startedAt: Date = .now,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.date = date
        self.prescriptionID = prescriptionID
        self.title = title
        self.startedAt = startedAt
        self.completedAt = completedAt
    }
}

@Model
final class ExercisePerformanceLog {
    /// Lowest estimated reserve across this exercise's working sets; nil is unknown.
    var reportedRepsInReserve: Int? = nil
    var id: UUID
    var sessionID: UUID
    var itemID: String
    var title: String
    var itemOrder: Int
    var prescribedSets: Int
    var minimumReps: Int
    var maximumReps: Int
    var loadBasisRaw: String
    var progressionIncrementPounds: Double
    var statusRaw: String

    init(
        id: UUID = UUID(),
        sessionID: UUID,
        item: WorkoutItem,
        itemOrder: Int,
        status: WorkoutCompletionStatus = .done
    ) {
        self.id = id
        self.sessionID = sessionID
        self.itemID = item.id
        self.title = item.title
        self.itemOrder = itemOrder
        self.prescribedSets = item.prescribedSets ?? 0
        self.minimumReps = item.minimumReps ?? 0
        self.maximumReps = item.maximumReps ?? 0
        self.loadBasisRaw = item.loadBasis.rawValue
        self.progressionIncrementPounds = item.progressionIncrementPounds
        self.statusRaw = status.rawValue
    }

    init(
        id: UUID,
        sessionID: UUID,
        itemID: String,
        title: String,
        itemOrder: Int,
        prescribedSets: Int,
        minimumReps: Int,
        maximumReps: Int,
        loadBasisRaw: String,
        progressionIncrementPounds: Double,
        statusRaw: String,
        reportedRepsInReserve: Int? = nil
    ) {
        self.id = id
        self.sessionID = sessionID
        self.itemID = itemID
        self.title = title
        self.itemOrder = itemOrder
        self.prescribedSets = prescribedSets
        self.minimumReps = minimumReps
        self.maximumReps = maximumReps
        self.loadBasisRaw = loadBasisRaw
        self.progressionIncrementPounds = progressionIncrementPounds
        self.statusRaw = statusRaw
        self.reportedRepsInReserve = reportedRepsInReserve
    }
}

extension ExercisePerformanceLog {
    var loadBasis: WorkoutLoadBasis {
        WorkoutLoadBasis(rawValue: loadBasisRaw) ?? .none
    }

    var status: WorkoutCompletionStatus {
        WorkoutCompletionStatus(rawValue: statusRaw) ?? .missed
    }
}

@Model
final class WorkoutSetLog {
    var id: UUID
    var exerciseLogID: UUID
    var setIndex: Int
    var reps: Int
    var loadPounds: Double

    init(
        id: UUID = UUID(),
        exerciseLogID: UUID,
        setIndex: Int,
        reps: Int,
        loadPounds: Double
    ) {
        self.id = id
        self.exerciseLogID = exerciseLogID
        self.setIndex = setIndex
        self.reps = reps
        self.loadPounds = loadPounds
    }
}

@Model
final class WorkoutExerciseSwap {
    @Attribute(.unique) var key: String
    var profileID: UUID
    var prescriptionID: String
    var date: Date
    var originalExerciseID: String
    var replacementData: Data

    init(profileID: UUID, prescription: WorkoutPrescription, originalExerciseID: String, replacement: WorkoutItem) throws {
        self.key = "\(profileID.uuidString)|\(prescription.id)|\(Int(Calendar.current.startOfDay(for: prescription.date).timeIntervalSince1970))|\(originalExerciseID)"
        self.profileID = profileID
        self.prescriptionID = prescription.id
        self.date = Calendar.current.startOfDay(for: prescription.date)
        self.originalExerciseID = originalExerciseID
        self.replacementData = try JSONEncoder().encode(replacement)
    }

    var replacement: WorkoutItem? { try? JSONDecoder().decode(WorkoutItem.self, from: replacementData) }
}

@Model
final class ExerciseSubstitutionPreference {
    var id: UUID
    @Attribute(.unique) var originalExerciseID: String
    var replacementExerciseID: String
    var updatedAt: Date
    var useCount: Int

    init(
        id: UUID = UUID(),
        originalExerciseID: String,
        replacementExerciseID: String,
        updatedAt: Date = .now,
        useCount: Int = 1
    ) {
        self.id = id
        self.originalExerciseID = originalExerciseID
        self.replacementExerciseID = replacementExerciseID
        self.updatedAt = updatedAt
        self.useCount = useCount
    }
}

@Model
final class TrainingPlanAdjustment {
    var id: UUID
    @Attribute(.unique) var signature: String
    var createdAt: Date
    var effectiveDate: Date
    var appliedAt: Date?
    var kindRaw: String
    var decisionRaw: String
    var title: String
    var evidence: String
    var proposedChange: String
    var currentSessionMinutes: Int?
    var proposedSessionMinutes: Int?
    var fromWeekday: Int?
    var toWeekday: Int?

    init(
        id: UUID = UUID(),
        signature: String,
        createdAt: Date = .now,
        effectiveDate: Date,
        kind: TrainingAdjustmentKind,
        decision: TrainingAdjustmentDecision,
        title: String,
        evidence: String,
        proposedChange: String,
        currentSessionMinutes: Int? = nil,
        proposedSessionMinutes: Int? = nil,
        fromWeekday: Int? = nil,
        toWeekday: Int? = nil
    ) {
        self.id = id
        self.signature = signature
        self.createdAt = createdAt
        self.effectiveDate = effectiveDate
        self.appliedAt = nil
        self.kindRaw = kind.rawValue
        self.decisionRaw = decision.rawValue
        self.title = title
        self.evidence = evidence
        self.proposedChange = proposedChange
        self.currentSessionMinutes = currentSessionMinutes
        self.proposedSessionMinutes = proposedSessionMinutes
        self.fromWeekday = fromWeekday
        self.toWeekday = toWeekday
    }
}

extension TrainingPlanAdjustment {
    var kind: TrainingAdjustmentKind {
        TrainingAdjustmentKind(rawValue: kindRaw) ?? .shortenSessions
    }

    var decision: TrainingAdjustmentDecision {
        TrainingAdjustmentDecision(rawValue: decisionRaw) ?? .dismissed
    }

    func decide(_ decision: TrainingAdjustmentDecision, appliedAt: Date? = nil) {
        decisionRaw = decision.rawValue
        self.appliedAt = appliedAt
    }
}

@Model
final class DailyActivitySummary {
    var id: UUID
    var date: Date
    var steps: Int
    var activeEnergyCalories: Double
    var cardioMinutes: Double
    var walkingRunningDistanceMiles: Double = 0
    var flightsClimbed: Double = 0
    var exerciseMinutes: Double = 0
    var basalEnergyCalories: Double = 0
    var standHours: Double = 0
    var sourceRaw: String
    var hasStepData: Bool = true
    var hasActiveEnergyData: Bool = true
    var hasCardioData: Bool = true
    var hasDistanceData: Bool = false
    var hasFlightsData: Bool = false
    var hasExerciseMinutesData: Bool = false
    var hasBasalEnergyData: Bool = false
    var hasStandData: Bool = false

    init(
        id: UUID = UUID(),
        date: Date,
        steps: Int,
        activeEnergyCalories: Double,
        cardioMinutes: Double,
        source: ActivityDataSource,
        hasStepData: Bool = true,
        hasActiveEnergyData: Bool = true,
        hasCardioData: Bool = true,
        walkingRunningDistanceMiles: Double = 0,
        flightsClimbed: Double = 0,
        exerciseMinutes: Double = 0,
        basalEnergyCalories: Double = 0,
        standHours: Double = 0,
        hasDistanceData: Bool = false,
        hasFlightsData: Bool = false,
        hasExerciseMinutesData: Bool = false,
        hasBasalEnergyData: Bool = false,
        hasStandData: Bool = false
    ) {
        self.id = id
        self.date = date
        self.steps = steps
        self.activeEnergyCalories = activeEnergyCalories
        self.cardioMinutes = cardioMinutes
        self.walkingRunningDistanceMiles = walkingRunningDistanceMiles
        self.flightsClimbed = flightsClimbed
        self.exerciseMinutes = exerciseMinutes
        self.basalEnergyCalories = basalEnergyCalories
        self.standHours = standHours
        self.sourceRaw = source.rawValue
        self.hasStepData = hasStepData
        self.hasActiveEnergyData = hasActiveEnergyData
        self.hasCardioData = hasCardioData
        self.hasDistanceData = hasDistanceData
        self.hasFlightsData = hasFlightsData
        self.hasExerciseMinutesData = hasExerciseMinutesData
        self.hasBasalEnergyData = hasBasalEnergyData
        self.hasStandData = hasStandData
    }
}

extension DailyActivitySummary {
    var source: ActivityDataSource {
        ActivityDataSource(rawValue: sourceRaw) ?? .reconFallback
    }
}

@Model
final class HealthBodyMeasurement {
    var id: UUID
    var externalID: String
    var date: Date
    var metricRaw: String
    var value: Double
    var sourceName: String

    init(
        id: UUID = UUID(),
        externalID: String,
        date: Date,
        metric: HealthBodyMetric,
        value: Double,
        sourceName: String
    ) {
        self.id = id
        self.externalID = externalID
        self.date = date
        self.metricRaw = metric.rawValue
        self.value = value
        self.sourceName = sourceName
    }

    var metric: HealthBodyMetric {
        HealthBodyMetric(rawValue: metricRaw) ?? .bodyFatPercentage
    }
}

@Model
final class HealthWorkoutRecord {
    var id: UUID
    var externalID: String
    var activityTypeRaw: UInt
    var title: String
    var startDate: Date
    var endDate: Date
    var durationMinutes: Double
    var activeEnergyCalories: Double?
    var distanceMiles: Double?
    var averageHeartRate: Double?
    var minimumHeartRate: Double?
    var maximumHeartRate: Double?
    var sourceName: String

    init(
        id: UUID = UUID(),
        externalID: String,
        activityTypeRaw: UInt,
        title: String,
        startDate: Date,
        endDate: Date,
        durationMinutes: Double,
        activeEnergyCalories: Double?,
        distanceMiles: Double?,
        averageHeartRate: Double?,
        minimumHeartRate: Double?,
        maximumHeartRate: Double?,
        sourceName: String
    ) {
        self.id = id
        self.externalID = externalID
        self.activityTypeRaw = activityTypeRaw
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.durationMinutes = durationMinutes
        self.activeEnergyCalories = activeEnergyCalories
        self.distanceMiles = distanceMiles
        self.averageHeartRate = averageHeartRate
        self.minimumHeartRate = minimumHeartRate
        self.maximumHeartRate = maximumHeartRate
        self.sourceName = sourceName
    }
}

@Model
final class HealthRecoverySummary {
    var id: UUID
    var date: Date
    var sleepHours: Double?
    var restingHeartRate: Double?
    var heartRateVariabilityMilliseconds: Double?
    var respiratoryRate: Double?
    var vo2Max: Double?
    var walkingHeartRate: Double?
    var oneMinuteHeartRateRecovery: Double?

    init(
        id: UUID = UUID(),
        date: Date,
        sleepHours: Double? = nil,
        restingHeartRate: Double? = nil,
        heartRateVariabilityMilliseconds: Double? = nil,
        respiratoryRate: Double? = nil,
        vo2Max: Double? = nil,
        walkingHeartRate: Double? = nil,
        oneMinuteHeartRateRecovery: Double? = nil
    ) {
        self.id = id
        self.date = date
        self.sleepHours = sleepHours
        self.restingHeartRate = restingHeartRate
        self.heartRateVariabilityMilliseconds = heartRateVariabilityMilliseconds
        self.respiratoryRate = respiratoryRate
        self.vo2Max = vo2Max
        self.walkingHeartRate = walkingHeartRate
        self.oneMinuteHeartRateRecovery = oneMinuteHeartRateRecovery
    }
}

@Model
final class HealthNutritionSummary {
    var id: UUID
    var date: Date
    var calories: Double?
    var proteinGrams: Double?
    var carbohydrateGrams: Double?
    var fatGrams: Double?
    var fiberGrams: Double?
    var waterLiters: Double?

    init(
        id: UUID = UUID(),
        date: Date,
        calories: Double? = nil,
        proteinGrams: Double? = nil,
        carbohydrateGrams: Double? = nil,
        fatGrams: Double? = nil,
        fiberGrams: Double? = nil,
        waterLiters: Double? = nil
    ) {
        self.id = id
        self.date = date
        self.calories = calories
        self.proteinGrams = proteinGrams
        self.carbohydrateGrams = carbohydrateGrams
        self.fatGrams = fatGrams
        self.fiberGrams = fiberGrams
        self.waterLiters = waterLiters
    }
}

@Model
final class AppleHealthConnection {
    var id: UUID
    var isEnabled: Bool
    var connectedAt: Date?
    var lastSyncAttemptAt: Date?
    var lastSuccessfulSyncAt: Date?
    var lastDataDate: Date?
    var availableMetricsRaw: String
    var failedMetricsRaw: String

    init(
        id: UUID = UUID(),
        isEnabled: Bool = false,
        connectedAt: Date? = nil,
        lastSyncAttemptAt: Date? = nil,
        lastSuccessfulSyncAt: Date? = nil,
        lastDataDate: Date? = nil,
        availableMetrics: Set<HealthMetric> = [],
        failedMetrics: Set<HealthMetric> = []
    ) {
        self.id = id
        self.isEnabled = isEnabled
        self.connectedAt = connectedAt
        self.lastSyncAttemptAt = lastSyncAttemptAt
        self.lastSuccessfulSyncAt = lastSuccessfulSyncAt
        self.lastDataDate = lastDataDate
        self.availableMetricsRaw = Self.encode(availableMetrics)
        self.failedMetricsRaw = Self.encode(failedMetrics)
    }

    var availableMetrics: Set<HealthMetric> {
        get { Self.decode(availableMetricsRaw) }
        set { availableMetricsRaw = Self.encode(newValue) }
    }

    var failedMetrics: Set<HealthMetric> {
        get { Self.decode(failedMetricsRaw) }
        set { failedMetricsRaw = Self.encode(newValue) }
    }

    private static func encode(_ metrics: Set<HealthMetric>) -> String {
        metrics.map(\.rawValue).sorted().joined(separator: ",")
    }

    private static func decode(_ rawValue: String) -> Set<HealthMetric> {
        Set(rawValue.split(separator: ",").compactMap { HealthMetric(rawValue: String($0)) })
    }
}

@Model
final class ProgressScoreRecord {
    var id: UUID
    @Attribute(.unique) var dayKey: String
    var date: Date
    var createdAt: Date
    var updatedAt: Date
    var policyVersion: Int
    var planRevisionID: UUID?
    var evidenceStartDate: Date
    var evidenceEndDate: Date
    var physicalOutcomeProgress: Double
    var executionProgress: Double
    var performanceProgress: Double
    var rawCombinedProgress: Double
    var combinedProgress: Double
    var isProvisional: Bool
    var confidenceRaw: String

    init(
        id: UUID = UUID(),
        dayKey: String,
        date: Date,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        policyVersion: Int,
        planRevisionID: UUID?,
        evidenceStartDate: Date,
        evidenceEndDate: Date,
        snapshot: ProgressSnapshot
    ) {
        self.id = id
        self.dayKey = dayKey
        self.date = date
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.policyVersion = policyVersion
        self.planRevisionID = planRevisionID
        self.evidenceStartDate = evidenceStartDate
        self.evidenceEndDate = evidenceEndDate
        self.physicalOutcomeProgress = snapshot.physicalOutcomeProgress
        self.executionProgress = snapshot.executionProgress
        self.performanceProgress = snapshot.performanceProgress
        self.rawCombinedProgress = snapshot.rawCombinedProgress
        self.combinedProgress = snapshot.combinedProgress
        self.isProvisional = snapshot.scoreIsProvisional
        self.confidenceRaw = snapshot.scoreConfidence.rawValue
    }

    init(
        id: UUID,
        dayKey: String,
        date: Date,
        createdAt: Date,
        updatedAt: Date,
        policyVersion: Int,
        planRevisionID: UUID?,
        evidenceStartDate: Date,
        evidenceEndDate: Date,
        physicalOutcomeProgress: Double,
        executionProgress: Double,
        performanceProgress: Double,
        rawCombinedProgress: Double,
        combinedProgress: Double,
        isProvisional: Bool,
        confidenceRaw: String
    ) {
        self.id = id
        self.dayKey = dayKey
        self.date = date
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.policyVersion = policyVersion
        self.planRevisionID = planRevisionID
        self.evidenceStartDate = evidenceStartDate
        self.evidenceEndDate = evidenceEndDate
        self.physicalOutcomeProgress = physicalOutcomeProgress
        self.executionProgress = executionProgress
        self.performanceProgress = performanceProgress
        self.rawCombinedProgress = rawCombinedProgress
        self.combinedProgress = combinedProgress
        self.isProvisional = isProvisional
        self.confidenceRaw = confidenceRaw
    }

    func update(
        snapshot: ProgressSnapshot,
        planRevisionID: UUID?,
        evidenceStartDate: Date,
        evidenceEndDate: Date,
        at date: Date = .now
    ) {
        updatedAt = date
        policyVersion = snapshot.scoringPolicyVersion
        self.planRevisionID = planRevisionID
        self.evidenceStartDate = evidenceStartDate
        self.evidenceEndDate = evidenceEndDate
        physicalOutcomeProgress = snapshot.physicalOutcomeProgress
        executionProgress = snapshot.executionProgress
        performanceProgress = snapshot.performanceProgress
        rawCombinedProgress = snapshot.rawCombinedProgress
        combinedProgress = snapshot.combinedProgress
        isProvisional = snapshot.scoreIsProvisional
        confidenceRaw = snapshot.scoreConfidence.rawValue
    }

    func matches(
        snapshot: ProgressSnapshot,
        planRevisionID: UUID?,
        evidenceStartDate: Date,
        evidenceEndDate: Date
    ) -> Bool {
        policyVersion == snapshot.scoringPolicyVersion
            && self.planRevisionID == planRevisionID
            && self.evidenceStartDate == evidenceStartDate
            && self.evidenceEndDate == evidenceEndDate
            && abs(physicalOutcomeProgress - snapshot.physicalOutcomeProgress) < 0.000_001
            && abs(executionProgress - snapshot.executionProgress) < 0.000_001
            && abs(performanceProgress - snapshot.performanceProgress) < 0.000_001
            && abs(rawCombinedProgress - snapshot.rawCombinedProgress) < 0.000_001
            && abs(combinedProgress - snapshot.combinedProgress) < 0.000_001
            && isProvisional == snapshot.scoreIsProvisional
            && confidenceRaw == snapshot.scoreConfidence.rawValue
    }

    var confidence: ProgressConfidence {
        ProgressConfidence(rawValue: confidenceRaw) ?? .low
    }
}

@Model
final class ProgressAchievement {
    var id: UUID
    var key: String
    var awardedAt: Date
    var points: Int

    init(id: UUID = UUID(), key: String, awardedAt: Date = .now, points: Int) {
        self.id = id
        self.key = key
        self.awardedAt = awardedAt
        self.points = points
    }
}

@Model
final class BodyScanRecord {
    var id: UUID
    var providerID: String?
    var createdAt: Date
    var completedAt: Date?
    var nextEligibleScanDate: Date?
    var providerRaw: String
    var statusRaw: String
    var heightInches: Double
    var weightPounds: Double
    var topologySignature: String?
    var failureMessage: String?
    var sourcePhotosWereUploaded: Bool
    @Attribute(.externalStorage) var currentGeometryData: Data?

    init(
        id: UUID = UUID(),
        providerID: String? = nil,
        createdAt: Date = .now,
        completedAt: Date? = nil,
        nextEligibleScanDate: Date? = nil,
        provider: AnatomyScanProvider,
        status: AnatomyScanStatus,
        heightInches: Double,
        weightPounds: Double,
        topologySignature: String? = nil,
        failureMessage: String? = nil,
        sourcePhotosWereUploaded: Bool,
        currentGeometryData: Data? = nil
    ) {
        self.id = id
        self.providerID = providerID
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.nextEligibleScanDate = nextEligibleScanDate
        self.providerRaw = provider.rawValue
        self.statusRaw = status.rawValue
        self.heightInches = heightInches
        self.weightPounds = weightPounds
        self.topologySignature = topologySignature
        self.failureMessage = failureMessage
        self.sourcePhotosWereUploaded = sourcePhotosWereUploaded
        self.currentGeometryData = currentGeometryData
    }

    var provider: AnatomyScanProvider {
        AnatomyScanProvider(rawValue: providerRaw) ?? .deterministicMock
    }

    var status: AnatomyScanStatus {
        get { AnatomyScanStatus(rawValue: statusRaw) ?? .failed }
        set { statusRaw = newValue.rawValue }
    }
}

@Model
final class BodyScanMeasurement {
    var id: UUID
    var scanID: UUID
    var name: String
    var value: Double
    var unit: String

    init(id: UUID = UUID(), scanID: UUID, name: String, value: Double, unit: String) {
        self.id = id
        self.scanID = scanID
        self.name = name
        self.value = value
        self.unit = unit
    }
}

@Model
final class AnatomyGoal {
    var id: UUID
    var scanID: UUID?
    var createdAt: Date
    var appliedAt: Date?
    var goalRaw: String
    var targetWeightPounds: Double
    var desiredTimelineWeeks: Int?
    var leanerTorso: Double
    var upperBodyDevelopment: Double
    var lowerBodyDevelopment: Double
    var shoulderDevelopment: Double = 0
    var chestDevelopment: Double = 0
    var backDevelopment: Double = 0
    var armDevelopment: Double = 0
    var gluteDevelopment: Double = 0
    var thighDevelopment: Double = 0
    var calfDevelopment: Double = 0
    var disclaimerAcceptedAt: Date
    var providerGoalID: String?
    var goalTopologySignature: String?
    var planRevisionID: UUID?
    var isActive: Bool
    @Attribute(.externalStorage) var goalGeometryData: Data?

    init(
        id: UUID = UUID(),
        scanID: UUID? = nil,
        createdAt: Date = .now,
        appliedAt: Date? = nil,
        goal: GoalType,
        targetWeightPounds: Double,
        desiredTimelineWeeks: Int? = nil,
        morphSettings: AnatomyMorphSettings = .neutral,
        disclaimerAcceptedAt: Date = .now,
        providerGoalID: String? = nil,
        goalTopologySignature: String? = nil,
        planRevisionID: UUID? = nil,
        isActive: Bool = true,
        goalGeometryData: Data? = nil
    ) {
        self.id = id
        self.scanID = scanID
        self.createdAt = createdAt
        self.appliedAt = appliedAt
        self.goalRaw = goal.rawValue
        self.targetWeightPounds = targetWeightPounds
        self.desiredTimelineWeeks = desiredTimelineWeeks
        self.leanerTorso = morphSettings.leanerTorso
        self.upperBodyDevelopment = morphSettings.upperBodyDevelopment
        self.lowerBodyDevelopment = morphSettings.lowerBodyDevelopment
        self.shoulderDevelopment = morphSettings.shoulderDevelopment
        self.chestDevelopment = morphSettings.chestDevelopment
        self.backDevelopment = morphSettings.backDevelopment
        self.armDevelopment = morphSettings.armDevelopment
        self.gluteDevelopment = morphSettings.gluteDevelopment
        self.thighDevelopment = morphSettings.thighDevelopment
        self.calfDevelopment = morphSettings.calfDevelopment
        self.disclaimerAcceptedAt = disclaimerAcceptedAt
        self.providerGoalID = providerGoalID
        self.goalTopologySignature = goalTopologySignature
        self.planRevisionID = planRevisionID
        self.isActive = isActive
        self.goalGeometryData = goalGeometryData
    }

    var goal: GoalType {
        GoalType(rawValue: goalRaw) ?? .cut
    }

    var morphSettings: AnatomyMorphSettings {
        AnatomyMorphSettings(
            leanerTorso: leanerTorso,
            upperBodyDevelopment: upperBodyDevelopment,
            lowerBodyDevelopment: lowerBodyDevelopment,
            shoulderDevelopment: shoulderDevelopment,
            chestDevelopment: chestDevelopment,
            backDevelopment: backDevelopment,
            armDevelopment: armDevelopment,
            gluteDevelopment: gluteDevelopment,
            thighDevelopment: thighDevelopment,
            calfDevelopment: calfDevelopment
        )
    }
}

@Model
final class AnatomyRegionPriority {
    var id: UUID
    var goalID: UUID
    var regionRaw: String
    var priorityRaw: String

    init(
        id: UUID = UUID(),
        goalID: UUID,
        region: MuscleRegion,
        priority: AnatomyPriority
    ) {
        self.id = id
        self.goalID = goalID
        self.regionRaw = region.rawValue
        self.priorityRaw = priority.rawValue
    }

    var region: MuscleRegion {
        MuscleRegion(rawValue: regionRaw) ?? .core
    }

    var priority: AnatomyPriority {
        AnatomyPriority(rawValue: priorityRaw) ?? .maintain
    }
}

@Model
final class WorkoutProgramRecord {
    var id: UUID
    var profileID: UUID
    var createdAt: Date
    var effectiveDate: Date
    var policyVersion: Int
    var catalogVersion: String
    var modelName: String
    var providerRequestID: String?
    var requestHash: String
    var isActive: Bool
    @Attribute(.externalStorage) var payload: Data
    @Transient private var decodedPayload = WorkoutProgramPayloadCache()

    init(program: GeneratedWorkoutProgram, isActive: Bool = true) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.id = program.id
        self.profileID = program.profileID
        self.createdAt = program.createdAt
        self.effectiveDate = program.effectiveDate
        self.policyVersion = program.policyVersion
        self.catalogVersion = program.catalogVersion
        self.modelName = program.model
        self.providerRequestID = program.providerRequestID
        self.requestHash = program.requestHash
        self.isActive = isActive
        self.payload = try encoder.encode(program)
    }

    var program: GeneratedWorkoutProgram? {
        decodedPayload.program(for: payload)
    }

    static func program(on date: Date, profileID: UUID, records: [WorkoutProgramRecord]) -> GeneratedWorkoutProgram? {
        let day = Calendar.current.startOfDay(for: date)
        let owned = records.filter { $0.profileID == profileID }
        guard let active = owned.first(where: \.isActive) else { return nil }
        if day >= Calendar.current.startOfDay(for: active.effectiveDate) { return active.program }
        return owned.filter { Calendar.current.startOfDay(for: $0.effectiveDate) <= day }
            .max { lhs, rhs in
                if lhs.effectiveDate == rhs.effectiveDate { return lhs.createdAt < rhs.createdAt }
                return lhs.effectiveDate < rhs.effectiveDate
            }?.program ?? active.program
    }

    func moveWorkout(from source: Date, to target: Date, profile: ProfileSnapshot,
                     sessions: [WorkoutSessionLog], completions: [WorkoutCompletion], now: Date = .now) throws {
        guard let program,
              Self.canMoveWorkout(from: source, to: target, in: program, profile: profile,
                                  sessions: sessions, completions: completions, now: now),
              let original = WorkoutPlanner.programDate(for: source, in: program) else {
            throw ProgramEditError.unavailableDate
        }
        try editSchedule { block in
            var moves = block.movedWorkoutDays ?? [:]
            let originalKey = PlanCalendarDay.string(original)
            let targetKey = PlanCalendarDay.string(target)
            moves[originalKey] = originalKey == targetKey ? nil : targetKey
            block.movedWorkoutDays = moves
        }
    }

    static func canMoveWorkout(from source: Date, to target: Date, in program: GeneratedWorkoutProgram,
                               profile: ProfileSnapshot, sessions: [WorkoutSessionLog],
                               completions: [WorkoutCompletion], now: Date = .now) -> Bool {
        let calendar = Calendar.current
        let sourceDay = calendar.startOfDay(for: source)
        let targetDay = calendar.startOfDay(for: target)
        let today = calendar.startOfDay(for: now)
        let hasRecordedWork = sessions.contains {
            calendar.isDate($0.date, inSameDayAs: sourceDay) || calendar.isDate($0.date, inSameDayAs: targetDay)
        } || completions.contains {
            $0.status == .done && (calendar.isDate($0.date, inSameDayAs: sourceDay) || calendar.isDate($0.date, inSameDayAs: targetDay))
        }
        let moves = program.blocks.first?.movedWorkoutDays ?? [:]
        let targetKey = PlanCalendarDay.string(targetDay)
        let returnsToOriginal = moves[targetKey] == PlanCalendarDay.string(sourceDay)
        return !program.blocks.isEmpty && targetDay >= today && sourceDay != targetDay && !hasRecordedWork
            && targetDay >= calendar.startOfDay(for: program.effectiveDate) && targetDay < program.endDateExclusive
            && WorkoutPlanner.scheduledProgramSession(for: sourceDay, program: program, profile: profile) != nil
            && (moves[targetKey] == nil || returnsToOriginal)
            && !WorkoutPlanner.hasPlannedSession(on: targetDay, profile: profile, program: program)
    }

    func updateSchedule(_ weekdays: Set<Int>, baseline: Set<Int>, effectiveDate: Date) throws {
        guard let program, !program.hasFixedDates, !program.blocks.isEmpty else { throw ProgramEditError.unavailableDate }
        try editSchedule { block in
            let key = PlanCalendarDay.string(effectiveDate)
            var changes = block.scheduleChanges ?? [
                ProgramScheduleChange(effectiveDay: PlanCalendarDay.string(program.effectiveDate), weekdays: baseline.sorted())
            ]
            changes.removeAll { $0.effectiveDay == key }
            changes.append(ProgramScheduleChange(effectiveDay: key, weekdays: weekdays.sorted()))
            block.scheduleChanges = changes.sorted { $0.effectiveDay < $1.effectiveDay }
        }
    }

    func updateSessionBudget(_ minutes: Int, effectiveDate: Date) throws {
        try editSchedule { block in
            let key = PlanCalendarDay.string(effectiveDate)
            var budgets = block.sessionBudgets ?? []
            budgets.removeAll { $0.effectiveDay == key }
            budgets.append(ProgramSessionBudget(effectiveDay: key, minutes: minutes))
            block.sessionBudgets = budgets.sorted { $0.effectiveDay < $1.effectiveDay }
        }
    }

    private func editSchedule(_ edit: (inout GeneratedProgramBlock) -> Void) throws {
        guard var updated = program, !updated.blocks.isEmpty else { throw ProgramEditError.unavailableDate }
        edit(&updated.blocks[0])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        payload = try encoder.encode(updated)
    }

    enum ProgramEditError: LocalizedError {
        case unavailableDate

        var errorDescription: String? { "That workout or date is unavailable. Refresh the plan and try another day." }
    }

    func updateTrainingWeekdays(_ weekdays: Set<Int>) throws {
        guard var updatedProgram = program else { return }
        let mondayFirstOrder = [2, 3, 4, 5, 6, 7, 1]
        updatedProgram.trainingWeekdays = mondayFirstOrder.filter(weekdays.contains)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        payload = try encoder.encode(updatedProgram)
    }
}

/// One version per live record, not a global cache keyed only by a program ID.
/// A sync merge or schedule edit can replace the payload without changing that ID.
/// The reference is transient; filling it does not publish a SwiftUI model change.
final class WorkoutProgramPayloadCache {
    private let lock = NSLock()
    private var data: Data?
    private var value: GeneratedWorkoutProgram?

    func program(for payload: Data) -> GeneratedWorkoutProgram? {
        lock.lock()
        defer { lock.unlock() }
        if data == payload { return value }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        value = try? decoder.decode(GeneratedWorkoutProgram.self, from: payload)
        data = payload
        return value
    }
}
