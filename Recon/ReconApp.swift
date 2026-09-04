import SwiftData
import SwiftUI

@main
struct ReconApp: App {
    @StateObject private var authSession = AuthSessionStore()
    @StateObject private var syncEngine = SyncEngine()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(authSession)
                .environmentObject(syncEngine)
                .task { authSession.start() }
        }
        .modelContainer(for: [
            LocalSchemaState.self,
            GoalCycle.self,
            UserProfile.self,
            FoodEntry.self,
            WorkoutCompletion.self,
            WeightLog.self,
            BodyProgressPhoto.self,
            BodyProgressCheckIn.self,
            DailyCheckIn.self,
            NutritionDayLog.self,
            PlanRevision.self,
            WeeklyProgressReview.self,
            WorkoutSessionLog.self,
            ExercisePerformanceLog.self,
            WorkoutSetLog.self,
            ExerciseSubstitutionPreference.self,
            TrainingPlanAdjustment.self,
            DailyActivitySummary.self,
            HealthBodyMeasurement.self,
            HealthWorkoutRecord.self,
            HealthRecoverySummary.self,
            HealthNutritionSummary.self,
            AppleHealthConnection.self,
            ProgressScoreRecord.self,
            ProgressAchievement.self,
            BodyScanRecord.self,
            BodyScanMeasurement.self,
            AnatomyGoal.self,
            AnatomyRegionPriority.self,
            WorkoutProgramRecord.self,
            ReconAccount.self,
            SyncRecordMetadata.self,
            SyncOutboxEntry.self
        ])
    }
}
