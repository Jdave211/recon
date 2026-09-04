import CryptoKit
import Foundation

enum PlanBlueprintBuilder {
    static let catalogVersion = "2026.08.15-plan-v1"

    static func make(
        for profile: ProfileSnapshot,
        on date: Date = .now,
        archetype requestedArchetype: TrainingProgramArchetype? = nil
    ) -> PlanBlueprint {
        let trainingPlan = WorkoutPlanner.trainingPlan(for: profile, on: date)
        let dayCount = max(trainingPlan.gymWeekdays.count, 1)
        let archetype = requestedArchetype ?? defaultArchetype(for: profile)
        let splits = splitOptions(dayCount: dayCount, profile: profile, archetype: archetype)
        let required = Set(splits.flatMap(\.sessions).flatMap(\.slots).flatMap(\.acceptedPatterns))

        return PlanBlueprint(
            policyVersion: PlanningPolicy.current.version,
            catalogVersion: catalogVersion,
            goal: profile.goal,
            trainingArchetype: archetype,
            experience: profile.experience,
            equipment: profile.equipment.sorted { $0.rawValue < $1.rawValue },
            trainingWeekdays: mondayFirst(trainingPlan.gymWeekdays),
            sessionMinutes: trainingPlan.sessionMinutes,
            dailyStepTarget: trainingPlan.dailyStepTarget,
            weeklyConditioningMinutes: trainingPlan.weeklyConditioningMinutes,
            conditioningActivities: profile.preferredConditioning.sorted { $0.rawValue < $1.rawValue },
            targetWeeklySetsPerMuscle: targetWeeklySets(
                base: trainingPlan.targetWeeklySetsPerMuscle,
                archetype: archetype
            ),
            focusRegions: profile.anatomyPriorities
                .filter { $0.value != .maintain }
                .map(\.key)
                .sorted { $0.rawValue < $1.rawValue },
            splitOptions: splits,
            requiredMovementPatterns: required.sorted { $0.rawValue < $1.rawValue },
            maximumExercisesPerSession: profile.gymSessionMinutes <= 45 ? 5 : 6
        )
    }

    static func requestHash(profileID: UUID, blueprint: PlanBlueprint) throws -> String {
        struct HashInput: Encodable {
            let profileID: UUID
            let blueprint: PlanBlueprint
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(HashInput(profileID: profileID, blueprint: blueprint))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func splitOptions(
        dayCount: Int,
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype
    ) -> [PlanSplitOption] {
        switch dayCount {
        case ...2:
            return [fullBodyAB(profile: profile, archetype: archetype)]
        case 3:
            let fullBody = fullBodyABC(profile: profile, archetype: archetype)
            let mixed = upperLowerFull(profile: profile, archetype: archetype)
            return archetype == .muscleBuilder || archetype == .controlledBulk
                ? [mixed, fullBody]
                : [fullBody, mixed]
        case 4:
            let upperLower = upperLower(profile: profile, archetype: archetype)
            let fullBody = fullBodyFourDay(profile: profile, archetype: archetype)
            return archetype == .liftingFoundations || archetype == .returnToLifting || archetype == .consistency
                ? [fullBody, upperLower]
                : [upperLower, fullBody]
        default:
            return [pushPullLegsUpperLower(profile: profile, archetype: archetype)]
        }
    }

    private static func fullBodyAB(profile: ProfileSnapshot, archetype: TrainingProgramArchetype) -> PlanSplitOption {
        split("full-body-ab", "Full body A/B", [
            session("full-a", "Full Body A", ["squat", "bench", "row", "rdl", "core"], profile, archetype),
            session("full-b", "Full Body B", ["hinge", "incline-db", "pulldown", "bulgarian", "ohp"], profile, archetype)
        ])
    }

    private static func fullBodyABC(profile: ProfileSnapshot, archetype: TrainingProgramArchetype) -> PlanSplitOption {
        split("full-body-abc", "Full body A/B/C", [
            session("full-a", "Full Body A", ["squat", "bench", "row", "rdl", "core"], profile, archetype),
            session("full-b", "Full Body B", ["hinge", "incline-db", "pulldown", "bulgarian", "arms"], profile, archetype),
            session("full-c", "Full Body C", ["leg-press", "ohp", "cable-row", "hamstring-curl", "calf"], profile, archetype)
        ])
    }

    private static func upperLowerFull(profile: ProfileSnapshot, archetype: TrainingProgramArchetype) -> PlanSplitOption {
        split("upper-lower-full", "Upper / Lower / Full", [
            session("upper", "Upper", ["bench", "row", "ohp", "pulldown", "arms"], profile, archetype),
            session("lower", "Lower", ["squat", "rdl", "bulgarian", "hamstring-curl", "calf"], profile, archetype),
            session("full", "Full Body", ["leg-press", "incline-db", "cable-row", "hinge", "core"], profile, archetype)
        ])
    }

    private static func upperLower(profile: ProfileSnapshot, archetype: TrainingProgramArchetype) -> PlanSplitOption {
        split("upper-lower", "Upper / Lower", [
            session("upper-a", "Upper A", ["bench", "row", "ohp", "pulldown", "arms"], profile, archetype),
            session("lower-a", "Lower A", ["squat", "rdl", "bulgarian", "calf", "core"], profile, archetype),
            session("upper-b", "Upper B", ["incline-db", "cable-row", "ohp", "pulldown", "arms"], profile, archetype),
            session("lower-b", "Lower B", ["hinge", "leg-press", "hamstring-curl", "bulgarian", "calf"], profile, archetype)
        ])
    }

    private static func fullBodyFourDay(profile: ProfileSnapshot, archetype: TrainingProgramArchetype) -> PlanSplitOption {
        split("full-body-four", "Full body rotation", [
            session("full-a", "Full Body A", ["squat", "bench", "row", "core"], profile, archetype),
            session("full-b", "Full Body B", ["hinge", "ohp", "pulldown", "bulgarian"], profile, archetype),
            session("full-c", "Full Body C", ["leg-press", "incline-db", "cable-row", "calf"], profile, archetype),
            session("full-d", "Full Body D", ["rdl", "bench", "pulldown", "hamstring-curl"], profile, archetype)
        ])
    }

    private static func pushPullLegsUpperLower(profile: ProfileSnapshot, archetype: TrainingProgramArchetype) -> PlanSplitOption {
        split("ppl-upper-lower", "Push / Pull / Legs + Upper / Lower", [
            session("push", "Push", ["bench", "ohp", "incline-db", "arms", "core"], profile, archetype),
            session("pull", "Pull", ["hinge", "row", "pulldown", "cable-row", "arms"], profile, archetype),
            session("legs", "Legs", ["squat", "rdl", "leg-press", "hamstring-curl", "calf"], profile, archetype),
            session("upper", "Upper", ["incline-db", "row", "ohp", "pulldown", "arms"], profile, archetype),
            session("lower", "Lower", ["hinge", "bulgarian", "leg-press", "hamstring-curl", "calf"], profile, archetype)
        ])
    }

    private static func split(_ id: String, _ title: String, _ sessions: [PlanSessionBlueprint]) -> PlanSplitOption {
        PlanSplitOption(id: id, title: title, sessions: sessions)
    }

    private static func session(
        _ id: String,
        _ title: String,
        _ legacySlotIDs: [String],
        _ profile: ProfileSnapshot,
        _ archetype: TrainingProgramArchetype
    ) -> PlanSessionBlueprint {
        PlanSessionBlueprint(
            id: id,
            title: title,
            slots: legacySlotIDs.enumerated().map { index, legacyID in
                movementSlot(
                    id: "\(id)-\(index)-\(legacyID)",
                    legacyID: legacyID,
                    profile: profile,
                    archetype: archetype
                )
            }
        )
    }

    private static func movementSlot(
        id: String,
        legacyID: String,
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype
    ) -> PlanMovementSlot {
        let definition = slotDefinition(legacyID, equipment: profile.equipment)
        let prescription = slotPrescription(
            definition: definition,
            profile: profile,
            archetype: archetype
        )

        return PlanMovementSlot(
            id: id,
            legacySlotID: legacyID,
            acceptedPatterns: definition.patterns,
            targetMuscles: definition.muscles,
            prescribedSets: prescription.sets,
            minimumReps: prescription.minimumReps,
            maximumReps: prescription.maximumReps,
            targetRepsInReserve: prescription.repsInReserve,
            loadBasis: definition.loadBasis,
            progressionIncrementPounds: definition.increment,
            estimatedMinutes: prescription.minimumReps <= 6
                ? Int(ceil(Double(prescription.sets) * 2.5))
                : prescription.sets * 2
        )
    }

    private static func defaultArchetype(for profile: ProfileSnapshot) -> TrainingProgramArchetype {
        if profile.goal == .cut { return .leanStrength }
        if profile.experience == .beginner { return .liftingFoundations }
        return .controlledBulk
    }

    private static func targetWeeklySets(
        base: Int,
        archetype: TrainingProgramArchetype
    ) -> Int {
        switch archetype {
        case .liftingFoundations: min(base, 6)
        case .leanStrength: min(base, 9)
        case .controlledBulk: min(max(base, 9), 12)
        case .muscleBuilder: min(max(base, 10), 12)
        case .strengthBuilder: min(max(base, 6), 10)
        case .returnToLifting: min(base, 6)
        case .bodyRecomposition: min(max(base, 8), 10)
        case .consistency: min(base, 8)
        }
    }

    private static func slotPrescription(
        definition: SlotDefinition,
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype
    ) -> SlotPrescription {
        var sets = definition.sets
            + WorkoutPlanner.resolvedTrainingDemand(for: profile).perExerciseSetAdjustment
        var minimumReps = definition.minimumReps
        var maximumReps = definition.maximumReps
        var repsInReserve = 2

        switch archetype {
        case .liftingFoundations:
            sets = 2
            minimumReps = definition.category == "Strength" ? 6 : max(minimumReps, 8)
            maximumReps = definition.category == "Strength" ? 10 : max(maximumReps, 12)
            repsInReserve = 4

        case .leanStrength:
            if definition.category == "Accessory" { sets -= 1 }
            repsInReserve = definition.category == "Strength" ? 3 : 2

        case .controlledBulk:
            if definition.category != "Strength" { sets += 1 }
            if definition.category == "Strength", minimumReps <= 6 {
                minimumReps = 5
                maximumReps = 8
            }

        case .muscleBuilder:
            if definition.category != "Strength" { sets += 1 }
            if definition.category == "Strength", minimumReps <= 6 {
                minimumReps = 5
                maximumReps = 8
            }
            if definition.category == "Accessory" {
                minimumReps = max(minimumReps, 10)
                maximumReps = max(maximumReps, 15)
                repsInReserve = 1
            }

        case .strengthBuilder:
            if definition.category == "Strength" {
                sets = 3
                minimumReps = 3
                maximumReps = 6
                repsInReserve = 2
            } else if definition.category == "Hypertrophy" {
                sets = min(sets, 3)
                minimumReps = 6
                maximumReps = 10
            }

        case .returnToLifting:
            sets = 2
            if definition.category == "Strength" {
                minimumReps = 6
                maximumReps = 10
            } else {
                minimumReps = max(minimumReps, 8)
                maximumReps = max(maximumReps, 12)
            }
            repsInReserve = 4

        case .bodyRecomposition:
            sets = min(max(sets, 2), 3)
            if definition.category == "Strength" {
                minimumReps = 4
                maximumReps = 8
            }

        case .consistency:
            sets = 2
            minimumReps = definition.category == "Strength" ? 6 : max(minimumReps, 8)
            maximumReps = definition.category == "Strength" ? 10 : max(maximumReps, 12)
            repsInReserve = 3
        }

        if profile.goal == .cut, definition.category == "Accessory" {
            sets -= 1
        }

        return SlotPrescription(
            sets: min(max(sets, 2), 4),
            minimumReps: minimumReps,
            maximumReps: max(maximumReps, minimumReps),
            repsInReserve: repsInReserve
        )
    }

    private static func slotDefinition(_ id: String, equipment: Set<EquipmentAccess>) -> SlotDefinition {
        switch id {
        case "bench": SlotDefinition([.horizontalPush], ["chest", "triceps"], 4, 4, 6, .total, 5, "Strength")
        case "incline-db": SlotDefinition([.horizontalPush], ["chest", "shoulders"], 3, 8, 12, .perHand, 2.5, "Hypertrophy")
        case "row": SlotDefinition([.horizontalPull], ["middle back", "lats"], 4, 6, 8, .total, 5, "Strength")
        case "cable-row": SlotDefinition([.horizontalPull], ["middle back", "lats"], 3, 8, 12, .total, 5, "Hypertrophy")
        case "ohp": SlotDefinition(
            equipment == [.bodyweight] ? [.verticalPush, .horizontalPush] : [.verticalPush],
            ["shoulders", "triceps"],
            3,
            6,
            8,
            .total,
            5,
            "Strength"
        )
        case "pulldown": SlotDefinition([.verticalPull], ["lats", "biceps"], 3, 8, 12, .total, 5, "Hypertrophy")
        case "squat": SlotDefinition([.squat], ["quadriceps", "glutes"], 4, 4, 6, .total, 10, "Strength")
        case "leg-press": SlotDefinition([.squat], ["quadriceps", "glutes"], 3, 8, 12, .total, 10, "Hypertrophy")
        case "rdl", "hinge": SlotDefinition([.hinge], ["hamstrings", "glutes"], 3, 6, 8, .total, 10, "Strength")
        case "bulgarian": SlotDefinition([.singleLeg], ["quadriceps", "glutes"], 3, 8, 10, .perHand, 2.5, "Hypertrophy")
        case "hamstring-curl": SlotDefinition([.kneeFlexion], ["hamstrings"], 3, 10, 15, .total, 5, "Accessory")
        case "calf": SlotDefinition([.calfRaise], ["calves"], 3, 10, 15, .total, 5, "Accessory")
        case "core": SlotDefinition([.core], ["abdominals"], 3, 10, 15, .total, 5, "Accessory")
        case "arms": SlotDefinition([.armAccessory], ["biceps", "triceps"], 3, 10, 15, .total, 5, "Accessory")
        default: SlotDefinition([.core], ["abdominals"], 3, 8, 12, .total, 5, "Accessory")
        }
    }

    private static func mondayFirst(_ days: Set<Int>) -> [Int] {
        [2, 3, 4, 5, 6, 7, 1].filter(days.contains)
    }
}

private struct SlotDefinition {
    var patterns: [ExerciseMovementPattern]
    var muscles: [String]
    var sets: Int
    var minimumReps: Int
    var maximumReps: Int
    var loadBasis: WorkoutLoadBasis
    var increment: Double
    var category: String

    init(
        _ patterns: [ExerciseMovementPattern],
        _ muscles: [String],
        _ sets: Int,
        _ minimumReps: Int,
        _ maximumReps: Int,
        _ loadBasis: WorkoutLoadBasis,
        _ increment: Double,
        _ category: String
    ) {
        self.patterns = patterns
        self.muscles = muscles
        self.sets = sets
        self.minimumReps = minimumReps
        self.maximumReps = maximumReps
        self.loadBasis = loadBasis
        self.increment = increment
        self.category = category
    }
}

private struct SlotPrescription {
    var sets: Int
    var minimumReps: Int
    var maximumReps: Int
    var repsInReserve: Int
}

enum WorkoutProgramValidator {
    static func materialize(
        selection: AIPlanSelection,
        blueprint: PlanBlueprint,
        profileID: UUID,
        requestHash: String,
        catalog: [CatalogExercise],
        createdAt: Date = .now,
        effectiveDate: Date? = nil
    ) throws -> GeneratedWorkoutProgram {
        guard blueprint.policyVersion == PlanningPolicy.current.version else {
            throw WorkoutProgramValidationError.policyMismatch
        }
        guard blueprint.catalogVersion == PlanBlueprintBuilder.catalogVersion else {
            throw WorkoutProgramValidationError.catalogMismatch
        }
        guard let split = blueprint.splitOptions.first(where: { $0.id == selection.selectedSplitID }) else {
            throw WorkoutProgramValidationError.splitNotAllowed
        }
        guard selection.sessions.map(\.sessionID) == split.sessions.map(\.id) else {
            throw WorkoutProgramValidationError.sessionMismatch
        }
        guard !selection.rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw WorkoutProgramValidationError.missingRationale
        }
        guard !selection.sourceIDs.isEmpty else {
            throw WorkoutProgramValidationError.missingSources
        }

        let catalogByID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        var selectedIDs = Set<String>()
        var sessions: [GeneratedProgramSession] = []

        for (sessionBlueprint, selectedSession) in zip(split.sessions, selection.sessions) {
            guard selectedSession.exercises.map(\.slotID) == sessionBlueprint.slots.map(\.id) else {
                throw WorkoutProgramValidationError.slotMismatch
            }
            var exercises: [GeneratedProgramExercise] = []
            for (slot, selected) in zip(sessionBlueprint.slots, selectedSession.exercises) {
                let exercise = try validatedExercise(
                    id: selected.catalogExerciseID,
                    slot: slot,
                    blueprint: blueprint,
                    catalogByID: catalogByID
                )
                guard selectedIDs.insert(exercise.id).inserted else {
                    throw WorkoutProgramValidationError.duplicateExercise(exercise.id)
                }
                for substitutionID in selected.substitutionIDs {
                    guard substitutionID != exercise.id else {
                        throw WorkoutProgramValidationError.invalidSubstitution(substitutionID)
                    }
                    _ = try validatedExercise(
                        id: substitutionID,
                        slot: slot,
                        blueprint: blueprint,
                        catalogByID: catalogByID
                    )
                }

                let load = resolvedLoad(for: exercise, slot: slot)
                let effort = slot.targetRepsInReserve.map { " · stop with \($0) reps in reserve" } ?? ""
                let detail = "\(slot.prescribedSets) sets × \(slot.minimumReps)–\(slot.maximumReps) reps\(effort)"
                exercises.append(GeneratedProgramExercise(
                    slotID: slot.id,
                    catalogExerciseID: exercise.id,
                    title: exercise.name,
                    category: slot.minimumReps <= 6 ? "Strength" : "Hypertrophy",
                    detail: detail,
                    estimatedMinutes: slot.estimatedMinutes,
                    prescribedSets: slot.prescribedSets,
                    minimumReps: slot.minimumReps,
                    maximumReps: slot.maximumReps,
                    targetRepsInReserve: slot.targetRepsInReserve,
                    loadBasis: load.basis,
                    progressionIncrementPounds: load.increment,
                    substitutionIDs: Array(selected.substitutionIDs.prefix(3)),
                    selectionReason: selected.selectionReason
                ))
            }
            let estimatedDuration = exercises.reduce(0) { $0 + $1.estimatedMinutes } + 5
            guard estimatedDuration <= blueprint.sessionMinutes + 5 else {
                throw WorkoutProgramValidationError.sessionTooLong(sessionBlueprint.id)
            }
            sessions.append(GeneratedProgramSession(id: sessionBlueprint.id, title: sessionBlueprint.title, exercises: exercises))
        }

        return GeneratedWorkoutProgram(
            id: UUID(),
            profileID: profileID,
            createdAt: createdAt,
            effectiveDate: effectiveDate ?? createdAt,
            policyVersion: blueprint.policyVersion,
            catalogVersion: blueprint.catalogVersion,
            model: selection.model,
            providerRequestID: selection.providerRequestID,
            requestHash: requestHash,
            splitID: split.id,
            splitName: split.title,
            trainingWeekdays: blueprint.trainingWeekdays,
            sessions: sessions,
            rationale: selection.rationale,
            sourceIDs: selection.sourceIDs
        )
    }

    static func validate(
        _ program: GeneratedWorkoutProgram,
        blueprint: PlanBlueprint,
        catalog: [CatalogExercise]
    ) throws {
        guard program.policyVersion == blueprint.policyVersion else {
            throw WorkoutProgramValidationError.policyMismatch
        }
        guard program.catalogVersion == blueprint.catalogVersion else {
            throw WorkoutProgramValidationError.catalogMismatch
        }
        guard let split = blueprint.splitOptions.first(where: { $0.id == program.splitID }) else {
            throw WorkoutProgramValidationError.splitNotAllowed
        }
        guard program.sessions.map(\.id) == split.sessions.map(\.id) else {
            throw WorkoutProgramValidationError.sessionMismatch
        }
        let catalogByID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        var exerciseIDs = Set<String>()
        for (session, sessionBlueprint) in zip(program.sessions, split.sessions) {
            guard session.exercises.map(\.slotID) == sessionBlueprint.slots.map(\.id) else {
                throw WorkoutProgramValidationError.slotMismatch
            }
            for (exercise, slot) in zip(session.exercises, sessionBlueprint.slots) {
                _ = try validatedExercise(
                    id: exercise.catalogExerciseID,
                    slot: slot,
                    blueprint: blueprint,
                    catalogByID: catalogByID
                )
                guard exerciseIDs.insert(exercise.catalogExerciseID).inserted else {
                    throw WorkoutProgramValidationError.duplicateExercise(exercise.catalogExerciseID)
                }
            }
        }
    }

    private static func validatedExercise(
        id: String,
        slot: PlanMovementSlot,
        blueprint: PlanBlueprint,
        catalogByID: [String: CatalogExercise]
    ) throws -> CatalogExercise {
        guard let exercise = catalogByID[id] else {
            throw WorkoutProgramValidationError.unknownExercise(id)
        }
        guard exercise.isReviewedForPlans else {
            throw WorkoutProgramValidationError.exerciseNotReviewed(id)
        }
        guard ExerciseCatalogService.equipmentIsCompatible(exercise.equipment, equipment: Set(blueprint.equipment)),
              ExerciseCatalogService.experienceIsCompatible(exercise.difficulty, experience: blueprint.experience) else {
            throw WorkoutProgramValidationError.incompatibleExercise(id)
        }
        guard let movement = exercise.resolvedMovementPattern, slot.acceptedPatterns.contains(movement) else {
            throw WorkoutProgramValidationError.movementMismatch(id)
        }
        return exercise
    }

    private static func resolvedLoad(
        for exercise: CatalogExercise,
        slot: PlanMovementSlot
    ) -> (basis: WorkoutLoadBasis, increment: Double) {
        if exercise.equipment == EquipmentAccess.bodyweight.rawValue {
            return (.bodyweight, 0)
        }
        if exercise.equipment == EquipmentAccess.dumbbells.rawValue {
            return (.perHand, 2.5)
        }
        let isLowerCompound = slot.acceptedPatterns.contains { [.squat, .hinge, .singleLeg].contains($0) }
        return (.total, isLowerCompound ? 10 : max(slot.progressionIncrementPounds, 5))
    }
}
