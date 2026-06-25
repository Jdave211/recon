import Foundation
import SwiftData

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
    var activityLevelRaw: String
    var experienceRaw: String
    var equipmentRaw: String
    var preferredTrainingWeekdaysRaw: String
    var wantsCardio: Bool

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
        activityLevel: ActivityLevel,
        experience: TrainingExperience,
        equipment: Set<EquipmentAccess>,
        preferredTrainingWeekdays: Set<Int>,
        wantsCardio: Bool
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
        self.activityLevelRaw = activityLevel.rawValue
        self.experienceRaw = experience.rawValue
        self.equipmentRaw = equipment.map(\.rawValue).sorted().joined(separator: ",")
        self.preferredTrainingWeekdaysRaw = preferredTrainingWeekdays.map(String.init).sorted().joined(separator: ",")
        self.wantsCardio = wantsCardio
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
            targetWeightPounds: targetWeightPounds,
            planStartDate: planStartDate ?? createdAt,
            desiredTimelineWeeks: desiredTimelineWeeks,
            activityLevel: ActivityLevel(rawValue: activityLevelRaw) ?? .moderate,
            experience: TrainingExperience(rawValue: experienceRaw) ?? .beginner,
            equipment: Set(equipmentRaw.split(separator: ",").compactMap { EquipmentAccess(rawValue: String($0)) }),
            preferredTrainingWeekdays: Set(preferredTrainingWeekdaysRaw.split(separator: ",").compactMap { Int($0) }),
            wantsCardio: wantsCardio
        )
    }

    func apply(snapshot: ProfileSnapshot) {
        goalRaw = snapshot.goal.rawValue
        sexRaw = snapshot.sex.rawValue
        age = snapshot.age
        heightInches = snapshot.heightInches
        currentWeightPounds = snapshot.currentWeightPounds
        targetWeightPounds = snapshot.targetWeightPounds
        planStartDate = snapshot.planStartDate
        desiredTimelineWeeks = snapshot.desiredTimelineWeeks
        activityLevelRaw = snapshot.activityLevel.rawValue
        experienceRaw = snapshot.experience.rawValue
        equipmentRaw = snapshot.equipment.map(\.rawValue).sorted().joined(separator: ",")
        preferredTrainingWeekdaysRaw = snapshot.preferredTrainingWeekdays.map(String.init).sorted().joined(separator: ",")
        wantsCardio = snapshot.wantsCardio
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

    init(
        id: UUID = UUID(),
        date: Date = .now,
        name: String,
        source: FoodEntrySource,
        calories: Int,
        proteinGrams: Double,
        carbsGrams: Double,
        fatGrams: Double,
        notes: String = ""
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

    init(id: UUID = UUID(), date: Date = .now, weightPounds: Double) {
        self.id = id
        self.date = date
        self.weightPounds = weightPounds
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
