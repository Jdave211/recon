import SwiftData
import XCTest
@testable import Recon

final class AnatomyMorphEngineTests: XCTestCase {
    func testProfileEstimateUsesHeightAndWeight() throws {
        let lighter = AnatomyMorphEngine.profileEstimatedMeasurements(
            heightInches: 70,
            weightPounds: 160
        )
        let heavier = AnatomyMorphEngine.profileEstimatedMeasurements(
            heightInches: 70,
            weightPounds: 220
        )

        XCTAssertEqual(lighter.count, 6)
        XCTAssertGreaterThan(
            try XCTUnwrap(heavier.first { $0.name == "waistGirth" }).value,
            try XCTUnwrap(lighter.first { $0.name == "waistGirth" }).value
        )
    }

    func testMorphSettingsAreCappedToRestrainedRange() {
        let capped = AnatomyMorphEngine.capped(
            AnatomyMorphSettings(
                leanerTorso: 2.5,
                upperBodyDevelopment: -0.4,
                lowerBodyDevelopment: 1.4,
                shoulderDevelopment: 1.8,
                armDevelopment: -1.4
            )
        )

        XCTAssertEqual(capped.leanerTorso, 1)
        XCTAssertEqual(capped.upperBodyDevelopment, -0.4)
        XCTAssertEqual(capped.lowerBodyDevelopment, 1)
        XCTAssertEqual(capped.shoulderDevelopment, 1)
        XCTAssertEqual(capped.armDevelopment, -1)
    }

    func testGoalAdjustmentsStayWithinProviderLimits() {
        let adjustments = AnatomyMorphEngine.measurementAdjustments(
            settings: AnatomyMorphSettings(
                leanerTorso: 1,
                upperBodyDevelopment: 1,
                lowerBodyDevelopment: 1
            ),
            priorities: [
                .chest: .highPriority,
                .arms: .highPriority,
                .quads: .highPriority,
                .calves: .highPriority
            ]
        )

        XCTAssertFalse(adjustments.isEmpty)
        XCTAssertTrue(adjustments.allSatisfy { (-10...8).contains($0.percentage) })
        XCTAssertEqual(adjustments.first(where: { $0.name == "waistGirth" })?.percentage, -8)
        XCTAssertEqual(adjustments.first(where: { $0.name == "bustGirth" })?.percentage, 8)
    }

    func testCurrentModelDoesNotHighlightGoalPriorities() {
        let current = AnatomyMorphEngine.renderState(
            measurements: [],
            heightInches: 70,
            weightPounds: 180,
            priorities: [.chest: .highPriority],
            isGoal: false
        )
        let goal = AnatomyMorphEngine.renderState(
            measurements: [],
            heightInches: 70,
            weightPounds: 180,
            priorities: [.chest: .highPriority],
            isGoal: true
        )

        XCTAssertEqual(current.highlights[MuscleRegion.chest.rawValue], 0)
        XCTAssertEqual(goal.highlights[MuscleRegion.chest.rawValue], 2)
        XCTAssertGreaterThan(current.torsoWidth, current.waistWidth)
    }

    func testFallbackAnatomyUsesSelectedSexForNeutralProportions() {
        let male = AnatomyMorphEngine.renderState(
            measurements: [],
            heightInches: 70,
            weightPounds: 180,
            sex: .male,
            priorities: [:],
            isGoal: false
        )
        let female = AnatomyMorphEngine.renderState(
            measurements: [],
            heightInches: 70,
            weightPounds: 180,
            sex: .female,
            priorities: [:],
            isGoal: false
        )

        XCTAssertGreaterThan(male.torsoWidth, female.torsoWidth)
        XCTAssertGreaterThan(female.hipWidth, male.hipWidth)
        XCTAssertGreaterThan(female.thighWidth, male.thighWidth)
    }

    func testPrioritiesRespectPerWorkoutVolumeCap() {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.anatomyPriorities = Dictionary(
            uniqueKeysWithValues: MuscleRegion.allCases.map { ($0, AnatomyPriority.highPriority) }
        )
        let items = [
            strengthItem(id: "bench"),
            strengthItem(id: "row"),
            strengthItem(id: "squat"),
            strengthItem(id: "rdl"),
            strengthItem(id: "calf"),
            strengthItem(id: "plank")
        ]

        for trainingIndex in 0..<4 {
            let adjusted = AnatomyMorphEngine.applyingWeeklyPriorities(
                to: items,
                profile: profile,
                trainingIndex: trainingIndex,
                trainingDayCount: 4
            )
            let addedSets = zip(items, adjusted).reduce(0) { result, pair in
                result + ((pair.1.prescribedSets ?? 0) - (pair.0.prescribedSets ?? 0))
            }
            XCTAssertLessThanOrEqual(addedSets, 2)
        }
    }

    func testTargetWeightBoundsRemainIndependentOfAnatomyPriorities() {
        var baseline = ProfileSnapshot.preview
        baseline.goal = .cut
        var prioritized = baseline
        prioritized.anatomyPriorities = [.core: .highPriority, .chest: .highPriority]

        XCTAssertEqual(
            NutritionCalculator.targetWeightBounds(for: baseline),
            NutritionCalculator.targetWeightBounds(for: prioritized)
        )
        XCTAssertEqual(
            NutritionCalculator.plan(for: baseline).weeklyAverageMacros,
            NutritionCalculator.plan(for: prioritized).weeklyAverageMacros
        )
    }

    private func strengthItem(id: String) -> WorkoutItem {
        WorkoutItem(
            id: id,
            title: id.capitalized,
            detail: "3 x 8-10",
            category: "Strength",
            estimatedMinutes: 8,
            prescribedSets: 3,
            minimumReps: 8,
            maximumReps: 10,
            loadBasis: .total,
            progressionIncrementPounds: 5
        )
    }
}

final class BodyScanServiceTests: XCTestCase {
    func testDeterministicScanGoalAndDeletionLifecycle() async throws {
        let service = DeterministicBodyScanService()
        let session = try await service.createSession(
            input: BodyScanInput(
                age: 30,
                sex: .male,
                heightInches: 70,
                weightPounds: 180,
                frontImageData: nil,
                sideImageData: nil
            )
        )
        let current = try await service.fetchResult(sessionID: session.id)
        let currentWaist = try XCTUnwrap(current.measurements.first { $0.name == "waistGirth" })

        let goal = try await service.createGoalAvatar(
            providerScanID: current.providerScanID,
            targetWeightPounds: 170,
            adjustments: [AnatomyMeasurementAdjustment(name: "waistGirth", percentage: -8)]
        )
        let goalWaist = try XCTUnwrap(goal.measurements.first { $0.name == "waistGirth" })

        XCTAssertEqual(session.status, .ready)
        XCTAssertEqual(current.topologySignature, goal.topologySignature)
        XCTAssertEqual(goalWaist.value, currentWaist.value * 0.92, accuracy: 0.001)

        try await service.deleteScan(providerScanID: current.providerScanID)
        do {
            _ = try await service.fetchResult(sessionID: session.id)
            XCTFail("Deleted scans must not remain retrievable")
        } catch let error as BodyScanServiceError {
            XCTAssertEqual(error, .invalidResponse)
        }
    }

    func testUnreadableCaptureReturnsNeutralValidationFailure() async {
        let validation = await VisionBodyCaptureValidationService().validate(imageData: Data([0x00]))

        XCTAssertFalse(validation.isValid)
        XCTAssertEqual(validation.issues, [.unreadableImage])
        XCTAssertEqual(validation.bodyConfidence, 0)
    }

    func testUnreadablePhotosCannotBeMapped() async {
        do {
            _ = try await VisionBodyPhotoMappingService().map(
                frontImageData: Data([0x00]),
                sideImageData: Data([0x00]),
                heightInches: 70
            )
            XCTFail("Unreadable photos must not produce body measurements")
        } catch let error as BodyPhotoMappingError {
            XCTAssertEqual(error, .unreadableImage)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

final class AnatomyPersistenceTests: XCTestCase {
    func testScanGoalMeasurementsAndPrioritiesPersistTogether() throws {
        let container = try ModelContainer(
            for: BodyScanRecord.self,
            BodyScanMeasurement.self,
            AnatomyGoal.self,
            AnatomyRegionPriority.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let scan = BodyScanRecord(
            providerID: "scan-1",
            provider: .deterministicMock,
            status: .ready,
            heightInches: 70,
            weightPounds: 180,
            topologySignature: "recon-anatomy-v1",
            sourcePhotosWereUploaded: false,
            currentGeometryData: Data([0x01])
        )
        let goal = AnatomyGoal(
            scanID: scan.id,
            goal: .cut,
            targetWeightPounds: 170,
            morphSettings: AnatomyMorphSettings(
                leanerTorso: 0.5,
                shoulderDevelopment: 0.65,
                calfDevelopment: -0.25
            )
        )

        context.insert(scan)
        context.insert(BodyScanMeasurement(scanID: scan.id, name: "waistGirth", value: 850, unit: "mm"))
        context.insert(goal)
        context.insert(AnatomyRegionPriority(goalID: goal.id, region: .chest, priority: .highPriority))
        try context.save()

        XCTAssertEqual(try context.fetch(FetchDescriptor<BodyScanRecord>()).first?.status, .ready)
        XCTAssertEqual(try context.fetch(FetchDescriptor<BodyScanMeasurement>()).first?.value, 850)
        let savedGoal = try context.fetch(FetchDescriptor<AnatomyGoal>()).first
        XCTAssertEqual(savedGoal?.targetWeightPounds, 170)
        XCTAssertEqual(savedGoal?.morphSettings.shoulderDevelopment, 0.65)
        XCTAssertEqual(savedGoal?.morphSettings.calfDevelopment, -0.25)
        XCTAssertEqual(try context.fetch(FetchDescriptor<AnatomyRegionPriority>()).first?.priority, .highPriority)
    }
}

final class OnboardingDraftStoreTests: XCTestCase {
    func testDraftRoundTripsAndClears() throws {
        let suiteName = "ReconTests.OnboardingDraft.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var draft = OnboardingDraft()
        draft.stepRaw = 6
        draft.goal = .bulk
        draft.sex = .male
        draft.age = 31
        draft.weight = 192
        draft.targetWeight = 205
        draft.equipment = [.fullGym, .dumbbells]
        draft.requestedTrainingDayCount = 3
        draft.trainingDays = [2, 4, 6]
        draft.preferredConditioning = [.sport]
        draft.preferredSports = [.soccer, .basketball]
        draft.mappedBodyMeasurements = [
            BodyScanMeasurementValue(name: "waistGirth", value: 860, unit: "mm")
        ]
        draft.bodyMappingSourceRaw = BodyPhotoMappingSource.profileEstimate.rawValue

        OnboardingDraftStore.save(draft, defaults: defaults)

        XCTAssertEqual(OnboardingDraftStore.load(defaults: defaults), draft)
        OnboardingDraftStore.clear(defaults: defaults)
        XCTAssertNil(OnboardingDraftStore.load(defaults: defaults))
    }

    func testInvalidDraftDataIsIgnored() throws {
        let suiteName = "ReconTests.OnboardingDraft.Invalid.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not-json".utf8), forKey: OnboardingDraftStore.storageKey)

        XCTAssertNil(OnboardingDraftStore.load(defaults: defaults))
    }

    func testVersionOneDraftMigratesToCurrentPaceStep() throws {
        let suiteName = "ReconTests.OnboardingDraft.Migration.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var legacyDraft = OnboardingDraft()
        legacyDraft.version = 1
        legacyDraft.stepRaw = 6
        OnboardingDraftStore.save(legacyDraft, defaults: defaults)

        let migrated = try XCTUnwrap(OnboardingDraftStore.load(defaults: defaults))
        XCTAssertEqual(migrated.version, OnboardingDraft.schemaVersion)
        XCTAssertEqual(migrated.stepRaw, 11)
    }

    func testVersionEightPhotoDraftReturnsToPreferences() throws {
        let suiteName = "ReconTests.OnboardingDraft.V8Photo.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var legacyDraft = OnboardingDraft()
        legacyDraft.version = 8
        legacyDraft.stepRaw = 5
        OnboardingDraftStore.save(legacyDraft, defaults: defaults)

        let migrated = try XCTUnwrap(OnboardingDraftStore.load(defaults: defaults))
        XCTAssertEqual(migrated.stepRaw, 9)
    }

    func testVersionEightScheduleDraftMovesToPlanReveal() throws {
        let suiteName = "ReconTests.OnboardingDraft.V8Plan.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var legacyDraft = OnboardingDraft()
        legacyDraft.version = 8
        legacyDraft.stepRaw = 8
        OnboardingDraftStore.save(legacyDraft, defaults: defaults)

        let migrated = try XCTUnwrap(OnboardingDraftStore.load(defaults: defaults))
        XCTAssertEqual(migrated.stepRaw, 12)
    }

    func testVersionNinePreferenceDraftFollowsItsScreen() throws {
        let suiteName = "ReconTests.OnboardingDraft.V9Preferences.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var legacyDraft = OnboardingDraft()
        legacyDraft.version = 9
        legacyDraft.stepRaw = 5
        OnboardingDraftStore.save(legacyDraft, defaults: defaults)

        let migrated = try XCTUnwrap(OnboardingDraftStore.load(defaults: defaults))
        XCTAssertEqual(migrated.stepRaw, 8)
    }

    func testVersionElevenPlanDraftMovesPastFitnessConnection() throws {
        let suiteName = "ReconTests.OnboardingDraft.V11Plan.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var legacyDraft = OnboardingDraft()
        legacyDraft.version = 11
        legacyDraft.stepRaw = 7
        OnboardingDraftStore.save(legacyDraft, defaults: defaults)

        let migrated = try XCTUnwrap(OnboardingDraftStore.load(defaults: defaults))
        XCTAssertEqual(migrated.stepRaw, 12)
    }
}
