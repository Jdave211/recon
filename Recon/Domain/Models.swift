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

enum LiftingGoalIntent: String, CaseIterable, Identifiable, Codable {
    case cut
    case bulk
    case buildMuscle
    case liftHeavier
    case returnToGym
    case generalStrength

    var id: String { rawValue }

    static let onboardingChoices: [Self] = [
        .cut,
        .bulk,
        .buildMuscle,
        .liftHeavier
    ]

    var title: String {
        switch self {
        case .cut: "Cut"
        case .bulk: "Bulk"
        case .buildMuscle: "Build muscle"
        case .liftHeavier: "Lift heavier"
        case .returnToGym: "Get back in the gym"
        case .generalStrength: "General strength"
        }
    }

    var detail: String? {
        switch self {
        case .cut: "Lose fat while protecting strength"
        case .bulk: "Gain weight at a controlled pace"
        case .buildMuscle, .liftHeavier, .returnToGym, .generalStrength: nil
        }
    }

    var emoji: String {
        switch self {
        case .cut: "✂️"
        case .bulk: "📈"
        case .buildMuscle: "💪"
        case .liftHeavier: "⚡️"
        case .returnToGym: "🔁"
        case .generalStrength: "🫀"
        }
    }

    var nutritionGoal: GoalType {
        switch self {
        case .cut: .cut
        case .bulk, .buildMuscle, .liftHeavier, .returnToGym, .generalStrength: .bulk
        }
    }

    var usesExplicitWeightTarget: Bool {
        self == .cut || self == .bulk
    }

}

enum GoalPaceDifficulty: String, CaseIterable, Identifiable, Codable {
    case easy
    case medium
    case hard
    case elite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .easy: "Light"
        case .medium: "Balanced"
        case .hard: "High"
        case .elite: "Maximum"
        }
    }

    var trainingDemand: TrainingDemandProfile {
        switch self {
        case .easy:
            TrainingDemandProfile(
                recommendedStrengthDays: 2,
                maximumStrengthDays: 3,
                sessionMinutes: 45,
                weeklySetsPerMuscle: 6,
                perExerciseSetAdjustment: -1
            )
        case .medium:
            TrainingDemandProfile(
                recommendedStrengthDays: 3,
                maximumStrengthDays: 4,
                sessionMinutes: 45,
                weeklySetsPerMuscle: 8,
                perExerciseSetAdjustment: 0
            )
        case .hard:
            TrainingDemandProfile(
                recommendedStrengthDays: 3,
                maximumStrengthDays: 4,
                sessionMinutes: 60,
                weeklySetsPerMuscle: 10,
                perExerciseSetAdjustment: 0
            )
        case .elite:
            TrainingDemandProfile(
                recommendedStrengthDays: 4,
                maximumStrengthDays: 5,
                sessionMinutes: 60,
                weeklySetsPerMuscle: 12,
                perExerciseSetAdjustment: 0
            )
        }
    }
}

struct TrainingDemandProfile: Equatable, Sendable {
    var recommendedStrengthDays: Int
    var maximumStrengthDays: Int
    var sessionMinutes: Int
    var weeklySetsPerMuscle: Int
    var perExerciseSetAdjustment: Int
}

enum BiologicalSex: String, CaseIterable, Identifiable, Codable {
    case male
    case female
    case nonBinary
    case preferNotToSay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .female: "Female"
        case .male: "Male"
        case .nonBinary: "Non-Binary"
        case .preferNotToSay: "Prefer not to say"
        }
    }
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
        case .bodyweight: "Bodyweight setup"
        case .cardio: "Cardio access"
        }
    }
}

enum ConditioningActivity: String, CaseIterable, Identifiable, Codable {
    case walking
    case running
    case cycling
    case swimming
    case sport

    var id: String { rawValue }

    static let optionalExtraCases: [ConditioningActivity] = [
        .running,
        .cycling,
        .swimming,
        .sport
    ]

    var title: String {
        switch self {
        case .walking: "Walking"
        case .running: "Running"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .sport: "Sport"
        }
    }

    var systemImage: String {
        switch self {
        case .walking: "figure.walk"
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .sport: "sportscourt.fill"
        }
    }

    var recoveryCost: Int {
        switch self {
        case .walking: 0
        case .cycling, .swimming: 1
        case .running, .sport: 2
        }
    }
}

enum PreferredSport: String, CaseIterable, Identifiable, Codable {
    case basketball
    case football
    case soccer
    case tennis
    case pickleball
    case volleyball
    case hockey
    case combatSports
    case rugby
    case baseball
    case golf
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .basketball: "Basketball"
        case .football: "Football"
        case .soccer: "Soccer"
        case .tennis: "Tennis"
        case .pickleball: "Pickleball"
        case .volleyball: "Volleyball"
        case .hockey: "Hockey"
        case .combatSports: "Combat"
        case .rugby: "Rugby"
        case .baseball: "Baseball"
        case .golf: "Golf"
        case .other: "Other"
        }
    }

    var systemImage: String {
        switch self {
        case .basketball: "basketball.fill"
        case .football: "football.fill"
        case .soccer: "soccerball"
        case .tennis: "tennis.racket"
        case .pickleball: "figure.pickleball"
        case .volleyball: "volleyball.fill"
        case .hockey: "hockey.puck.fill"
        case .combatSports: "figure.boxing"
        case .rugby: "figure.rugby"
        case .baseball: "baseball.fill"
        case .golf: "figure.golf"
        case .other: "sportscourt.fill"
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

enum WorkoutLoadBasis: String, Codable {
    case total
    case perHand
    case bodyweight
    case none
}

enum WorkoutWeightUnit: String {
    case pounds = "us"
    case kilograms = "metric"

    var symbol: String { self == .pounds ? "lb" : "kg" }
    func displayed(_ pounds: Double) -> Double { self == .pounds ? pounds : pounds / 2.2046226218 }
    func pounds(from value: Double) -> Double { self == .pounds ? value : value * 2.2046226218 }
    func label(_ pounds: Double, basis: WorkoutLoadBasis) -> String {
        if basis == .bodyweight { return "Bodyweight" }
        let number = displayed(pounds).formatted(.number.precision(.fractionLength(0...1)))
        return "\(number) \(symbol)\(basis == .perHand ? " / hand" : " total")"
    }
}

enum ProgressState: String, Equatable {
    case collectingData
    case onPace
    case ahead
    case behind
    case needsReview
    case goalReached

    var title: String {
        switch self {
        case .collectingData: "Collecting data"
        case .onPace: "On pace"
        case .ahead: "Ahead"
        case .behind: "Behind"
        case .needsReview: "Needs review"
        case .goalReached: "Goal reached"
        }
    }
}

enum ProgressConfidence: String, Equatable {
    case low
    case medium
    case high

    var title: String { rawValue.capitalized }
}

enum ReviewRecommendationKind: String, Codable {
    case hold
    case improveLogging
    case improveTraining
    case improveActivity
    case increaseSteps
    case increaseCalories
    case decreaseCalories
}

enum ReviewDecision: String, Codable {
    case pending
    case applied
    case dismissed
}

enum PlanRevisionSource: String, Codable {
    case initial
    case weeklyReview
    case manual
    case anatomyGoal
}

enum NutritionDayStatus: String, Codable {
    case open
    case finished
}

enum ActivityDataSource: String, Codable {
    case appleHealth
    case reconFallback
}

enum WeightDataSource: String, Codable {
    case manual
    case appleHealth
}

enum HealthBodyMetric: String, Codable, CaseIterable {
    case bodyFatPercentage
    case leanBodyMass
    case waistCircumference

    var title: String {
        switch self {
        case .bodyFatPercentage: "Body fat"
        case .leanBodyMass: "Lean mass"
        case .waistCircumference: "Waist"
        }
    }

    var unit: String {
        switch self {
        case .bodyFatPercentage: "%"
        case .leanBodyMass: "lb"
        case .waistCircumference: "in"
        }
    }
}

enum BodyPhotoPose: String, CaseIterable, Identifiable, Codable {
    case front
    case side
    case back

    var id: String { rawValue }

    var title: String { rawValue.capitalized }
}

enum BodyMeasurementKind: String, CaseIterable, Identifiable, Codable {
    case chest
    case waist
    case hips
    case arm
    case thigh

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum MuscleRegion: String, CaseIterable, Identifiable, Codable {
    case chest
    case shoulders
    case arms
    case back
    case core
    case glutes
    case quads
    case hamstrings
    case calves

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chest: "Chest"
        case .shoulders: "Shoulders"
        case .arms: "Arms"
        case .back: "Back"
        case .core: "Core"
        case .glutes: "Glutes"
        case .quads: "Quads"
        case .hamstrings: "Hamstrings"
        case .calves: "Calves"
        }
    }
}

enum AnatomyPriority: String, CaseIterable, Identifiable, Codable {
    case maintain
    case prioritize
    case highPriority

    var id: String { rawValue }

    var title: String {
        switch self {
        case .maintain: "Maintain"
        case .prioritize: "Prioritize"
        case .highPriority: "High priority"
        }
    }

    var extraWeeklySets: Int {
        switch self {
        case .maintain: 0
        case .prioritize: 1
        case .highPriority: 2
        }
    }
}

enum AnatomyScanStatus: String, Codable {
    case processing
    case ready
    case failed
    case deleted
}

enum AnatomyScanProvider: String, Codable {
    case bodygram
    case onDeviceVision
    case openAI
    case profileEstimate
    case deterministicMock
}

enum AnatomyViewAngle: String, CaseIterable, Identifiable {
    case front
    case side
    case back

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct AnatomyMorphSettings: Equatable, Codable {
    var leanerTorso: Double = 0
    var upperBodyDevelopment: Double = 0
    var lowerBodyDevelopment: Double = 0
    var shoulderDevelopment: Double = 0
    var chestDevelopment: Double = 0
    var backDevelopment: Double = 0
    var armDevelopment: Double = 0
    var gluteDevelopment: Double = 0
    var thighDevelopment: Double = 0
    var calfDevelopment: Double = 0

    init(
        leanerTorso: Double = 0,
        upperBodyDevelopment: Double = 0,
        lowerBodyDevelopment: Double = 0,
        shoulderDevelopment: Double = 0,
        chestDevelopment: Double = 0,
        backDevelopment: Double = 0,
        armDevelopment: Double = 0,
        gluteDevelopment: Double = 0,
        thighDevelopment: Double = 0,
        calfDevelopment: Double = 0
    ) {
        self.leanerTorso = leanerTorso
        self.upperBodyDevelopment = upperBodyDevelopment
        self.lowerBodyDevelopment = lowerBodyDevelopment
        self.shoulderDevelopment = shoulderDevelopment
        self.chestDevelopment = chestDevelopment
        self.backDevelopment = backDevelopment
        self.armDevelopment = armDevelopment
        self.gluteDevelopment = gluteDevelopment
        self.thighDevelopment = thighDevelopment
        self.calfDevelopment = calfDevelopment
    }

    private enum CodingKeys: String, CodingKey {
        case leanerTorso, upperBodyDevelopment, lowerBodyDevelopment
        case shoulderDevelopment, chestDevelopment, backDevelopment, armDevelopment
        case gluteDevelopment, thighDevelopment, calfDevelopment
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        leanerTorso = try values.decodeIfPresent(Double.self, forKey: .leanerTorso) ?? 0
        upperBodyDevelopment = try values.decodeIfPresent(Double.self, forKey: .upperBodyDevelopment) ?? 0
        lowerBodyDevelopment = try values.decodeIfPresent(Double.self, forKey: .lowerBodyDevelopment) ?? 0
        shoulderDevelopment = try values.decodeIfPresent(Double.self, forKey: .shoulderDevelopment) ?? 0
        chestDevelopment = try values.decodeIfPresent(Double.self, forKey: .chestDevelopment) ?? 0
        backDevelopment = try values.decodeIfPresent(Double.self, forKey: .backDevelopment) ?? 0
        armDevelopment = try values.decodeIfPresent(Double.self, forKey: .armDevelopment) ?? 0
        gluteDevelopment = try values.decodeIfPresent(Double.self, forKey: .gluteDevelopment) ?? 0
        thighDevelopment = try values.decodeIfPresent(Double.self, forKey: .thighDevelopment) ?? 0
        calfDevelopment = try values.decodeIfPresent(Double.self, forKey: .calfDevelopment) ?? 0
    }

    static let neutral = AnatomyMorphSettings()
}

struct BodyMeasurementChange: Identifiable, Equatable {
    var kind: BodyMeasurementKind
    var changeInches: Double

    var id: BodyMeasurementKind { kind }
}

struct BodyProgressAnalysis: Equatable {
    var checkInCount: Int
    var latestCheckInDate: Date?
    var nextRecommendedCheckInDate: Date?
    var isCheckInDue: Bool
    var weightChangePounds: Double?
    var latestPoseCount: Int
    var measurementChanges: [BodyMeasurementChange]
    var muscleCoverage: [MuscleRegion: Double]
}

struct WeightTrendPoint: Identifiable, Equatable {
    var date: Date
    var rawWeightPounds: Double
    var rollingMedianPounds: Double?

    var id: Date { date }
}

struct AdherenceSummary: Equatable {
    var loggingCoverage: Double?
    var calorieAdherence: Double?
    var proteinAdherence: Double?
    var trainingAdherence: Double?
    var activityAdherence: Double?

    static let empty = AdherenceSummary()
}

struct ExecutionDomainWeights: Equatable {
    var nutrition: Double
    var training: Double
    var activity: Double
    var weighIns: Double
}

struct ProgressScoringPolicy: Equatable {
    static let current = ProgressScoringPolicy()

    var policyVersion = 2
    var outcomeWeight = 0.45
    var executionWeight = 0.45
    var performanceWeight = 0.10
    var maximumLeadOverOutcome = 0.20
    var provisionalMaximum = 0.10
    var preCompletionMaximum = 0.99

    func executionWeights(for goal: GoalType) -> ExecutionDomainWeights {
        switch goal {
        case .cut:
            ExecutionDomainWeights(nutrition: 0.45, training: 0.30, activity: 0.15, weighIns: 0.10)
        case .bulk:
            ExecutionDomainWeights(nutrition: 0.40, training: 0.40, activity: 0.10, weighIns: 0.10)
        }
    }
}

/// Versioned product rules shared by nutrition, training, progress, and review engines.
struct PlanningPolicy: Equatable, Sendable {
    static let current = PlanningPolicy()

    let version = 10
    let adjustmentWindowDays = 14
    let weeklyReviewIntervalDays = 7
    let maximumRequestedTimelineWeeks = 104
    let maximumTargetPlanningWeeks = 52
    let minimumStrengthDays = 2
    let maximumBeginnerStrengthDays = 3
    let maximumIntermediateStrengthDays = 4
    let maximumAdvancedStrengthDays = 5
    let maximumStepIncreaseFromBaseline = 2_000
    let maximumWeeklyCalorieAdjustment = 100
    let cutTrainingDayCalorieSwing = 100
    let bulkTrainingDayCalorieSwing = 150
    let femaleCalorieFloor = 1_300
    let maleCalorieFloor = 1_600
    let maximumDeficitFraction = 0.25
    let maximumBulkSurplusCalories = 400

    func maximumStrengthDays(for experience: TrainingExperience) -> Int {
        switch experience {
        case .beginner: maximumBeginnerStrengthDays
        case .intermediate: maximumIntermediateStrengthDays
        case .advanced: maximumAdvancedStrengthDays
        }
    }

    func calorieFloor(for sex: BiologicalSex) -> Int {
        switch sex {
        case .female:
            femaleCalorieFloor
        case .male:
            maleCalorieFloor
        case .nonBinary, .preferNotToSay:
            min(femaleCalorieFloor, maleCalorieFloor)
        }
    }
}

enum ReconFeatureFlags {
    static var anatomyStudioEnabled: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-reconEnableAnatomy")
#else
        false
#endif
    }
}

struct ExecutionScoreBreakdown: Equatable {
    var nutrition: Double = 0
    var training: Double = 0
    var activity: Double = 0
    var weighIns: Double = 0
    var calorieAccuracy: Double = 0
    var proteinAccuracy: Double = 0
    var loggingCoverage: Double = 0
    var strengthAttendance: Double = 0
    var setLoggingCoverage: Double = 0
    var stepCompletion: Double = 0
    var conditioningCompletion: Double = 0
    var hasCalorieSafetyViolation = false

    static let empty = ExecutionScoreBreakdown()
}

struct ProgressSnapshot: Equatable {
    var state: ProgressState
    var confidence: ProgressConfidence
    var goalProgress: Double
    var trendWeightPounds: Double?
    var expectedWeightPounds: Double
    var observedWeeklyChangePounds: Double?
    var targetWeeklyChangePounds: Double
    var projectedCompletionDate: Date?
    var uniqueRecentWeighInDays: Int
    var weighInsNeededForBaseline: Int
    var hasReliableTrend: Bool
    var isGoalComplete: Bool
    var nextAction: String
    var trendPoints: [WeightTrendPoint]
    var adherence: AdherenceSummary
    var physicalOutcomeProgress: Double = 0
    var executionProgress: Double = 0
    var performanceProgress: Double = 0
    var combinedProgress: Double = 0
    var rawCombinedProgress: Double = 0
    var scheduleProgress: Double = 0
    var scoreIsProvisional: Bool = true
    var performanceIsProvisional: Bool = true
    var scoreConfidence: ProgressConfidence = .low
    var scoreHeadline: String = "Building your baseline"
    var scoringPolicyVersion: Int = ProgressScoringPolicy.current.policyVersion
    var executionBreakdown: ExecutionScoreBreakdown = .empty
}

struct ProgressionSuggestion: Equatable {
    enum Kind: String {
        case establishBaseline
        case addLoad
        case addReps
        case repeatLoad
        case deload
    }

    var kind: Kind
    var itemID: String
    var suggestedLoadPounds: Double?
    var suggestedReps: Int?
    var title: String
    var detail: String
}

struct TrainingPerformanceSummary: Equatable {
    var completedSessions: Int
    var totalVolumePounds: Double
    var personalRecordCount: Int
    var suggestions: [ProgressionSuggestion]
}

struct ProfileSnapshot: Equatable {
    var goal: GoalType
    var sex: BiologicalSex
    var age: Int
    var heightInches: Double
    var currentWeightPounds: Double
    var startingWeightPounds: Double? = nil
    var targetWeightPounds: Double? = nil
    var planStartDate: Date = .now
    var desiredTimelineWeeks: Int? = nil
    var paceDifficulty: GoalPaceDifficulty? = nil
    var activityLevel: ActivityLevel
    var experience: TrainingExperience
    var equipment: Set<EquipmentAccess>
    var preferredTrainingWeekdays: Set<Int>
    var wantsCardio: Bool
    var anatomyPriorities: [MuscleRegion: AnatomyPriority] = [:]
    var gymSessionMinutes: Int = 60
    var preferredConditioning: Set<ConditioningActivity> = [.walking]
    var preferredSports: Set<PreferredSport> = []
    var openToConditioningSuggestions: Bool = true

    // Nil preserves existing cut/bulk profiles without guessing their original intent.
    var trainingGoalIntent: LiftingGoalIntent? = nil

    var maintainsWeight: Bool {
        guard goal == .bulk else { return false }
        return trainingGoalIntent == .liftHeavier || trainingGoalIntent == .returnToGym
            || trainingGoalIntent == .generalStrength
    }

    static let preview = ProfileSnapshot(
        goal: .cut,
        sex: .male,
        age: 28,
        heightInches: 70,
        currentWeightPounds: 185,
        startingWeightPounds: 185,
        targetWeightPounds: 170,
        planStartDate: .now,
        desiredTimelineWeeks: nil,
        paceDifficulty: .medium,
        activityLevel: .moderate,
        experience: .intermediate,
        equipment: [.fullGym, .cardio],
        preferredTrainingWeekdays: [2, 3, 5, 7],
        wantsCardio: true,
        gymSessionMinutes: 60,
        preferredConditioning: [.walking, .cycling],
        preferredSports: [],
        openToConditioningSuggestions: true
    )
}

struct TrainingAdaptationContext: Equatable {
    var recentAverageSteps: Int?
    var strengthAdherence: Double?
    var weeklyConditioningMinutes: Int?
    var recoveryIsLimited: Bool

    static let empty = TrainingAdaptationContext(
        recentAverageSteps: nil,
        strengthAdherence: nil,
        weeklyConditioningMinutes: nil,
        recoveryIsLimited: false
    )
}

enum TrainingAdjustmentKind: String, Codable, Equatable {
    case rescheduleTrainingDay
    case shortenSessions
}

enum TrainingAdjustmentDecision: String, Codable, Equatable {
    case accepted
    case dismissed
    case applied
}

struct TrainingAdaptationProposal: Identifiable, Equatable {
    var id: String { signature }
    var signature: String
    var kind: TrainingAdjustmentKind
    var title: String
    var evidence: String
    var proposedChange: String
    var currentSessionMinutes: Int? = nil
    var proposedSessionMinutes: Int? = nil
    var fromWeekday: Int? = nil
    var toWeekday: Int? = nil
}

struct AdaptiveTrainingPlan: Equatable {
    var gymWeekdays: Set<Int>
    var conditioningWeekdays: Set<Int>
    var conditioningSchedule: [Int: ConditioningActivity]
    var splitName: String
    var sessionMinutes: Int
    var dailyStepTarget: Int
    var weeklyConditioningMinutes: Int
    var conditioningSessions: Int
    var conditioningActivity: ConditioningActivity
    var targetWeeklySetsPerMuscle: Int
    var rationale: [String]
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
    var hasWeightChangeProjection: Bool {
        abs(totalWeightChangePounds) > 0.05 && abs(weeklyWeightChangePounds) > 0.05
    }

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

struct TargetWeightBounds: Equatable {
    var minimumPounds: Double
    var maximumPounds: Double
    var suggestedPounds: Double
    var healthyMinimumPounds: Double
    var healthyMaximumPounds: Double
    var requiresBodyCompositionReview: Bool
    var isFeasible: Bool

    var range: ClosedRange<Double> {
        minimumPounds...maximumPounds
    }

    func contains(_ weightPounds: Double) -> Bool {
        isFeasible && range.contains(weightPounds)
    }

    func clamped(_ weightPounds: Double) -> Double {
        min(max(weightPounds, minimumPounds), maximumPounds)
    }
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
    var servingDescription: String = ""
    var providerID: String? = nil
    var providerName: String? = nil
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
    var movementPattern: String?
    var exerciseFamily: String?
    var planEligible: Bool?
    var qualityScore: Double?
    var reviewStatus: String?

    var resolvedMovementPattern: ExerciseMovementPattern? {
        movementPattern.flatMap(ExerciseMovementPattern.init(rawValue:))
    }

    var requiredEquipment: [String]? = nil
    var substitutionRole: String? = nil

    var resolvedLoadBasis: WorkoutLoadBasis {
        if equipment == "bodyweight" { return .bodyweight }
        // A goblet movement uses one implement held with both hands.
        if equipment == "dumbbells", !name.lowercased().contains("goblet") { return .perHand }
        return .total
    }

    var isReviewedForPlans: Bool {
        planEligible == true && reviewStatus == ExerciseReviewStatus.reviewed.rawValue
    }
}

struct WorkoutItem: Identifiable, Equatable, Codable {
    var id: String
    var title: String
    var detail: String
    var category: String
    var estimatedMinutes: Int
    var prescribedSets: Int? = nil
    var minimumReps: Int? = nil
    var maximumReps: Int? = nil
    var targetRepsInReserve: Int? = nil
    var loadBasis: WorkoutLoadBasis = .none
    var progressionIncrementPounds: Double = 0
    var startingLoadPounds: Double? = nil
    var workingLoadPounds: Double? = nil
    var workingReps: Int? = nil
    var isEstimatedLoad: Bool? = nil
    var forecastWeek: Int? = nil
    var forecastDate: Date? = nil
    var forecastWeeklyGainPercent: Double? = nil
    var forecastMaximumGainPercent: Double? = nil
    var forecastRecovery: Bool? = nil
    var restSeconds: Int? = nil
    var originalExerciseID: String? = nil

    var recommendedRestSeconds: Int { restSeconds ?? ((prescribedReps ?? 8) <= 6 ? 180 : 120) }

    func prescriptionSummary(unit: WorkoutWeightUnit = .pounds) -> String {
        guard supportsSetLogging else { return detail }
        let dose = "\(prescribedSets ?? 0) × \(workingReps ?? prescribedReps ?? 0) reps"
        if loadBasis == .bodyweight { return "\(dose) · Bodyweight" }
        guard let load = workingLoadPounds ?? startingLoadPounds else { return dose }
        return "\(dose) · \(unit.label(load, basis: loadBasis))\(isEstimatedLoad == false ? "" : forecastWeek != nil ? " · planned" : " · est.")"
    }

    var supportsSetLogging: Bool {
        prescribedSets != nil && minimumReps != nil && maximumReps != nil
    }

    func progressionRule(unit: WorkoutWeightUnit = .pounds) -> String {
        guard supportsSetLogging else { return "" }
        if let week = forecastWeek {
            return "Rest \(recommendedRestSeconds) sec between sets. Week \(week) follows your progression forecast; completed workouts refine upcoming targets."
        }
        let increment = loadBasis == .bodyweight ? "Add 1 rep per set" :
            "Add \(unit.label(progressionIncrementPounds, basis: loadBasis))"
        return "\(increment) after every set meets its reps and effort target in two completed sessions."
    }

    /// Older saved ranges resolve to their upper target until the plan is rebuilt.
    var prescribedReps: Int? { maximumReps ?? minimumReps }
}

struct WorkoutPrescription: Identifiable, Equatable {
    var id: String
    var date: Date
    var title: String
    var focus: String
    var items: [WorkoutItem]
    var plannedSessionMinutes: Int = 0
    var dailyStepTarget: Int = 0
    var splitName: String = ""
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
