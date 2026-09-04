import XCTest
@testable import Recon

final class AIPlanBuilderTests: XCTestCase {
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
        XCTAssertEqual(muscleSlot.minimumReps, 5)
        XCTAssertEqual(strengthSlot.minimumReps, 3)
        XCTAssertEqual(strengthSlot.maximumReps, 6)
        XCTAssertEqual(strengthSlot.targetRepsInReserve, 2)
    }

    func testLiftingFoundationsUsesAConservativeStartingDose() throws {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.preferredTrainingWeekdays = [2, 5]

        let foundations = PlanBlueprintBuilder.make(for: profile, archetype: .liftingFoundations)
        let firstSlot = try XCTUnwrap(foundations.splitOptions.first?.sessions.first?.slots.first)

        XCTAssertEqual(foundations.trainingArchetype, .liftingFoundations)
        XCTAssertEqual(firstSlot.prescribedSets, 2)
        XCTAssertEqual(firstSlot.minimumReps, 6)
        XCTAssertEqual(firstSlot.maximumReps, 10)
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

        let firstDay = try XCTUnwrap(program.trainingWeekdays.first)
        let date = date(weekday: firstDay)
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
        let duplicate = selection.sessions[0].exercises[1].catalogExerciseID
        selection.sessions[1].exercises[1].catalogExerciseID = duplicate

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
        XCTAssertEqual(decoded.model, program.model)
        XCTAssertEqual(record.requestHash, hash)
        XCTAssertTrue(record.isActive)
    }

    private func date(weekday: Int) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let base = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_735_689_600))
        return (0..<7)
            .compactMap { calendar.date(byAdding: .day, value: $0, to: base) }
            .first { calendar.component(.weekday, from: $0) == weekday } ?? base
    }
}
