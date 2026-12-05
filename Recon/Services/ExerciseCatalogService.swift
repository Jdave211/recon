import Foundation

enum ExerciseCatalogService {
    // Version of the reviewed exercise data, not of the program compiler.
    static let catalogVersion = "2026.08.15-plan-v1"
    static func loadCatalog() -> [CatalogExercise] {
        bundledCatalog
    }

    private static let catalogByID = Dictionary(bundledCatalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    static func exercise(id: String) -> CatalogExercise? { catalogByID[id] }

    static func displayExercise(for item: WorkoutItem, profile: ProfileSnapshot? = nil) -> CatalogExercise? {
        let catalog = loadCatalog()
        guard !catalog.isEmpty else { return nil }

        if let exactID = exercise(id: item.id), !exactID.localImageNames.isEmpty {
            return exactID
        }

        let candidates = preferredExerciseNames(for: item, profile: profile)
        for candidate in candidates {
            if let exact = catalog.first(where: { normalized($0.name) == normalized(candidate) && !$0.localImageNames.isEmpty }) {
                return exact
            }
        }

        let titleTokens = meaningfulTokens(from: item.title)
        return catalog
            .filter { !$0.localImageNames.isEmpty }
            .map { exercise in
                (exercise, matchScore(exercise: exercise, tokens: titleTokens, category: item.category))
            }
            .filter { $0.1 > 0 }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.name < rhs.0.name
            }
            .first?
            .0
    }

    static func selectedExercise(
        for slotID: String,
        profile: ProfileSnapshot,
        excluding excludedIDs: Set<String> = []
    ) -> CatalogExercise? {
        let catalog = loadCatalog().filter { exercise in
            !excludedIDs.contains(exercise.id)
                && !exercise.localImageNames.isEmpty
                && equipmentIsCompatible(exercise, equipment: profile.equipment)
                && experienceIsCompatible(exercise.difficulty, profile: profile)
        }
        let candidates = preferredExerciseNames(
            for: WorkoutItem(id: slotID, title: slotID, detail: "", category: "Strength", estimatedMinutes: 0),
            profile: profile
        )
        for name in candidates {
            if let exact = catalog.first(where: { normalized($0.name) == normalized(name) }) {
                return exact
            }
        }

        let tokens = candidates.flatMap(meaningfulTokens(from:))
        return catalog
            .map { ($0, matchScore(exercise: $0, tokens: tokens, category: "Strength")) }
            .filter { $0.1 > 0 }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.name < rhs.0.name
            }
            .first?.0
    }

    static func exercise(id: String, compatibleWith profile: ProfileSnapshot) -> CatalogExercise? {
        loadCatalog().first {
            $0.id == id
                && !$0.localImageNames.isEmpty
                && equipmentIsCompatible($0, equipment: profile.equipment)
                && experienceIsCompatible($0.difficulty, profile: profile)
        }
    }

    static func planCandidates(
        for slot: PlanMovementSlot,
        blueprint: PlanBlueprint,
        excluding excludedIDs: Set<String> = [],
        limit: Int = 12
    ) -> [CatalogExercise] {
        loadCatalog()
            .filter { exercise in
                guard !excludedIDs.contains(exercise.id),
                      !(blueprint.excludedExerciseIDs ?? []).contains(exercise.id),
                      exercise.isReviewedForPlans,
                      !exercise.localImageNames.isEmpty,
                      let movement = exercise.resolvedMovementPattern,
                      slot.acceptedPatterns.contains(movement),
                      muscleIntentMatches(exercise, slot: slot) else { return false }
                return equipmentIsCompatible(exercise, equipment: Set(blueprint.equipment))
                    && experienceIsCompatible(exercise, blueprint: blueprint)
            }
            .sorted { lhs, rhs in
                let lhsPlanFit = planFitScore(lhs, for: slot)
                let rhsPlanFit = planFitScore(rhs, for: slot)
                if lhsPlanFit != rhsPlanFit { return lhsPlanFit > rhsPlanFit }
                let lhsMuscles = Set(lhs.primaryMuscles)
                let rhsMuscles = Set(rhs.primaryMuscles)
                let target = Set(slot.targetMuscles)
                let lhsOverlap = lhsMuscles.intersection(target).count
                let rhsOverlap = rhsMuscles.intersection(target).count
                if lhsOverlap != rhsOverlap { return lhsOverlap > rhsOverlap }
                if (lhs.qualityScore ?? 0) != (rhs.qualityScore ?? 0) {
                    return (lhs.qualityScore ?? 0) > (rhs.qualityScore ?? 0)
                }
                return lhs.name < rhs.name
            }
            .prefix(limit)
            .map { $0 }
    }

    static func muscleIntentMatches(_ exercise: CatalogExercise, slot: PlanMovementSlot) -> Bool {
        if slot.legacySlotID == "hamstring-curl" && slot.acceptedPatterns == [.hinge] { return exercise.id == "Single_Leg_Glute_Bridge" }
        if slot.legacySlotID == "biceps" && slot.acceptedPatterns == [.verticalPull] { return true }
        // Arm accessories share a catalog pattern, but a curl must never fill
        // the triceps slot on a push day (including later substitutions).
        guard ["biceps", "triceps"].contains(slot.legacySlotID) else { return true }
        return exercise.primaryMuscles.contains(slot.legacySlotID)
    }

    private static func planFitScore(_ exercise: CatalogExercise, for slot: PlanMovementSlot) -> Int {
        let exerciseName = normalized(exercise.name)
        let preferences = preferredExerciseNames(
            for: WorkoutItem(
                id: slot.legacySlotID,
                title: slot.legacySlotID,
                detail: "",
                category: "Strength",
                estimatedMinutes: 0
            ),
            profile: nil
        )
        if let exactIndex = preferences.firstIndex(where: { normalized($0) == exerciseName }) {
            return 1_000 - exactIndex
        }

        let preferredTokens = preferences.flatMap(meaningfulTokens(from:))
        return preferredTokens.reduce(0) { score, token in
            score + (exerciseName.contains(token) ? 4 : 0)
        }
    }

    private static let bundledCatalog: [CatalogExercise] = {
        guard let url = Bundle.main.url(forResource: "exercises.normalized", withExtension: "json") else {
            return []
        }

        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode([CatalogExercise].self, from: data)
        } catch {
            return []
        }
    }()

    static func recommendedExercises(for profile: ProfileSnapshot, limit: Int = 24) -> [CatalogExercise] {
        let catalog = loadCatalog()
        let equipmentRank = equipmentPreference(for: profile)

        return catalog
            .filter { exercise in
                if profile.goal == .cut {
                    return exercise.category == "Strength" || exercise.category == "Cardio"
                }
                return exercise.category == "Strength"
            }
            .sorted { lhs, rhs in
                let lhsRank = equipmentRank[lhs.equipment] ?? 99
                let rhsRank = equipmentRank[rhs.equipment] ?? 99
                if lhsRank != rhsRank { return lhsRank < rhsRank }
                return lhs.name < rhs.name
            }
            .prefix(limit)
            .map { $0 }
    }

    static func search(_ query: String, in catalog: [CatalogExercise]) -> [CatalogExercise] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return catalog }

        return catalog.filter { exercise in
            exercise.name.lowercased().contains(cleaned)
                || exercise.category.lowercased().contains(cleaned)
                || exercise.equipment.lowercased().contains(cleaned)
                || exercise.primaryMuscles.contains { $0.lowercased().contains(cleaned) }
        }
    }

    private static func equipmentPreference(for profile: ProfileSnapshot) -> [String: Int] {
        var ranks: [String: Int] = ["bodyweight": 3, "dumbbells": 3, "fullGym": 3]

        if profile.equipment.contains(.fullGym) {
            ranks["fullGym"] = 0
            ranks["dumbbells"] = 1
            ranks["bodyweight"] = 2
        } else if profile.equipment.contains(.dumbbells) {
            ranks["dumbbells"] = 0
            ranks["bodyweight"] = 1
            ranks["fullGym"] = 4
        } else {
            ranks["bodyweight"] = 0
            ranks["dumbbells"] = 3
            ranks["fullGym"] = 4
        }

        return ranks
    }

    static func equipmentIsCompatible(_ equipment: String, profile: ProfileSnapshot) -> Bool {
        equipmentIsCompatible(equipment, equipment: profile.equipment)
    }

    static func equipmentIsCompatible(_ exercise: CatalogExercise, equipment: Set<EquipmentAccess>) -> Bool {
        guard equipmentIsCompatible(exercise.equipment, equipment: equipment) else { return false }
        if equipment.contains(.fullGym) { return true }
        var available: Set<String> = []
        if equipment.contains(.dumbbells) { available.formUnion(["dumbbells", "bench"]) }
        if equipment.contains(.bodyweight) { available.formUnion(["bar", "bands", "bench"]) }
        return Set(exercise.requiredEquipment ?? []).isSubset(of: available)
    }

    static func equipmentIsCompatible(_ exerciseEquipment: String, equipment: Set<EquipmentAccess>) -> Bool {
        if equipment.contains(.fullGym) { return true }
        if exerciseEquipment == "bodyweight" { return true }
        if exerciseEquipment == "dumbbells" { return equipment.contains(.dumbbells) }
        return false
    }

    static func experienceIsCompatible(_ exercise: CatalogExercise, blueprint: PlanBlueprint) -> Bool {
        guard experienceIsCompatible(exercise.difficulty, experience: blueprint.experience) else { return false }
        let context = blueprint.loadContext
        let unprovenNovice = blueprint.experience == .beginner && context?.liftingRecency != "currentlyLifting"
        let demandingBodyweight: Set<String> = ["Chin-Up", "Pullups", "Push-Ups_With_Feet_Elevated", "Decline_Push-Up", "Single-Arm_Push-Up"]
        if unprovenNovice, demandingBodyweight.contains(exercise.id) {
            return context?.recentLifts?.contains { $0.catalogExerciseID == exercise.id } == true
        }
        return true
    }

    static func experienceIsCompatible(_ difficulty: String?, profile: ProfileSnapshot) -> Bool {
        experienceIsCompatible(difficulty, experience: profile.experience)
    }

    static func experienceIsCompatible(_ difficulty: String?, experience: TrainingExperience) -> Bool {
        guard experience == .beginner else { return true }
        return difficulty?.lowercased() != "expert"
    }

    private static func preferredExerciseNames(for item: WorkoutItem, profile: ProfileSnapshot?) -> [String] {
        switch item.id {
        case "bench":
            ["Barbell Bench Press - Medium Grip", "Bench Press - Powerlifting"]
        case "row":
            ["Incline Bench Pull", "T-Bar Row with Handle", "Seated Cable Rows"]
        case "ohp":
            ["Standing Military Press", "Seated Barbell Military Press", "Machine Shoulder (Military) Press"]
        case "pulldown":
            ["Wide-Grip Lat Pulldown", "Close-Grip Front Lat Pulldown", "Full Range-Of-Motion Lat Pulldown"]
        case "squat":
            ["Barbell Full Squat", "Barbell Squat"]
        case "rdl":
            profile?.equipment.contains(.dumbbells) == true
                ? ["Dumbbell Stiff Leg Deadlift", "Romanian Deadlift"]
                : ["Romanian Deadlift", "Barbell Deadlift"]
        case "leg-press":
            ["Leg Press", "Narrow Stance Leg Press", "Smith Machine Leg Press"]
        case "calf":
            ["Standing Calf Raises", "Standing Barbell Calf Raise", "Smith Machine Calf Raise"]
        case "incline-db":
            ["Incline Dumbbell Press", "Hammer Grip Incline DB Bench Press"]
        case "cable-row":
            ["Seated Cable Rows", "T-Bar Row with Handle"]
        case "lateral-raise":
            ["Side Lateral Raise", "Seated Side Lateral Raise", "Cable Seated Lateral Raise"]
        case "curl-triceps":
            ["Triceps Pushdown", "Barbell Curl", "Dumbbell Bicep Curl"]
        case "deadlift":
            ["Trap Bar Deadlift", "Barbell Deadlift", "Deadlift with Bands"]
        case "bulgarian":
            ["Split Squat with Dumbbells", "Smith Single-Leg Split Squat", "Split Squats"]
        case "hamstring-curl":
            ["Seated Band Hamstring Curl", "Ball Leg Curl"]
        case "cable-crunch":
            ["Cable Crunch", "Cable Seated Crunch", "Crunches"]
        case "goblet-squat":
            ["Goblet Squat"]
        case "db-press":
            ["Dumbbell Bench Press", "Dumbbell Floor Press", "Two-Arm Kettlebell Military Press"]
        case "db-row":
            ["One-Arm Dumbbell Row", "Bent Over Two-Dumbbell Row", "Dumbbell Incline Row"]
        case "pushup":
            ["Push-Up Wide", "Incline Push-Up", "Close-Grip Push-Up off of a Dumbbell"]
        case "split-squat":
            ["Split Squats", "Split Squat with Dumbbells"]
        case "inverted-row":
            ["Inverted Row with Straps", "Bodyweight Mid Row"]
        case "plank":
            ["Plank"]
        case "steps":
            ["Walking, Treadmill", "Trail Running/Walking", "Farmer's Walk"]
        case "mobility":
            ["World's Greatest Stretch", "Spinal Stretch", "Dynamic Back Stretch"]
        case "zone2", "post-lift-cardio", "conditioning-walking":
            ["Walking, Treadmill", "Jogging, Treadmill", "Elliptical Trainer"]
        case "conditioning-running":
            ["Jogging, Treadmill", "Running, Treadmill", "Trail Running/Walking"]
        case "conditioning-cycling":
            ["Bicycling, Stationary", "Stationary Bike"]
        case "conditioning-swimming":
            ["Swimming", "Freestyle Swimming"]
        case "conditioning-sport":
            ["Basketball", "Tennis", "Soccer"]
        default:
            [item.title]
        }
    }

    private static func matchScore(exercise: CatalogExercise, tokens: [String], category: String) -> Int {
        let exerciseName = normalized(exercise.name)
        var score = tokens.reduce(0) { partial, token in
            partial + (exerciseName.contains(token) ? 4 : 0)
        }

        if normalized(exercise.category) == normalized(category) {
            score += 2
        }

        if !exercise.localImageNames.isEmpty {
            score += 1
        }

        return score
    }

    private static func meaningfulTokens(from text: String) -> [String] {
        let ignored: Set<String> = ["and", "or", "the", "with", "plus", "bar", "table", "towel"]
        return normalized(text)
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count > 2 && !ignored.contains($0) }
    }

    private static func normalized(_ text: String) -> String {
        text
            .lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
