// Compile against the same source list as verify_programming.sh, replacing its main.
// Fictional profile; no account/database writes. Selection input must be real AI output.
import Foundation

@main
struct AuditSamplePlan {
    struct Scenario: Decodable {
        var title: String
        var age: Int
        var sex: BiologicalSex
        var heightInches: Double
        var weightPounds: Double
        var targetPounds: Double?
        var goal: LiftingGoalIntent
        var experience: TrainingExperience
        var equipment: Set<EquipmentAccess>
        var weekdays: Set<Int>
        var minutes: Int
        var weeks: Int
        var activity: ActivityLevel
        var programID: TrainingProgramID
        var recency: String
        var focus: [String: String]
        var lifts: [PlanLiftReference]
    }

    @MainActor static func main() throws {
        let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        var withHistory = !CommandLine.arguments.contains("--no-history") && !CommandLine.arguments.contains("--bulk") && !CommandLine.arguments.contains("--muscle") && !CommandLine.arguments.contains("--strength")
        var profile = ProfileSnapshot.preview
        profile.age = 30
        profile.heightInches = 70
        profile.currentWeightPounds = 185
        profile.startingWeightPounds = 185
        profile.targetWeightPounds = 170
        profile.goal = .cut
        profile.trainingGoalIntent = .cut
        profile.experience = .intermediate
        profile.equipment = [.fullGym, .dumbbells]
        profile.preferredTrainingWeekdays = [2, 3, 5, 6]
        profile.gymSessionMinutes = 60
        profile.activityLevel = .moderate
        profile.desiredTimelineWeeks = 12
        profile.paceDifficulty = nil
        profile.wantsCardio = false
        profile.preferredConditioning = [.walking]
        profile.planStartDate = ISO8601DateFormatter().date(from: "2026-09-14T12:00:00Z")!
        profile.anatomyPriorities = [.chest: .highPriority, .shoulders: .highPriority]
        var programID: TrainingProgramID = .leanStrength
        var recency = "currentlyLifting"
        if CommandLine.arguments.contains("--bulk") {
            profile.age = 24; profile.currentWeightPounds = 150; profile.startingWeightPounds = 150; profile.targetWeightPounds = 156
            profile.experience = .beginner; profile.goal = .bulk; profile.trainingGoalIntent = .bulk
            profile.equipment = [.dumbbells]; profile.preferredTrainingWeekdays = [2, 4, 6]; profile.gymSessionMinutes = 45
            profile.activityLevel = .light; profile.anatomyPriorities = [.back: .highPriority]
            programID = .controlledBuild; recency = "neverLifted"
        } else if CommandLine.arguments.contains("--muscle") {
            profile.age = 35; profile.sex = .female; profile.heightInches = 65
            profile.currentWeightPounds = 140; profile.startingWeightPounds = 140; profile.targetWeightPounds = nil
            profile.experience = .beginner; profile.goal = .bulk; profile.trainingGoalIntent = .buildMuscle
            profile.equipment = [.bodyweight]; profile.preferredTrainingWeekdays = [2, 4, 6]; profile.gymSessionMinutes = 30
            profile.activityLevel = .light; profile.anatomyPriorities = [.glutes: .highPriority, .shoulders: .prioritize]
            programID = .hypertrophyBuilder; recency = "neverLifted"
        } else if CommandLine.arguments.contains("--strength") {
            profile.age = 67; profile.currentWeightPounds = 175; profile.startingWeightPounds = 175; profile.targetWeightPounds = nil
            profile.experience = .advanced; profile.goal = .bulk; profile.trainingGoalIntent = .liftHeavier
            profile.preferredTrainingWeekdays = [3, 6]; profile.anatomyPriorities = [:]; profile.activityLevel = .light
            programID = .strengthBase
        }
        var requestedWeeks = 12
        var scenario: Scenario?
        if let position = CommandLine.arguments.firstIndex(of: "--scenario") {
            scenario = try JSONDecoder().decode(Scenario.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[position + 1])))
        }
        if let scenario {
            profile.age = scenario.age; profile.sex = scenario.sex; profile.heightInches = scenario.heightInches
            profile.currentWeightPounds = scenario.weightPounds; profile.startingWeightPounds = scenario.weightPounds
            profile.targetWeightPounds = scenario.targetPounds; profile.trainingGoalIntent = scenario.goal
            profile.goal = scenario.goal == .cut ? .cut : .bulk
            profile.experience = scenario.experience; profile.equipment = scenario.equipment
            profile.preferredTrainingWeekdays = scenario.weekdays; profile.gymSessionMinutes = scenario.minutes
            profile.activityLevel = scenario.activity; requestedWeeks = scenario.weeks
            programID = scenario.programID; recency = scenario.recency; withHistory = !scenario.lifts.isEmpty
            profile.anatomyPriorities = Dictionary(uniqueKeysWithValues: scenario.focus.compactMap { key, value in
                guard let region = MuscleRegion(rawValue: key), let priority = AnatomyPriority(rawValue: value) else { return nil }
                return (region, priority)
            })
        }
        profile.desiredTimelineWeeks = NutritionCalculator.programWeeks(for: profile, requested: requestedWeeks)
        let history: [PlanLiftReference] = scenario?.lifts ?? (withHistory ? [
            .init(catalogExerciseID: "Barbell_Bench_Press_-_Medium_Grip", loadPounds: 135, reps: 8, daysAgo: 4),
            .init(catalogExerciseID: "Barbell_Squat", loadPounds: 185, reps: 8, daysAgo: 5),
            .init(catalogExerciseID: "Dumbbell_Bench_Press", loadPounds: 45, reps: 10, daysAgo: 7)
        ] : [])
        let blueprint = PlanBlueprintBuilder.make(for: profile, on: profile.planStartDate, programID: programID,
            openingRampWeeks: profile.experience == .beginner ? 3 : 1, liftingRecency: recency, recentLifts: history)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(blueprint).write(to: destination.appendingPathComponent("blueprint.json"))
        let nutrition = NutritionCalculator.plan(for: profile, on: profile.planStartDate)
        func macros(_ value: MacroTarget) -> [String: Int] {
            ["calories": value.calories, "proteinGrams": value.proteinGrams, "carbsGrams": value.carbsGrams, "fatGrams": value.fatGrams]
        }
        let data: [String: Any] = ["sample": ["title": scenario?.title ?? destination.lastPathComponent, "focus": profile.anatomyPriorities.mapValues(\.rawValue).reduce(into: [String: String]()) { $0[$1.key.rawValue] = $1.value }, "age": profile.age, "sex": profile.sex.rawValue,
            "heightInches": profile.heightInches, "weightPounds": profile.currentWeightPounds,
            "targetPounds": profile.targetWeightPounds as Any? ?? NSNull(), "goal": profile.trainingGoalIntent!.rawValue,
            "experience": profile.experience.rawValue, "trainingDays": profile.preferredTrainingWeekdays.count,
            "minutesPerSession": profile.gymSessionMinutes, "requestedWeeks": requestedWeeks, "resolvedWeeks": profile.desiredTimelineWeeks!,
            "reportedRecency": recency, "withLoggedHistory": withHistory, "equipment": profile.equipment.map(\.rawValue).sorted(),
            "equipmentDescription": profile.equipment == [.bodyweight] ? "Pull-up/row bar, resistance bands, bench and floor space" : profile.equipment == [.dumbbells] ? "Dumbbells and an adjustable bench" : "Full gym"],
            "nutrition": ["bmrCalories": nutrition.bmrCalories, "maintenanceCalories": nutrition.maintenanceCalories,
                "trainingDay": macros(nutrition.trainingDayMacros), "restDay": macros(nutrition.restDayMacros),
                "average": macros(nutrition.weeklyAverageMacros), "weeklyWeightChangePounds": nutrition.weeklyWeightChangePounds,
                "effectiveWeeks": nutrition.timeline.effectiveWeeks, "safetyStatus": nutrition.timeline.safetyStatus.rawValue,
                "guidance": nutrition.nutritionGuidance, "summary": nutrition.summary]]
        try JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]).write(to: destination.appendingPathComponent("profile-and-nutrition.json"))
        let input = destination.appendingPathComponent("selection.json")
        if FileManager.default.fileExists(atPath: input.path) {
            let selection = try JSONDecoder().decode(AIPlanSelection.self, from: Data(contentsOf: input))
            let program = try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint, profileID: UUID(), requestHash: "fictional-audit", catalog: ExerciseCatalogService.loadCatalog(), effectiveDate: profile.planStartDate)
            try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: ExerciseCatalogService.loadCatalog())
            try encoder.encode(program).write(to: destination.appendingPathComponent("program.json"))
            try encoder.encode((1...program.durationWeeks).map { program.sessions(forWeek: $0) }).write(to: destination.appendingPathComponent("weekly-prescriptions.json"))
            var logs: [WorkoutSessionLog] = []
            var exerciseLogs: [ExercisePerformanceLog] = []
            var setLogs: [WorkoutSetLog] = []
            for reference in history {
                let date = profile.planStartDate.addingTimeInterval(-Double(reference.daysAgo) * 86400)
                let session = WorkoutSessionLog(date: date, prescriptionID: "fictional-history", title: "Sample history", completedAt: date)
                let catalogExercise = ExerciseCatalogService.loadCatalog().first { $0.id == reference.catalogExerciseID }!
                let item = WorkoutItem(id: reference.catalogExerciseID, title: catalogExercise.name, detail: "Fictional history", category: "Strength", estimatedMinutes: 10,
                    prescribedSets: 3, minimumReps: reference.reps, maximumReps: reference.reps,
                    targetRepsInReserve: 2, loadBasis: catalogExercise.resolvedLoadBasis, progressionIncrementPounds: catalogExercise.equipment == "dumbbells" ? 2.5 : 5)
                let log = ExercisePerformanceLog(sessionID: session.id, item: item, itemOrder: 0)
                log.reportedRepsInReserve = 2
                logs.append(session)
                exerciseLogs.append(log)
                setLogs += (0..<3).map { WorkoutSetLog(exerciseLogID: log.id, setIndex: $0, reps: reference.reps, loadPounds: reference.loadPounds) }
            }
            let rendered = (1...program.durationWeeks).map { week in
                program.sessions(forWeek: week).enumerated().map { index, session in
                    let date = profile.planStartDate.addingTimeInterval(Double((week - 1) * 7 + program.trainingWeekdays[index] - 2) * 86400)
                    return session.exercises.map { TrainingProgressionEngine.prescribedItem($0.workoutItem,
                        sessions: logs, exercises: exerciseLogs, sets: setLogs, on: date) }
                }
            }
            try encoder.encode(rendered).write(to: destination.appendingPathComponent("rendered-weekly-prescriptions.json"))
            print("Validated real AI selection and exported every week: \(destination.lastPathComponent)")
        }
    }
}
