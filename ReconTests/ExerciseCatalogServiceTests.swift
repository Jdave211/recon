import XCTest
@testable import Recon

final class ExerciseCatalogServiceTests: XCTestCase {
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
