import Foundation

enum WorkoutSwapEquipment: String, CaseIterable, Identifiable {
    case gym, dumbbells, bodyweight
    var id: String { rawValue }
    var title: String {
        switch self { case .gym: "Gym"; case .dumbbells: "Dumbbells"; case .bodyweight: "Bodyweight" }
    }

    func includes(_ exercise: CatalogExercise) -> Bool {
        switch self {
        case .gym: exercise.equipment == "fullGym"
        case .dumbbells:
            exercise.equipment == "dumbbells"
                && Set(exercise.requiredEquipment ?? []).isSubset(of: ["dumbbells", "bench"])
        case .bodyweight:
            // Bodyweight means no apparatus, not a pull-up machine or suspension trainer.
            exercise.equipment == "bodyweight" && exercise.requiredEquipment?.isEmpty == true
        }
    }
}

struct WorkoutSwapOption: Identifiable {
    var exercise: CatalogExercise
    var score: Double
    var reason: String
    var id: String { exercise.id }
}

/// One shared selection contract for both the picker and applying replacements.
/// Scores rank compatible options; no score can override a movement/dose constraint.
enum WorkoutSubstitutionEngine {
    static func applyingLegacyPreferences(_ preferences: [String: String], to items: [WorkoutItem],
                                          profile: ProfileSnapshot, knownLoads: [String: Double] = [:]) -> [WorkoutItem] {
        var result = items
        let catalog = ExerciseCatalogService.loadCatalog()
        for index in result.indices {
            let item = result[index]
            guard let id = preferences[item.id], let source = catalog.first(where: { $0.id == item.id }),
                  let candidate = ExerciseCatalogService.exercise(id: id, compatibleWith: profile),
                  !result.contains(where: { $0.id == id }),
                  isCompatible(candidate, with: source, item: item, profile: profile) else { continue }
            var replacement = replacement(candidate, for: item, profile: profile, knownLoad: knownLoads[id])
            // Legacy preferences form the base plan; new day-specific swaps restore to it.
            replacement.originalExerciseID = nil
            result[index] = replacement
        }
        return result
    }

    @MainActor
    static func applying(_ swaps: [WorkoutExerciseSwap], to prescription: WorkoutPrescription, profileID: UUID) -> WorkoutPrescription {
        var result = prescription
        let matching = swaps.filter {
            $0.profileID == profileID && $0.prescriptionID == prescription.id && DateHelpers.isSameDay($0.date, prescription.date)
        }
        for index in result.items.indices {
            let source = result.items[index]
            guard let replacement = matching.first(where: { $0.originalExerciseID == source.id })?.replacement,
                  replacement.originalExerciseID == source.id,
                  !result.items.enumerated().contains(where: { $0.offset != index && $0.element.id == replacement.id }) else { continue }
            result.items[index] = replacement
        }
        return result
    }

    static func alternatives(for item: WorkoutItem, in session: [WorkoutItem], profile: ProfileSnapshot,
                             equipment: WorkoutSwapEquipment, catalog: [CatalogExercise] = ExerciseCatalogService.loadCatalog()) -> [WorkoutSwapOption] {
        guard item.supportsSetLogging, let source = catalog.first(where: { $0.id == item.id }) else { return [] }
        let occupied = Set(session.filter { $0.id != item.id && $0.originalExerciseID != item.id }.map(\.id))
        return catalog.compactMap { candidate -> WorkoutSwapOption? in
            guard candidate.id != source.id, !occupied.contains(candidate.id), equipment.includes(candidate),
                  isCompatible(candidate, with: source, item: item, profile: profile) else { return nil }
            let primary = Set(source.primaryMuscles)
            let overlap = Double(primary.intersection(candidate.primaryMuscles).count) / Double(max(primary.count, 1))
            let familyMatch = source.exerciseFamily != nil && source.exerciseFamily == candidate.exerciseFamily
            let score = 50 * overlap + (familyMatch ? 25 : 0)
                + (candidate.mechanic == source.mechanic ? 10 : 0)
                + (candidate.difficulty == source.difficulty ? 5 : 0) + (candidate.qualityScore ?? 0) * 10
            return WorkoutSwapOption(exercise: candidate, score: score,
                reason: "Same \(movementLabel(source.resolvedMovementPattern)) · \(candidate.primaryMuscles.map { $0.capitalized }.joined(separator: ", "))")
        }.sorted {
            $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score
        }
    }

    static func isCompatible(_ candidate: CatalogExercise, with source: CatalogExercise,
                             item: WorkoutItem, profile: ProfileSnapshot) -> Bool {
        guard candidate.isReviewedForPlans, !candidate.localImageNames.isEmpty,
              let pattern = source.resolvedMovementPattern, candidate.resolvedMovementPattern == pattern,
              let role = source.substitutionRole, candidate.substitutionRole == role,
              !Set(source.primaryMuscles).isDisjoint(with: candidate.primaryMuscles),
              candidate.force != "static", source.force != "static",
              ExerciseCatalogService.experienceIsCompatible(candidate.difficulty, profile: profile) else { return false }
        // A fly is not a substitute for a press; shared muscle labels alone are insufficient.
        if source.mechanic == "compound", candidate.mechanic != "compound" { return false }
        if pattern == .armAccessory, Set(source.primaryMuscles) != Set(candidate.primaryMuscles) { return false }
        // Protect a main strength lift's loading intent. A no-load movement cannot
        // silently replace a heavy 3-rep anchor with the same 3-rep prescription.
        if (item.workingReps ?? item.prescribedReps ?? 8) <= 6, source.equipment != "bodyweight",
           candidate.equipment == "bodyweight" { return false }
        if candidate.equipment == "bodyweight" {
            let levels = ["beginner": 0, "intermediate": 1, "expert": 2]
            if (levels[candidate.difficulty ?? "expert"] ?? 2) > (levels[source.difficulty ?? "beginner"] ?? 0) { return false }
        }
        return true
    }

    static func replacement(_ exercise: CatalogExercise, for source: WorkoutItem,
                            profile: ProfileSnapshot, knownLoad: Double? = nil) -> WorkoutItem {
        var item = source
        item.originalExerciseID = source.originalExerciseID ?? source.id
        item.id = exercise.id
        item.title = exercise.name
        item.loadBasis = exercise.resolvedLoadBasis
        item.progressionIncrementPounds = item.loadBasis == .bodyweight ? 0 : item.loadBasis == .perHand ? 2.5 : 5
        // No load, rep progression or forecast from a different exercise survives a swap.
        item.workingLoadPounds = nil
        item.workingReps = nil
        item.forecastWeeklyGainPercent = nil
        item.forecastMaximumGainPercent = nil
        item.isEstimatedLoad = true
        if item.loadBasis == .bodyweight {
            item.startingLoadPounds = 0
        } else if let knownLoad, knownLoad.isFinite, knownLoad > 0 {
            item.startingLoadPounds = knownLoad
        } else {
            let context = PlanLoadContext(bodyWeightPounds: profile.currentWeightPounds, age: profile.age,
                experience: profile.experience, returningToTraining: source.forecastRecovery == true,
                startingLoadPolicyVersion: 2)
            let step = item.progressionIncrementPounds
            // An explicitly labelled conservative estimate, not a strength measurement.
            let ceiling = StartingLoadPolicy.limit(for: exercise, context: context)
            item.startingLoadPounds = max(step, floor(ceiling * 0.5 / step) * step)
        }
        return item
    }

    static func movementLabel(_ pattern: ExerciseMovementPattern?) -> String {
        switch pattern {
        case .horizontalPush: "horizontal push"
        case .horizontalPull: "horizontal pull"
        case .verticalPush: "overhead push"
        case .verticalPull: "vertical pull"
        case .squat: "squat pattern"
        case .hinge: "hip hinge"
        case .singleLeg: "single-leg pattern"
        case .kneeFlexion: "knee flexion"
        case .calfRaise: "calf focus"
        case .core: "core focus"
        case .armAccessory: "arm focus"
        case .shoulderAbduction: "side-delt focus"
        case .rearDelt: "rear-delt focus"
        case nil: "movement"
        }
    }
}
