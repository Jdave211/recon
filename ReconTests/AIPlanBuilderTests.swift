import XCTest
@testable import Recon

final class AIPlanBuilderTests: XCTestCase {
    @MainActor
    func testVariedSamplePlansFitEveryWeekIncludingLateBodyweightProgression() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "plan-audit-samples", withExtension: "json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let samples = try decoder.decode([PlanAuditSample].self, from: Data(contentsOf: url))
        XCTAssertEqual(samples.count, 6)
        for sample in samples {
            for week in 1...sample.program.durationWeeks {
                let sessions = sample.program.sessions(forWeek: week)
                XCTAssertEqual(sessions.count, sample.program.trainingWeekdays.count)
                for session in sessions {
                    XCTAssertLessThanOrEqual(session.exercises.reduce(5) { $0 + $1.estimatedMinutes }, sample.budgetMinutes, "\(sample.id), week \(week), \(session.title)")
                }
            }
        }
    }

    func testTrainingTimelineRespondsToFrequencyWithoutHalvingTheBlock() {
        for preset in TrainingProgramID.allCases {
            let two = OnboardingPlanLengthRules.recommendedTrainingWeeks(preset: preset, trainingDays: 2)
            let four = OnboardingPlanLengthRules.recommendedTrainingWeeks(preset: preset, trainingDays: 4)
            XCTAssertGreaterThan(two, four, preset.rawValue)
            XCTAssertGreaterThan(four, two / 2, preset.rawValue)
            for days in 2...5 {
                let options = OnboardingPlanLengthRules.trainingOptions(preset: preset, trainingDays: days)
                XCTAssertEqual(options.count, 3)
                XCTAssertTrue(options.contains(OnboardingPlanLengthRules.recommendedTrainingWeeks(preset: preset, trainingDays: days)))
            }
        }
    }

    func testActivityInferenceUsesObservedMovementAndDoesNotInventAnActiveJob() {
        XCTAssertEqual(OnboardingPlanRecommendationRules.inferredActivityLevel(trainingDays: 2, sessionMinutes: 45, recentAverageSteps: nil), .light)
        XCTAssertEqual(OnboardingPlanRecommendationRules.inferredActivityLevel(trainingDays: 4, sessionMinutes: 45, recentAverageSteps: nil), .moderate)
        XCTAssertEqual(OnboardingPlanRecommendationRules.inferredActivityLevel(trainingDays: 2, sessionMinutes: 45, recentAverageSteps: 11_000), .active)
        XCTAssertEqual(OnboardingPlanRecommendationRules.inferredActivityLevel(trainingDays: 5, sessionMinutes: 75, recentAverageSteps: nil), .moderate)
    }

    func testFourDayPlansUseUpperLowerAndFocusAddsDeliveredWork() {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.goal = .bulk
        profile.gymSessionMinutes = 60
        profile.equipment = [.fullGym]
        profile.preferredTrainingWeekdays = [2, 3, 5, 6]
        for preset in TrainingProgramID.allCases where preset != .weekendStrength {
            let blueprint = PlanBlueprintBuilder.make(for: profile, programID: preset)
            XCTAssertEqual(blueprint.splitOptions[0].sessions.count, 4)
            XCTAssertEqual(blueprint.splitOptions[0].title, "Upper / Lower")
        }
        profile.preferredTrainingWeekdays = [3, 6]
        profile.anatomyPriorities = [:]
        let baseline = PlanBlueprintBuilder.make(for: profile, programID: .consistency)
        profile.anatomyPriorities = [.chest: .prioritize, .back: .prioritize, .shoulders: .prioritize]
        let focused = PlanBlueprintBuilder.make(for: profile, programID: .consistency)
        let baseDose = WeeklyProgramDesigner.weeklySets(baseline.splitOptions[0].sessions)
        let focusDose = WeeklyProgramDesigner.weeklySets(focused.splitOptions[0].sessions)
        XCTAssertGreaterThan(focusDose[.chest, default: 0] + focusDose[.back, default: 0], baseDose[.chest, default: 0] + baseDose[.back, default: 0])
        XCTAssertEqual(focused.splitOptions[0].title, "Full Body")
    }

    func testRecommendationsRespectEquipmentAndTimeBeforeScoring() {
        let choices = OnboardingPlanRecommendationRules.recommendations(
            intent: .liftHeavier, lastLifted: .neverLifted, experience: .beginner,
            liftingHabit: .rarely, equipment: [.bodyweight], sessionMinutes: 30, trainingDays: 2)
        XCTAssertEqual(choices.count, 3)
        XCTAssertFalse(choices.contains(.machineConfidence))
        XCTAssertFalse(choices.contains(.benchBuilder))
        XCTAssertFalse(choices.contains(.highVolumeHypertrophy))
        XCTAssertTrue(choices.contains(.express30) || choices.contains(.homeStrength))
    }

    func testSpecializationChangesAllocationAndRepeatsPriorityPattern() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.experience = .intermediate
        profile.preferredTrainingWeekdays = [2, 3, 5, 6]
        let bench = PlanBlueprintBuilder.make(for: profile, programID: .benchBuilder)
        XCTAssertTrue(bench.focusRegions.contains(.chest))
        XCTAssertGreaterThanOrEqual(bench.splitOptions[0].sessions.filter {
            $0.slots.contains { $0.legacySlotID == "bench" }
        }.count, 2)
    }

    func testStartingWeightsAreRequiredValidatedAndSurviveAllBlocksAndSerialization() async throws {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.preferredTrainingWeekdays = [3, 6]
        profile.desiredTimelineWeeks = 12
        let blueprint = PlanBlueprintBuilder.make(for: profile, programID: .hypertrophyBuilder)
        let request = PlanGenerationRequest(requestID: UUID(), profileID: UUID(), requestHash: "loads", blueprint: blueprint, useFallbackModel: false)
        let selection = try await PreviewAIPlanService().generatePlan(for: request)
        func build(_ selection: AIPlanSelection) throws -> GeneratedWorkoutProgram {
            try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint, profileID: request.profileID,
                                                     requestHash: request.requestHash, catalog: ExerciseCatalogService.loadCatalog())
        }
        let program = try build(selection)
        XCTAssertFalse(program.needsProgrammingUpdate)
        for exercise in program.blocks.flatMap(\.sessions).flatMap(\.exercises) {
            let load = try XCTUnwrap(exercise.workoutItem.startingLoadPounds)
            if exercise.loadBasis == .bodyweight { XCTAssertEqual(load, 0) }
            else { XCTAssertGreaterThan(load, 0) }
            XCTAssertGreaterThanOrEqual(exercise.targetRepsInReserve ?? 0, 3)
            let suggestion = TrainingProgressionEngine.suggestion(for: exercise.workoutItem, sessions: [], exercises: [], sets: [])
            XCTAssertEqual(suggestion.suggestedLoadPounds, load)
            XCTAssertEqual(suggestion.kind, .establishBaseline)
        }
        // This is also the payload used by normalized cloud sync.
        let blocks = try JSONDecoder().decode([GeneratedProgramBlock].self, from: JSONEncoder().encode(program.blocks))
        XCTAssertEqual(blocks, program.blocks)
        var missing = selection
        missing.loadEstimates = nil
        XCTAssertThrowsError(try build(missing))
        var invalid = selection
        invalid.loadEstimates?[0].loadPounds = 9999
        XCTAssertThrowsError(try build(invalid))
        var duplicate = selection
        duplicate.loadEstimates?.append(try XCTUnwrap(selection.loadEstimates?.first))
        XCTAssertThrowsError(try build(duplicate))
    }

    func testForecastExistsWithoutLogsAndSurvivesPersistenceAndRecovery() async throws {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.preferredTrainingWeekdays = [3, 6]
        profile.desiredTimelineWeeks = 12
        let blueprint = PlanBlueprintBuilder.make(for: profile, programID: .strengthBase, liftingRecency: "neverLifted")
        XCTAssertEqual(blueprint.loadContext?.heightInches, profile.heightInches)
        XCTAssertEqual(blueprint.loadContext?.liftingRecency, "neverLifted")
        let request = PlanGenerationRequest(requestID: UUID(), profileID: UUID(), requestHash: "forecast", blueprint: blueprint, useFallbackModel: false)
        let selection = try await PreviewAIPlanService().generatePlan(for: request)
        func build(_ value: AIPlanSelection) throws -> GeneratedWorkoutProgram {
            try WorkoutProgramValidator.materialize(selection: value, blueprint: blueprint, profileID: request.profileID, requestHash: "forecast", catalog: ExerciseCatalogService.loadCatalog())
        }
        let program = try build(selection)
        let restored = try JSONDecoder().decode(GeneratedWorkoutProgram.self, from: JSONEncoder().encode(program))
        XCTAssertEqual(program.sessions(forWeek: 8), restored.sessions(forWeek: 8))
        let first = program.sessions(forWeek: 1).flatMap(\.exercises)
        for opening in first {
            let stored = program.sessions.flatMap(\.exercises).first { $0.slotID == opening.slotID }
            XCTAssertEqual(opening.startingLoadsPounds, stored?.startingLoadsPounds)
        }
        let later = program.sessions(forWeek: 8).flatMap(\.exercises)
        XCTAssertTrue(later.contains { x in first.contains { $0.catalogExerciseID == x.catalogExerciseID && (x.workoutItem.startingLoadPounds ?? 0) > ($0.workoutItem.startingLoadPounds ?? 0) } })
        for exercise in later {
            let item = exercise.workoutItem
            XCTAssertEqual(TrainingProgressionEngine.suggestion(for: item, sessions: [], exercises: [], sets: []).suggestedLoadPounds, item.startingLoadPounds)
            XCTAssertEqual(item.forecastWeek, 8)
        }
        for recovery in program.blocks where recovery.isRecovery {
            for item in program.sessions(forWeek: recovery.weekStart).flatMap(\.exercises).map(\.workoutItem) {
                XCTAssertEqual(item.forecastRecovery, true)
            }
        }
        var invalid = selection
        invalid.loadEstimates?[0].progression = nil
        XCTAssertThrowsError(try build(invalid))
        invalid.loadEstimates?[0].progression = LoadProgressionForecast(gainPercentPerExposure: 100, maximumGainPercent: 40, adaptationExposures: 1)
        XCTAssertThrowsError(try build(invalid))
        XCTAssertFalse(LoadProgressionForecast(gainPercentPerExposure: .nan, maximumGainPercent: 40, adaptationExposures: 1).isValid)
        XCTAssertEqual(LoadProgressionForecast(gainPercentPerExposure: 3, maximumGainPercent: 40, adaptationExposures: 2).multiplier(after: 999), 1.4)
    }

    func testForecastRecalibratesFromLoggedLoadsAndDoesNotEscalateAfterFailure() {
        let start = Calendar.current.startOfDay(for: .now)
        let item = WorkoutItem(id: "db", title: "Dumbbell press", detail: "", category: "Strength", estimatedMinutes: 10,
            prescribedSets: 1, minimumReps: 8, maximumReps: 8, targetRepsInReserve: 3, loadBasis: .perHand,
            progressionIncrementPounds: 2.5, startingLoadPounds: 15, forecastWeek: 8,
            forecastDate: start.addingTimeInterval(8 * 7 * 86400), forecastWeeklyGainPercent: 3, forecastRecovery: false)
        let session = WorkoutSessionLog(date: start, prescriptionID: "test", title: "Test", completedAt: start)
        let log = ExercisePerformanceLog(sessionID: session.id, item: item, itemOrder: 0)
        let set = WorkoutSetLog(exerciseLogID: log.id, setIndex: 0, reps: 8, loadPounds: 30)
        let forecast = TrainingProgressionEngine.suggestion(for: item, sessions: [session], exercises: [log], sets: [set])
        XCTAssertGreaterThan(forecast.suggestedLoadPounds ?? 0, 30)
        set.reps = 3
        let failed = TrainingProgressionEngine.suggestion(for: item, sessions: [session], exercises: [log], sets: [set])
        XCTAssertLessThan(failed.suggestedLoadPounds ?? 999, 30)
    }

    func testUnprovenNoviceGetsAssistedPullingCandidates() throws {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.equipment = [.bodyweight]
        let blueprint = PlanBlueprintBuilder.make(for: profile, liftingRecency: "neverLifted")
        let catalog = ExerciseCatalogService.loadCatalog()
        for id in ["Chin-Up", "Pullups", "Push-Ups_With_Feet_Elevated"] {
            XCTAssertFalse(ExerciseCatalogService.experienceIsCompatible(try XCTUnwrap(catalog.first { $0.id == id }), blueprint: blueprint))
        }
        XCTAssertTrue(ExerciseCatalogService.experienceIsCompatible(try XCTUnwrap(catalog.first { $0.id == "Band_Assisted_Pull-Up" }), blueprint: blueprint))
        var experienced = blueprint
        experienced.loadContext?.recentLifts = [.init(catalogExerciseID: "Chin-Up", loadPounds: 0, reps: 8, daysAgo: 4)]
        XCTAssertTrue(ExerciseCatalogService.experienceIsCompatible(try XCTUnwrap(catalog.first { $0.id == "Chin-Up" }), blueprint: experienced))
    }

    func testLimitedEquipmentRejectsHiddenGymAttachments() throws {
        let catalog = ExerciseCatalogService.loadCatalog()
        for id in ["Band_Assisted_Pull-Up", "Suspended_Row", "Ball_Leg_Curl", "Trap_Bar_Deadlift", "Weighted_Pull_Ups", "Alternating_Kettlebell_Row", "Decline_Dumbbell_Bench_Press"] {
            let exercise = try XCTUnwrap(catalog.first { $0.id == id })
            XCTAssertFalse(ExerciseCatalogService.equipmentIsCompatible(exercise, equipment: [.dumbbells]), id)
        }
        for id in ["Suspended_Row", "Ball_Leg_Curl", "Trap_Bar_Deadlift", "Weighted_Pull_Ups"] {
            let exercise = try XCTUnwrap(catalog.first { $0.id == id })
            XCTAssertFalse(ExerciseCatalogService.equipmentIsCompatible(exercise, equipment: [.bodyweight]), id)
        }
        var profile = ProfileSnapshot.preview
        profile.equipment = [.dumbbells]
        profile.preferredTrainingWeekdays = [2, 4, 6]
        let blueprint = PlanBlueprintBuilder.make(for: profile)
        for slot in blueprint.allSlots {
            let candidates = ExerciseCatalogService.planCandidates(for: slot, blueprint: blueprint)
            XCTAssertFalse(candidates.isEmpty, slot.id)
            XCTAssertTrue(candidates.allSatisfy { ExerciseCatalogService.equipmentIsCompatible($0, equipment: profile.equipment) })
        }
    }

    func testCompletePlanHasShoulderIsolationAndBudgetedRestAcrossAllWeeks() async throws {
        var profile = ProfileSnapshot.preview
        profile.trainingGoalIntent = .cut
        profile.paceDifficulty = nil
        profile.desiredTimelineWeeks = 12
        profile.preferredTrainingWeekdays = [2, 3, 5, 6]
        profile.equipment = [.fullGym, .dumbbells]
        profile.anatomyPriorities = [.chest: .highPriority, .shoulders: .highPriority]
        let blueprint = PlanBlueprintBuilder.make(for: profile)
        let patterns = Set(blueprint.allSlots.flatMap(\.acceptedPatterns))
        XCTAssertTrue(patterns.contains(.shoulderAbduction))
        XCTAssertTrue(patterns.contains(.rearDelt))
        XCTAssertTrue(patterns.isSuperset(of: [.horizontalPush, .horizontalPull, .squat, .hinge]))
        let request = PlanGenerationRequest(requestID: UUID(), profileID: UUID(), requestHash: "complete-plan", blueprint: blueprint, useFallbackModel: false)
        let selection = try await PreviewAIPlanService().generatePlan(for: request)
        let program = try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint, profileID: request.profileID,
            requestHash: request.requestHash, catalog: ExerciseCatalogService.loadCatalog())
        let restored = try JSONDecoder().decode(GeneratedWorkoutProgram.self, from: JSONEncoder().encode(program))
        for week in 1...program.durationWeeks {
            for session in restored.sessions(forWeek: week) {
                XCTAssertLessThanOrEqual(session.exercises.reduce(5) { $0 + $1.estimatedMinutes }, blueprint.sessionMinutes)
                for exercise in session.exercises {
                    XCTAssertNotNil(exercise.restSeconds)
                    XCTAssertTrue([90, 120, 180].contains(exercise.workoutItem.recommendedRestSeconds))
                    if exercise.role == .anchor && exercise.maximumReps <= 6 { XCTAssertEqual(exercise.restSeconds, 180) }
                }
            }
        }
    }

    func testUnloggedExperienceAndAgeDoNotForceANoviceLoadCap() throws {
        let bench = try XCTUnwrap(ExerciseCatalogService.loadCatalog().first { $0.id == "Barbell_Bench_Press_-_Medium_Grip" })
        var context = PlanLoadContext(bodyWeightPounds: 185, age: 30, experience: .intermediate, returningToTraining: false,
            startingLoadPolicyVersion: 2)
        XCTAssertTrue(StartingLoadPolicy.isValid(135, for: bench, context: context))
        let adult = StartingLoadPolicy.limit(for: bench, context: context)
        context.age = 67
        XCTAssertEqual(StartingLoadPolicy.limit(for: bench, context: context), adult)
        context.experience = .beginner
        XCTAssertLessThan(StartingLoadPolicy.limit(for: bench, context: context), adult)
    }

    func testDisplayedLoadAndLoggingSuggestionUseTheSameStartingPrescription() {
        let item = WorkoutItem(id: "db", title: "Dumbbell press", detail: "", category: "Strength", estimatedMinutes: 10,
                               prescribedSets: 3, minimumReps: 8, maximumReps: 8, loadBasis: .perHand,
                               progressionIncrementPounds: 2.5, startingLoadPounds: 15)
        let displayed = TrainingProgressionEngine.prescribedItem(item, sessions: [], exercises: [], sets: [], on: .now)
        XCTAssertEqual(displayed.workingLoadPounds, 15)
        XCTAssertTrue(displayed.prescriptionSummary().contains("15 lb / hand"))
        XCTAssertTrue(displayed.prescriptionSummary().contains("est."))
        XCTAssertEqual(WorkoutWeightUnit.kilograms.pounds(from: WorkoutWeightUnit.kilograms.displayed(15)), 15, accuracy: 0.001)
    }

    func testEveryProgramCoversTheWeekWithExactRepsAcrossSchedules() {
        let upper: Set<ExerciseMovementPattern> = [.horizontalPush, .verticalPush, .horizontalPull, .verticalPull, .armAccessory]
        let lower: Set<ExerciseMovementPattern> = [.squat, .hinge, .singleLeg, .kneeFlexion, .calfRaise]
        for programID in TrainingProgramID.allCases {
            for days in 2...6 {
                var profile = ProfileSnapshot.preview
                profile.preferredTrainingWeekdays = Set([2, 3, 4, 5, 6, 7].prefix(days))
                let blueprint = PlanBlueprintBuilder.make(for: profile, programID: programID)
                let sessions = blueprint.splitOptions[0].sessions
                XCTAssertEqual(sessions.count, blueprint.trainingWeekdays.count, "\(programID): \(days)")
                let coverage = WeeklyProgramDesigner.weeklySets(sessions)
                for muscle: MuscleRegion in [.chest, .back, .quads, .hamstrings] {
                    XCTAssertGreaterThanOrEqual(coverage[muscle, default: 0], 2, "Missing \(muscle): \(programID), \(days)")
                }
                for slot in blueprint.allSlots {
                    XCTAssertEqual(slot.minimumReps, slot.maximumReps)
                    XCTAssertGreaterThan(slot.minimumReps, 0)
                }
                for session in sessions {
                    let sessionKey = String(session.id.dropFirst(programID.rawValue.count + 1))
                    let patterns = Set(session.slots.flatMap(\.acceptedPatterns))
                    if sessionKey.contains("upper") { XCTAssertTrue(patterns.isDisjoint(with: lower)) }
                    if sessionKey.contains("lower") || sessionKey.contains("legs") { XCTAssertTrue(patterns.isDisjoint(with: upper)) }
                    if sessionKey.contains("push") {
                        XCTAssertTrue(patterns.isDisjoint(with: [.horizontalPull, .verticalPull, .hinge]))
                        XCTAssertFalse(session.slots.contains { $0.legacySlotID == "biceps" })
                    }
                    if sessionKey.contains("pull") {
                        // Program prefixes can contain pull; only inspect PPL sessions.
                        if session.title.hasPrefix("Pull") && blueprint.splitOptions[0].title.contains("Push") {
                            XCTAssertTrue(patterns.isDisjoint(with: [.horizontalPush, .verticalPush, .squat]))
                        }
                    }
                }
            }
        }
    }

    func testTwoDayStructureRespondsToRecoverySpacingInsteadOfBanningFullBody() {
        var profile = ProfileSnapshot.preview
        profile.preferredTrainingWeekdays = [3, 6]
        let blueprint = PlanBlueprintBuilder.make(for: profile, programID: .hypertrophyBuilder)
        XCTAssertEqual(blueprint.splitOptions[0].title, "Full Body")
        XCTAssertEqual(blueprint.trainingWeekdays, [3, 6])
        profile.preferredTrainingWeekdays = [7, 1]
        let consecutive = PlanBlueprintBuilder.make(for: profile, programID: .hypertrophyBuilder)
        XCTAssertEqual(consecutive.splitOptions[0].title, "Upper / Lower")
    }

    func testRegionalProgramsMaterializeWithExactTargetsInEveryBlock() async throws {
        for days in 2...5 {
            var profile = ProfileSnapshot.preview
            profile.preferredTrainingWeekdays = Set([2, 3, 4, 5, 6].prefix(days))
            profile.desiredTimelineWeeks = 12
            let blueprint = PlanBlueprintBuilder.make(for: profile, programID: .hypertrophyBuilder)
            let id = UUID()
            let hash = try PlanBlueprintBuilder.requestHash(profileID: id, blueprint: blueprint)
            let selection = try await PreviewAIPlanService().generatePlan(for: PlanGenerationRequest(requestID: UUID(), profileID: id, requestHash: hash, blueprint: blueprint, useFallbackModel: false))
            let program = try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint, profileID: id, requestHash: hash, catalog: ExerciseCatalogService.loadCatalog())
            try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: ExerciseCatalogService.loadCatalog())
            for week in 1...12 {
                for exercise in program.sessions(forWeek: week).flatMap(\.exercises) {
                    XCTAssertEqual(exercise.minimumReps, exercise.maximumReps)
                    XCTAssertFalse(exercise.detail.contains("–"))
                }
            }
        }
    }

    func testCompletingOnboardingReleasesForcedPresentation() {
        var presentation = OnboardingPresentationState()
        XCTAssertTrue(presentation.shouldPresent(forceRequested: true))
        presentation.finish()
        XCTAssertFalse(presentation.shouldPresent(forceRequested: true))
    }

    func testCompletingOnboardingReleasesWelcomeContinuation() {
        var presentation = OnboardingPresentationState()
        presentation.begin()
        XCTAssertTrue(presentation.shouldPresent(forceRequested: false))
        presentation.finish()
        XCTAssertFalse(presentation.shouldPresent(forceRequested: false))
        XCTAssertFalse(presentation.continuesFromWelcome)
    }

    func testFullCatalogRecommendationsRespondToEveryHabitAnswer() {
        for goal in LiftingGoalIntent.onboardingChoices {
            let results = ExerciseHabit.allCases.map { habit in
                OnboardingPlanRecommendationRules.recommendations(
                    intent: goal, lastLifted: .lessThanOneMonth,
                    experience: OnboardingPlanRecommendationRules.startingExperience(lastLifted: .lessThanOneMonth, liftingHabit: habit), liftingHabit: habit
                )
            }
            print("Recommendation matrix \(goal.rawValue): \(results)")
            XCTAssertTrue(results.allSatisfy { Set($0).count == 3 })
            XCTAssertEqual(Set(results).count, 4, "Habit choices have identical results for \(goal)")
            XCTAssertFalse(results[0].contains(.returnToLifting))
            XCTAssertTrue(results[3].contains(.returnToLifting))
        }
    }

    func testGoalsRemainMeaningfulForEveryHabit() {
        for habit in ExerciseHabit.allCases {
            let muscle = OnboardingPlanRecommendationRules.recommendations(
                intent: .buildMuscle, lastLifted: .lessThanOneMonth,
                experience: OnboardingPlanRecommendationRules.startingExperience(lastLifted: .lessThanOneMonth, liftingHabit: habit), liftingHabit: habit
            )
            let strength = OnboardingPlanRecommendationRules.recommendations(
                intent: .liftHeavier, lastLifted: .lessThanOneMonth,
                experience: OnboardingPlanRecommendationRules.startingExperience(lastLifted: .lessThanOneMonth, liftingHabit: habit), liftingHabit: habit
            )
            XCTAssertNotEqual(muscle, strength, "Goal ignored for \(habit)")
            XCTAssertTrue(muscle.contains(.hypertrophyBuilder))
            XCTAssertTrue(strength.contains(.strengthBase))
        }
    }

    func testBlueprintUsesTheSeededExerciseCatalogVersion() {
        XCTAssertEqual(PlanBlueprintBuilder.make(for: .preview).catalogVersion, "2026.08.15-plan-v1")
    }

    func testBackendErrorBodiesAreClassifiedBeforeHTTPStatus() {
        let cases: [(Int, String, PlanGenerationFailure)] = [
            (503, "catalog_unavailable", .catalogUnavailable),
            (503, "fallback_not_configured", .configurationMissing),
            (502, "provider_rejected", .configurationMissing),
            (502, "invalid_output", .invalidResult("invalid_output")),
            (429, "rate_limited", .providerBusy),
            (502, "provider_unavailable", .providerBusy),
            (401, "unauthorized", .authenticationRequired)
        ]
        for (status, category, expected) in cases {
            let data = Data("{\"error\":\"\(category)\"}".utf8)
            XCTAssertEqual(SupabaseAIPlanService.failure(status: status, data: data), expected)
        }
        XCTAssertFalse(PlanGenerationRetryPolicy.shouldRetry(.catalogUnavailable))
        XCTAssertFalse(PlanGenerationRetryPolicy.shouldRetry(.configurationMissing))
        XCTAssertTrue(PlanGenerationRetryPolicy.shouldRetry(.providerBusy))
    }

    func testLivePlanGenerationOnSignedInDevice() async throws {
        guard ProcessInfo.processInfo.environment["RECON_LIVE_PLAN_TEST"] == "1" else {
            throw XCTSkip("Opt-in live backend check; requires a signed-in physical device")
        }
        let client = try XCTUnwrap(ReconConfiguration.current?.makeClient())
        _ = try await client.auth.session
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.preferredTrainingWeekdays = [2, 4, 6]
        profile.desiredTimelineWeeks = 8
        let blueprint = PlanBlueprintBuilder.make(for: profile, programID: .hypertrophyBuilder)
        let profileID = UUID()
        let hash = try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: blueprint)
        let request = PlanGenerationRequest(requestID: UUID(), profileID: profileID,
            requestHash: hash, blueprint: blueprint, useFallbackModel: false)
        let selection = try await SupabaseAIPlanService(client: client).generatePlanWithRetry(for: request)
        let program = try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint,
            profileID: profileID, requestHash: hash, catalog: ExerciseCatalogService.loadCatalog())
        try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: ExerciseCatalogService.loadCatalog())
        XCTAssertEqual(program.sessions.count, 3)
        XCTAssertFalse(program.blocks.isEmpty)
    }

    func testLiveSavedOnboardingRequestOnSignedInDevice() async throws {
        guard ProcessInfo.processInfo.environment["RECON_LIVE_PLAN_TEST"] == "1" else {
            throw XCTSkip("Opt-in replay of the signed-in device's saved onboarding request")
        }
        let client = try XCTUnwrap(ReconConfiguration.current?.makeClient())
        _ = try await client.auth.session
        struct Draft: Decodable { let profileID: UUID }
        struct Job: Decodable { var blueprint: PlanBlueprint }
        let draftData = try XCTUnwrap(UserDefaults.standard.data(forKey: "recon.liftingOnboardingDraft.v3"))
        let draft = try JSONDecoder().decode(Draft.self, from: draftData)
        let response = try await client.from("plan_generation_jobs")
            .select("blueprint").eq("profile_id", value: draft.profileID.uuidString)
            .order("created_at", ascending: false).limit(1).execute()
        var blueprint = try XCTUnwrap(JSONDecoder().decode([Job].self, from: response.data).first?.blueprint)
        blueprint.catalogVersion = ExerciseCatalogService.catalogVersion
        let hash = try PlanBlueprintBuilder.requestHash(profileID: draft.profileID, blueprint: blueprint)
        let request = PlanGenerationRequest(requestID: UUID(), profileID: draft.profileID,
            requestHash: hash, blueprint: blueprint, useFallbackModel: false)
        let selection = try await SupabaseAIPlanService(client: client).generatePlanWithRetry(for: request)
        let program = try WorkoutProgramValidator.materialize(selection: selection, blueprint: blueprint,
            profileID: draft.profileID, requestHash: hash, catalog: ExerciseCatalogService.loadCatalog())
        try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: ExerciseCatalogService.loadCatalog())
        XCTAssertEqual(program.programID, blueprint.programID)
        XCTAssertEqual(program.sessions.count, blueprint.trainingWeekdays.count)
        XCTAssertEqual(program.blocks.last?.weekEnd, blueprint.durationWeeks)
    }

    func testMissingBackendCannotUsePreviewPlanProvider() {
        XCTAssertTrue(AIPlanServiceFactory.make(client: nil) is UnavailableAIPlanService)
    }

    func testFallbackModelIsReservedForFinalAutomaticAttempt() {
        XCTAssertEqual(PlanGenerationRetryPolicy.delaysInSeconds, [0, 2, 5, 10])
        XCTAssertFalse(PlanGenerationRetryPolicy.usesFallbackModel(onAttempt: 0))
        XCTAssertFalse(PlanGenerationRetryPolicy.usesFallbackModel(onAttempt: 1))
        XCTAssertFalse(PlanGenerationRetryPolicy.usesFallbackModel(onAttempt: 2))
        XCTAssertTrue(PlanGenerationRetryPolicy.usesFallbackModel(onAttempt: 3))
    }

    func testBlueprintKeepsReconOwnedWorkloadAndSchedule() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.paceDifficulty = .hard
        profile.preferredTrainingWeekdays = [2, 3, 5, 7]
        profile.gymSessionMinutes = 60

        let blueprint = PlanBlueprintBuilder.make(for: profile)

        XCTAssertEqual(blueprint.policyVersion, PlanningPolicy.current.version)
        XCTAssertEqual(blueprint.goal, .cut)
        XCTAssertEqual(Set(blueprint.trainingWeekdays), profile.preferredTrainingWeekdays)
        XCTAssertEqual(blueprint.sessionMinutes, 60)
        XCTAssertGreaterThanOrEqual(blueprint.dailyStepTarget, 5_000)
        XCTAssertFalse(blueprint.splitOptions.isEmpty)
        XCTAssertTrue(blueprint.requiredMovementPatterns.contains(.horizontalPush))
        XCTAssertTrue(blueprint.requiredMovementPatterns.contains(.hinge))
    }

    func testPlanArchetypesProduceDifferentCoachingPrescriptions() throws {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.preferredTrainingWeekdays = [2, 4, 6]

        let returnPlan = PlanBlueprintBuilder.make(for: profile, archetype: .returnToLifting)
        let musclePlan = PlanBlueprintBuilder.make(for: profile, archetype: .muscleBuilder)
        let strengthPlan = PlanBlueprintBuilder.make(for: profile, archetype: .strengthBuilder)

        let returnSlot = try XCTUnwrap(returnPlan.splitOptions.first?.sessions.first?.slots.first)
        let muscleSlot = try XCTUnwrap(musclePlan.splitOptions.first?.sessions.first?.slots.first)
        let strengthSlot = try XCTUnwrap(strengthPlan.splitOptions.first?.sessions.first?.slots.first)

        XCTAssertEqual(returnPlan.trainingArchetype, .returnToLifting)
        XCTAssertEqual(returnSlot.prescribedSets, 2)
        XCTAssertEqual(returnSlot.targetRepsInReserve, 4)
        XCTAssertGreaterThan(musclePlan.targetWeeklySetsPerMuscle, returnPlan.targetWeeklySetsPerMuscle)
        XCTAssertEqual(muscleSlot.minimumReps, 8)
        XCTAssertEqual(muscleSlot.maximumReps, 8)
        XCTAssertEqual(strengthSlot.minimumReps, 5)
        XCTAssertEqual(strengthSlot.maximumReps, 5)
        XCTAssertEqual(strengthSlot.targetRepsInReserve, 2)
    }

    func testLiftingFoundationsUsesAConservativeStartingDose() throws {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.preferredTrainingWeekdays = [2, 5]

        let foundations = PlanBlueprintBuilder.make(for: profile, archetype: .liftingFoundations)
        let firstSlot = try XCTUnwrap(foundations.splitOptions.first?.sessions.first?.slots.first)

        XCTAssertEqual(foundations.trainingArchetype, .liftingFoundations)
        XCTAssertLessThanOrEqual(firstSlot.prescribedSets, 3)
        let opening = ProgramDoseCompiler.session(try XCTUnwrap(foundations.splitOptions.first?.sessions.first),
                                                   block: try XCTUnwrap(foundations.blocks.first),
                                                   minutes: foundations.sessionMinutes, experience: foundations.experience)
        XCTAssertEqual(opening.slots.first?.prescribedSets, 2)
        XCTAssertEqual(firstSlot.minimumReps, 8)
        XCTAssertEqual(firstSlot.maximumReps, 8)
        XCTAssertEqual(firstSlot.targetRepsInReserve, 4)
        XCTAssertLessThanOrEqual(foundations.targetWeeklySetsPerMuscle, 6)
    }

    func testLimitedEquipmentBlueprintsHaveReviewedCandidatesForEverySlot() {
        let configurations: [Set<EquipmentAccess>] = [[.dumbbells], [.bodyweight]]
        for equipment in configurations {
            var profile = ProfileSnapshot.preview
            profile.experience = .beginner
            profile.equipment = equipment
            profile.preferredTrainingWeekdays = [2, 5]

            let blueprint = PlanBlueprintBuilder.make(for: profile, archetype: .liftingFoundations)
            for slot in blueprint.splitOptions[0].sessions.flatMap(\.slots) {
                XCTAssertFalse(
                    ExerciseCatalogService.planCandidates(for: slot, blueprint: blueprint).isEmpty,
                    "Missing a reviewed \(equipment) candidate for \(slot.legacySlotID)"
                )
            }
        }
    }

    func testRequestHashChangesWhenPlanArchetypeChanges() throws {
        let profileID = UUID()
        let strength = PlanBlueprintBuilder.make(for: .preview, archetype: .strengthBuilder)
        let muscle = PlanBlueprintBuilder.make(for: .preview, archetype: .muscleBuilder)

        XCTAssertNotEqual(
            try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: strength),
            try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: muscle)
        )
    }

    func testCatalogHasReviewedPlanMetadataForEveryRequiredPattern() {
        let blueprint = PlanBlueprintBuilder.make(for: .preview)
        let reviewed = ExerciseCatalogService.loadCatalog().filter(\.isReviewedForPlans)

        XCTAssertGreaterThan(reviewed.count, 100)
        for pattern in blueprint.requiredMovementPatterns {
            XCTAssertTrue(
                reviewed.contains { $0.resolvedMovementPattern == pattern },
                "Missing reviewed candidates for \(pattern.rawValue)"
            )
        }
        XCTAssertTrue(reviewed.allSatisfy { !$0.source.isEmpty && !$0.license.isEmpty && !$0.attribution.isEmpty })
    }

    func testEveryNamedProgramCompilesItsOwnCompleteTimeline() {
        var profile = ProfileSnapshot.preview
        profile.desiredTimelineWeeks = 11
        profile.preferredTrainingWeekdays = [2, 4, 6]

        let blueprints = TrainingProgramID.allCases.map {
            PlanBlueprintBuilder.make(for: profile, programID: $0)
        }

        XCTAssertEqual(blueprints.count, 26)
        XCTAssertEqual(Set(blueprints.map { $0.splitOptions[0].id }).count, 26)
        for (programID, blueprint) in zip(TrainingProgramID.allCases, blueprints) {
            XCTAssertEqual(blueprint.programID, programID)
            XCTAssertEqual(blueprint.durationWeeks, 11)
            XCTAssertEqual(blueprint.blocks.first?.weekStart, 1)
            XCTAssertEqual(blueprint.blocks.last?.weekEnd, 11)
            XCTAssertEqual(
                blueprint.blocks.flatMap { Array($0.weekStart...$0.weekEnd) },
                Array(1...11),
                "Incomplete block coverage for \(programID.rawValue)"
            )
        }
    }

    func testCoreProgramsUseGoalSpecificThreeDayStructures() {
        var profile = ProfileSnapshot.preview
        profile.preferredTrainingWeekdays = [2, 4, 6]

        let foundations = PlanBlueprintBuilder.make(for: profile, programID: .foundations)
        let muscle = PlanBlueprintBuilder.make(for: profile, programID: .hypertrophyBuilder)
        let strength = PlanBlueprintBuilder.make(for: profile, programID: .strengthBase)

        for blueprint in [foundations, muscle, strength] {
            XCTAssertNotNil(blueprint.splitOptions[0].designReason)
            let doses = blueprint.splitOptions[0].sessions.map { WeeklyProgramDesigner.weeklySets([$0]) }
            for region: MuscleRegion in [.chest, .back, .quads, .hamstrings] {
                XCTAssertGreaterThanOrEqual(doses.filter { $0[region, default: 0] >= 1.5 }.count, 2)
            }
        }
        XCTAssertNotEqual(
            muscle.allSlots.map(\.minimumReps),
            strength.allSlots.map(\.minimumReps)
        )
    }

    func testRecoveryBlocksAreRecipeAndExperienceSpecific() {
        var profile = ProfileSnapshot.preview
        profile.desiredTimelineWeeks = 12
        profile.experience = .beginner

        let foundations = PlanBlueprintBuilder.make(for: profile, programID: .foundations)
        let powerbuilding = PlanBlueprintBuilder.make(for: profile, programID: .powerbuilding)

        XCTAssertFalse(foundations.blocks.contains(where: \.isRecovery))
        XCTAssertTrue(powerbuilding.blocks.contains(where: \.isRecovery))
    }

    func testLongPlansUseBoundedRepeatedTrainingCycles() {
        var profile = ProfileSnapshot.preview
        profile.desiredTimelineWeeks = 40
        profile.experience = .intermediate

        let plan = PlanBlueprintBuilder.make(for: profile, programID: .powerbuilding)

        XCTAssertEqual(plan.blocks.flatMap { Array($0.weekStart...$0.weekEnd) }, Array(1...40))
        XCTAssertTrue(plan.blocks.allSatisfy { $0.weekEnd - $0.weekStart + 1 <= 5 })
        XCTAssertGreaterThan(plan.blocks.filter(\.isRecovery).count, 1)
        XCTAssertGreaterThan(plan.blocks.filter { $0.kind == .accumulation }.count, 1)
    }

    func testConstraintPlansEnforceTheirPromise() {
        var profile = ProfileSnapshot.preview
        profile.equipment = [.fullGym, .dumbbells]
        profile.preferredTrainingWeekdays = [2, 4, 6, 7]
        profile.gymSessionMinutes = 75

        let express = PlanBlueprintBuilder.make(for: profile, programID: .express30)
        let dumbbell = PlanBlueprintBuilder.make(for: profile, programID: .dumbbellOnly)
        let weekend = PlanBlueprintBuilder.make(for: profile, programID: .weekendStrength)

        XCTAssertEqual(express.sessionMinutes, 30)
        XCTAssertTrue(express.splitOptions[0].sessions.allSatisfy { $0.slots.count <= 4 })
        XCTAssertEqual(Set(dumbbell.equipment), [.dumbbells])
        XCTAssertEqual(weekend.trainingWeekdays.count, 2)
        XCTAssertEqual(weekend.splitOptions[0].sessions.count, 2)
    }

    func testPreviewSelectionMaterializesAndDrivesPrescription() async throws {
        let profileID = UUID()
        let blueprint = PlanBlueprintBuilder.make(for: .preview)
        let hash = try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: blueprint)
        let request = PlanGenerationRequest(
            requestID: UUID(),
            profileID: profileID,
            requestHash: hash,
            blueprint: blueprint,
            useFallbackModel: false
        )

        let selection = try await PreviewAIPlanService().generatePlan(for: request)
        let selectedStartDate = Date(timeIntervalSince1970: 1_788_739_200)
        let program = try WorkoutProgramValidator.materialize(
            selection: selection,
            blueprint: blueprint,
            profileID: profileID,
            requestHash: hash,
            catalog: ExerciseCatalogService.loadCatalog(),
            effectiveDate: selectedStartDate
        )
        try WorkoutProgramValidator.validate(program, blueprint: blueprint, catalog: ExerciseCatalogService.loadCatalog())
        XCTAssertEqual(program.effectiveDate, selectedStartDate)
        XCTAssertEqual(program.blocks.count, blueprint.blocks.count)
        XCTAssertEqual(program.durationWeeks, blueprint.durationWeeks)

        let firstBlock = try XCTUnwrap(program.blocks.first)
        let finalBlock = try XCTUnwrap(program.blocks.last)
        let firstAnchors = firstBlock.sessions.flatMap(\.exercises).filter { $0.role == .anchor }
        let finalAnchors = finalBlock.sessions.flatMap(\.exercises).filter { $0.role == .anchor }
        XCTAssertEqual(firstAnchors.map(\.catalogExerciseID), finalAnchors.map(\.catalogExerciseID))
        XCTAssertNotEqual(
            firstBlock.sessions.flatMap(\.exercises).map { [$0.prescribedSets, $0.minimumReps, $0.targetRepsInReserve ?? 0] },
            finalBlock.sessions.flatMap(\.exercises).map { [$0.prescribedSets, $0.minimumReps, $0.targetRepsInReserve ?? 0] }
        )
        if firstBlock.weekEnd - firstBlock.weekStart >= 2 {
            XCTAssertNotEqual(
                program.sessions(forWeek: firstBlock.weekStart).flatMap(\.exercises).map(\.targetRepsInReserve),
                program.sessions(forWeek: firstBlock.weekStart + 2).flatMap(\.exercises).map(\.targetRepsInReserve)
            )
        }
        XCTAssertTrue(program.blocks.allSatisfy { block in
            block.sessions.allSatisfy { session in
                session.exercises.reduce(5) { $0 + $1.estimatedMinutes } <= blueprint.sessionMinutes + 5
            }
        })

        let firstDay = try XCTUnwrap(program.trainingWeekdays.first)
        let date = date(weekday: firstDay, onOrAfter: selectedStartDate)
        var profile = ProfileSnapshot.preview
        profile.planStartDate = date
        let prescription = WorkoutPlanner.prescription(for: date, profile: profile, program: program)

        XCTAssertEqual(prescription.splitName, program.splitName)
        XCTAssertEqual(
            prescription.items.filter(\.supportsSetLogging).map(\.id),
            program.sessions[0].exercises.map(\.catalogExerciseID)
        )
    }

    func testValidatorRejectsUnknownExercise() async throws {
        let profileID = UUID()
        let blueprint = PlanBlueprintBuilder.make(for: .preview)
        let hash = try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: blueprint)
        let request = PlanGenerationRequest(
            requestID: UUID(),
            profileID: profileID,
            requestHash: hash,
            blueprint: blueprint,
            useFallbackModel: false
        )
        var selection = try await PreviewAIPlanService().generatePlan(for: request)
        selection.sessions[0].exercises[0].catalogExerciseID = "not-in-recon-catalog"

        XCTAssertThrowsError(
            try WorkoutProgramValidator.materialize(
                selection: selection,
                blueprint: blueprint,
                profileID: profileID,
                requestHash: hash,
                catalog: ExerciseCatalogService.loadCatalog()
            )
        ) { error in
            XCTAssertEqual(error as? WorkoutProgramValidationError, .unknownExercise("not-in-recon-catalog"))
        }
    }

    func testValidatorRejectsDuplicatePrimaryExercise() async throws {
        let profileID = UUID()
        var profile = ProfileSnapshot.preview
        profile.preferredTrainingWeekdays = [2, 3, 4, 5, 6]
        let blueprint = PlanBlueprintBuilder.make(for: profile, programID: .hypertrophyBuilder)
        let hash = try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: blueprint)
        let request = PlanGenerationRequest(
            requestID: UUID(),
            profileID: profileID,
            requestHash: hash,
            blueprint: blueprint,
            useFallbackModel: false
        )
        var selection = try await PreviewAIPlanService().generatePlan(for: request)
        let pushSlots = blueprint.splitOptions[0].sessions[0].slots
        let matching = pushSlots.indices.filter { pushSlots[$0].acceptedPatterns == [.horizontalPush] }
        XCTAssertEqual(matching.count, 2)
        let first = try XCTUnwrap(matching.first)
        let last = try XCTUnwrap(matching.last)
        selection.sessions[0].exercises[last].catalogExerciseID = selection.sessions[0].exercises[first].catalogExerciseID

        XCTAssertThrowsError(
            try WorkoutProgramValidator.materialize(
                selection: selection,
                blueprint: blueprint,
                profileID: profileID,
                requestHash: hash,
                catalog: ExerciseCatalogService.loadCatalog()
            )
        )
    }

    func testRequestHashChangesWhenOnboardingInputsChange() throws {
        let profileID = UUID()
        var first = ProfileSnapshot.preview
        let firstBlueprint = PlanBlueprintBuilder.make(for: first)
        let firstHash = try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: firstBlueprint)

        first.gymSessionMinutes = 45
        first.preferredTrainingWeekdays = [2, 5]
        let secondBlueprint = PlanBlueprintBuilder.make(for: first)
        let secondHash = try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: secondBlueprint)

        XCTAssertNotEqual(firstHash, secondHash)
    }

    func testWorkoutProgramRecordRoundTripsImmutablePayload() async throws {
        let profileID = UUID()
        let blueprint = PlanBlueprintBuilder.make(for: .preview)
        let hash = try PlanBlueprintBuilder.requestHash(profileID: profileID, blueprint: blueprint)
        let request = PlanGenerationRequest(
            requestID: UUID(),
            profileID: profileID,
            requestHash: hash,
            blueprint: blueprint,
            useFallbackModel: false
        )
        let selection = try await PreviewAIPlanService().generatePlan(for: request)
        let program = try WorkoutProgramValidator.materialize(
            selection: selection,
            blueprint: blueprint,
            profileID: profileID,
            requestHash: hash,
            catalog: ExerciseCatalogService.loadCatalog()
        )

        let record = try WorkoutProgramRecord(program: program)

        let decoded = try XCTUnwrap(record.program)
        XCTAssertEqual(decoded.id, program.id)
        XCTAssertEqual(decoded.profileID, program.profileID)
        XCTAssertEqual(decoded.splitID, program.splitID)
        XCTAssertEqual(decoded.sessions, program.sessions)
        XCTAssertEqual(decoded.blocks, program.blocks)
        XCTAssertEqual(decoded.programID, program.programID)
        XCTAssertEqual(decoded.model, program.model)
        XCTAssertEqual(record.requestHash, hash)
        XCTAssertTrue(record.isActive)
    }

    func testOnboardingRecommendationsUseSystemicFitAndReturnThreePlans() {
        let recommendations = OnboardingPlanRecommendationRules.recommendations(
            intent: .liftHeavier, lastLifted: .currentlyLifting,
            experience: .advanced, liftingHabit: .weekly
        )
        XCTAssertTrue(recommendations.contains(.powerbuilding))
        XCTAssertTrue(recommendations.contains(.strengthBase))
        XCTAssertFalse(recommendations.contains(.returnToLifting))
        XCTAssertEqual(recommendations.count, OnboardingPlanRecommendationRules.cardCount)
    }

    func testReturnPlanCanRankForLongLayoffWithoutAnExplicitReturnGoal() {
        let goalPlanScore = OnboardingPlanRecommendationRules.score(
            preset: .hypertrophyBuilder,
            goalFitScore: 100,
            baselineFitScore: 0,
            bodyGoalAdjustment: 0,
            lastLifted: .threeMonthsOrLonger,
            experience: .beginner,
            liftingHabit: .restarting
        )
        let returnPlanScore = OnboardingPlanRecommendationRules.score(
            preset: .returnToLifting,
            goalFitScore: 0,
            baselineFitScore: 38,
            bodyGoalAdjustment: 0,
            lastLifted: .threeMonthsOrLonger,
            experience: .beginner,
            liftingHabit: .restarting
        )

        XCTAssertGreaterThan(returnPlanScore, goalPlanScore)
    }

    func testNewLifterFitPenalizesAdvancedSpecialtiesWithoutHardExclusion() {
        let advancedScore = OnboardingPlanRecommendationRules.score(
            preset: .powerbuilding,
            goalFitScore: 88,
            baselineFitScore: 0,
            bodyGoalAdjustment: 0,
            lastLifted: .neverLifted,
            experience: .beginner,
            liftingHabit: .rarely
        )
        let foundationsScore = OnboardingPlanRecommendationRules.score(
            preset: .foundations,
            goalFitScore: 42,
            baselineFitScore: 42,
            bodyGoalAdjustment: 0,
            lastLifted: .neverLifted,
            experience: .beginner,
            liftingHabit: .rarely
        )

        XCTAssertGreaterThan(advancedScore, 0)
        XCTAssertGreaterThan(foundationsScore, advancedScore)
    }

    func testOpeningRampLengthAdaptsWithoutChangingPlanFamily() throws {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.experience = .advanced
        profile.desiredTimelineWeeks = 8

        let activePlan = PlanBlueprintBuilder.make(
            for: profile,
            programID: .powerbuilding,
            openingRampWeeks: 1
        )
        let returningPlan = PlanBlueprintBuilder.make(
            for: profile,
            programID: .powerbuilding,
            openingRampWeeks: 3
        )

        XCTAssertEqual(activePlan.programID, .powerbuilding)
        XCTAssertEqual(returningPlan.programID, .powerbuilding)
        XCTAssertEqual(try XCTUnwrap(activePlan.blocks.first).weekEnd, 1)
        XCTAssertEqual(try XCTUnwrap(returningPlan.blocks.first).weekEnd, 3)
    }

    func testCustomPlanLengthUsesVisibleOptionBounds() {
        XCTAssertEqual(
            OnboardingPlanLengthRules.customRange(options: [6, 8], recommendedLength: 6),
            6...8
        )
        XCTAssertEqual(
            OnboardingPlanLengthRules.customRange(options: [16, 8, 12], recommendedLength: 12),
            8...16
        )
    }

    private func date(weekday: Int, onOrAfter start: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let base = calendar.startOfDay(for: start)
        return (0..<7)
            .compactMap { calendar.date(byAdding: .day, value: $0, to: base) }
            .first { calendar.component(.weekday, from: $0) == weekday } ?? base
    }
}
