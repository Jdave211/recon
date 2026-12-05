import CryptoKit
import Foundation

enum PlanBlueprintBuilder {
    static let catalogVersion = ExerciseCatalogService.catalogVersion
    static let compilerVersion = "2026.09.10-complete-program-v9"

    static func make(
        for profile: ProfileSnapshot,
        on date: Date = .now,
        programID requestedProgramID: TrainingProgramID? = nil,
        archetype requestedArchetype: TrainingProgramArchetype? = nil,
        openingRampWeeks: Int? = nil,
        liftingRecency: String? = nil,
        recentLifts: [PlanLiftReference] = []
    ) -> PlanBlueprint {
        let trainingPlan = WorkoutPlanner.trainingPlan(for: profile, on: date)
        let programID = requestedProgramID
            ?? requestedArchetype.map(defaultProgram(for:))
            ?? defaultProgram(for: profile)
        let archetype = requestedArchetype ?? programID.archetype
        let recipe = ProgramRecipeCatalog.recipe(for: programID)
        let durationWeeks = NutritionCalculator.programWeeks(for: profile, requested: min(max(profile.desiredTimelineWeeks ?? recipe.defaultDurationWeeks, 2), 52))
        let trainingWeekdays = recipe.trainingWeekdays(from: trainingPlan.gymWeekdays)
        let sessionMinutes = recipe.sessionMinutes(from: trainingPlan.sessionMinutes)
        var compilationProfile = profile
        compilationProfile.equipment = recipe.equipment(from: profile.equipment)
        compilationProfile.preferredTrainingWeekdays = trainingWeekdays
        compilationProfile.gymSessionMinutes = sessionMinutes
        let dayCount = max(trainingWeekdays.count, 1)
        let blocks = ProgramBlockCompiler.makeBlocks(
            durationWeeks: durationWeeks,
            recipe: recipe,
            experience: profile.experience,
            goal: profile.goal,
            openingRampWeeks: openingRampWeeks
        )
        let weeklyTarget = recipe.weeklySetTarget(profile: compilationProfile,
                                                  base: trainingPlan.targetWeeklySetsPerMuscle)
        // Program identity and personal focus both influence the allocator.
        for region in recipe.focusMuscles where compilationProfile.anatomyPriorities[region] == nil {
            compilationProfile.anatomyPriorities[region] = .highPriority
        }
        let candidates = splitOptions(dayCount: dayCount, profile: compilationProfile, archetype: archetype, recipe: recipe)
        let splits = [WeeklyProgramDesigner.select(candidates: candidates, profile: compilationProfile,
                                                  targetSets: weeklyTarget, blocks: blocks)]
        let required = Set(splits.flatMap(\.sessions).flatMap(\.slots).flatMap(\.acceptedPatterns))

        return PlanBlueprint(
            policyVersion: PlanningPolicy.current.version,
            catalogVersion: catalogVersion,
            programID: programID,
            durationWeeks: durationWeeks,
            goal: profile.goal,
            trainingArchetype: archetype,
            experience: profile.experience,
            equipment: compilationProfile.equipment.sorted { $0.rawValue < $1.rawValue },
            trainingWeekdays: mondayFirst(trainingWeekdays),
            sessionMinutes: sessionMinutes,
            dailyStepTarget: trainingPlan.dailyStepTarget,
            weeklyConditioningMinutes: trainingPlan.weeklyConditioningMinutes,
            conditioningActivities: profile.preferredConditioning.sorted { $0.rawValue < $1.rawValue },
            targetWeeklySetsPerMuscle: weeklyTarget,
            focusRegions: compilationProfile.anatomyPriorities
                .filter { $0.value != .maintain }
                .map(\.key)
                .sorted { $0.rawValue < $1.rawValue },
            splitOptions: splits,
            blocks: blocks,
            requiredMovementPatterns: required.sorted { $0.rawValue < $1.rawValue },
            maximumExercisesPerSession: recipe.maximumExercises(sessionMinutes: sessionMinutes),
            excludedExerciseIDs: ExerciseCatalogService.loadCatalog().filter { $0.force == "static" }.map(\.id).sorted(),
            allowsExerciseReuseAcrossSessions: true,
            loadContext: PlanLoadContext(bodyWeightPounds: profile.currentWeightPounds, age: profile.age,
                                         experience: profile.experience, returningToTraining: archetype == .returnToLifting,
                                         heightInches: profile.heightInches, liftingRecency: liftingRecency,
                                         recentLifts: recentLifts, forecastVersion: 1, startingLoadPolicyVersion: 2,
                                         calorieBalanceFraction: Double(NutritionCalculator.plan(for: profile).calorieDelta) / Double(max(NutritionCalculator.maintenanceCalories(for: profile), 1)))
        )
    }

    static func requestHash(profileID: UUID, blueprint: PlanBlueprint) throws -> String {
        struct HashInput: Encodable {
            let compilerVersion: String
            let profileID: UUID
            let blueprint: PlanBlueprint
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(HashInput(compilerVersion: compilerVersion, profileID: profileID, blueprint: blueprint))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func splitOptions(
        dayCount: Int,
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype,
        recipe: ProgramRecipe
    ) -> [PlanSplitOption] {
        switch dayCount {
        case 1:
            return [makeSplit(id: "full-body", title: "Full Body", sessions: [
                ("full", "Full Body", ["squat", "bench", "row", "rdl", "core"])
            ], profile: profile, archetype: archetype, recipe: recipe)]
        case 2:
            return [fullBody(days: 2, profile: profile, archetype: archetype, recipe: recipe),
                    twoDaySplit(profile: profile, archetype: archetype, recipe: recipe)]
        case 3:
            return [fullBody(days: 3, profile: profile, archetype: archetype, recipe: recipe),
                    upperLowerFull(profile: profile, archetype: archetype, recipe: recipe),
                    threeDaySplit(profile: profile, archetype: archetype, recipe: recipe),
                    pushPullLegs(profile: profile, archetype: archetype, recipe: recipe, twice: false)]
        case 4:
            return [upperLower(profile: profile, archetype: archetype, recipe: recipe)]
        case 6:
            return [pushPullLegs(profile: profile, archetype: archetype, recipe: recipe, twice: true)]
        default:
            return [pushPullLegsUpperLower(profile: profile, archetype: archetype, recipe: recipe)]
        }
    }

    private static func fullBody(days: Int, profile: ProfileSnapshot, archetype: TrainingProgramArchetype, recipe: ProgramRecipe) -> PlanSplitOption {
        let sessions = [
            ("full-squat", "Full Body · Squat & Press", ["squat", "bench", "row", "rdl", "ohp"]),
            ("full-hinge", "Full Body · Hinge & Pull", ["hinge", "incline-db", "pulldown", "bulgarian", "core"]),
            ("full-volume", "Full Body · Volume", ["leg-press", "cable-row", "bench", "hamstring-curl", "ohp"]),
            ("full-support", "Full Body · Technique", ["bulgarian", "incline-db", "row", "rdl", "arms"])
        ]
        return makeSplit(id: "full-body-\(days)", title: "Full Body", sessions: Array(sessions.prefix(days)),
                         profile: profile, archetype: archetype, recipe: recipe)
    }

    private static func twoDaySplit(
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype,
        recipe: ProgramRecipe
    ) -> PlanSplitOption {
        makeSplit(id: "two-day-upper-lower", title: "Upper / Lower", sessions: [
            ("upper", "Upper Body", ["bench", "row", "ohp", "pulldown", "arms"]),
            ("lower", "Lower Body", ["squat", "rdl", "bulgarian", "hamstring-curl", "calf"])
        ], profile: profile, archetype: archetype, recipe: recipe)
    }

    private static func threeDaySplit(
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype,
        recipe: ProgramRecipe
    ) -> PlanSplitOption {
        switch recipe.threeDayStyle {
        case .fullBody:
            return upperLowerFull(profile: profile, archetype: archetype, recipe: recipe)
        case .upperLowerFull:
            return upperLowerFull(profile: profile, archetype: archetype, recipe: recipe)
        case .priority:
            return priorityThreeDay(profile: profile, archetype: archetype, recipe: recipe)
        }
    }

    private static func upperLowerFull(profile: ProfileSnapshot, archetype: TrainingProgramArchetype, recipe: ProgramRecipe) -> PlanSplitOption {
        makeSplit(id: "upper-lower-full", title: "Upper / Lower / Full", sessions: [
            ("upper", "Upper", ["bench", "row", "ohp", "pulldown", "arms"]),
            ("lower", "Lower", ["squat", "rdl", "bulgarian", "hamstring-curl", "calf"]),
            ("full", "Full Body", ["leg-press", "incline-db", "cable-row", "hinge", "core"])
        ], profile: profile, archetype: archetype, recipe: recipe)
    }

    private static func priorityThreeDay(profile: ProfileSnapshot, archetype: TrainingProgramArchetype, recipe: ProgramRecipe) -> PlanSplitOption {
        let sessions: [(String, String, [String])]
        switch recipe.emphasis {
        case .upper:
            sessions = [
                ("priority", recipe.prioritySessionTitle, ["bench", "row", "ohp", "pulldown", "arms"]),
                ("lower", "Lower", ["squat", "rdl", "leg-press", "hamstring-curl", "calf"]),
                ("upper-volume", "Upper Volume", ["incline-db", "cable-row", "pulldown", "ohp", "arms"])
            ]
        case .lower:
            sessions = [
                ("priority", recipe.prioritySessionTitle, ["squat", "rdl", "bulgarian", "calf", "core"]),
                ("upper", "Upper", ["bench", "row", "ohp", "pulldown", "arms"]),
                ("lower-volume", "Lower Volume", ["hinge", "leg-press", "hamstring-curl", "bulgarian", "calf"])
            ]
        case .pull:
            sessions = [
                ("priority", recipe.prioritySessionTitle, ["pulldown", "row", "cable-row", "arms", "core"]),
                ("lower", "Lower", ["squat", "rdl", "leg-press", "hamstring-curl", "calf"]),
                ("pull-volume", "Pull Volume + Push", ["pulldown", "cable-row", "bench", "incline-db", "arms"])
            ]
        case .balanced:
            return upperLowerFull(profile: profile, archetype: archetype, recipe: recipe)
        }
        return makeSplit(id: "priority-three", title: recipe.threeDaySplitTitle, sessions: sessions, profile: profile, archetype: archetype, recipe: recipe)
    }

    private static func upperLower(profile: ProfileSnapshot, archetype: TrainingProgramArchetype, recipe: ProgramRecipe) -> PlanSplitOption {
        makeSplit(id: "upper-lower", title: "Upper / Lower", sessions: [
            ("upper-a", recipe.emphasis == .upper || recipe.emphasis == .pull ? recipe.prioritySessionTitle : "Upper Strength", ["bench", "row", "ohp", "pulldown", "arms"]),
            ("lower-a", recipe.emphasis == .lower ? recipe.prioritySessionTitle : "Lower Strength", ["squat", "rdl", "bulgarian", "calf", "core"]),
            ("upper-b", "Upper Volume", ["incline-db", "cable-row", "ohp", "pulldown", "arms"]),
            ("lower-b", "Lower Volume", ["hinge", "leg-press", "hamstring-curl", "bulgarian", "calf"])
        ], profile: profile, archetype: archetype, recipe: recipe)
    }

    private static func pushPullLegsUpperLower(profile: ProfileSnapshot, archetype: TrainingProgramArchetype, recipe: ProgramRecipe) -> PlanSplitOption {
        makeSplit(id: "ppl-upper-lower", title: "Push / Pull / Legs + Upper / Lower", sessions: [
            ("push", "Push", ["bench", "ohp", "incline-db", "triceps", "core"]),
            ("pull", "Pull", ["row", "pulldown", "cable-row", "biceps"]),
            ("legs", recipe.emphasis == .lower ? recipe.prioritySessionTitle : "Legs", ["squat", "rdl", "leg-press", "hamstring-curl", "calf"]),
            ("upper", recipe.emphasis == .upper ? recipe.prioritySessionTitle : "Upper", ["incline-db", "row", "ohp", "pulldown", "arms"]),
            ("lower", "Lower", ["hinge", "bulgarian", "leg-press", "hamstring-curl", "calf"])
        ], profile: profile, archetype: archetype, recipe: recipe)
    }

    private static func pushPullLegs(profile: ProfileSnapshot, archetype: TrainingProgramArchetype, recipe: ProgramRecipe, twice: Bool) -> PlanSplitOption {
        var sessions: [(String, String, [String])] = [
            ("push-strength", "Push Strength", ["bench", "ohp", "incline-db", "triceps"]),
            ("pull-strength", "Pull Strength", ["row", "pulldown", "cable-row", "biceps"]),
            ("legs-strength", "Legs Strength", ["squat", "rdl", "bulgarian", "calf"])
        ]
        if twice {
            sessions += [
                ("push-volume", "Push Volume", ["incline-db", "ohp", "bench", "triceps"]),
                ("pull-volume", "Pull Volume", ["pulldown", "cable-row", "row", "biceps"]),
                ("legs-volume", "Legs Volume", ["leg-press", "hinge", "hamstring-curl", "calf"])
            ]
        }
        return makeSplit(id: "push-pull-legs", title: "Push / Pull / Legs", sessions: sessions,
                         profile: profile, archetype: archetype, recipe: recipe)
    }

    private static func makeSplit(
        id: String,
        title: String,
        sessions: [(String, String, [String])],
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype,
        recipe: ProgramRecipe
    ) -> PlanSplitOption {
        let prefixedID = "\(recipe.id.rawValue)-\(id)"
        return PlanSplitOption(
            id: prefixedID,
            title: title,
            sessions: sessions.enumerated().map { sessionIndex, session in
                let (sessionID, sessionTitle, slotIDs) = session
                let limit = recipe.maximumExercises(sessionMinutes: profile.gymSessionMinutes)
                var orderedSlots = Array(recipe.ordered(recipe.specializedSlots(slotIDs)).prefix(limit))
                let shoulderFocus = profile.anatomyPriorities[.shoulders].map { $0 != .maintain } == true
                    && profile.equipment != [.bodyweight]
                if shoulderFocus, (sessionID.contains("volume") || sessionID.hasSuffix("-b")),
                   let press = orderedSlots.firstIndex(of: "ohp") {
                    orderedSlots[press] = "lateral-raise"
                }
                if orderedSlots.count < limit,
                   let extra = focusSlot(profile: profile, existing: orderedSlots, sessionID: sessionID, index: sessionIndex) {
                    orderedSlots.append(extra)
                }
                if profile.equipment == [.bodyweight], orderedSlots.contains("pulldown") {
                    // The assisted pull already trains elbow flexion in this setup.
                    orderedSlots.removeAll { $0 == "biceps" }
                }
                // Limited setups have one reviewed weighted hinge (or one floor bridge).
                // Keep its sets productive instead of requesting duplicate variants.
                if !profile.equipment.contains(.fullGym) {
                    var hasHinge = false
                    orderedSlots = orderedSlots.filter { slot in
                        guard ["hinge", "rdl"].contains(slot) else { return true }
                        defer { hasHinge = true }
                        return !hasHinge
                    }
                }
                return PlanSessionBlueprint(
                    id: "\(recipe.id.rawValue)-\(sessionID)",
                    title: sessionTitle,
                    slots: orderedSlots.enumerated().map { index, legacyID in
                        movementSlot(
                            id: "\(recipe.id.rawValue)-\(sessionID)-\(index)-\(legacyID)",
                            legacyID: legacyID,
                            profile: profile,
                            archetype: archetype,
                            recipe: recipe,
                            isVolumeSession: sessionID.contains("volume") || sessionID.hasSuffix("-b")
                        )
                    }
                )
            }
        )
    }

    /// A focus target also needs exercise capacity; increasing a target alone
    /// cannot change a template whose existing exercises are already capped.
    private static func focusSlot(profile: ProfileSnapshot, existing: [String], sessionID: String, index: Int) -> String? {
        if profile.anatomyPriorities[.shoulders].map({ $0 != .maintain }) == true,
           profile.equipment != [.bodyweight], existing.contains(where: { ["ohp", "lateral-raise"].contains($0) }) {
            if sessionID.hasPrefix("pull") { return "rear-delt" }
            return existing.contains("lateral-raise") && !sessionID.hasPrefix("push") ? "rear-delt" : "lateral-raise"
        }
        let priorities = profile.anatomyPriorities.filter { $0.value != .maintain }
            .sorted { $0.key.rawValue < $1.key.rawValue }.map(\.key)
        guard !priorities.isEmpty else { return nil }
        let rotated = Array(priorities.dropFirst(index % priorities.count)) + Array(priorities.prefix(index % priorities.count))
        let existingPatterns = Set(existing.flatMap { slotDefinition($0, equipment: profile.equipment).patterns })
        let upper: Set<ExerciseMovementPattern> = [.horizontalPush, .verticalPush, .horizontalPull, .verticalPull, .armAccessory, .shoulderAbduction, .rearDelt]
        let lower: Set<ExerciseMovementPattern> = [.squat, .hinge, .singleLeg, .kneeFlexion, .calfRaise]
        let additions = rotated.flatMap { region -> [String] in
            switch region {
            case .chest: ["incline-db", "bench"]
            case .back: ["cable-row", "pulldown", "row"]
            case .shoulders: profile.equipment == [.bodyweight] ? ["ohp"] : ["lateral-raise", "rear-delt", "ohp"]
            case .arms: ["arms"]
            case .quads: ["leg-press", "bulgarian"]
            case .hamstrings: ["hamstring-curl", "rdl"]
            case .glutes: ["bulgarian", "hinge"]
            case .calves: ["calf"]
            case .core: ["core"]
            }
        }
        return additions.first { id in
            guard !existing.contains(id) else { return false }
            let patterns = Set(slotDefinition(id, equipment: profile.equipment).patterns)
            if !patterns.isDisjoint(with: upper), existingPatterns.isDisjoint(with: upper) { return false }
            if !patterns.isDisjoint(with: lower), existingPatterns.isDisjoint(with: lower) { return false }
            if sessionID.hasPrefix("push"), !patterns.isDisjoint(with: [.horizontalPull, .verticalPull, .rearDelt]) { return false }
            if sessionID.hasPrefix("pull"), !patterns.isDisjoint(with: [.horizontalPush, .verticalPush, .shoulderAbduction]) { return false }
            return true
        }
    }

    private static func movementSlot(
        id: String,
        legacyID: String,
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype,
        recipe: ProgramRecipe,
        isVolumeSession: Bool
    ) -> PlanMovementSlot {
        let definition = slotDefinition(legacyID, equipment: profile.equipment)
        var prescription = recipe.adjusted(
            slotPrescription(
            definition: definition,
            profile: profile,
            archetype: archetype
            ),
            slotID: legacyID
        )
        if isVolumeSession, definition.category == "Strength" {
            prescription.minimumReps = max(prescription.minimumReps, 8)
            prescription.maximumReps = prescription.minimumReps
        }

        return PlanMovementSlot(
            id: id,
            legacySlotID: legacyID,
            acceptedPatterns: definition.patterns,
            targetMuscles: definition.muscles,
            prescribedSets: prescription.sets,
            minimumReps: prescription.minimumReps,
            maximumReps: prescription.maximumReps,
            targetRepsInReserve: prescription.repsInReserve,
            role: recipe.role(for: legacyID),
            loadBasis: definition.loadBasis,
            progressionIncrementPounds: definition.increment,
            estimatedMinutes: TrainingRestPolicy.minutes(sets: prescription.sets, reps: prescription.maximumReps,
                patterns: definition.patterns),
            restSeconds: TrainingRestPolicy.seconds(reps: prescription.maximumReps, patterns: definition.patterns)
        )
    }

    private static func defaultProgram(for profile: ProfileSnapshot) -> TrainingProgramID {
        if profile.goal == .cut { return .leanStrength }
        if profile.experience == .beginner { return .foundations }
        return .controlledBuild
    }

    private static func defaultProgram(for archetype: TrainingProgramArchetype) -> TrainingProgramID {
        switch archetype {
        case .liftingFoundations: .foundations
        case .leanStrength: .leanStrength
        case .controlledBulk: .controlledBuild
        case .muscleBuilder: .hypertrophyBuilder
        case .strengthBuilder: .strengthBase
        case .returnToLifting: .returnToLifting
        case .bodyRecomposition: .bodyRecomp
        case .consistency: .consistency
        }
    }

    private static func slotPrescription(
        definition: SlotDefinition,
        profile: ProfileSnapshot,
        archetype: TrainingProgramArchetype
    ) -> SlotPrescription {
        var sets = definition.sets
            + WorkoutPlanner.resolvedTrainingDemand(for: profile).perExerciseSetAdjustment
        var repsInReserve = 2

        switch archetype {
        case .liftingFoundations:
            sets = 2
            repsInReserve = 4

        case .leanStrength:
            if definition.category == "Accessory" { sets -= 1 }
            repsInReserve = definition.category == "Strength" ? 3 : 2

        case .controlledBulk:
            if definition.category != "Strength" { sets += 1 }

        case .muscleBuilder:
            if definition.category != "Strength" { sets += 1 }
            if definition.category == "Accessory" {
                repsInReserve = 1
            }

        case .strengthBuilder:
            if definition.category == "Strength" {
                sets = 3
                repsInReserve = 2
            } else if definition.category == "Hypertrophy" {
                sets = min(sets, 3)
            }

        case .returnToLifting:
            sets = 2
            repsInReserve = 4

        case .bodyRecomposition:
            sets = min(max(sets, 2), 3)

        case .consistency:
            sets = 2
            repsInReserve = 3
        }

        if profile.goal == .cut, definition.category == "Accessory" {
            sets -= 1
        }

        // Wire fields stay compatible with saved plans; new prescriptions contain
        // one exact target, not a range the user must interpret.
        let target: Int
        switch definition.category {
        case "Accessory": target = 12
        case "Strength": target = archetype == .strengthBuilder ? 5 : 8
        default: target = 10
        }
        if profile.experience == .beginner { repsInReserve = max(repsInReserve, 3) }
        return SlotPrescription(
            sets: min(max(sets, 2), 4),
            minimumReps: target,
            maximumReps: target,
            repsInReserve: repsInReserve
        )
    }

    private static func slotDefinition(_ id: String, equipment: Set<EquipmentAccess>) -> SlotDefinition {
        if !equipment.contains(.fullGym), !equipment.contains(.bodyweight) {
            if id == "pulldown" { return SlotDefinition([.horizontalPull], ["middle back", "lats"], 3, 10, 12, .perHand, 2.5, "Hypertrophy") }
            if id == "hamstring-curl" { return SlotDefinition([.hinge], ["hamstrings", "glutes"], 2, 12, 15, .bodyweight, 0, "Accessory") }
        }
        if equipment == [.bodyweight], id == "leg-press" { return SlotDefinition([.singleLeg], ["quadriceps", "glutes"], 2, 10, 12, .bodyweight, 0, "Hypertrophy") }
        if equipment == [.bodyweight], id == "biceps" { return SlotDefinition([.verticalPull], ["biceps", "lats"], 2, 8, 10, .bodyweight, 0, "Accessory") }
        return switch id {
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
        case "lateral-raise": SlotDefinition([.shoulderAbduction], ["shoulders"], 3, 12, 15, .perHand, 2.5, "Accessory")
        case "rear-delt": SlotDefinition([.rearDelt], ["shoulders"], 3, 12, 15, .perHand, 2.5, "Accessory")
        case "pulldown": SlotDefinition([.verticalPull], ["lats", "biceps"], 3, 8, 12, .total, 5, "Hypertrophy")
        case "squat": SlotDefinition([.squat], ["quadriceps", "glutes"], 4, 4, 6, .total, 10, "Strength")
        case "leg-press": SlotDefinition([.squat], ["quadriceps", "glutes"], 3, 8, 12, .total, 10, "Hypertrophy")
        case "rdl", "hinge": SlotDefinition([.hinge], ["hamstrings", "glutes"], 3, 6, 8, .total, 10, "Strength")
        case "bulgarian": SlotDefinition([.singleLeg], ["quadriceps", "glutes"], 3, 8, 10, .perHand, 2.5, "Hypertrophy")
        case "hamstring-curl": SlotDefinition([.kneeFlexion], ["hamstrings"], 3, 10, 15, .total, 5, "Accessory")
        case "calf": SlotDefinition([.calfRaise], ["calves"], 3, 10, 15, .total, 5, "Accessory")
        case "core": SlotDefinition([.core], ["abdominals"], 3, 10, 15, .total, 5, "Accessory")
        case "arms": SlotDefinition([.armAccessory], ["biceps", "triceps"], 3, 10, 15, .total, 5, "Accessory")
        case "biceps": SlotDefinition([.armAccessory], ["biceps"], 3, 12, 12, .total, 5, "Accessory")
        case "triceps": SlotDefinition([.armAccessory], ["triceps"], 3, 12, 12, .total, 5, "Accessory")
        default: SlotDefinition([.core], ["abdominals"], 3, 8, 12, .total, 5, "Accessory")
        }
    }

    private static func mondayFirst(_ days: Set<Int>) -> [Int] {
        [2, 3, 4, 5, 6, 7, 1].filter(days.contains)
    }
}

/// Transparent product policy, not a claim that a split has a proven optimal score.
/// Credit compounds fractionally so pressing is not counted as a full chest,
/// shoulder AND triceps set. Evaluate the dose that will actually be delivered.
enum WeeklyProgramDesigner {
    static func credits(for slot: PlanMovementSlot) -> [MuscleRegion: Double] {
        switch slot.legacySlotID {
        case "bench", "incline-db": [.chest: 1, .shoulders: 0.5, .arms: 0.5]
        case "row", "cable-row", "pulldown": [.back: 1, .arms: 0.5]
        case "ohp": [.shoulders: 1, .arms: 0.5]
        case "lateral-raise", "rear-delt": [.shoulders: 1]
        case "squat", "leg-press", "bulgarian": [.quads: 1, .glutes: 0.5]
        case "rdl", "hinge": [.hamstrings: 1, .glutes: 1]
        case "hamstring-curl": slot.acceptedPatterns == [.hinge] ? [.hamstrings: 0.5, .glutes: 1] : [.hamstrings: 1]
        case "calf": [.calves: 1]
        case "core": [.core: 1]
        case "arms", "biceps", "triceps": [.arms: 1]
        default: [:]
        }
    }

    static func weeklySets(_ sessions: [PlanSessionBlueprint]) -> [MuscleRegion: Double] {
        var totals: [MuscleRegion: Double] = [:]
        for slot in sessions.flatMap(\.slots) {
            for (muscle, credit) in credits(for: slot) {
                totals[muscle, default: 0] += Double(slot.prescribedSets) * credit
            }
        }
        return totals
    }

    static func select(candidates: [PlanSplitOption], profile: ProfileSnapshot, targetSets: Int,
                       blocks: [PlanBlockBlueprint]) -> PlanSplitOption {
        let days = [2, 3, 4, 5, 6, 7, 1].filter(profile.preferredTrainingWeekdays.contains)
        let foundation: [MuscleRegion] = [.chest, .back, .quads, .hamstrings, .glutes, .shoulders]
        let major = foundation + [MuscleRegion.arms, .calves, .core].filter {
            (profile.anatomyPriorities[$0]?.extraWeeklySets ?? 0) > 0
        }
        func target(_ muscle: MuscleRegion) -> Double {
            Double(targetSets + (profile.anatomyPriorities[muscle]?.extraWeeklySets ?? 0))
        }
        func volumeCost(_ sessions: [PlanSessionBlueprint], scale: Double = 1) -> Double {
            let totals = weeklySets(sessions)
            return major.reduce(0) { cost, muscle in
                let goal = target(muscle) * scale
                let dose = totals[muscle, default: 0]
                let priority = 1 + Double(profile.anatomyPriorities[muscle]?.extraWeeklySets ?? 0) * 0.4
                return cost + priority * (pow(max(goal - dose, 0), 2) + 1.5 * pow(max(dose - goal * 1.3, 0), 2))
            }
        }
        func score(_ split: PlanSplitOption) -> Double {
            var cost = 0.0
            for block in blocks {
                let sessions = split.sessions.map {
                    ProgramDoseCompiler.session($0, block: block, minutes: profile.gymSessionMinutes, experience: profile.experience)
                }
                let scale = block.isRecovery ? 0.55 : block.kind == .onRamp ? 0.7 : 1.0
                var blockCost = volumeCost(sessions, scale: scale)
                let doses = sessions.map { weeklySets([$0]) }
                for muscle in major {
                    let exposures = doses.filter { $0[muscle, default: 0] >= 1.5 }.count
                    // Two useful exposures are a planning preference, not a ban on once/week.
                    blockCost += Double(max(min(days.count, 2) - exposures, 0)) * 14
                    for index in doses.indices where days.count == doses.count {
                        let next = (index + 1) % doses.count
                        let gap = (days[next] - days[index] + 7) % 7
                        if gap == 1 {
                            let overlap = min(doses[index][muscle, default: 0], doses[next][muscle, default: 0])
                            blockCost += overlap * (profile.experience == .beginner ? 10 : 7)
                        }
                    }
                }
                // Long plans count each delivered week, not each block equally.
                cost += blockCost * Double(block.weekEnd - block.weekStart + 1)
            }
            return cost
        }

        var best = candidates[0]
        var bestCost = Double.infinity
        for candidate in candidates {
            var allocated = candidate
            // Start with repeatable doses; allocate extra sets where they close a
            // weekly deficit, never via a per-screen anatomy mutation afterwards.
            for s in allocated.sessions.indices {
                for e in allocated.sessions[s].slots.indices {
                    allocated.sessions[s].slots[e].prescribedSets = 2
                }
            }
            for _ in 0..<60 {
                let oldCost = volumeCost(allocated.sessions)
                var addition: (Int, Int)?
                var improvement = 0.0
                for s in allocated.sessions.indices {
                    for e in allocated.sessions[s].slots.indices {
                        let slot = allocated.sessions[s].slots[e]
                        guard slot.prescribedSets < (profile.experience == .beginner ? 3 : 4) else { continue }
                        var trial = allocated.sessions
                        trial[s].slots[e].prescribedSets += 1
                        let duration = trial[s].slots.reduce(5) { $0 + ProgramDoseCompiler.minutes(for: $1) }
                        guard duration <= profile.gymSessionMinutes else { continue }
                        let gain = oldCost - volumeCost(trial)
                        if gain > improvement + 0.001 { improvement = gain; addition = (s, e) }
                    }
                }
                guard let (s, e) = addition else { break }
                allocated.sessions[s].slots[e].prescribedSets += 1
            }
            for s in allocated.sessions.indices {
                for e in allocated.sessions[s].slots.indices {
                    allocated.sessions[s].slots[e].estimatedMinutes = ProgramDoseCompiler.minutes(for: allocated.sessions[s].slots[e])
                }
            }
            // Match session order to actual weekdays, including Sunday-to-Monday.
            // Enumerate all orders for short schedules; preserve alternating split
            // structure with rotations/reversals for longer schedules.
            let orders: [[PlanSessionBlueprint]]
            if allocated.sessions.count <= 4 {
                orders = permutations(allocated.sessions)
            } else {
                let source = allocated.sessions
                orders = source.indices.flatMap { offset -> [[PlanSessionBlueprint]] in
                    let rotated = Array(source[offset...] + source[..<offset])
                    return [rotated, Array(rotated.reversed())]
                }
            }
            for order in orders {
                var option = allocated
                option.sessions = order
                let cost = score(option)
                if cost < bestCost - 0.001 { bestCost = cost; best = option }
            }
        }
        let totals = weeklySets(best.sessions)
        let coverage = major.map { "\($0.title.lowercased()) \(Int(totals[$0, default: 0].rounded()))" }.joined(separator: ", ")
        best.designReason = "\(profile.goal == .cut ? "Preserve strength with recoverable volume." : "Build from repeatable work and logged performance.") \(best.title) fits your \(days.count) training days and \(profile.gymSessionMinutes)-minute sessions. Compared weekly muscle coverage, goal-focused volume and recovery spacing across every block. Base weekly set equivalents: \(coverage). Compound assistance counts fractionally; opening and recovery weeks use less work."
        return best
    }

    private static func permutations<T>(_ values: [T]) -> [[T]] {
        guard values.count > 1 else { return [values] }
        return values.indices.flatMap { index in
            var rest = values
            let first = rest.remove(at: index)
            return permutations(rest).map { [first] + $0 }
        }
    }
}

enum TrainingRestPolicy {
    static func seconds(reps: Int, patterns: [ExerciseMovementPattern]) -> Int {
        let accessories: Set<ExerciseMovementPattern> = [.armAccessory, .shoulderAbduction, .rearDelt, .core, .calfRaise, .kneeFlexion]
        if !Set(patterns).isDisjoint(with: accessories) { return 90 }
        return reps <= 6 ? 180 : 120
    }

    static func minutes(sets: Int, reps: Int, patterns: [ExerciseMovementPattern]) -> Int {
        let work = max(30, reps * 3) * (patterns.contains(.singleLeg) ? 2 : 1)
        return Int(ceil(Double(sets * work + max(sets - 1, 0) * seconds(reps: reps, patterns: patterns)) / 60)) + 1
    }
}

enum ProgramDoseCompiler {
    static func minutes(for slot: PlanMovementSlot) -> Int {
        TrainingRestPolicy.minutes(sets: slot.prescribedSets, reps: slot.maximumReps, patterns: slot.acceptedPatterns)
    }

    static func session(_ source: PlanSessionBlueprint, block: PlanBlockBlueprint, minutes budget: Int,
                        experience: TrainingExperience) -> PlanSessionBlueprint {
        var session = source
        session.slots = source.slots.map { source in
            var slot = source
            let delta = slot.role == .anchor ? block.anchorSetDelta : block.supportSetDelta
            // A novice's build block restores the base budget rather than adding
            // sets to every exercise immediately after an introductory fortnight.
            slot.prescribedSets = min(max(slot.prescribedSets + (experience == .beginner ? min(delta, 0) : delta), block.isRecovery ? 1 : 2), 5)
            slot.minimumReps = max(slot.minimumReps + block.repDelta, 2)
            if !Set(slot.acceptedPatterns).isDisjoint(with: [.shoulderAbduction, .rearDelt]) { slot.minimumReps = max(slot.minimumReps, 12) }
            slot.maximumReps = slot.minimumReps
            slot.restSeconds = TrainingRestPolicy.seconds(reps: slot.maximumReps, patterns: slot.acceptedPatterns)
            slot.targetRepsInReserve = slot.targetRepsInReserve.map {
                min(max($0 + block.rirDelta, experience == .beginner ? 3 : 2), 5)
            }
            slot.estimatedMinutes = minutes(for: slot)
            return slot
        }
        while session.slots.reduce(5, { $0 + $1.estimatedMinutes }) > budget {
            let index = session.slots.indices.reversed().first { session.slots[$0].role != .anchor && session.slots[$0].prescribedSets > 2 }
                ?? session.slots.indices.reversed().first { session.slots[$0].prescribedSets > 2 }
            guard let index else { break }
            session.slots[index].prescribedSets -= 1
            session.slots[index].estimatedMinutes = minutes(for: session.slots[index])
        }
        return session
    }
}

private enum ProgramEmphasis {
    case balanced
    case upper
    case lower
    case pull
}

private enum ThreeDaySplitStyle {
    case fullBody
    case upperLowerFull
    case priority
}

private enum ProgramRecoveryStyle {
    case rampOnly
    case standard
    case highFatigue
}

private struct ProgramRecipe {
    var id: TrainingProgramID
    var defaultDurationWeeks: Int
    var emphasis: ProgramEmphasis
    var threeDayStyle: ThreeDaySplitStyle
    var anchorSlots: Set<String>
    var signatureSlots: Set<String>
    var priorityOrder: [String]
    var recoveryStyle: ProgramRecoveryStyle
    var prioritySessionTitle: String
    var threeDaySplitTitle: String
    var promise: String

    var archetype: TrainingProgramArchetype { id.archetype }

    var focusMuscles: [MuscleRegion] {
        switch id {
        case .lowerBodyGlutes: [.glutes, .quads, .hamstrings]
        case .upperBodyBuilder: [.chest, .back, .shoulders]
        case .backWidth, .pullUpProject: [.back]
        case .chestShouldersArms: [.chest, .shoulders, .arms]
        case .benchBuilder: [.chest]
        case .squatBuilder: [.quads]
        case .deadliftBuilder: [.hamstrings, .glutes]
        default: []
        }
    }

    func weeklySetTarget(profile: ProfileSnapshot, base: Int) -> Int {
        if profile.experience == .beginner || id == .returnToLifting { return 6 }
        let target: Int
        switch id {
        case .foundations, .consistency, .express30, .travelStrength, .strongForLife: target = 6
        case .leanStrength, .strengthBase, .weekendStrength, .machineConfidence,
             .homeStrength, .dumbbellOnly, .athleticStrengthPower: target = 8
        case .highVolumeHypertrophy: target = profile.experience == .advanced ? 14 : 12
        case .lowerBodyGlutes, .upperBodyBuilder, .backWidth, .chestShouldersArms,
             .benchBuilder, .squatBuilder, .deadliftBuilder, .pullUpProject: target = 8
        default: target = 10
        }
        return profile.goal == .cut ? min(target, base, 8) : target
    }

    func specializedSlots(_ slots: [String]) -> [String] {
        // Repeat the priority movement on a second exposure, with a lighter rep
        // target on volume days. Preserve complementary patterns and uniqueness.
        let mapped = slots.map { slot -> String in
            switch id {
            case .benchBuilder where slot == "incline-db": return "bench"
            case .squatBuilder where slot == "leg-press": return "squat"
            default: return slot
            }
        }
        var seen = Set<String>()
        return mapped.filter { seen.insert($0).inserted }
    }

    func trainingWeekdays(from selected: Set<Int>) -> Set<Int> {
        guard id == .weekendStrength, selected.count > 2 else { return selected }
        let weekend = [7, 1].filter(selected.contains)
        let fallback = [2, 3, 4, 5, 6].filter { selected.contains($0) && !weekend.contains($0) }
        return Set((weekend + fallback).prefix(2))
    }

    func sessionMinutes(from selected: Int) -> Int {
        id == .express30 ? 30 : selected
    }

    func maximumExercises(sessionMinutes: Int) -> Int {
        sessionMinutes <= 30 ? 4 : (sessionMinutes <= 45 ? 5 : 6)
    }

    func equipment(from selected: Set<EquipmentAccess>) -> Set<EquipmentAccess> {
        switch id {
        case .dumbbellOnly:
            [.dumbbells]
        case .homeStrength, .travelStrength:
            selected.contains(.dumbbells) ? [.dumbbells] : [.bodyweight]
        default:
            selected
        }
    }

    func adjusted(_ prescription: SlotPrescription, slotID: String) -> SlotPrescription {
        var result = prescription
        let role = role(for: slotID)

        switch id {
        case .highVolumeHypertrophy:
            if role != .anchor { result.sets += 1 }
        case .powerbuilding:
            if role == .anchor { result.sets += 1 }
        case .squatBuilder, .benchBuilder, .deadliftBuilder:
            if role == .anchor { result.sets += 1 }
        case .pullUpProject:
            if slotID == "pulldown" { result.sets += 1 }
        case .lowerBodyGlutes, .upperBodyBuilder, .backWidth, .chestShouldersArms:
            if role == .signature { result.sets += 1 }
        case .weekendStrength:
            if role == .anchor { result.sets += 1 }
        case .dumbbellOnly, .homeStrength, .travelStrength:
            result.minimumReps += 2
            result.maximumReps += 2
        case .machineConfidence:
            result.repsInReserve += 1
        case .athleticStrengthPower:
            if role == .anchor {
                result.minimumReps = max(result.minimumReps - 1, 2)
                result.maximumReps = max(result.maximumReps - 1, result.minimumReps)
            }
        case .strongForLife:
            result.minimumReps += 2
            result.maximumReps += 2
            result.repsInReserve += 1
        case .foundations, .leanStrength, .controlledBuild, .hypertrophyBuilder,
             .strengthBase, .returnToLifting, .bodyRecomp, .consistency, .express30:
            break
        }

        result.sets = min(max(result.sets, 2), 5)
        result.repsInReserve = min(max(result.repsInReserve, 1), 5)
        return result
    }

    func role(for slotID: String) -> PlanExerciseRole {
        if anchorSlots.contains(slotID) { return .anchor }
        if signatureSlots.contains(slotID) { return .signature }
        return .support
    }

    func ordered(_ slotIDs: [String]) -> [String] {
        slotIDs.enumerated().sorted { lhs, rhs in
            let leftRank = priorityOrder.firstIndex(of: lhs.element) ?? .max
            let rightRank = priorityOrder.firstIndex(of: rhs.element) ?? .max
            return leftRank == rightRank ? lhs.offset < rhs.offset : leftRank < rightRank
        }.map(\.element)
    }
}

private enum ProgramRecipeCatalog {
    static func recipe(for id: TrainingProgramID) -> ProgramRecipe {
        ProgramRecipe(
            id: id,
            defaultDurationWeeks: defaultDuration(for: id),
            emphasis: emphasis(for: id),
            threeDayStyle: threeDayStyle(for: id),
            anchorSlots: anchors(for: id),
            signatureSlots: signatures(for: id),
            priorityOrder: priorityOrder(for: id),
            recoveryStyle: recoveryStyle(for: id),
            prioritySessionTitle: priorityTitle(for: id),
            threeDaySplitTitle: threeDayTitle(for: id),
            promise: promise(for: id)
        )
    }

    private static func defaultDuration(for id: TrainingProgramID) -> Int {
        switch id {
        case .returnToLifting, .express30: 6
        case .foundations, .squatBuilder, .benchBuilder, .deadliftBuilder,
             .pullUpProject, .consistency, .weekendStrength, .dumbbellOnly,
             .homeStrength, .machineConfidence, .travelStrength: 8
        default: 12
        }
    }

    private static func emphasis(for id: TrainingProgramID) -> ProgramEmphasis {
        switch id {
        case .lowerBodyGlutes, .squatBuilder, .deadliftBuilder: .lower
        case .upperBodyBuilder, .benchBuilder, .chestShouldersArms, .powerbuilding: .upper
        case .backWidth, .pullUpProject: .pull
        default: .balanced
        }
    }

    private static func threeDayStyle(for id: TrainingProgramID) -> ThreeDaySplitStyle {
        switch id {
        case .foundations, .returnToLifting, .consistency, .express30,
             .weekendStrength, .dumbbellOnly, .homeStrength, .machineConfidence,
             .travelStrength, .strongForLife:
            .fullBody
        case .controlledBuild, .hypertrophyBuilder, .bodyRecomp,
             .highVolumeHypertrophy, .lowerBodyGlutes, .upperBodyBuilder,
             .backWidth, .chestShouldersArms:
            .upperLowerFull
        case .leanStrength, .strengthBase, .powerbuilding, .squatBuilder,
             .benchBuilder, .deadliftBuilder, .pullUpProject, .athleticStrengthPower:
            .priority
        }
    }

    private static func anchors(for id: TrainingProgramID) -> Set<String> {
        switch id {
        case .squatBuilder: ["squat"]
        case .benchBuilder: ["bench"]
        case .deadliftBuilder: ["hinge", "rdl"]
        case .pullUpProject, .backWidth: ["pulldown"]
        case .lowerBodyGlutes: ["hinge", "bulgarian"]
        case .upperBodyBuilder, .chestShouldersArms: ["bench", "row"]
        case .athleticStrengthPower: ["squat", "hinge"]
        case .powerbuilding: ["squat", "bench", "hinge"]
        case .strengthBase, .leanStrength: ["squat", "bench", "row", "hinge"]
        default: ["squat", "bench", "row", "hinge"]
        }
    }

    private static func signatures(for id: TrainingProgramID) -> Set<String> {
        switch id {
        case .lowerBodyGlutes: ["bulgarian", "leg-press"]
        case .upperBodyBuilder: ["ohp", "arms"]
        case .backWidth, .pullUpProject: ["cable-row", "row"]
        case .chestShouldersArms, .benchBuilder: ["incline-db", "arms"]
        case .squatBuilder: ["bulgarian", "leg-press"]
        case .deadliftBuilder: ["hamstring-curl", "row"]
        case .athleticStrengthPower: ["bulgarian", "core"]
        case .machineConfidence: ["leg-press", "hamstring-curl"]
        case .highVolumeHypertrophy: ["arms", "calf"]
        default: ["core", "arms", "calf"]
        }
    }

    private static func priorityOrder(for id: TrainingProgramID) -> [String] {
        if id == .benchBuilder { return ["bench", "row", "incline-db", "ohp", "pulldown", "arms"] }
        if id == .squatBuilder { return ["squat", "rdl", "bulgarian", "leg-press", "hamstring-curl"] }
        if id == .deadliftBuilder { return ["hinge", "rdl", "row", "squat", "hamstring-curl"] }
        return switch emphasis(for: id) {
        case .upper: ["bench", "incline-db", "row", "ohp", "pulldown", "arms"]
        case .lower: ["squat", "hinge", "rdl", "bulgarian", "leg-press", "hamstring-curl"]
        case .pull: ["pulldown", "row", "cable-row", "hinge", "arms"]
        case .balanced: ["squat", "bench", "hinge", "row"]
        }
    }

    private static func recoveryStyle(for id: TrainingProgramID) -> ProgramRecoveryStyle {
        switch id {
        case .foundations, .returnToLifting, .consistency, .express30,
             .dumbbellOnly, .homeStrength, .machineConfidence, .travelStrength,
             .strongForLife:
            .rampOnly
        case .highVolumeHypertrophy, .powerbuilding, .squatBuilder, .benchBuilder,
             .deadliftBuilder, .athleticStrengthPower:
            .highFatigue
        default:
            .standard
        }
    }

    private static func priorityTitle(for id: TrainingProgramID) -> String {
        switch id {
        case .squatBuilder: "Squat Priority"
        case .benchBuilder: "Bench Priority"
        case .deadliftBuilder: "Deadlift Priority"
        case .pullUpProject: "Pull-Up Priority"
        case .lowerBodyGlutes: "Glute & Lower Priority"
        case .upperBodyBuilder: "Upper Body Priority"
        case .backWidth: "Back Width Priority"
        case .chestShouldersArms: "Pressing & Arms Priority"
        case .athleticStrengthPower: "Power Priority"
        case .powerbuilding: "Primary Lifts"
        default: "Priority Strength"
        }
    }

    private static func threeDayTitle(for id: TrainingProgramID) -> String {
        switch threeDayStyle(for: id) {
        case .fullBody: "Upper / Lower / Full"
        case .upperLowerFull: "Upper / Lower / Full"
        case .priority:
            switch emphasis(for: id) {
            case .upper: "Upper / Lower / Upper"
            case .lower: "Lower / Upper / Lower"
            case .pull: "Pull / Lower / Upper"
            case .balanced: "Upper / Lower / Full"
            }
        }
    }

    private static func promise(for id: TrainingProgramID) -> String {
        switch id {
        case .foundations: "Learn the main movement patterns, then earn more work."
        case .leanStrength: "Protect heavy strength while the calorie deficit does its job."
        case .controlledBuild: "Build recoverable volume before pushing harder growth work."
        case .hypertrophyBuilder: "Accumulate balanced muscle-building work with deliberate variation."
        case .strengthBase: "Turn repeatable technique into heavier, lower-rep strength work."
        case .returnToLifting: "Rebuild tolerance before chasing previous numbers."
        case .bodyRecomp: "Progress strength and muscle without outrunning recovery."
        case .consistency: "Make training repeatable, then add one demand at a time."
        case .powerbuilding: "Keep the primary lifts heavy while building supporting muscle."
        case .highVolumeHypertrophy: "Earn higher volume through staged accumulation and recovery."
        case .squatBuilder: "Practice the squat first and strengthen its limiting patterns."
        case .benchBuilder: "Bench consistently and build the pressing musculature around it."
        case .deadliftBuilder: "Build pulling strength without letting hinge fatigue run the week."
        case .pullUpProject: "Progress vertical pulling strength, back volume, and control."
        case .express30: "Progress the essential work inside a strict thirty-minute budget."
        case .weekendStrength: "Concentrate balanced strength work into two recoverable sessions."
        case .dumbbellOnly: "Progress every major pattern with stable dumbbell anchors."
        case .homeStrength: "Create progressive overload with the equipment available at home."
        case .machineConfidence: "Build confidence and effort on stable machine-based patterns."
        case .travelStrength: "Maintain anchors and rotate practical work around changing equipment."
        case .lowerBodyGlutes: "Prioritize glutes and legs while maintaining upper-body strength."
        case .upperBodyBuilder: "Prioritize upper-body volume with enough lower-body maintenance."
        case .backWidth: "Prioritize vertical pulls, rows, and rear-body support work."
        case .chestShouldersArms: "Prioritize pressing and arm volume without abandoning balance."
        case .athleticStrengthPower: "Build force first, then express it with faster intent."
        case .strongForLife: "Build durable strength with joint-friendly, repeatable work."
        }
    }
}

private enum ProgramBlockCompiler {
    static func makeBlocks(
        durationWeeks: Int,
        recipe: ProgramRecipe,
        experience: TrainingExperience,
        goal: GoalType,
        openingRampWeeks: Int?
    ) -> [PlanBlockBlueprint] {
        let duration = max(durationWeeks, 1)
        let shouldRecover = duration >= 8 && (
            recipe.recoveryStyle == .highFatigue
                || (recipe.recoveryStyle == .standard && experience != .beginner)
        )

        var ranges: [(ProgramBlockKind, Int)] = []
        var remainingWeeks = duration
        var cycleIndex = 0
        let maximumCycleLength = shouldRecover ? 12 : 11

        while remainingWeeks > 0 {
            let cycleLength = min(remainingWeeks, maximumCycleLength)
            let openingKind: ProgramBlockKind = cycleIndex == 0 ? .onRamp : .foundation
            guard cycleLength > 2 else {
                ranges.append((openingKind, cycleLength))
                break
            }

            let defaultOpeningLength = cycleIndex == 0 ? 2 : 1
            let requestedOpeningLength = cycleIndex == 0
                ? openingRampWeeks ?? defaultOpeningLength
                : defaultOpeningLength
            let openingLength = min(max(requestedOpeningLength, 1), cycleLength - 2)
            ranges.append((openingKind, openingLength))

            let remainingAfterOpening = cycleLength - openingLength
            let recoveryLength = shouldRecover && cycleLength >= 7 ? 1 : 0
            let workWeeks = remainingAfterOpening - recoveryLength
            let buildLength = min(max(workWeeks / 2, 1), 5)
            let finalLength = workWeeks - buildLength

            ranges.append((.accumulation, buildLength))
            if recoveryLength > 0 {
                ranges.append((.recovery, recoveryLength))
            }
            if finalLength > 0 {
                ranges.append((finalKind(for: recipe.archetype), finalLength))
            }

            remainingWeeks -= cycleLength
            cycleIndex += 1
        }

        var start = 1
        return ranges.enumerated().map { index, element in
            let end = start + element.1 - 1
            defer { start = end + 1 }
            return block(
                index: index,
                kind: element.0,
                weekStart: start,
                weekEnd: end,
                recipe: recipe,
                goal: goal
            )
        }
    }

    private static func finalKind(for archetype: TrainingProgramArchetype) -> ProgramBlockKind {
        switch archetype {
        case .strengthBuilder, .leanStrength: .intensification
        case .controlledBulk, .muscleBuilder, .bodyRecomposition: .realization
        case .liftingFoundations, .returnToLifting, .consistency: .foundation
        }
    }

    private static func block(
        index: Int,
        kind: ProgramBlockKind,
        weekStart: Int,
        weekEnd: Int,
        recipe: ProgramRecipe,
        goal: GoalType
    ) -> PlanBlockBlueprint {
        let settings: (String, Int, Int, Int, Int, Bool, Bool)
        switch kind {
        case .onRamp:
            settings = ("Establish", -1, -1, 2, 1, false, false)
        case .foundation:
            settings = ("Consolidate", 0, 0, 0, 0, false, false)
        case .accumulation:
            settings = ("Build", 0, goal == .cut ? 0 : 1, 0, -1, true, false)
        case .intensification:
            settings = ("Intensify", 1, goal == .cut ? -1 : 0, -2, -1, true, false)
        case .recovery:
            settings = ("Recover", -1, -2, 1, 2, false, true)
        case .realization:
            settings = ("Progress", 0, recipe.archetype == .muscleBuilder ? 1 : 0, -1, -1, true, false)
        }

        return PlanBlockBlueprint(
            id: "\(recipe.id.rawValue)-block-\(index + 1)",
            title: settings.0,
            focus: focus(for: kind, recipe: recipe),
            kind: kind,
            weekStart: weekStart,
            weekEnd: weekEnd,
            anchorSetDelta: settings.1,
            supportSetDelta: settings.2,
            repDelta: settings.3,
            rirDelta: settings.4,
            rotatesSupportExercises: settings.5,
            isRecovery: settings.6
        )
    }

    private static func focus(for kind: ProgramBlockKind, recipe: ProgramRecipe) -> String {
        switch kind {
        case .onRamp: "\(recipe.promise) Start with clean reps and room to recover."
        case .foundation: "Make the current workload repeatable before the next progression."
        case .accumulation: "Add recoverable work while keeping the programme anchors stable."
        case .intensification: "Shift the anchor lifts toward heavier work and lower rep targets."
        case .recovery: "Reduce working sets, preserve technique, and arrive fresh for the next block."
        case .realization: "Apply the foundation with harder targets and purposeful support variation."
        }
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
        var startingLoads: [String: Double] = [:]
        if let context = blueprint.loadContext {
            let requiredIDs = Set(selection.sessions.flatMap(\.exercises).flatMap { [$0.catalogExerciseID] + $0.substitutionIDs })
            for id in requiredIDs where catalogByID[id] == nil {
                throw WorkoutProgramValidationError.unknownExercise(id)
            }
            for estimate in selection.loadEstimates ?? [] {
                guard startingLoads[estimate.catalogExerciseID] == nil,
                      requiredIDs.contains(estimate.catalogExerciseID),
                      let exercise = catalogByID[estimate.catalogExerciseID],
                      StartingLoadPolicy.isValid(estimate.loadPounds, for: exercise, context: context),
                      context.forecastVersion == nil || estimate.progression?.isValid == true else {
                    throw WorkoutProgramValidationError.invalidStartingLoad(estimate.catalogExerciseID)
                }
                startingLoads[estimate.catalogExerciseID] = estimate.loadPounds
            }
            guard requiredIDs == Set(startingLoads.keys) else {
                throw WorkoutProgramValidationError.invalidStartingLoad("one or more exercises")
            }
        }
        var selectedIDs = Set<String>()
        var sessions: [GeneratedProgramSession] = []

        for (sessionBlueprint, selectedSession) in zip(split.sessions, selection.sessions) {
            var sessionExerciseIDs = Set<String>()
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
                guard sessionExerciseIDs.insert(exercise.id).inserted,
                      blueprint.allowsExerciseReuseAcrossSessions == true || !selectedIDs.contains(exercise.id) else {
                    throw WorkoutProgramValidationError.duplicateExercise(exercise.id)
                }
                selectedIDs.insert(exercise.id)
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
                let detail = "\(slot.prescribedSets) sets × \(slot.maximumReps) reps\(effort)"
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
                    role: slot.role,
                    loadBasis: load.basis,
                    progressionIncrementPounds: load.increment,
                    substitutionIDs: Array(selected.substitutionIDs.prefix(3)),
                    selectionReason: selected.selectionReason,
                    startingLoadsPounds: blueprint.loadContext == nil ? nil : startingLoads.filter {
                        ([selected.catalogExerciseID] + selected.substitutionIDs).contains($0.key)
                    },
                    loadForecasts: blueprint.loadContext?.forecastVersion == nil ? nil : Dictionary(uniqueKeysWithValues:
                        (selection.loadEstimates ?? []).filter { ([selected.catalogExerciseID] + selected.substitutionIDs).contains($0.catalogExerciseID) }
                            .compactMap { estimate in estimate.progression.map { (estimate.catalogExerciseID, $0) } }),
                    restSeconds: slot.restSeconds
                ))
            }
            exercises = fit(exercises, sessionMinutes: blueprint.sessionMinutes)
            let estimatedDuration = exercises.reduce(0) { $0 + $1.estimatedMinutes } + 5
            guard estimatedDuration <= blueprint.sessionMinutes + 5 else {
                throw WorkoutProgramValidationError.sessionTooLong(sessionBlueprint.id)
            }
            sessions.append(GeneratedProgramSession(id: sessionBlueprint.id, title: sessionBlueprint.title, exercises: exercises))
        }

        // A substitution is a planned same-pattern variation, not permission to duplicate
        // another anchor or support movement elsewhere in the training week.
        sessions = sessions.map { session in
            var session = session
            session.exercises = session.exercises.map { exercise in
                var exercise = exercise
                exercise.substitutionIDs = exercise.substitutionIDs.filter { !selectedIDs.contains($0) }
                return exercise
            }
            return session
        }

        let blocks = blueprint.blocks.enumerated().map { index, block in
            GeneratedProgramBlock(
                id: block.id,
                title: block.title,
                focus: block.focus,
                kind: block.kind,
                weekStart: block.weekStart,
                weekEnd: block.weekEnd,
                isRecovery: block.isRecovery,
                sessions: blockSessions(
                    baseSessions: sessions,
                    split: split,
                    block: block,
                    blockIndex: index,
                    sessionMinutes: blueprint.sessionMinutes,
                    experience: blueprint.experience,
                    catalogByID: catalogByID
                ),
                sessionMinutes: blueprint.sessionMinutes
            )
        }
        guard blocks.allSatisfy({ block in
            block.sessions.allSatisfy { session in
                session.exercises.reduce(5) { $0 + $1.estimatedMinutes } <= blueprint.sessionMinutes + 5
            }
        }) else {
            throw WorkoutProgramValidationError.sessionTooLong("program-block")
        }
        let startingSessions = blocks.first?.sessions ?? sessions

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
            programID: blueprint.programID,
            durationWeeks: blueprint.durationWeeks,
            splitID: split.id,
            splitName: split.title,
            trainingWeekdays: blueprint.trainingWeekdays,
            sessions: startingSessions,
            blocks: blocks,
            rationale: [split.designReason, selection.rationale].compactMap { $0 }.joined(separator: "\n\n"),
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
        guard program.programID == blueprint.programID,
              program.durationWeeks == blueprint.durationWeeks,
              program.blocks.map(\.id) == blueprint.blocks.map(\.id),
              program.blocks.first?.weekStart == 1,
              program.blocks.last?.weekEnd == blueprint.durationWeeks else {
            throw WorkoutProgramValidationError.sessionMismatch
        }
        let catalogByID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        var weeklyExerciseIDs = Set<String>()
        for (session, sessionBlueprint) in zip(program.sessions, split.sessions) {
            var exerciseIDs = Set<String>()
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
                guard exerciseIDs.insert(exercise.catalogExerciseID).inserted,
                      blueprint.allowsExerciseReuseAcrossSessions == true || !weeklyExerciseIDs.contains(exercise.catalogExerciseID) else {
                    throw WorkoutProgramValidationError.duplicateExercise(exercise.catalogExerciseID)
                }
                weeklyExerciseIDs.insert(exercise.catalogExerciseID)
            }
        }

        for block in program.blocks {
            guard block.sessions.map(\.id) == split.sessions.map(\.id) else {
                throw WorkoutProgramValidationError.sessionMismatch
            }
            for (session, sessionBlueprint) in zip(block.sessions, split.sessions) {
                guard session.exercises.reduce(5, { $0 + $1.estimatedMinutes }) <= blueprint.sessionMinutes + 5 else {
                    throw WorkoutProgramValidationError.sessionTooLong(session.id)
                }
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
                    if let context = blueprint.loadContext {
                        guard let catalogExercise = catalogByID[exercise.catalogExerciseID],
                              let load = exercise.startingLoadsPounds?[exercise.catalogExerciseID],
                              StartingLoadPolicy.isValid(load, for: catalogExercise, context: context),
                              context.forecastVersion == nil || exercise.loadForecasts?[exercise.catalogExerciseID]?.isValid == true else {
                            throw WorkoutProgramValidationError.invalidStartingLoad(exercise.catalogExerciseID)
                        }
                    }
                }
            }
        }
    }

    private static func blockSessions(
        baseSessions: [GeneratedProgramSession],
        split: PlanSplitOption,
        block: PlanBlockBlueprint,
        blockIndex: Int,
        sessionMinutes: Int,
        experience: TrainingExperience,
        catalogByID: [String: CatalogExercise]
    ) -> [GeneratedProgramSession] {
        return zip(baseSessions, split.sessions).map { baseSession, sessionBlueprint in
            var usedExerciseIDs = Set<String>()
            let dose = ProgramDoseCompiler.session(sessionBlueprint, block: block, minutes: sessionMinutes, experience: experience)
            let exercises = zip(baseSession.exercises, dose.slots).map { baseExercise, slot in
                var exercise = baseExercise
                let shouldRotate = !block.isRecovery && (slot.role == .signature
                    || (slot.role == .support
                        && block.rotatesSupportExercises
                        && stableRotationIndex(for: slot.id).isMultiple(of: 2)))
                if shouldRotate,
                   blockIndex > 0,
                   !baseExercise.substitutionIDs.isEmpty {
                    let rotationIndex = (blockIndex - 1) % baseExercise.substitutionIDs.count
                    let replacementID = baseExercise.substitutionIDs[rotationIndex]
                    if !usedExerciseIDs.contains(replacementID),
                       let replacement = catalogByID[replacementID] {
                        exercise.catalogExerciseID = replacement.id
                        exercise.title = replacement.name
                        let load = resolvedLoad(for: replacement, slot: slot)
                        exercise.loadBasis = load.basis
                        exercise.progressionIncrementPounds = load.increment
                        exercise.substitutionIDs = Array(
                            ([baseExercise.catalogExerciseID] + baseExercise.substitutionIDs)
                                .filter { $0 != replacement.id }
                                .prefix(3)
                        )
                    }
                }
                if usedExerciseIDs.contains(exercise.catalogExerciseID) {
                    exercise = baseExercise
                }
                usedExerciseIDs.insert(exercise.catalogExerciseID)

                exercise.prescribedSets = slot.prescribedSets
                exercise.minimumReps = slot.minimumReps
                exercise.maximumReps = slot.maximumReps
                exercise.targetRepsInReserve = slot.targetRepsInReserve
                exercise.category = exercise.minimumReps <= 6 ? "Strength" : "Hypertrophy"
                let effort = exercise.targetRepsInReserve.map { " · stop with \($0) reps in reserve" } ?? ""
                exercise.detail = "\(exercise.prescribedSets) sets × \(exercise.maximumReps) reps\(effort)"
                exercise.restSeconds = slot.restSeconds
                exercise.estimatedMinutes = TrainingRestPolicy.minutes(sets: exercise.prescribedSets, reps: exercise.maximumReps, patterns: slot.acceptedPatterns)
                return exercise
            }

            return GeneratedProgramSession(id: baseSession.id, title: baseSession.title, exercises: exercises)
        }
    }

    private static func stableRotationIndex(for value: String) -> Int {
        value.utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
    }

    static func fit(
        _ source: [GeneratedProgramExercise],
        sessionMinutes: Int
    ) -> [GeneratedProgramExercise] {
        var exercises = source
        while exercises.reduce(5, { $0 + $1.estimatedMinutes }) > sessionMinutes {
            let reducibleIndex = exercises.indices.reversed().first {
                exercises[$0].role != .anchor && exercises[$0].prescribedSets > 1
            } ?? exercises.indices.reversed().first {
                exercises[$0].prescribedSets > 1
            }
            guard let reducibleIndex else { break }
            exercises[reducibleIndex].prescribedSets -= 1
            let patterns = ExerciseCatalogService.loadCatalog().first { $0.id == exercises[reducibleIndex].catalogExerciseID }?.resolvedMovementPattern.map { [$0] } ?? []
            exercises[reducibleIndex].estimatedMinutes = TrainingRestPolicy.minutes(sets: exercises[reducibleIndex].prescribedSets,
                reps: exercises[reducibleIndex].maximumReps, patterns: patterns)
            let exercise = exercises[reducibleIndex]
            let effort = exercise.targetRepsInReserve.map { " · stop with \($0) reps in reserve" } ?? ""
            exercises[reducibleIndex].detail = "\(exercise.prescribedSets) sets × \(exercise.maximumReps) reps\(effort)"
        }
        return exercises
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
        guard !(blueprint.excludedExerciseIDs ?? []).contains(id) else {
            throw WorkoutProgramValidationError.incompatibleExercise(id)
        }
        guard ExerciseCatalogService.equipmentIsCompatible(exercise, equipment: Set(blueprint.equipment)),
              ExerciseCatalogService.experienceIsCompatible(exercise, blueprint: blueprint) else {
            throw WorkoutProgramValidationError.incompatibleExercise(id)
        }
        guard let movement = exercise.resolvedMovementPattern, slot.acceptedPatterns.contains(movement),
              ExerciseCatalogService.muscleIntentMatches(exercise, slot: slot) else {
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
            return (exercise.resolvedLoadBasis, 2.5)
        }
        let isLowerCompound = slot.acceptedPatterns.contains { [.squat, .hinge, .singleLeg].contains($0) }
        return (.total, isLowerCompound ? 10 : max(slot.progressionIncrementPounds, 5))
    }
}
