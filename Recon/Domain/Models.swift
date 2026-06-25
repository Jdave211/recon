import Foundation

enum GoalType: String, CaseIterable, Identifiable, Codable {
    case cut
    case bulk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cut: "Cut"
        case .bulk: "Bulk"
        }
    }
}

enum BiologicalSex: String, CaseIterable, Identifiable, Codable {
    case male
    case female

    var id: String { rawValue }
}

enum ActivityLevel: String, CaseIterable, Identifiable, Codable {
    case sedentary
    case light
    case moderate
    case active
    case veryActive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sedentary: "Sedentary"
        case .light: "Light"
        case .moderate: "Moderate"
        case .active: "Active"
        case .veryActive: "Very active"
        }
    }

    var multiplier: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        case .veryActive: 1.9
        }
    }
}

enum TrainingExperience: String, CaseIterable, Identifiable, Codable {
    case beginner
    case intermediate
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .beginner: "Beginner"
        case .intermediate: "Intermediate"
        case .advanced: "Advanced"
        }
    }
}

enum EquipmentAccess: String, CaseIterable, Identifiable, Codable {
    case fullGym
    case dumbbells
    case bodyweight
    case cardio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullGym: "Full gym"
        case .dumbbells: "Dumbbells"
        case .bodyweight: "Bodyweight"
        case .cardio: "Cardio access"
        }
    }
}

enum FoodEntrySource: String, CaseIterable, Codable {
    case manual
    case photo
    case barcode
    case text

    var label: String {
        switch self {
        case .manual: "Manual"
        case .photo: "Photo"
        case .barcode: "Barcode"
        case .text: "Text"
        }
    }
}

enum WorkoutCompletionStatus: String, Codable {
    case done
    case missed
}

struct ProfileSnapshot: Equatable {
    var goal: GoalType
    var sex: BiologicalSex
    var age: Int
    var heightInches: Double
    var currentWeightPounds: Double
    var targetWeightPounds: Double? = nil
    var planStartDate: Date = .now
    var desiredTimelineWeeks: Int? = nil
    var activityLevel: ActivityLevel
    var experience: TrainingExperience
    var equipment: Set<EquipmentAccess>
    var preferredTrainingWeekdays: Set<Int>
    var wantsCardio: Bool

    static let preview = ProfileSnapshot(
        goal: .cut,
        sex: .male,
        age: 28,
        heightInches: 70,
        currentWeightPounds: 185,
        targetWeightPounds: 170,
        planStartDate: .now,
        desiredTimelineWeeks: nil,
        activityLevel: .moderate,
        experience: .intermediate,
        equipment: [.fullGym, .cardio],
        preferredTrainingWeekdays: [2, 3, 5, 7],
        wantsCardio: true
    )
}

struct MacroTarget: Equatable {
    var calories: Int
    var proteinGrams: Int
    var carbsGrams: Int
    var fatGrams: Int
}

struct NutritionTarget: Equatable {
    var maintenanceCalories: Int
    var macros: MacroTarget
}

enum PlanSafetyStatus: String, Equatable {
    case recommended
    case intensified
    case maxSafe
    case unsafe

    var title: String {
        switch self {
        case .recommended: "Recommended"
        case .intensified: "Intensified"
        case .maxSafe: "Max safe"
        case .unsafe: "Unsafe"
        }
    }
}

struct GoalPlanPhase: Identifiable, Equatable {
    var id: String
    var weekStart: Int
    var weekEnd: Int
    var title: String
    var calorieAdjustment: Int
    var trainingFocus: String
    var cardioFocus: String
}

struct GoalTimelinePlan: Equatable {
    var goal: GoalType
    var currentWeightPounds: Double
    var targetWeightPounds: Double
    var totalWeightChangePounds: Double
    var recommendedWeeks: Int
    var requestedWeeks: Int?
    var effectiveWeeks: Int
    var weeklyWeightChangePounds: Double
    var weeklyWeightChangePercent: Double
    var safetyStatus: PlanSafetyStatus
    var currentWeek: Int
    var estimatedCompletionDate: Date
    var phases: [GoalPlanPhase]
    var summary: String
    var safetyNote: String
}

struct CutBulkPlan: Equatable {
    var goal: GoalType
    var bmrCalories: Int
    var maintenanceCalories: Int
    var targetMacros: MacroTarget
    var trainingDayMacros: MacroTarget
    var restDayMacros: MacroTarget
    var weeklyAverageMacros: MacroTarget
    var calorieDelta: Int
    var weeklyWeightChangePounds: Double
    var weeklyWeightChangePercent: Double
    var timeline: GoalTimelinePlan
    var proteinRange: ClosedRange<Int>
    var fatRange: ClosedRange<Int>
    var adjustmentWindowDays: Int
    var summary: String
    var nutritionGuidance: [String]
    var trainingGuidance: [String]
}

struct FoodEstimate: Equatable {
    var name: String
    var calories: Int
    var proteinGrams: Double
    var carbsGrams: Double
    var fatGrams: Double
    var source: FoodEntrySource
    var confidenceNote: String
}

struct Exercise: Identifiable, Equatable, Codable {
    var id: String
    var name: String
    var category: String
    var equipment: EquipmentAccess
    var primaryMuscles: [String]
    var instructions: String
    var mediaName: String?
    var attribution: String
}

struct CatalogExercise: Identifiable, Equatable, Codable {
    var id: String
    var name: String
    var category: String
    var equipment: String
    var difficulty: String?
    var force: String?
    var mechanic: String?
    var primaryMuscles: [String]
    var secondaryMuscles: [String]
    var instructions: String
    var imageURLs: [String]
    var localImageNames: [String]
    var source: String
    var license: String
    var attribution: String
}

struct WorkoutItem: Identifiable, Equatable {
    var id: String
    var title: String
    var detail: String
    var category: String
    var estimatedMinutes: Int
}

struct WorkoutPrescription: Identifiable, Equatable {
    var id: String
    var date: Date
    var title: String
    var focus: String
    var items: [WorkoutItem]
}

struct PlanRecommendation: Equatable {
    enum Severity: String {
        case steady
        case adjust
        case review
    }

    var severity: Severity
    var title: String
    var detail: String
    var calorieDelta: Int
}

struct DailyMacroTotals: Equatable {
    var calories: Int
    var proteinGrams: Double
    var carbsGrams: Double
    var fatGrams: Double

    static let zero = DailyMacroTotals(calories: 0, proteinGrams: 0, carbsGrams: 0, fatGrams: 0)
}
