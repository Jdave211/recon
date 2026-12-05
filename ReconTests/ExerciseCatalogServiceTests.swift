import XCTest
@testable import Recon

final class ExerciseCatalogServiceTests: XCTestCase {
    func testIndexedCatalogLookupMatchesSourceIncludingUnknownID() {
        for exercise in ExerciseCatalogService.loadCatalog() {
            XCTAssertEqual(ExerciseCatalogService.exercise(id: exercise.id)?.id, exercise.id)
        }
        XCTAssertNil(ExerciseCatalogService.exercise(id: "missing-exercise"))
    }

    func testImageLoaderDownsamplesCachesAndHandlesMissingImages() async throws {
        let name = try XCTUnwrap(ExerciseCatalogService.loadCatalog().first?.localImageNames.first)
        let loader = BundleImageLoader()
        let firstResult = await loader.image(named: name, maximumPixelSize: 96)
        let first = try XCTUnwrap(firstResult)
        let cgImage = try XCTUnwrap(first.cgImage)
        XCTAssertLessThanOrEqual(max(cgImage.width, cgImage.height), 96)
        let repeated = await loader.image(named: name, maximumPixelSize: 96)
        XCTAssertTrue(first === repeated, "Repeated rows should reuse decoded pixels")
        let detailResult = await loader.image(named: name, maximumPixelSize: 1024)
        let detail = try XCTUnwrap(detailResult)
        XCTAssertFalse(first === detail, "Detail images need their own resolution")
        let missing = await loader.image(named: "not-a-bundled-image.jpg", maximumPixelSize: 96)
        XCTAssertNil(missing)
    }

    private var swapProfile: ProfileSnapshot {
        ProfileSnapshot(goal: .bulk, sex: .male, age: 30, heightInches: 70,
            currentWeightPounds: 180, activityLevel: .moderate, experience: .intermediate,
            equipment: [.fullGym], preferredTrainingWeekdays: [2, 4, 6], wantsCardio: false)
    }

    private func swapItem(_ id: String, reps: Int = 8) throws -> WorkoutItem {
        let exercise = try XCTUnwrap(ExerciseCatalogService.loadCatalog().first { $0.id == id })
        return WorkoutItem(id: id, title: exercise.name, detail: "", category: "Strength", estimatedMinutes: 6,
            prescribedSets: 3, minimumReps: reps, maximumReps: reps, targetRepsInReserve: 2,
            loadBasis: exercise.resolvedLoadBasis, startingLoadPounds: 100, workingLoadPounds: 120,
            workingReps: reps, forecastWeeklyGainPercent: 2, forecastMaximumGainPercent: 20, restSeconds: 120)
    }

    func testSwapsPreserveMovementAndDoNotReplacePressWithFly() throws {
        let item = try swapItem("Barbell_Bench_Press_-_Medium_Grip")
        let options = WorkoutSubstitutionEngine.alternatives(for: item, in: [item], profile: swapProfile, equipment: .dumbbells)
        XCTAssertFalse(options.isEmpty)
        XCTAssertTrue(options.allSatisfy { $0.exercise.resolvedMovementPattern == .horizontalPush && $0.exercise.mechanic == "compound" })
        XCTAssertFalse(options.contains { $0.exercise.name.lowercased().contains("fly") })
    }

    func testSwapsNeverDuplicateAnotherExerciseInSession() throws {
        let item = try swapItem("Barbell_Bench_Press_-_Medium_Grip")
        let first = try XCTUnwrap(WorkoutSubstitutionEngine.alternatives(for: item, in: [item], profile: swapProfile, equipment: .dumbbells).first)
        let occupied = WorkoutSubstitutionEngine.replacement(first.exercise, for: item, profile: swapProfile)
        var unrelatedSlot = occupied
        unrelatedSlot.originalExerciseID = nil
        XCTAssertFalse(WorkoutSubstitutionEngine.alternatives(for: item, in: [item, unrelatedSlot], profile: swapProfile, equipment: .dumbbells).contains { $0.id == first.id })
        // The currently swapped slot is not mistaken for a separate occupied slot.
        XCTAssertTrue(WorkoutSubstitutionEngine.alternatives(for: item, in: [occupied], profile: swapProfile, equipment: .dumbbells).contains { $0.id == first.id })
    }

    func testBodyweightSwapsAreEquipmentFreeAndProtectHeavyStrengthDose() throws {
        let item = try swapItem("Barbell_Bench_Press_-_Medium_Grip")
        let options = WorkoutSubstitutionEngine.alternatives(for: item, in: [item], profile: swapProfile, equipment: .bodyweight)
        XCTAssertFalse(options.isEmpty)
        XCTAssertTrue(options.allSatisfy { $0.exercise.requiredEquipment?.isEmpty == true })
        let heavy = try swapItem(item.id, reps: 3)
        XCTAssertTrue(WorkoutSubstitutionEngine.alternatives(for: heavy, in: [heavy], profile: swapProfile, equipment: .bodyweight).isEmpty)
    }

    func testSwapResetsForeignLoadAndForecastButPreservesSessionDose() throws {
        let item = try swapItem("Barbell_Bench_Press_-_Medium_Grip")
        let candidate = try XCTUnwrap(WorkoutSubstitutionEngine.alternatives(for: item, in: [item], profile: swapProfile, equipment: .dumbbells).first?.exercise)
        let replacement = WorkoutSubstitutionEngine.replacement(candidate, for: item, profile: swapProfile, knownLoad: 25)
        XCTAssertEqual(replacement.startingLoadPounds, 25)
        XCTAssertEqual(replacement.loadBasis, .perHand)
        XCTAssertNil(replacement.workingLoadPounds)
        XCTAssertNil(replacement.forecastWeeklyGainPercent)
        XCTAssertNil(replacement.forecastMaximumGainPercent)
        XCTAssertEqual(replacement.prescribedSets, item.prescribedSets)
        XCTAssertEqual(replacement.prescribedReps, item.prescribedReps)
        XCTAssertEqual(replacement.targetRepsInReserve, item.targetRepsInReserve)
        XCTAssertEqual(replacement.recommendedRestSeconds, item.recommendedRestSeconds)
    }

    func testCatalogWideSubstitutionAudit() {
        let catalog = ExerciseCatalogService.loadCatalog()
        let reviewed = catalog.filter { $0.isReviewedForPlans && $0.force != "static" }
        var coverage = [String: Int]()
        var gaps = [String: [String]]()
        for exercise in reviewed {
            let item = WorkoutItem(id: exercise.id, title: exercise.name, detail: "", category: "Strength", estimatedMinutes: 5,
                prescribedSets: 3, minimumReps: 8, maximumReps: 8, loadBasis: exercise.resolvedLoadBasis)
            for equipment in WorkoutSwapEquipment.allCases {
                let options = WorkoutSubstitutionEngine.alternatives(for: item, in: [item], profile: swapProfile, equipment: equipment, catalog: catalog)
                if !options.isEmpty { coverage[equipment.rawValue, default: 0] += 1 }
                else { gaps[equipment.rawValue, default: []].append(exercise.id) }
                XCTAssertEqual(options.count, Set(options.map(\.id)).count)
                for option in options {
                    XCTAssertNotEqual(option.id, item.id)
                    XCTAssertTrue(option.exercise.isReviewedForPlans)
                    XCTAssertTrue(equipment.includes(option.exercise))
                    XCTAssertTrue(WorkoutSubstitutionEngine.isCompatible(option.exercise, with: exercise, item: item, profile: swapProfile))
                    if exercise.resolvedMovementPattern == .armAccessory {
                        XCTAssertEqual(Set(option.exercise.primaryMuscles), Set(exercise.primaryMuscles))
                    }
                }
            }
        }
        print("SWAP_AUDIT reviewed=\(reviewed.count) covered=\(coverage) gapCounts=\(gaps.mapValues(\.count))")
        XCTAssertGreaterThan(coverage["gym", default: 0], 100)
    }

    func testBundledCatalogLoadsWithLocalImages() throws {
        let catalog = ExerciseCatalogService.loadCatalog()

        XCTAssertGreaterThan(catalog.count, 500)
        XCTAssertTrue(catalog.allSatisfy { !$0.name.isEmpty })
        XCTAssertTrue(catalog.allSatisfy { !$0.source.isEmpty && !$0.attribution.isEmpty })

        let illustratedExercise = catalog.first { !$0.localImageNames.isEmpty }
        XCTAssertNotNil(illustratedExercise)

        let imageName = try XCTUnwrap(illustratedExercise?.localImageNames.first)
        XCTAssertNotNil(Bundle.main.url(forResource: imageName, withExtension: nil))
    }

    func testRecommendationsPreferProfileEquipment() {
        let bodyweightProfile = ProfileSnapshot(
            goal: .cut,
            sex: .male,
            age: 30,
            heightInches: 70,
            currentWeightPounds: 180,
            activityLevel: .moderate,
            experience: .beginner,
            equipment: [.bodyweight],
            preferredTrainingWeekdays: [2, 4, 6],
            wantsCardio: true
        )

        let recommendations = ExerciseCatalogService.recommendedExercises(for: bodyweightProfile, limit: 12)

        XCTAssertEqual(recommendations.count, 12)
        XCTAssertTrue(recommendations.prefix(4).allSatisfy { $0.equipment == "bodyweight" })
    }

    func testWorkoutTemplateItemsResolveToIllustratedExercises() {
        let profile = ProfileSnapshot(
            goal: .cut,
            sex: .male,
            age: 30,
            heightInches: 70,
            currentWeightPounds: 180,
            activityLevel: .moderate,
            experience: .intermediate,
            equipment: [.fullGym, .dumbbells, .bodyweight, .cardio],
            preferredTrainingWeekdays: [2, 3, 5, 7],
            wantsCardio: true
        )

        let itemIDsAndTitles = [
            ("bench", "Bench press", "Strength"),
            ("row", "Chest-supported row", "Strength"),
            ("ohp", "Overhead press", "Strength"),
            ("pulldown", "Lat pulldown", "Strength"),
            ("squat", "Back squat", "Strength"),
            ("rdl", "Romanian deadlift", "Strength"),
            ("leg-press", "Leg press", "Strength"),
            ("calf", "Standing calf raise", "Accessory"),
            ("incline-db", "Incline dumbbell press", "Hypertrophy"),
            ("cable-row", "Seated cable row", "Hypertrophy"),
            ("lateral-raise", "Lateral raise", "Accessory"),
            ("curl-triceps", "Curl + triceps pressdown", "Accessory"),
            ("deadlift", "Deadlift or trap-bar deadlift", "Strength"),
            ("bulgarian", "Bulgarian split squat", "Hypertrophy"),
            ("hamstring-curl", "Hamstring curl", "Accessory"),
            ("cable-crunch", "Cable crunch", "Core"),
            ("goblet-squat", "Goblet squat", "Strength"),
            ("db-press", "Dumbbell press", "Strength"),
            ("db-row", "One-arm dumbbell row", "Strength"),
            ("pushup", "Push-ups", "Strength"),
            ("split-squat", "Split squats", "Strength"),
            ("inverted-row", "Table or towel rows", "Strength"),
            ("plank", "Plank", "Core"),
            ("steps", "Steps", "Activity"),
            ("mobility", "Mobility", "Recovery"),
            ("zone2", "Easy cardio", "Cardio"),
            ("post-lift-cardio", "Post-lift incline walk", "Cardio")
        ]

        for (id, title, category) in itemIDsAndTitles {
            let item = WorkoutItem(id: id, title: title, detail: "", category: category, estimatedMinutes: 10)
            let exercise = ExerciseCatalogService.displayExercise(for: item, profile: profile)
            XCTAssertNotNil(exercise, "\(title) should resolve to a catalog exercise")
            XCTAssertFalse(exercise?.localImageNames.isEmpty ?? true, "\(title) should resolve to a local image")
        }
    }
}
