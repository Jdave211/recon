import SwiftData
import SwiftUI

@main
struct ReconApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [
            UserProfile.self,
            FoodEntry.self,
            WorkoutCompletion.self,
            WeightLog.self,
            DailyCheckIn.self
        ])
    }
}
