import SwiftData
import XCTest
@testable import Recon

final class PersistenceTests: XCTestCase {
    @MainActor
    func testVersionTwoMigrationBootstrapsGoalWithoutLosingExistingRecords() throws {
        let container = try ModelContainer(
            for: LocalSchemaState.self, GoalCycle.self, UserProfile.self, FoodEntry.self,
            WeightLog.self, WorkoutCompletion.self, WeeklyProgressReview.self,
            ProgressAchievement.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let profile = UserProfile(
            goal: .cut,
            sex: .male,
            age: 30,
            heightInches: 70,
            startingWeightPounds: 190,
            currentWeightPounds: 188,
            targetWeightPounds: 175,
            activityLevel: .moderate,
            experience: .intermediate,
            equipment: [.fullGym],
            preferredTrainingWeekdays: [2, 4, 6],
            wantsCardio: true
        )
        let food = FoodEntry(name: "Breakfast", source: .manual, calories: 500, proteinGrams: 35, carbsGrams: 50, fatGrams: 15)
        let weight = WeightLog(weightPounds: 188)
        let completion = WorkoutCompletion(itemID: "bench", workoutTitle: "Upper", itemTitle: "Bench press", status: .done)
        let achievement = ProgressAchievement(key: "first-workout", points: 25)
        context.insert(profile)
        context.insert(food)
        context.insert(weight)
        context.insert(completion)
        context.insert(achievement)
        try context.save()

        try LocalDataMigrator.migrate(context)
        try LocalDataMigrator.migrate(context)

        XCTAssertEqual(try context.fetch(FetchDescriptor<LocalSchemaState>()).first?.version, 2)
        XCTAssertEqual(try context.fetch(FetchDescriptor<GoalCycle>()).count, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<FoodEntry>()).first?.id, food.id)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WeightLog>()).first?.id, weight.id)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutCompletion>()).first?.id, completion.id)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ProgressAchievement>()).first?.id, achievement.id)
    }

    func testTrainingPreferencesRoundTripThroughProfileSnapshot() throws {
        let container = try ModelContainer(
            for: UserProfile.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let profile = UserProfile(
            goal: .cut,
            sex: .male,
            age: 30,
            heightInches: 70,
            startingWeightPounds: 190,
            currentWeightPounds: 190,
            targetWeightPounds: 175,
            activityLevel: .moderate,
            experience: .intermediate,
            equipment: [.fullGym, .cardio],
            preferredTrainingWeekdays: [2, 4, 6],
            wantsCardio: true,
            gymSessionMinutes: 45,
            preferredConditioning: [.swimming, .cycling],
            preferredSports: [.basketball, .soccer],
            openToConditioningSuggestions: false
        )
        context.insert(profile)
        try context.save()

        let fetched = try XCTUnwrap(context.fetch(FetchDescriptor<UserProfile>()).first)

        XCTAssertEqual(fetched.snapshot.gymSessionMinutes, 45)
        XCTAssertEqual(fetched.snapshot.preferredConditioning, [.swimming, .cycling])
        XCTAssertEqual(fetched.snapshot.preferredSports, [.basketball, .soccer])
        XCTAssertFalse(fetched.snapshot.openToConditioningSuggestions)
    }

    func testWorkoutCompletionCanBeSavedAndFetched() throws {
        let container = try ModelContainer(
            for: UserProfile.self, FoodEntry.self, WorkoutCompletion.self, WeightLog.self, BodyProgressPhoto.self, BodyProgressCheckIn.self, DailyCheckIn.self,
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
            for: UserProfile.self, FoodEntry.self, WorkoutCompletion.self, WeightLog.self, BodyProgressPhoto.self, BodyProgressCheckIn.self, DailyCheckIn.self,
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

    func testBodyProgressPhotoPreservesPoseAndImage() throws {
        let container = try ModelContainer(
            for: UserProfile.self, FoodEntry.self, WorkoutCompletion.self, WeightLog.self, BodyProgressPhoto.self, BodyProgressCheckIn.self, DailyCheckIn.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let imageData = Data([0x01, 0x02, 0x03])
        context.insert(BodyProgressPhoto(weightPounds: 185, pose: .front, imageData: imageData))
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<BodyProgressPhoto>())
        XCTAssertEqual(fetched.first?.pose, .front)
        XCTAssertEqual(fetched.first?.imageData, imageData)
        XCTAssertEqual(fetched.first?.weightPounds, 185)
    }

    func testBodyCheckInGroupsMeasurementsAndPhotos() throws {
        let container = try ModelContainer(
            for: UserProfile.self, FoodEntry.self, WorkoutCompletion.self, WeightLog.self, BodyProgressPhoto.self, BodyProgressCheckIn.self, DailyCheckIn.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let checkIn = BodyProgressCheckIn(weightPounds: 184, waistInches: 32.5, armInches: 15)
        let photo = BodyProgressPhoto(
            checkInID: checkIn.id,
            weightPounds: checkIn.weightPounds,
            pose: .side,
            imageData: Data([0x01])
        )

        context.insert(checkIn)
        context.insert(photo)
        try context.save()

        let fetchedCheckIn = try XCTUnwrap(context.fetch(FetchDescriptor<BodyProgressCheckIn>()).first)
        let fetchedPhoto = try XCTUnwrap(context.fetch(FetchDescriptor<BodyProgressPhoto>()).first)
        XCTAssertEqual(fetchedPhoto.checkInID, fetchedCheckIn.id)
        XCTAssertEqual(fetchedCheckIn.measurement(for: .waist), 32.5)
        XCTAssertEqual(fetchedCheckIn.measurement(for: .arm), 15)
    }

    func testProgressRevisionNutritionDayAndWorkoutSetsPersistTogether() throws {
        let container = try ModelContainer(
            for: NutritionDayLog.self,
            PlanRevision.self,
            WeeklyProgressReview.self,
            WorkoutSessionLog.self,
            ExercisePerformanceLog.self,
            WorkoutSetLog.self,
            DailyActivitySummary.self,
            ProgressScoreRecord.self,
            ProgressAchievement.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let item = WorkoutItem(
            id: "bench",
            title: "Bench press",
            detail: "3 x 4-6",
            category: "Strength",
            estimatedMinutes: 10,
            prescribedSets: 3,
            minimumReps: 4,
            maximumReps: 6,
            loadBasis: .total,
            progressionIncrementPounds: 5
        )
        let session = WorkoutSessionLog(date: .now, prescriptionID: "upper", title: "Upper")
        let exercise = ExercisePerformanceLog(sessionID: session.id, item: item, itemOrder: 0)
        let set = WorkoutSetLog(exerciseLogID: exercise.id, setIndex: 0, reps: 6, loadPounds: 135)
        let revision = PlanRevision(
            effectiveDate: .now,
            source: .initial,
            goal: .bulk,
            trainingMacros: MacroTarget(calories: 2_700, proteinGrams: 180, carbsGrams: 320, fatGrams: 75),
            restMacros: MacroTarget(calories: 2_500, proteinGrams: 180, carbsGrams: 270, fatGrams: 75),
            targetWeeklyChangePounds: 0.5,
            dailyStepTarget: 7_000,
            weeklyCardioMinutes: 60,
            rationale: "Initial"
        )
        let nutritionDay = NutritionDayLog(status: .finished, finishedAt: .now)

        context.insert(session)
        context.insert(exercise)
        context.insert(set)
        context.insert(revision)
        context.insert(nutritionDay)
        try context.save()

        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSetLog>()).first?.loadPounds, 135)
        XCTAssertEqual(try context.fetch(FetchDescriptor<PlanRevision>()).first?.trainingCalories, 2_700)
        XCTAssertEqual(try context.fetch(FetchDescriptor<NutritionDayLog>()).first?.status, .finished)
    }

    func testExerciseSubstitutionPreferencePersists() throws {
        let container = try ModelContainer(
            for: ExerciseSubstitutionPreference.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        context.insert(ExerciseSubstitutionPreference(
            originalExerciseID: "bench_press",
            replacementExerciseID: "dumbbell_press"
        ))
        try context.save()

        let preference = try XCTUnwrap(context.fetch(FetchDescriptor<ExerciseSubstitutionPreference>()).first)
        XCTAssertEqual(preference.originalExerciseID, "bench_press")
        XCTAssertEqual(preference.replacementExerciseID, "dumbbell_press")
        XCTAssertEqual(preference.useCount, 1)
    }

    func testTrainingPlanAdjustmentPersistsDecisionAndEffectiveDate() throws {
        let container = try ModelContainer(
            for: TrainingPlanAdjustment.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let effectiveDate = Date(timeIntervalSince1970: 1_800_086_400)
        context.insert(TrainingPlanAdjustment(
            signature: "move-monday-to-tuesday",
            effectiveDate: effectiveDate,
            kind: .rescheduleTrainingDay,
            decision: .accepted,
            title: "Move your Monday workout",
            evidence: "Monday was repeatedly missed.",
            proposedChange: "Train Tuesday instead.",
            fromWeekday: 2,
            toWeekday: 3
        ))
        try context.save()

        let adjustment = try XCTUnwrap(context.fetch(FetchDescriptor<TrainingPlanAdjustment>()).first)
        XCTAssertEqual(adjustment.kind, .rescheduleTrainingDay)
        XCTAssertEqual(adjustment.decision, .accepted)
        XCTAssertEqual(adjustment.effectiveDate, effectiveDate)
        XCTAssertEqual(adjustment.fromWeekday, 2)
        XCTAssertEqual(adjustment.toWeekday, 3)
    }

    @MainActor
    func testProgressScoreRecorderUpsertsOneRecordPerDay() throws {
        let container = try ModelContainer(
            for: ProgressScoreRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        var profile = ProfileSnapshot.preview
        profile.planStartDate = Date(timeIntervalSince1970: 1_800_000_000)
        var snapshot = ProgressSnapshot(
            state: .onPace,
            confidence: .medium,
            goalProgress: 0.4,
            trendWeightPounds: 180,
            expectedWeightPounds: 180,
            observedWeeklyChangePounds: nil,
            targetWeeklyChangePounds: -1,
            projectedCompletionDate: nil,
            uniqueRecentWeighInDays: 3,
            weighInsNeededForBaseline: 0,
            hasReliableTrend: false,
            isGoalComplete: false,
            nextAction: "Continue",
            trendPoints: [],
            adherence: .empty,
            physicalOutcomeProgress: 0.3,
            executionProgress: 0.5,
            performanceProgress: 0.4,
            combinedProgress: 0.4,
            rawCombinedProgress: 0.4,
            scoreIsProvisional: false
        )
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        try ProgressScoreRecorder.upsert(
            snapshot: snapshot,
            profile: profile,
            revisions: [],
            on: date,
            modelContext: context
        )
        let initialRecord = try XCTUnwrap(context.fetch(FetchDescriptor<ProgressScoreRecord>()).first)
        let initialUpdatedAt = initialRecord.updatedAt
        try ProgressScoreRecorder.upsert(
            snapshot: snapshot,
            profile: profile,
            revisions: [],
            on: date.addingTimeInterval(1_800),
            modelContext: context
        )
        XCTAssertEqual(initialRecord.updatedAt, initialUpdatedAt)

        snapshot.combinedProgress = 0.6
        snapshot.goalProgress = 0.6
        try ProgressScoreRecorder.upsert(
            snapshot: snapshot,
            profile: profile,
            revisions: [],
            on: date.addingTimeInterval(3_600),
            modelContext: context
        )

        let records = try context.fetch(FetchDescriptor<ProgressScoreRecord>())
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(record.combinedProgress, 0.6, accuracy: 0.001)
        XCTAssertEqual(record.policyVersion, 2)
    }
}
