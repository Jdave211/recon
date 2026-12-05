import SwiftData
import XCTest
@testable import Recon

final class PersistenceTests: XCTestCase {
    @MainActor
    func testSyncMetadataSnapshotPreservesDatesAndRefreshesBetweenExports() async throws {
        let container = try ModelContainer(for: LocalSchemaState.self, GoalCycle.self, UserProfile.self,
            FoodEntry.self, WorkoutCompletion.self, WeightLog.self, BodyProgressPhoto.self,
            BodyProgressCheckIn.self, DailyCheckIn.self, NutritionDayLog.self, PlanRevision.self,
            WeeklyProgressReview.self, WorkoutSessionLog.self, ExercisePerformanceLog.self,
            WorkoutSetLog.self, ExerciseSubstitutionPreference.self, WorkoutExerciseSwap.self, TrainingPlanAdjustment.self,
            DailyActivitySummary.self, HealthBodyMeasurement.self, HealthWorkoutRecord.self,
            HealthRecoverySummary.self, HealthNutritionSummary.self, AppleHealthConnection.self,
            ProgressScoreRecord.self, ProgressAchievement.self, BodyScanRecord.self,
            BodyScanMeasurement.self, AnatomyGoal.self, AnatomyRegionPriority.self,
            WorkoutProgramRecord.self, ReconAccount.self, SyncRecordMetadata.self, SyncOutboxEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let date = Calendar.current.startOfDay(for: .now)
        let profile = UserProfile(createdAt: date, goal: .bulk, sex: .male, age: 30,
            heightInches: 70, startingWeightPounds: 180, currentWeightPounds: 180,
            planStartDate: date, desiredTimelineWeeks: 2, activityLevel: .moderate,
            experience: .intermediate, equipment: [.fullGym], preferredTrainingWeekdays: [2, 4, 6], wantsCardio: false)
        context.insert(profile)
        context.insert(GoalCycle(profileID: profile.id, goal: .bulk, difficulty: nil,
            startingWeightPounds: 180, targetWeightPounds: 180, planStartDate: date,
            desiredTimelineWeeks: 2, effectiveTimelineWeeks: 2))
        struct Sample: Decodable { var program: GeneratedWorkoutProgram }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let url = try XCTUnwrap(Bundle.main.url(forResource: "plan-audit-samples", withExtension: "json"))
        var program = try XCTUnwrap(decoder.decode([Sample].self, from: Data(contentsOf: url)).first?.program)
        program.profileID = profile.id
        program.effectiveDate = date
        program.createdAt = date
        context.insert(try WorkoutProgramRecord(program: program))
        try context.save()

        struct Archive: Decodable { var rows: [Row] }
        struct Row: Decodable { var table: String; var id: UUID; var payload: Data }
        let store = NormalizedSyncStore()
        let userID = UUID()
        func schedule() throws -> [ScheduleItemRow] {
            let archive = try decoder.decode(Archive.self, from: store.exportData(userID: userID, context: context))
            return try archive.rows.filter { $0.table == ScheduleItemRow.table }
                .map { try decoder.decode(ScheduleItemRow.self, from: $0.payload) }
        }
        let initial = try schedule()
        let first = try XCTUnwrap(initial.first)
        XCTAssertEqual(first.updatedAt, date)
        let updated = date.addingTimeInterval(3600)
        let metadata = SyncRecordMetadata(recordID: first.id, recordType: ScheduleItemRow.table,
            contentHash: "fixture", updatedAt: updated, schemaVersion: 2)
        context.insert(metadata)
        // Same UUID in a different table must not supply this row's timestamp.
        context.insert(SyncRecordMetadata(recordID: first.id, recordType: ProfileRow.table,
            contentHash: "other-table", updatedAt: date.addingTimeInterval(7200), schemaVersion: 2))
        try context.save()
        let second = try schedule()
        XCTAssertEqual(second.count, initial.count)
        XCTAssertEqual(second.first(where: { $0.id == first.id })?.updatedAt, updated)
        metadata.updatedAt = updated.addingTimeInterval(60)
        try context.save()
        XCTAssertEqual(try schedule().first(where: { $0.id == first.id })?.updatedAt, metadata.updatedAt)
        context.delete(metadata)
        try context.save()
        XCTAssertEqual(try schedule().first(where: { $0.id == first.id })?.updatedAt, date)
        try await store.captureLocalChanges(userID: userID, context: context)
        let queued = try context.fetch(FetchDescriptor<SyncOutboxEntry>())
            .filter { $0.recordType == ScheduleItemRow.table && $0.operation == .upsert }
        XCTAssertEqual(Set(queued.map(\.recordID)), Set(initial.map(\.id)))
        let queuedRow = try XCTUnwrap(queued.first(where: { $0.recordID == first.id }))
        XCTAssertEqual(try decoder.decode(ScheduleItemRow.self, from: queuedRow.payload).updatedAt, date)
        let pendingCount = try context.fetchCount(FetchDescriptor<SyncOutboxEntry>())
        let cancelled = Task { @MainActor in
            try await store.captureLocalChanges(userID: userID, context: context)
        }
        cancelled.cancel()
        do {
            try await cancelled.value
            XCTFail("A cancelled capture must not enqueue a new snapshot")
        } catch is CancellationError { }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SyncOutboxEntry>()), pendingCount)
    }

    @MainActor
    func testProgramCacheTracksScheduleEditsSyncReplacementAndInvalidPayloads() throws {
        struct Sample: Decodable { var program: GeneratedWorkoutProgram }
        let url = try XCTUnwrap(Bundle.main.url(forResource: "plan-audit-samples", withExtension: "json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let original = try XCTUnwrap(decoder.decode([Sample].self, from: Data(contentsOf: url)).first?.program)
        let record = try WorkoutProgramRecord(program: original)
        let initial = try XCTUnwrap(record.program)
        XCTAssertEqual(record.program, initial)
        try record.updateTrainingWeekdays([2, 4, 6])
        XCTAssertEqual(record.program?.trainingWeekdays, [2, 4, 6])
        XCTAssertEqual(record.program?.id, initial.id)

        var merged = try XCTUnwrap(record.program)
        merged.sessions[0].title = "Updated by sync"
        record.payload = try WorkoutProgramRecord(program: merged).payload
        XCTAssertEqual(record.program?.sessions.first?.title, "Updated by sync")

        let changedPayload = record.payload
        record.payload = Data("invalid sync payload".utf8)
        XCTAssertNil(record.program, "A corrupt update must not return a stale cached plan")
        XCTAssertNil(record.program)
        record.payload = changedPayload
        XCTAssertEqual(record.program?.trainingWeekdays, [2, 4, 6])
        XCTAssertEqual(record.program?.sessions.first?.title, "Updated by sync")

        // Two model instances may have the same ID but different payloads during a merge.
        let otherRecord = try WorkoutProgramRecord(program: original)
        XCTAssertEqual(otherRecord.program, initial)
        XCTAssertEqual(record.program?.trainingWeekdays, [2, 4, 6])

        let container = try ModelContainer(for: WorkoutProgramRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        container.mainContext.insert(record)
        try container.mainContext.save()
        let reopened = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<WorkoutProgramRecord>()).first)
        XCTAssertEqual(reopened.program, record.program, "Transient cache must not change the persisted schema or payload")
    }

    @MainActor
    func testRepeatedProgramReadPerformance() throws {
        struct Sample: Decodable { var program: GeneratedWorkoutProgram }
        let url = try XCTUnwrap(Bundle.main.url(forResource: "plan-audit-samples", withExtension: "json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let samples = try decoder.decode([Sample].self, from: Data(contentsOf: url))
        let record = try WorkoutProgramRecord(program: samples[1].program)
        XCTAssertNotNil(record.program)
        var count = 0
        measure {
            count = 0
            for _ in 0..<100 { count += record.program?.sessions.count ?? 0 }
        }
        XCTAssertEqual(count, samples[1].program.sessions.count * 100)
    }

    func testDirectPayloadCacheReadPerformance() throws {
        struct Sample: Decodable { var program: GeneratedWorkoutProgram }
        let url = try XCTUnwrap(Bundle.main.url(forResource: "plan-audit-samples", withExtension: "json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let sample = try XCTUnwrap(decoder.decode([Sample].self, from: Data(contentsOf: url)).dropFirst().first)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = try encoder.encode(sample.program)
        let cache = WorkoutProgramPayloadCache()
        XCTAssertNotNil(cache.program(for: payload))
        var count = 0
        measure {
            count = 0
            for _ in 0..<100 { count += cache.program(for: payload)?.sessions.count ?? 0 }
        }
        XCTAssertEqual(count, sample.program.sessions.count * 100)
    }

    @MainActor
    func testDaySpecificSwapPersistsRestoresAndDoesNotCreateWorkoutLogs() throws {
        let container = try workoutRecordingContainer()
        let context = container.mainContext
        let profile = ProfileSnapshot(goal: .bulk, sex: .male, age: 30, heightInches: 70, currentWeightPounds: 180,
            activityLevel: .moderate, experience: .intermediate, equipment: [.fullGym],
            preferredTrainingWeekdays: [2, 4, 6], wantsCardio: false)
        let profileID = UUID()
        let source = WorkoutItem(id: "Barbell_Bench_Press_-_Medium_Grip", title: "Bench press", detail: "", category: "Strength",
            estimatedMinutes: 5, prescribedSets: 2, minimumReps: 8, maximumReps: 8, loadBasis: .total, startingLoadPounds: 65)
        let prescription = WorkoutPrescription(id: "swap-test", date: .now, title: "Push", focus: "", items: [source])
        let candidates = WorkoutSubstitutionEngine.alternatives(for: source, in: [source], profile: profile, equipment: .dumbbells)
        let candidate = try XCTUnwrap(candidates.first?.exercise)
        let replacement = WorkoutSubstitutionEngine.replacement(candidate, for: source, profile: profile)
        let recorder = WorkoutSessionRecorder(context: context)
        try recorder.saveSwap(source: source, current: source, replacement: replacement, profileID: profileID, profile: profile, in: prescription)
        var records = try ModelContext(container).fetch(FetchDescriptor<WorkoutExerciseSwap>())
        let swapped = WorkoutSubstitutionEngine.applying(records, to: prescription, profileID: profileID)
        XCTAssertEqual(swapped.items.first?.id, candidate.id)
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSetLog>()).isEmpty)
        XCTAssertEqual(WorkoutSubstitutionEngine.applying(records, to: prescription, profileID: UUID()), prescription)
        var tomorrow = prescription
        tomorrow.date = Calendar.current.date(byAdding: .day, value: 1, to: prescription.date)!
        XCTAssertEqual(WorkoutSubstitutionEngine.applying(records, to: tomorrow, profileID: profileID), tomorrow)
        let secondCandidate = try XCTUnwrap(candidates.dropFirst().first?.exercise)
        let second = WorkoutSubstitutionEngine.replacement(secondCandidate, for: source, profile: profile)
        try recorder.saveSwap(source: source, current: replacement, replacement: second, profileID: profileID, profile: profile, in: swapped)
        records = try context.fetch(FetchDescriptor<WorkoutExerciseSwap>())
        XCTAssertEqual(records.count, 1)
        let swappedAgain = WorkoutSubstitutionEngine.applying(records, to: prescription, profileID: profileID)
        XCTAssertEqual(swappedAgain.items.first?.id, second.id)
        try recorder.saveSwap(source: source, current: second, replacement: nil, profileID: profileID, profile: profile, in: swappedAgain)
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutExerciseSwap>()).isEmpty)
        try recorder.recordSet(item: source, index: 0, reps: 8, loadPounds: 65, repsInReserve: 2, in: prescription)
        XCTAssertThrowsError(try recorder.saveSwap(source: source, current: source, replacement: replacement,
            profileID: profileID, profile: profile, in: prescription))
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSetLog>()).count, 1)
    }

    @MainActor
    func testWorkoutCheckboxesAreReversibleAndNeverInventPerformance() throws {
        let container = try workoutRecordingContainer()
        let context = container.mainContext
        let recorder = WorkoutSessionRecorder(context: context)
        let prescription = workoutRecordingPrescription()
        try recorder.setCompletion([prescription.items[0]], complete: true, in: prescription)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutCompletion>()).count, 1)
        XCTAssertNil(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).first?.completedAt)
        try recorder.setCompletion(prescription.items, complete: true, in: prescription)
        try recorder.setCompletion(prescription.items, complete: true, in: prescription)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutCompletion>()).count, 2)
        XCTAssertNotNil(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).first?.completedAt)
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSetLog>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<ExercisePerformanceLog>()).isEmpty)
        try recorder.setCompletion([prescription.items[0]], complete: false, in: prescription)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutCompletion>()).count, 1)
        XCTAssertNil(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).first?.completedAt)
        let reopened = ModelContext(container)
        XCTAssertEqual(try reopened.fetch(FetchDescriptor<WorkoutCompletion>()).count, 1)
    }

    @MainActor
    func testGuidedSetsPersistIndividuallyAndCompleteOnlyAfterLastSet() throws {
        let container = try workoutRecordingContainer()
        let context = container.mainContext
        let recorder = WorkoutSessionRecorder(context: context)
        var prescription = workoutRecordingPrescription()
        prescription.items = [prescription.items[0]]
        let item = prescription.items[0]
        try recorder.recordSet(item: item, index: 0, reps: 8, loadPounds: 25, repsInReserve: 3, in: prescription)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSetLog>()).count, 1)
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutCompletion>()).isEmpty)
        XCTAssertNil(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).first?.completedAt)
        // A repeated tap updates the same set, not a duplicate measurement.
        try recorder.recordSet(item: item, index: 0, reps: 8, loadPounds: 22.5, repsInReserve: 2, in: prescription)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSetLog>()).count, 1)
        let reopened = ModelContext(container)
        XCTAssertEqual(try reopened.fetch(FetchDescriptor<WorkoutSetLog>()).first?.loadPounds, 22.5)
        try recorder.recordSet(item: item, index: 1, reps: 8, loadPounds: 22.5, repsInReserve: nil, in: prescription)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSetLog>()).count, 2)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ExercisePerformanceLog>()).first?.reportedRepsInReserve, 2)
        XCTAssertNotNil(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).first?.completedAt)
        try recorder.setCompletion([item], complete: false, in: prescription)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSetLog>()).count, 2, "Undo completion must preserve actual lifting records")
    }

    @MainActor
    func testGuidedRecordingRejectsInvalidMeasurementsAndFutureDays() throws {
        let container = try workoutRecordingContainer()
        let context = container.mainContext
        let recorder = WorkoutSessionRecorder(context: context)
        var prescription = workoutRecordingPrescription()
        let item = prescription.items[0]
        for load in [0.0, -5, .nan, .infinity] {
            XCTAssertThrowsError(try recorder.recordSet(item: item, index: 0, reps: 8, loadPounds: load, repsInReserve: nil, in: prescription))
        }
        XCTAssertThrowsError(try recorder.recordSet(item: item, index: 2, reps: 8, loadPounds: 25, repsInReserve: nil, in: prescription))
        XCTAssertThrowsError(try recorder.recordSet(item: item, index: 0, reps: 0, loadPounds: 25, repsInReserve: nil, in: prescription))
        prescription.date = Calendar.current.date(byAdding: .day, value: 2, to: .now)!
        XCTAssertThrowsError(try recorder.setCompletion(prescription.items, complete: true, in: prescription))
        XCTAssertThrowsError(try recorder.recordSet(item: item, index: 0, reps: 8, loadPounds: 25, repsInReserve: nil, in: prescription))
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSetLog>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).isEmpty)
    }

    @MainActor
    func testCompletionDoesNotFinishAnotherSessionOnTheSameDay() throws {
        let container = try workoutRecordingContainer()
        let context = container.mainContext
        let other = WorkoutSessionLog(date: .now, prescriptionID: "another-session", title: "Another workout")
        context.insert(other)
        let prescription = workoutRecordingPrescription()
        try WorkoutSessionRecorder(context: context).setCompletion(prescription.items, complete: true, in: prescription)
        XCTAssertNil(other.completedAt)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).count, 2)
    }

    @MainActor
    private func workoutRecordingContainer() throws -> ModelContainer {
        try ModelContainer(for: WorkoutSessionLog.self, ExercisePerformanceLog.self, WorkoutSetLog.self, WorkoutCompletion.self, WorkoutExerciseSwap.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func workoutRecordingPrescription() -> WorkoutPrescription {
        let item = WorkoutItem(id: "press", title: "Dumbbell press", detail: "", category: "Strength", estimatedMinutes: 5,
            prescribedSets: 2, minimumReps: 8, maximumReps: 8, loadBasis: .perHand, startingLoadPounds: 25)
        var second = item
        second.id = "row"
        second.title = "Dumbbell row"
        return WorkoutPrescription(id: "recording-fixture", date: .now, title: "Workout", focus: "", items: [item, second])
    }

    func testDatabaseCodingRoundTripsAcronymFieldsUsingActualColumnNames() throws {
        struct Row: Codable, Equatable {
            var userID: UUID
            var sourceIDs: [String]
            var goalCycleID: UUID
            var providerRequestID: String
            var schemaVersion: Int
        }
        let row = Row(userID: UUID(), sourceIDs: ["acsm"], goalCycleID: UUID(), providerRequestID: "request", schemaVersion: 2)
        let data = try ReconDatabaseCoding.encoder().encode(row)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(object["source_ids"])
        XCTAssertNotNil(object["user_id"])
        XCTAssertNotNil(object["goal_cycle_id"])
        XCTAssertNotNil(object["provider_request_id"])
        XCTAssertNil(object["source_i_ds"])
        XCTAssertEqual(try ReconDatabaseCoding.decoder().decode(Row.self, from: data), row)
    }

    func testDatabaseDatesAcceptPostgresFractionalAndWholeSecondTimestamps() throws {
        struct Row: Decodable { let serverUpdatedAt: Date }
        let decoder = ReconDatabaseCoding.decoder()
        let whole = try decoder.decode(Row.self, from: Data(#"{"server_updated_at":"2026-09-10T04:48:15Z"}"#.utf8))
        let fractional = try decoder.decode(Row.self, from: Data(#"{"server_updated_at":"2026-09-10T04:48:15.282533+00:00"}"#.utf8))
        XCTAssertEqual(fractional.serverUpdatedAt.timeIntervalSince(whole.serverUpdatedAt), 0.282533, accuracy: 0.001)
    }

    @MainActor
    func testReplacementPlanDeactivatesPredecessorBeforeActivationRegardlessOfQueueOrder() throws {
        let now = Date.now
        let replacement = SyncOutboxEntry(recordID: UUID(), recordType: "workout_programs", operation: .upsert,
            payload: Data(#"{"isActive":true}"#.utf8), createdAt: now)
        let previous = SyncOutboxEntry(recordID: UUID(), recordType: "workout_programs", operation: .upsert,
            payload: Data(#"{"isActive":false}"#.utf8), createdAt: now.addingTimeInterval(1))
        let session = SyncOutboxEntry(recordID: UUID(), recordType: "workout_program_sessions", operation: .upsert,
            payload: Data(), createdAt: now.addingTimeInterval(-1))
        let profile = SyncOutboxEntry(recordID: UUID(), recordType: "profiles", operation: .upsert,
            payload: Data(), createdAt: now.addingTimeInterval(2))
        let ordered = NormalizedSyncStore.orderedForUpload([replacement, session, previous, profile])
        XCTAssertEqual(ordered.map(\.id), [profile.id, previous.id, replacement.id, session.id])
        // Model the database's one-active-plan constraint during the upload sequence.
        var activePlans = 1
        for entry in ordered where entry.recordType == "workout_programs" {
            activePlans += entry.id == previous.id ? -1 : 1
            XCTAssertLessThanOrEqual(activePlans, 1)
        }
        XCTAssertEqual(activePlans, 1)
    }

    @MainActor
    func testPlanRestartClearsPlanningAndPendingSyncButPreservesLogs() throws {
        let container = try ModelContainer(for: UserProfile.self, GoalCycle.self,
            WorkoutProgramRecord.self, PlanRevision.self, TrainingPlanAdjustment.self,
            ExerciseSubstitutionPreference.self, WorkoutExerciseSwap.self, SyncOutboxEntry.self, SyncRecordMetadata.self,
            FoodEntry.self, WeightLog.self, WorkoutCompletion.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let profile = UserProfile(goal: .cut, sex: .male, age: 30, heightInches: 70,
            startingWeightPounds: 190, currentWeightPounds: 188, targetWeightPounds: 175,
            activityLevel: .moderate, experience: .intermediate, equipment: [.fullGym],
            preferredTrainingWeekdays: [2, 4, 6], wantsCardio: true)
        context.insert(profile)
        context.insert(ProgressEngine.makeInitialRevision(profile: profile.snapshot))
        context.insert(SyncOutboxEntry(recordID: profile.id, recordType: "profiles", operation: .upsert, payload: Data()))
        context.insert(SyncRecordMetadata(recordID: profile.id, recordType: "profiles", contentHash: "old"))
        context.insert(WeightLog(weightPounds: 188))
        context.insert(FoodEntry(name: "Breakfast", source: .manual, calories: 500, proteinGrams: 35, carbsGrams: 50, fatGrams: 15))
        context.insert(WorkoutCompletion(itemID: "bench", workoutTitle: "Upper", itemTitle: "Bench", status: .done))
        try context.save()
        let suite = "recon-reset-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data([1]), forKey: "recon.liftingOnboardingDraft.v3")
        try PlanRestart.clearPlanningData(context, defaults: defaults)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<UserProfile>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PlanRevision>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SyncOutboxEntry>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SyncRecordMetadata>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WeightLog>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FoodEntry>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<WorkoutCompletion>()), 1)
        XCTAssertNil(defaults.data(forKey: "recon.liftingOnboardingDraft.v3"))
    }

    @MainActor
    func testTrainingIntentSurvivesPersistenceAndSnapshotEdits() throws {
        let container = try ModelContainer(for: UserProfile.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let profile = UserProfile(goal: .bulk, sex: .male, age: 30, heightInches: 70,
            startingWeightPounds: 180, currentWeightPounds: 180, activityLevel: .light,
            experience: .intermediate, equipment: [.dumbbells], preferredTrainingWeekdays: [2, 5],
            wantsCardio: false, trainingGoalIntent: .liftHeavier)
        context.insert(profile)
        try context.save()
        let restored = try XCTUnwrap(ModelContext(container).fetch(FetchDescriptor<UserProfile>()).first)
        XCTAssertEqual(restored.snapshot.trainingGoalIntent, .liftHeavier)
        var updated = restored.snapshot
        updated.gymSessionMinutes = 30
        restored.apply(snapshot: updated)
        XCTAssertTrue(restored.snapshot.maintainsWeight)
        XCTAssertEqual(NutritionCalculator.plan(for: restored.snapshot).calorieDelta, 0)
    }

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
