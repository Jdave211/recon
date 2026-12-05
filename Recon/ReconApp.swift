import SwiftData
import SwiftUI

@main
struct ReconApp: App {
    @StateObject private var authSession = AuthSessionStore()
    @StateObject private var syncEngine = SyncEngine()
    private let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: LocalSchemaState.self, GoalCycle.self, UserProfile.self,
                FoodEntry.self, WorkoutCompletion.self, WeightLog.self, BodyProgressPhoto.self,
                BodyProgressCheckIn.self, DailyCheckIn.self, NutritionDayLog.self, PlanRevision.self,
                WeeklyProgressReview.self, WorkoutSessionLog.self, ExercisePerformanceLog.self,
                WorkoutSetLog.self, ExerciseSubstitutionPreference.self, WorkoutExerciseSwap.self, TrainingPlanAdjustment.self,
                DailyActivitySummary.self, HealthBodyMeasurement.self, HealthWorkoutRecord.self,
                HealthRecoverySummary.self, HealthNutritionSummary.self, AppleHealthConnection.self,
                ProgressScoreRecord.self, ProgressAchievement.self, BodyScanRecord.self,
                BodyScanMeasurement.self, AnatomyGoal.self, AnatomyRegionPriority.self,
                WorkoutProgramRecord.self, ReconAccount.self, SyncRecordMetadata.self, SyncOutboxEntry.self)
#if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-reconResetPlan") {
                let profileID = arguments.firstIndex(of: "-reconRestartProfileID")
                    .flatMap { arguments.indices.contains($0 + 1) ? UUID(uuidString: arguments[$0 + 1]) : nil }
                try PlanRestart.clearPlanningData(container.mainContext)
                UserDefaults.standard.set(profileID?.uuidString, forKey: "recon.restartProfileID")
                UserDefaults.standard.set("cleared", forKey: "recon.planRestartDiagnostic")
            }
#endif
        } catch {
            fatalError("Could not prepare Recon's local data: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(authSession)
                .environmentObject(syncEngine)
                .task { authSession.start() }
        }
        .modelContainer(container)
    }
}
