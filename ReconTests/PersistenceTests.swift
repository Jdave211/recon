import SwiftData
import XCTest
@testable import Recon

final class PersistenceTests: XCTestCase {
    func testWorkoutCompletionCanBeSavedAndFetched() throws {
        let container = try ModelContainer(
            for: UserProfile.self, FoodEntry.self, WorkoutCompletion.self, WeightLog.self, DailyCheckIn.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let completion = WorkoutCompletion(itemID: "squat", workoutTitle: "Lower", itemTitle: "Back squat", status: .done)

        context.insert(completion)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<WorkoutCompletion>())
        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.status, .done)
    }

    func testFoodEntryCanBeEditedAndDeleted() throws {
        let container = try ModelContainer(
            for: UserProfile.self, FoodEntry.self, WorkoutCompletion.self, WeightLog.self, DailyCheckIn.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let entry = FoodEntry(name: "Bowl", source: .manual, calories: 500, proteinGrams: 30, carbsGrams: 55, fatGrams: 15)

        context.insert(entry)
        entry.calories = 550
        context.delete(entry)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<FoodEntry>())
        XCTAssertTrue(fetched.isEmpty)
    }
}
