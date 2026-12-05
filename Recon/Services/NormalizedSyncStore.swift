import CryptoKit
import Foundation
import SwiftData
import Supabase

@MainActor
final class NormalizedSyncStore {
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let timeZoneID: String
    private let payloadHasher = SyncPayloadHasher()

    init() {
        encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        timeZoneID = TimeZone.current.identifier
    }

    func captureLocalChanges(userID: UUID, context: ModelContext) async throws {
        try Task.checkCancellation()
        let rows = try localRows(userID: userID, context: context)
        // Only immutable row values cross actors. Keep ModelContext and models here,
        // while hashing suspends this task so UI work can run between capture phases.
        let hashes = try await payloadHasher.hashes(rows)
        try Task.checkCancellation()
        let localKeys = Set(rows.map(\.compoundKey))
        let metadata = try context.fetch(FetchDescriptor<SyncRecordMetadata>())
        let metadataByKey = Dictionary(uniqueKeysWithValues: metadata.map { ($0.compoundKey, $0) })
        var outbox = try context.fetch(FetchDescriptor<SyncOutboxEntry>())

        for (row, hash) in zip(rows, hashes) {
            let meta: SyncRecordMetadata
            if let existing = metadataByKey[row.compoundKey] {
                meta = existing
                guard existing.contentHash != hash else { continue }
                existing.contentHash = hash
                existing.updatedAt = row.isImmutable ? row.createdAt : .now
                existing.deletedAt = nil
                existing.schemaVersion = 2
            } else {
                meta = SyncRecordMetadata(
                    recordID: row.id,
                    recordType: row.table,
                    contentHash: hash,
                    updatedAt: row.createdAt,
                    schemaVersion: 2
                )
                context.insert(meta)
            }
            outbox.filter { $0.recordID == row.id && $0.recordType == row.table }.forEach(context.delete)
            let entry = SyncOutboxEntry(recordID: row.id, recordType: row.table, operation: .upsert, payload: row.payload)
            context.insert(entry)
            outbox.append(entry)
        }

        for meta in metadata where meta.schemaVersion >= 2 && !localKeys.contains(meta.compoundKey) && meta.deletedAt == nil {
            meta.deletedAt = .now
            meta.updatedAt = .now
            outbox.filter { $0.recordID == meta.recordID && $0.recordType == meta.recordType }.forEach(context.delete)
            let entry = SyncOutboxEntry(recordID: meta.recordID, recordType: meta.recordType, operation: .delete, payload: Data())
            context.insert(entry)
            outbox.append(entry)
        }
        try context.save()
    }

    func prepareDevice(userID: UUID, account: ReconAccount, client: SupabaseClient) async throws {
        try await registerDevice(userID: userID, account: account, client: client)
    }

    /// Deactivate the previous plan before uploading its replacement. Outbox insertion
    /// order can differ from program creation order, especially after a long sync.
    static func orderedForUpload(_ entries: [SyncOutboxEntry]) -> [SyncOutboxEntry] {
        let ranks = Dictionary(uniqueKeysWithValues: entries.map { entry in
            let payload = (try? JSONSerialization.jsonObject(with: entry.payload)) as? [String: Any]
            let inactive = entry.operation == .delete || payload?["isActive"] as? Bool == false
            return (entry.id, inactive ? 0 : 1)
        })
        return entries.filter { tables.contains($0.recordType) }.sorted {
            let left = tables.firstIndex(of: $0.recordType) ?? .max
            let right = tables.firstIndex(of: $1.recordType) ?? .max
            if left != right { return left < right }
            if $0.recordType == WorkoutProgramRow.table, ranks[$0.id] != ranks[$1.id] {
                return ranks[$0.id, default: 1] < ranks[$1.id, default: 1]
            }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func flushOutbox(userID: UUID, client: SupabaseClient, context: ModelContext) async throws {
        let entries = Self.orderedForUpload(try context.fetch(FetchDescriptor<SyncOutboxEntry>()))
        guard !entries.isEmpty else { return }
        let metadata = try context.fetch(FetchDescriptor<SyncRecordMetadata>())
        let metadataByKey = Dictionary(uniqueKeysWithValues: metadata.map { ($0.compoundKey, $0) })

        for entry in entries {
            let meta = metadataByKey["\(entry.recordType):\(entry.recordID.uuidString.lowercased())"]
            do {
                if entry.operation == .delete {
                    let timestamp = meta?.deletedAt ?? .now
                    try await client.from(entry.recordType)
                        .update(SyncDeletePatch(updatedAt: timestamp, deletedAt: timestamp))
                        .eq("user_id", value: userID.uuidString)
                        .eq("id", value: entry.recordID.uuidString)
                        .execute()
                } else {
                    try await upsert(entry: entry, timestamp: meta?.updatedAt ?? entry.createdAt, client: client)
                }
                meta?.lastSyncedAt = .now
                context.delete(entry)
                try context.save()
            } catch {
                entry.attemptCount += 1
                entry.lastAttemptAt = .now
                entry.lastError = sanitizedErrorCode(error)
                try? context.save()
                throw error
            }
        }
    }

    func pullRemote(userID: UUID, account: ReconAccount, client: SupabaseClient, context: ModelContext) async throws {
        let profileRows: [ProfileRow] = try await pull(ProfileRow.self, userID: userID, account: account, client: client)
        let goalRows: [GoalCycleRow] = try await pull(GoalCycleRow.self, userID: userID, account: account, client: client)
        try apply(profileRows, goals: goalRows, context: context)

        try await pullPreferences(userID: userID, account: account, client: client, context: context)

        let revisionRows: [PlanRevisionRow] = try await pull(PlanRevisionRow.self, userID: userID, account: account, client: client)
        try apply(revisionRows, context: context)
        try await pullPrograms(userID: userID, account: account, client: client, context: context)
        let _: [ScheduleItemRow] = try await pull(ScheduleItemRow.self, userID: userID, account: account, client: client)

        let nutritionRows: [NutritionDayRow] = try await pull(NutritionDayRow.self, userID: userID, account: account, client: client)
        try apply(nutritionRows, context: context)
        let foodRows: [FoodEntrySyncRow] = try await pull(FoodEntrySyncRow.self, userID: userID, account: account, client: client)
        try apply(foodRows, context: context)
        let weightRows: [WeightLogRow] = try await pull(WeightLogRow.self, userID: userID, account: account, client: client)
        try apply(weightRows, context: context)
        let checkinRows: [BodyCheckinRow] = try await pull(BodyCheckinRow.self, userID: userID, account: account, client: client)
        let measurementChanges: [BodyMeasurementRow] = try await pull(BodyMeasurementRow.self, userID: userID, account: account, client: client)
        let measurementRows: [BodyMeasurementRow] = checkinRows.isEmpty
            ? measurementChanges
            : try await fetchAll(BodyMeasurementRow.self, userID: userID, client: client)
        try apply(checkinRows, measurements: measurementRows, context: context)
        let dailyRows: [DailyCheckinRow] = try await pull(DailyCheckinRow.self, userID: userID, account: account, client: client)
        try apply(dailyRows, context: context)

        let sessionRows: [WorkoutSessionRow] = try await pull(WorkoutSessionRow.self, userID: userID, account: account, client: client)
        try apply(sessionRows, context: context)
        let exerciseRows: [WorkoutExerciseRow] = try await pull(WorkoutExerciseRow.self, userID: userID, account: account, client: client)
        try apply(exerciseRows, context: context)
        let setRows: [WorkoutSetRow] = try await pull(WorkoutSetRow.self, userID: userID, account: account, client: client)
        try apply(setRows, context: context)
        let completionRows: [WorkoutCompletionRow] = try await pull(WorkoutCompletionRow.self, userID: userID, account: account, client: client)
        try apply(completionRows, context: context)
        let substitutionRows: [SubstitutionPreferenceRow] = try await pull(SubstitutionPreferenceRow.self, userID: userID, account: account, client: client)
        try apply(substitutionRows, context: context)
        let activityRows: [ManualActivityRow] = try await pull(ManualActivityRow.self, userID: userID, account: account, client: client)
        try apply(activityRows, context: context)

        let reviewRows: [WeeklyReviewRow] = try await pull(WeeklyReviewRow.self, userID: userID, account: account, client: client)
        try apply(reviewRows, context: context)
        let adjustmentRows: [PlanAdjustmentRow] = try await pull(PlanAdjustmentRow.self, userID: userID, account: account, client: client)
        try apply(adjustmentRows, context: context)
        let scoreRows: [ProgressScoreRow] = try await pull(ProgressScoreRow.self, userID: userID, account: account, client: client)
        try apply(scoreRows, context: context)
        let achievementRows: [AchievementRow] = try await pull(AchievementRow.self, userID: userID, account: account, client: client)
        try apply(achievementRows, context: context)

        try refreshMetadata(userID: userID, context: context)
        try await registerDevice(userID: userID, account: account, client: client)
        try context.save()
    }

    func exportData(userID: UUID, context: ModelContext) throws -> Data {
        let rows = try localRows(userID: userID, context: context)
        let items = rows.map { LocalExportRow(table: $0.table, id: $0.id, payload: $0.payload) }
        return try encoder.encode(LocalExportArchive(exportedAt: .now, schemaVersion: 2, rows: items))
    }

    func recordSyncFailure(userID: UUID, operation: String, retryCount: Int, error: Error, client: SupabaseClient) async {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let row = DiagnosticInsert(id: UUID(), userID: userID, category: "sync", errorCode: sanitizedErrorCode(error), operation: operation, retryCount: min(max(retryCount, 0), 100), appVersion: version, metadata: [:], schemaVersion: 2)
        try? await client.from("diagnostic_events").insert(row).execute()
    }

    private func localRows(userID: UUID, context: ModelContext) throws -> [AnyLocalSyncRow] {
        guard let profile = try context.fetch(FetchDescriptor<UserProfile>()).first else { return [] }
        let cycles = try context.fetch(FetchDescriptor<GoalCycle>())
        guard let activeGoal = cycles.first(where: { $0.status == .active }) ?? cycles.last else { return [] }
        let sourceDeviceID = try context.fetch(FetchDescriptor<ReconAccount>())
            .first(where: { $0.userID == userID })?.installationID
        // Snapshot once per capture/export. A fetch inside each schedule-row lookup
        // caused a multi-second main-thread hang on device. Don't retain this across
        // captures: remote merges and local edits must be reflected on the next pass.
        let metadataDates = Dictionary(try context.fetch(FetchDescriptor<SyncRecordMetadata>())
            .map { ($0.compoundKey, $0.updatedAt) }, uniquingKeysWith: { first, _ in first })
        var collector = SyncRowCollector(encoder: encoder, metadataDates: metadataDates)
        let profileUpdatedAt = collector.metadataDate(table: ProfileRow.table, id: profile.id) ?? profile.createdAt

        try collector.add(ProfileRow(
            id: profile.id, userID: userID, biologicalSex: profile.sexRaw, ageYears: profile.age,
            heightInches: profile.heightInches, trainingExperience: profile.experienceRaw,
            baselineActivityLevel: profile.activityLevelRaw, preferredSessionMinutes: profile.gymSessionMinutes,
            wantsCardio: profile.wantsCardio, allowsConditioningSuggestions: profile.openToConditioningSuggestions,
            trainingGoalIntent: profile.trainingGoalIntentRaw,
            unitSystem: "us", timeZone: timeZoneID,
            createdAt: profile.createdAt, updatedAt: profileUpdatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2
        ))
        for goal in cycles {
            try collector.add(GoalCycleRow(
                id: goal.id, userID: userID, profileID: goal.profileID, goalType: goal.goalRaw, status: goal.statusRaw,
                difficulty: goal.difficultyRaw, startingWeightPounds: goal.startingWeightPounds,
                targetWeightPounds: goal.targetWeightPounds, planStartDate: DatabaseDay.string(goal.planStartDate),
                desiredTimelineWeeks: goal.desiredTimelineWeeks, effectiveTimelineWeeks: goal.effectiveTimelineWeeks,
                completedAt: goal.completedAt, createdAt: goal.createdAt, updatedAt: goal.updatedAt,
                serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2
            ))
        }

        let profileKey = profile.id.uuidString.lowercased()
        for weekday in profile.snapshot.preferredTrainingWeekdays.sorted() {
            let id = StableSyncID.make(profileKey, "weekday", String(weekday))
            try collector.add(TrainingDayRow(id: id, userID: userID, profileID: profile.id, weekday: weekday, createdAt: profile.createdAt, updatedAt: profileUpdatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for equipment in profile.snapshot.equipment.sorted(by: { $0.rawValue < $1.rawValue }) {
            let id = StableSyncID.make(profileKey, "equipment", equipment.rawValue)
            try collector.add(EquipmentRow(id: id, userID: userID, profileID: profile.id, equipment: equipment.rawValue, createdAt: profile.createdAt, updatedAt: profileUpdatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for activity in profile.snapshot.preferredConditioning.sorted(by: { $0.rawValue < $1.rawValue }) {
            let id = StableSyncID.make(profileKey, "conditioning", activity.rawValue)
            try collector.add(ActivityPreferenceRow(id: id, userID: userID, profileID: profile.id, preferenceKind: "conditioning", preferenceValue: activity.rawValue, createdAt: profile.createdAt, updatedAt: profileUpdatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for sport in profile.snapshot.preferredSports.sorted(by: { $0.rawValue < $1.rawValue }) {
            let id = StableSyncID.make(profileKey, "sport", sport.rawValue)
            try collector.add(ActivityPreferenceRow(id: id, userID: userID, profileID: profile.id, preferenceKind: "sport", preferenceValue: sport.rawValue, createdAt: profile.createdAt, updatedAt: profileUpdatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for (region, priority) in profile.snapshot.anatomyPriorities where priority != .maintain {
            let id = StableSyncID.make(activeGoal.id.uuidString.lowercased(), "muscle", region.rawValue)
            try collector.add(MusclePriorityRow(id: id, userID: userID, goalCycleID: activeGoal.id, muscleRegion: region.rawValue, priority: priority.rawValue, createdAt: activeGoal.createdAt, updatedAt: activeGoal.updatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }

        for revision in try context.fetch(FetchDescriptor<PlanRevision>()) {
            try collector.add(PlanRevisionRow(
                id: revision.id, userID: userID, goalCycleID: activeGoal.id, source: revision.sourceRaw,
                effectiveDate: DatabaseDay.string(revision.effectiveDate), goalType: revision.goalRaw,
                trainingCalories: revision.trainingCalories, trainingProteinGrams: revision.trainingProteinGrams,
                trainingCarbsGrams: revision.trainingCarbsGrams, trainingFatGrams: revision.trainingFatGrams,
                restCalories: revision.restCalories, restProteinGrams: revision.restProteinGrams,
                restCarbsGrams: revision.restCarbsGrams, restFatGrams: revision.restFatGrams,
                targetWeeklyChangePounds: revision.targetWeeklyChangePounds, dailyStepTarget: revision.dailyStepTarget,
                weeklyCardioMinutes: revision.weeklyCardioMinutes, rationale: revision.rationale, policyVersion: 1,
                createdAt: revision.createdAt, updatedAt: revision.createdAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2
            ))
        }

        let nutritionDays = try context.fetch(FetchDescriptor<NutritionDayLog>())
        for day in nutritionDays {
            try collector.add(NutritionDayRow(id: day.id, userID: userID, goalCycleID: activeGoal.id, localDay: DatabaseDay.string(day.date), timeZone: timeZoneID, status: day.statusRaw, finishedAt: day.finishedAt, createdAt: day.date, updatedAt: day.finishedAt ?? day.date, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for food in try context.fetch(FetchDescriptor<FoodEntry>()) {
            let dayID = nutritionDays.first(where: { Calendar.current.isDate($0.date, inSameDayAs: food.date) })?.id
            try collector.add(FoodEntrySyncRow(id: food.id, userID: userID, nutritionDayID: dayID, loggedAt: food.date, localDay: DatabaseDay.string(food.date), timeZone: timeZoneID, name: food.name, source: food.sourceRaw, calories: food.calories, proteinGrams: food.proteinGrams, carbsGrams: food.carbsGrams, fatGrams: food.fatGrams, servingAmount: nil, servingUnit: nil, servingDescription: food.servingDescription, notes: food.notes, providerID: food.providerID, providerName: food.providerName, wasConfirmed: food.wasConfirmed, createdAt: food.date, updatedAt: collector.metadataDate(table: FoodEntrySyncRow.table, id: food.id) ?? food.date, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for weight in try context.fetch(FetchDescriptor<WeightLog>()).filter({ $0.source == .manual }) {
            try collector.add(WeightLogRow(id: weight.id, userID: userID, goalCycleID: activeGoal.id, measuredAt: weight.date, localDay: DatabaseDay.string(weight.date), timeZone: timeZoneID, weightPounds: weight.weightPounds, sourceName: weight.sourceName, createdAt: weight.date, updatedAt: collector.metadataDate(table: WeightLogRow.table, id: weight.id) ?? weight.date, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }

        try appendBodyAndCheckins(to: &collector, userID: userID, goalID: activeGoal.id, context: context)
        try appendWorkoutExecution(to: &collector, userID: userID, goalID: activeGoal.id, context: context)
        try appendReviewsAndProgress(to: &collector, userID: userID, goalID: activeGoal.id, sourceDeviceID: sourceDeviceID, context: context)
        try appendPrograms(to: &collector, userID: userID, goalID: activeGoal.id, context: context)
        try appendSchedule(
            to: &collector,
            userID: userID,
            goal: activeGoal,
            profile: profile.snapshot,
            context: context
        )
        return collector.rows
    }

    private func appendBodyAndCheckins(to collector: inout SyncRowCollector, userID: UUID, goalID: UUID, context: ModelContext) throws {
        for checkin in try context.fetch(FetchDescriptor<BodyProgressCheckIn>()) {
            try collector.add(BodyCheckinRow(id: checkin.id, userID: userID, goalCycleID: goalID, weightLogID: checkin.weightLogID, checkedInAt: checkin.date, localDay: DatabaseDay.string(checkin.date), timeZone: timeZoneID, weightPounds: checkin.weightPounds, notes: checkin.notes, createdAt: checkin.date, updatedAt: collector.metadataDate(table: BodyCheckinRow.table, id: checkin.id) ?? checkin.date, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
            for kind in BodyMeasurementKind.allCases {
                guard let value = checkin.measurement(for: kind) else { continue }
                let id = StableSyncID.make(checkin.id.uuidString.lowercased(), "measurement", kind.rawValue)
                try collector.add(BodyMeasurementRow(id: id, userID: userID, bodyCheckinID: checkin.id, measurementKind: kind.rawValue, valueInches: value, createdAt: checkin.date, updatedAt: checkin.date, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
            }
        }
        for checkin in try context.fetch(FetchDescriptor<DailyCheckIn>()) {
            try collector.add(DailyCheckinRow(id: checkin.id, userID: userID, goalCycleID: goalID, localDay: DatabaseDay.string(checkin.date), timeZone: timeZoneID, energyLevel: checkin.energyLevel, note: checkin.note, createdAt: checkin.date, updatedAt: collector.metadataDate(table: DailyCheckinRow.table, id: checkin.id) ?? checkin.date, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
    }

    private func appendWorkoutExecution(to collector: inout SyncRowCollector, userID: UUID, goalID: UUID, context: ModelContext) throws {
        let catalogIDs = Set(ExerciseCatalogService.loadCatalog().map(\.id))
        let sessions = try context.fetch(FetchDescriptor<WorkoutSessionLog>())
        for session in sessions {
            try collector.add(WorkoutSessionRow(id: session.id, userID: userID, goalCycleID: goalID, scheduleItemID: nil, programSessionID: nil, localDay: DatabaseDay.string(session.date), timeZone: timeZoneID, title: session.title, loggingMode: "full", startedAt: session.startedAt, completedAt: session.completedAt, createdAt: session.startedAt, updatedAt: session.completedAt ?? session.startedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        let sessionIDs = Set(sessions.map(\.id))
        let exerciseLogs = try context.fetch(FetchDescriptor<ExercisePerformanceLog>()).filter { sessionIDs.contains($0.sessionID) }
        for exercise in exerciseLogs {
            try collector.add(WorkoutExerciseRow(id: exercise.id, userID: userID, workoutSessionID: exercise.sessionID, programExerciseID: nil, catalogExerciseID: catalogIDs.contains(exercise.itemID) ? exercise.itemID : nil, itemKey: exercise.itemID, title: exercise.title, exerciseOrder: exercise.itemOrder, prescribedSets: exercise.prescribedSets, minimumReps: exercise.minimumReps, maximumReps: exercise.maximumReps, loadBasis: exercise.loadBasisRaw, progressionIncrementPounds: exercise.progressionIncrementPounds, status: exercise.statusRaw, createdAt: sessions.first(where: { $0.id == exercise.sessionID })?.startedAt ?? .now, updatedAt: sessions.first(where: { $0.id == exercise.sessionID })?.completedAt ?? .now, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2, reportedRepsInReserve: exercise.reportedRepsInReserve))
        }
        let exerciseIDs = Set(exerciseLogs.map(\.id))
        for set in try context.fetch(FetchDescriptor<WorkoutSetLog>()).filter({ exerciseIDs.contains($0.exerciseLogID) }) {
            let date = exerciseLogs.first(where: { $0.id == set.exerciseLogID }).flatMap { exercise in sessions.first(where: { $0.id == exercise.sessionID })?.completedAt } ?? .now
            try collector.add(WorkoutSetRow(id: set.id, userID: userID, exerciseLogID: set.exerciseLogID, setIndex: set.setIndex, reps: set.reps, loadPounds: set.loadPounds, createdAt: date, updatedAt: date, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for completion in try context.fetch(FetchDescriptor<WorkoutCompletion>()) {
            try collector.add(WorkoutCompletionRow(id: completion.id, userID: userID, goalCycleID: goalID, workoutSessionID: nil, localDay: DatabaseDay.string(completion.date), timeZone: timeZoneID, itemKey: completion.itemID, workoutTitle: completion.workoutTitle, itemTitle: completion.itemTitle, status: completion.statusRaw, completedAt: completion.completedAt, createdAt: completion.completedAt, updatedAt: completion.completedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for preference in try context.fetch(FetchDescriptor<ExerciseSubstitutionPreference>()) {
            guard catalogIDs.contains(preference.originalExerciseID), catalogIDs.contains(preference.replacementExerciseID) else { continue }
            try collector.add(SubstitutionPreferenceRow(id: preference.id, userID: userID, originalExerciseID: preference.originalExerciseID, replacementExerciseID: preference.replacementExerciseID, useCount: preference.useCount, createdAt: preference.updatedAt, updatedAt: preference.updatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for activity in try context.fetch(FetchDescriptor<DailyActivitySummary>()).filter({ $0.source == .reconFallback }) {
            try collector.add(ManualActivityRow(id: activity.id, userID: userID, goalCycleID: goalID, localDay: DatabaseDay.string(activity.date), timeZone: timeZoneID, activityType: "dailySummary", steps: activity.hasStepData ? activity.steps : nil, minutes: activity.hasCardioData ? activity.cardioMinutes : nil, distanceMiles: activity.hasDistanceData ? activity.walkingRunningDistanceMiles : nil, createdAt: activity.date, updatedAt: collector.metadataDate(table: ManualActivityRow.table, id: activity.id) ?? activity.date, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
    }

    private func appendReviewsAndProgress(to collector: inout SyncRowCollector, userID: UUID, goalID: UUID, sourceDeviceID: UUID?, context: ModelContext) throws {
        for review in try context.fetch(FetchDescriptor<WeeklyProgressReview>()) {
            try collector.add(WeeklyReviewRow(id: review.id, userID: userID, goalCycleID: goalID, periodStart: DatabaseDay.string(review.periodStart), periodEnd: DatabaseDay.string(review.periodEnd), observedWeeklyChangePounds: review.observedWeeklyChangePounds, targetWeeklyChangePounds: review.targetWeeklyChangePounds, loggingCoverage: review.loggingCoverage, calorieAdherence: review.calorieAdherence, proteinAdherence: review.proteinAdherence, trainingAdherence: review.trainingAdherence, activityAdherence: review.activityAdherence, confidence: review.confidenceRaw, recommendation: review.recommendationRaw, decision: review.decisionRaw, proposedCalorieDelta: review.proposedCalorieDelta, proposedStepDelta: review.proposedStepDelta, title: review.title, detail: review.detail, decidedAt: review.decidedAt, appliedRevisionID: review.appliedRevisionID, createdAt: review.createdAt, updatedAt: review.decidedAt ?? review.createdAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for adjustment in try context.fetch(FetchDescriptor<TrainingPlanAdjustment>()) {
            try collector.add(PlanAdjustmentRow(id: adjustment.id, userID: userID, goalCycleID: goalID, signature: adjustment.signature, effectiveDate: DatabaseDay.string(adjustment.effectiveDate), appliedAt: adjustment.appliedAt, adjustmentKind: adjustment.kindRaw, decision: adjustment.decisionRaw, title: adjustment.title, evidence: adjustment.evidence, proposedChange: adjustment.proposedChange, currentSessionMinutes: adjustment.currentSessionMinutes, proposedSessionMinutes: adjustment.proposedSessionMinutes, fromWeekday: adjustment.fromWeekday, toWeekday: adjustment.toWeekday, createdAt: adjustment.createdAt, updatedAt: adjustment.appliedAt ?? adjustment.createdAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        let hasHealthActivity = try context.fetch(FetchDescriptor<DailyActivitySummary>()).contains { $0.source == .appleHealth }
        let hasHealthWeight = try context.fetch(FetchDescriptor<WeightLog>()).contains { $0.source == .appleHealth }
        let healthEvidenceExists = hasHealthActivity || hasHealthWeight
        for score in try context.fetch(FetchDescriptor<ProgressScoreRecord>()) {
            try collector.add(ProgressScoreRow(id: score.id, userID: userID, goalCycleID: goalID, planRevisionID: score.planRevisionID, sourceDeviceID: sourceDeviceID, localDay: score.dayKey, timeZone: timeZoneID, policyVersion: score.policyVersion, evidenceStartDate: DatabaseDay.string(score.evidenceStartDate), evidenceEndDate: DatabaseDay.string(score.evidenceEndDate), physicalOutcomeProgress: score.physicalOutcomeProgress, executionProgress: score.executionProgress, performanceProgress: score.performanceProgress, rawCombinedProgress: score.rawCombinedProgress, combinedProgress: score.combinedProgress, isProvisional: score.isProvisional, confidence: score.confidenceRaw, hasDeviceOnlyEvidence: healthEvidenceExists, createdAt: score.createdAt, updatedAt: score.updatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
        for achievement in try context.fetch(FetchDescriptor<ProgressAchievement>()) {
            try collector.add(AchievementRow(id: achievement.id, userID: userID, goalCycleID: goalID, achievementKey: achievement.key, awardedAt: achievement.awardedAt, points: achievement.points, createdAt: achievement.awardedAt, updatedAt: achievement.awardedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
        }
    }

    private func appendPrograms(to collector: inout SyncRowCollector, userID: UUID, goalID: UUID, context: ModelContext) throws {
        for record in try context.fetch(FetchDescriptor<WorkoutProgramRecord>()) {
            guard let program = record.program else { continue }
            let blockPayload = try encoder.encode(program.blocks).base64EncodedString()
            try collector.add(WorkoutProgramRow(id: record.id, userID: userID, goalCycleID: goalID, profileID: record.profileID, effectiveDate: program.blocks.first?.scheduledWeekStartDay ?? PlanCalendarDay.string(record.effectiveDate), policyVersion: record.policyVersion, catalogVersion: record.catalogVersion, modelName: record.modelName, providerRequestID: record.providerRequestID, requestHash: record.requestHash, programKey: program.programID.rawValue, durationWeeks: program.durationWeeks, blockPayload: blockPayload, splitID: program.splitID, splitName: program.splitName, rationale: program.rationale, sourceIDs: program.sourceIDs, trainingWeekdays: program.trainingWeekdays, isActive: record.isActive, createdAt: record.createdAt, updatedAt: record.createdAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
            let programKey = record.id.uuidString.lowercased()
            for (sessionOrder, session) in program.sessions.enumerated() {
                let sessionID = StableSyncID.make(programKey, "session", session.id)
                try collector.add(ProgramSessionRow(id: sessionID, userID: userID, programID: record.id, localKey: session.id, title: session.title, sessionOrder: sessionOrder, createdAt: record.createdAt, updatedAt: record.createdAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
                for (exerciseOrder, exercise) in session.exercises.enumerated() {
                    let exerciseID = StableSyncID.make(programKey, "exercise", session.id, exercise.slotID)
                    try collector.add(ProgramExerciseRow(id: exerciseID, userID: userID, programSessionID: sessionID, slotID: exercise.slotID, catalogExerciseID: exercise.catalogExerciseID, title: exercise.title, category: exercise.category, detail: exercise.detail, exerciseOrder: exerciseOrder, estimatedMinutes: exercise.estimatedMinutes, prescribedSets: exercise.prescribedSets, minimumReps: exercise.minimumReps, maximumReps: exercise.maximumReps, targetRepsInReserve: exercise.targetRepsInReserve, exerciseRole: exercise.role.rawValue, loadBasis: exercise.loadBasis.rawValue, progressionIncrementPounds: exercise.progressionIncrementPounds, selectionReason: exercise.selectionReason, createdAt: record.createdAt, updatedAt: record.createdAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
                    for (order, substitutionID) in exercise.substitutionIDs.enumerated() {
                        let id = StableSyncID.make(programKey, "sub", session.id, exercise.slotID, substitutionID)
                        try collector.add(ProgramSubstitutionRow(id: id, userID: userID, programExerciseID: exerciseID, catalogExerciseID: substitutionID, substitutionOrder: order, createdAt: record.createdAt, updatedAt: record.createdAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2))
                    }
                }
            }
        }
    }

    private func appendSchedule(
        to collector: inout SyncRowCollector,
        userID: UUID,
        goal: GoalCycle,
        profile: ProfileSnapshot,
        context: ModelContext
    ) throws {
        guard let record = try context.fetch(FetchDescriptor<WorkoutProgramRecord>())
            .filter({ $0.isActive && $0.effectiveDate <= .now })
            .max(by: { $0.effectiveDate < $1.effectiveDate }),
              let program = record.program,
              !program.sessions.isEmpty else { return }

        let revisions = try context.fetch(FetchDescriptor<PlanRevision>()).sorted { $0.effectiveDate < $1.effectiveDate }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: goal.planStartDate)
        let plannedWeeks = min(max(goal.effectiveTimelineWeeks ?? goal.desiredTimelineWeeks ?? 12, 1), 104)
        let plannedEnd = calendar.date(byAdding: .day, value: plannedWeeks * 7 - 1, to: start) ?? start
        let rollingEnd = calendar.date(byAdding: .day, value: 28, to: calendar.startOfDay(for: .now)) ?? plannedEnd
        let absoluteEnd = calendar.date(byAdding: .day, value: 104 * 7 - 1, to: start) ?? plannedEnd
        let end = min(max(plannedEnd, rollingEnd), absoluteEnd)
        guard start <= end else { return }

        var day = start
        while day <= end {
            let localDay = DatabaseDay.string(day)
            let revisionID = revisions.last(where: { $0.effectiveDate <= day })?.id
            let prescription = WorkoutPlanner.prescription(for: day, profile: profile, program: program)
            let strengthItems = prescription.items.filter(\.supportsSetLogging)
            let cardioItems = prescription.items.filter { $0.category == "Cardio" }
            let programSessionID = WorkoutPlanner.scheduledProgramSession(for: day, program: program, profile: profile)
                .flatMap { scheduled -> UUID? in
                    guard program.sessions.contains(where: { $0.id == scheduled.session.id }) else { return nil }
                    return StableSyncID.make(record.id.uuidString.lowercased(), "session", scheduled.session.id)
                }

            if !strengthItems.isEmpty {
                try addScheduleRow(
                    to: &collector, userID: userID, goalID: goal.id, programSessionID: programSessionID,
                    revisionID: revisionID, localDay: localDay, type: "strength", title: prescription.title,
                    target: Double(prescription.plannedSessionMinutes), unit: "minutes", createdAt: record.createdAt
                )
            } else {
                try addScheduleRow(
                    to: &collector, userID: userID, goalID: goal.id, programSessionID: nil,
                    revisionID: revisionID, localDay: localDay, type: "rest", title: "Recovery",
                    target: nil, unit: nil, createdAt: record.createdAt
                )
            }

            if prescription.dailyStepTarget > 0 {
                try addScheduleRow(
                    to: &collector, userID: userID, goalID: goal.id, programSessionID: nil,
                    revisionID: revisionID, localDay: localDay, type: "steps", title: "Daily steps",
                    target: Double(prescription.dailyStepTarget), unit: "steps", createdAt: record.createdAt
                )
            }
            if let cardio = cardioItems.first {
                try addScheduleRow(
                    to: &collector, userID: userID, goalID: goal.id, programSessionID: nil,
                    revisionID: revisionID, localDay: localDay, type: "conditioning", title: cardio.title,
                    target: Double(cardio.estimatedMinutes), unit: "minutes", createdAt: record.createdAt
                )
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? end.addingTimeInterval(1)
        }
    }

    private func addScheduleRow(
        to collector: inout SyncRowCollector,
        userID: UUID,
        goalID: UUID,
        programSessionID: UUID?,
        revisionID: UUID?,
        localDay: String,
        type: String,
        title: String,
        target: Double?,
        unit: String?,
        createdAt: Date
    ) throws {
        let id = StableSyncID.make(goalID.uuidString.lowercased(), "schedule", localDay, type)
        try collector.add(ScheduleItemRow(
            id: id, userID: userID, goalCycleID: goalID, programSessionID: programSessionID,
            planRevisionID: revisionID, localDay: localDay, timeZone: timeZoneID, itemType: type,
            title: title, targetValue: target, targetUnit: unit, createdAt: createdAt,
            updatedAt: collector.metadataDate(table: ScheduleItemRow.table, id: id) ?? createdAt,
            serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2
        ))
    }

    private func weekdayRank(_ weekday: Int) -> Int {
        weekday == 1 ? 7 : weekday - 1
    }

    private func upsert(entry: SyncOutboxEntry, timestamp: Date, client: SupabaseClient) async throws {
        switch entry.recordType {
        case ProfileRow.table: try await upsert(ProfileRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case GoalCycleRow.table: try await upsert(GoalCycleRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case TrainingDayRow.table: try await upsert(TrainingDayRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case EquipmentRow.table: try await upsert(EquipmentRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case ActivityPreferenceRow.table: try await upsert(ActivityPreferenceRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case MusclePriorityRow.table: try await upsert(MusclePriorityRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case PlanRevisionRow.table: try await upsert(PlanRevisionRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case WorkoutProgramRow.table: try await upsert(WorkoutProgramRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case ProgramSessionRow.table: try await upsert(ProgramSessionRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case ProgramExerciseRow.table: try await upsert(ProgramExerciseRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case ProgramSubstitutionRow.table: try await upsert(ProgramSubstitutionRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case ScheduleItemRow.table: try await upsert(ScheduleItemRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case NutritionDayRow.table: try await upsert(NutritionDayRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case FoodEntrySyncRow.table: try await upsert(FoodEntrySyncRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case WeightLogRow.table: try await upsert(WeightLogRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case BodyCheckinRow.table: try await upsert(BodyCheckinRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case BodyMeasurementRow.table: try await upsert(BodyMeasurementRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case DailyCheckinRow.table: try await upsert(DailyCheckinRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case WorkoutSessionRow.table: try await upsert(WorkoutSessionRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case WorkoutExerciseRow.table: try await upsert(WorkoutExerciseRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case WorkoutSetRow.table: try await upsert(WorkoutSetRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case WorkoutCompletionRow.table: try await upsert(WorkoutCompletionRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case SubstitutionPreferenceRow.table: try await upsert(SubstitutionPreferenceRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case ManualActivityRow.table: try await upsert(ManualActivityRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case WeeklyReviewRow.table: try await upsert(WeeklyReviewRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case PlanAdjustmentRow.table: try await upsert(PlanAdjustmentRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case ProgressScoreRow.table: try await upsert(ProgressScoreRow.self, data: entry.payload, timestamp: timestamp, client: client)
        case AchievementRow.table: try await upsert(AchievementRow.self, data: entry.payload, timestamp: timestamp, client: client)
        default: throw NormalizedSyncError.unsupportedTable(entry.recordType)
        }
    }

    private func upsert<Row: NormalizedSyncRow>(_ type: Row.Type, data: Data, timestamp: Date, client: SupabaseClient) async throws {
        var row = try decoder.decode(Row.self, from: data)
        row.updatedAt = Row.isImmutable ? row.createdAt : timestamp
        row.serverUpdatedAt = nil
        row.deletedAt = nil
        try await client.from(Row.table).upsert(row, onConflict: "user_id,id").execute()
    }

    private func pull<Row: NormalizedSyncRow>(
        _ type: Row.Type,
        userID: UUID,
        account: ReconAccount,
        client: SupabaseClient
    ) async throws -> [Row] {
        let cursor = account.syncCursors[Row.table]
        let rows: [Row]
        if let cursor {
            rows = try await client.from(Row.table)
                .select()
                .eq("user_id", value: userID.uuidString)
                .gte("server_updated_at", value: ISO8601DateFormatter().string(from: cursor.serverUpdatedAt))
                .order("server_updated_at", ascending: true)
                .order("id", ascending: true)
                .limit(1_000)
                .execute()
                .value
        } else {
            rows = try await client.from(Row.table)
                .select()
                .eq("user_id", value: userID.uuidString)
                .order("server_updated_at", ascending: true)
                .order("id", ascending: true)
                .limit(1_000)
                .execute()
                .value
        }
        let incremental = rows.filter { row in
            guard let cursor, let serverTime = row.serverUpdatedAt else { return true }
            return serverTime > cursor.serverUpdatedAt || (serverTime == cursor.serverUpdatedAt && row.id.uuidString > cursor.id.uuidString)
        }
        if let last = incremental.last, let serverTime = last.serverUpdatedAt {
            var cursors = account.syncCursors
            cursors[Row.table] = SyncCursor(serverUpdatedAt: serverTime, id: last.id)
            account.syncCursors = cursors
        }
        return incremental
    }

    private func fetchAll<Row: NormalizedSyncRow>(_ type: Row.Type, userID: UUID, client: SupabaseClient) async throws -> [Row] {
        try await client.from(Row.table)
            .select()
            .eq("user_id", value: userID.uuidString)
            .is("deleted_at", value: nil)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    private func registerDevice(userID: UUID, account: ReconAccount, client: SupabaseClient) async throws {
        let now = Date.now
        let cursorValues = account.syncCursors.mapValues {
            "\(ISO8601DateFormatter().string(from: $0.serverUpdatedAt))|\($0.id.uuidString.lowercased())"
        }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let row = AppDeviceRow(id: account.installationID, userID: userID, installationID: account.installationID, platform: "iOS", appVersion: version, syncCursors: cursorValues, lastSeenAt: now, createdAt: account.linkedAt, updatedAt: now, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2)
        try await client.from(AppDeviceRow.table).upsert(row, onConflict: "user_id,installation_id").execute()
    }

    private func pullPreferences(userID: UUID, account: ReconAccount, client: SupabaseClient, context: ModelContext) async throws {
        let dayChanges: [TrainingDayRow] = try await pull(TrainingDayRow.self, userID: userID, account: account, client: client)
        let equipmentChanges: [EquipmentRow] = try await pull(EquipmentRow.self, userID: userID, account: account, client: client)
        let activityChanges: [ActivityPreferenceRow] = try await pull(ActivityPreferenceRow.self, userID: userID, account: account, client: client)
        let priorityChanges: [MusclePriorityRow] = try await pull(MusclePriorityRow.self, userID: userID, account: account, client: client)
        guard !dayChanges.isEmpty || !equipmentChanges.isEmpty || !activityChanges.isEmpty || !priorityChanges.isEmpty else { return }
        guard let profile = try context.fetch(FetchDescriptor<UserProfile>()).first else { return }
        var snapshot = profile.snapshot

        for row in dayChanges {
            if row.deletedAt == nil { snapshot.preferredTrainingWeekdays.insert(row.weekday) }
            else { snapshot.preferredTrainingWeekdays.remove(row.weekday) }
        }
        for row in equipmentChanges {
            guard let value = EquipmentAccess(rawValue: row.equipment) else { continue }
            if row.deletedAt == nil { snapshot.equipment.insert(value) }
            else { snapshot.equipment.remove(value) }
        }
        for row in activityChanges {
            if row.preferenceKind == "conditioning", let value = ConditioningActivity(rawValue: row.preferenceValue) {
                if row.deletedAt == nil { snapshot.preferredConditioning.insert(value) }
                else { snapshot.preferredConditioning.remove(value) }
            } else if row.preferenceKind == "sport", let value = PreferredSport(rawValue: row.preferenceValue) {
                if row.deletedAt == nil { snapshot.preferredSports.insert(value) }
                else { snapshot.preferredSports.remove(value) }
            }
        }
        for row in priorityChanges {
            guard let region = MuscleRegion(rawValue: row.muscleRegion) else { continue }
            if row.deletedAt == nil, let value = AnatomyPriority(rawValue: row.priority) { snapshot.anatomyPriorities[region] = value }
            else { snapshot.anatomyPriorities.removeValue(forKey: region) }
        }
        profile.apply(snapshot: snapshot)
    }

    private func pullPrograms(userID: UUID, account: ReconAccount, client: SupabaseClient, context: ModelContext) async throws {
        let programsChanged: [WorkoutProgramRow] = try await pull(WorkoutProgramRow.self, userID: userID, account: account, client: client)
        let sessionsChanged: [ProgramSessionRow] = try await pull(ProgramSessionRow.self, userID: userID, account: account, client: client)
        let exercisesChanged: [ProgramExerciseRow] = try await pull(ProgramExerciseRow.self, userID: userID, account: account, client: client)
        let substitutionsChanged: [ProgramSubstitutionRow] = try await pull(ProgramSubstitutionRow.self, userID: userID, account: account, client: client)
        guard !programsChanged.isEmpty || !sessionsChanged.isEmpty || !exercisesChanged.isEmpty || !substitutionsChanged.isEmpty else { return }

        let programs: [WorkoutProgramRow] = try await fetchAll(WorkoutProgramRow.self, userID: userID, client: client)
        let sessions: [ProgramSessionRow] = try await fetchAll(ProgramSessionRow.self, userID: userID, client: client)
        let exercises: [ProgramExerciseRow] = try await fetchAll(ProgramExerciseRow.self, userID: userID, client: client)
        let substitutions: [ProgramSubstitutionRow] = try await fetchAll(ProgramSubstitutionRow.self, userID: userID, client: client)
        let existing = try context.fetch(FetchDescriptor<WorkoutProgramRecord>())

        for row in programs {
            let generatedSessions = sessions.filter { $0.programID == row.id }.sorted { $0.sessionOrder < $1.sessionOrder }.map { session in
                let generatedExercises = exercises.filter { $0.programSessionID == session.id }.sorted { $0.exerciseOrder < $1.exerciseOrder }.map { exercise in
                    GeneratedProgramExercise(
                        slotID: exercise.slotID,
                        catalogExerciseID: exercise.catalogExerciseID,
                        title: exercise.title,
                        category: exercise.category,
                        detail: exercise.detail,
                        estimatedMinutes: exercise.estimatedMinutes,
                        prescribedSets: exercise.prescribedSets,
                        minimumReps: exercise.minimumReps,
                        maximumReps: exercise.maximumReps,
                        targetRepsInReserve: exercise.targetRepsInReserve,
                        role: PlanExerciseRole(rawValue: exercise.exerciseRole) ?? .support,
                        loadBasis: WorkoutLoadBasis(rawValue: exercise.loadBasis) ?? .none,
                        progressionIncrementPounds: exercise.progressionIncrementPounds,
                        substitutionIDs: substitutions.filter { $0.programExerciseID == exercise.id }.sorted { $0.substitutionOrder < $1.substitutionOrder }.map(\.catalogExerciseID),
                        selectionReason: exercise.selectionReason
                    )
                }
                return GeneratedProgramSession(id: session.localKey, title: session.title, exercises: generatedExercises)
            }
            let blocks = Data(base64Encoded: row.blockPayload)
                .flatMap { try? decoder.decode([GeneratedProgramBlock].self, from: $0) }
                ?? []
            let effectiveDate = PlanCalendarDay.date(blocks.first?.scheduledWeekStartDay ?? row.effectiveDate, in: .current)
                .map { Calendar.current.startOfDay(for: $0) } ?? DatabaseDay.date(row.effectiveDate)
            let program = GeneratedWorkoutProgram(id: row.id, profileID: row.profileID, createdAt: row.createdAt, effectiveDate: effectiveDate, policyVersion: row.policyVersion, catalogVersion: row.catalogVersion, model: row.modelName, providerRequestID: row.providerRequestID, requestHash: row.requestHash, programID: TrainingProgramID(rawValue: row.programKey) ?? .strengthBase, durationWeeks: row.durationWeeks, splitID: row.splitID, splitName: row.splitName, trainingWeekdays: row.trainingWeekdays, sessions: blocks.first?.sessions ?? generatedSessions, blocks: blocks, rationale: row.rationale, sourceIDs: row.sourceIDs)
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            context.insert(try WorkoutProgramRecord(program: program, isActive: row.isActive))
        }
        for changed in programsChanged where changed.deletedAt != nil {
            existing.filter { $0.id == changed.id }.forEach(context.delete)
        }
    }

    private func apply(_ profiles: [ProfileRow], goals: [GoalCycleRow], context: ModelContext) throws {
        var localProfiles = try context.fetch(FetchDescriptor<UserProfile>())
        var localGoals = try context.fetch(FetchDescriptor<GoalCycle>())
        for row in profiles where row.deletedAt != nil {
            localProfiles.filter { $0.id == row.id }.forEach(context.delete)
        }
        for row in goals where row.deletedAt != nil {
            localGoals.filter { $0.id == row.id }.forEach(context.delete)
        }
        for row in goals where row.deletedAt == nil {
            if let goal = localGoals.first(where: { $0.id == row.id }) {
                goal.profileID = row.profileID
                goal.goalRaw = row.goalType
                goal.statusRaw = row.status
                goal.difficultyRaw = row.difficulty
                goal.startingWeightPounds = row.startingWeightPounds
                goal.targetWeightPounds = row.targetWeightPounds
                goal.planStartDate = DatabaseDay.date(row.planStartDate)
                goal.desiredTimelineWeeks = row.desiredTimelineWeeks
                goal.effectiveTimelineWeeks = row.effectiveTimelineWeeks
                goal.completedAt = row.completedAt
                goal.updatedAt = row.updatedAt
            } else {
                let goal = GoalCycle(id: row.id, profileID: row.profileID, goal: GoalType(rawValue: row.goalType) ?? .cut, status: GoalCycleStatus(rawValue: row.status) ?? .active, difficulty: row.difficulty.flatMap(GoalPaceDifficulty.init(rawValue:)), startingWeightPounds: row.startingWeightPounds, targetWeightPounds: row.targetWeightPounds, planStartDate: DatabaseDay.date(row.planStartDate), desiredTimelineWeeks: row.desiredTimelineWeeks, effectiveTimelineWeeks: row.effectiveTimelineWeeks, completedAt: row.completedAt, createdAt: row.createdAt, updatedAt: row.updatedAt)
                context.insert(goal)
                localGoals.append(goal)
            }
        }
        for row in profiles where row.deletedAt == nil {
            let matchingGoal = goals.first(where: { $0.profileID == row.id && $0.status == "active" }) ?? localGoals.first(where: { $0.profileID == row.id && $0.status == .active }).map {
                GoalCycleRow(id: $0.id, userID: row.userID, profileID: $0.profileID, goalType: $0.goalRaw, status: $0.statusRaw, difficulty: $0.difficultyRaw, startingWeightPounds: $0.startingWeightPounds, targetWeightPounds: $0.targetWeightPounds, planStartDate: DatabaseDay.string($0.planStartDate), desiredTimelineWeeks: $0.desiredTimelineWeeks, effectiveTimelineWeeks: $0.effectiveTimelineWeeks, completedAt: $0.completedAt, createdAt: $0.createdAt, updatedAt: $0.updatedAt, serverUpdatedAt: nil, deletedAt: nil, schemaVersion: 2)
            }
            guard let goal = matchingGoal else { continue }
            if let profile = localProfiles.first(where: { $0.id == row.id }) {
                var snapshot = profile.snapshot
                snapshot.goal = GoalType(rawValue: goal.goalType) ?? .cut
                snapshot.trainingGoalIntent = row.trainingGoalIntent.flatMap(LiftingGoalIntent.init(rawValue:))
                snapshot.sex = BiologicalSex(rawValue: row.biologicalSex) ?? .male
                snapshot.age = row.ageYears
                snapshot.heightInches = row.heightInches
                snapshot.startingWeightPounds = goal.startingWeightPounds
                snapshot.targetWeightPounds = goal.targetWeightPounds
                snapshot.planStartDate = DatabaseDay.date(goal.planStartDate)
                snapshot.desiredTimelineWeeks = goal.desiredTimelineWeeks
                snapshot.paceDifficulty = goal.difficulty.flatMap(GoalPaceDifficulty.init(rawValue:))
                snapshot.experience = TrainingExperience(rawValue: row.trainingExperience) ?? .beginner
                snapshot.activityLevel = ActivityLevel(rawValue: row.baselineActivityLevel) ?? .moderate
                snapshot.gymSessionMinutes = row.preferredSessionMinutes
                snapshot.wantsCardio = row.wantsCardio
                snapshot.openToConditioningSuggestions = row.allowsConditioningSuggestions
                profile.apply(snapshot: snapshot)
            } else {
                let profile = UserProfile(id: row.id, createdAt: row.createdAt, goal: GoalType(rawValue: goal.goalType) ?? .cut, sex: BiologicalSex(rawValue: row.biologicalSex) ?? .male, age: row.ageYears, heightInches: row.heightInches, startingWeightPounds: goal.startingWeightPounds, currentWeightPounds: goal.startingWeightPounds, targetWeightPounds: goal.targetWeightPounds, planStartDate: DatabaseDay.date(goal.planStartDate), desiredTimelineWeeks: goal.desiredTimelineWeeks, paceDifficulty: goal.difficulty.flatMap(GoalPaceDifficulty.init(rawValue:)), activityLevel: ActivityLevel(rawValue: row.baselineActivityLevel) ?? .moderate, experience: TrainingExperience(rawValue: row.trainingExperience) ?? .beginner, equipment: [], preferredTrainingWeekdays: [], wantsCardio: row.wantsCardio, gymSessionMinutes: row.preferredSessionMinutes, preferredConditioning: [], preferredSports: [], openToConditioningSuggestions: row.allowsConditioningSuggestions, trainingGoalIntent: row.trainingGoalIntent.flatMap(LiftingGoalIntent.init(rawValue:)))
                context.insert(profile)
                localProfiles.append(profile)
            }
        }
    }

    private func apply(_ rows: [PlanRevisionRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<PlanRevision>())
        for row in rows {
            if row.deletedAt != nil { existing.filter { $0.id == row.id }.forEach(context.delete); continue }
            guard !existing.contains(where: { $0.id == row.id }) else { continue }
            context.insert(PlanRevision(id: row.id, createdAt: row.createdAt, effectiveDate: DatabaseDay.date(row.effectiveDate), source: PlanRevisionSource(rawValue: row.source) ?? .initial, goal: GoalType(rawValue: row.goalType) ?? .cut, trainingMacros: MacroTarget(calories: row.trainingCalories, proteinGrams: row.trainingProteinGrams, carbsGrams: row.trainingCarbsGrams, fatGrams: row.trainingFatGrams), restMacros: MacroTarget(calories: row.restCalories, proteinGrams: row.restProteinGrams, carbsGrams: row.restCarbsGrams, fatGrams: row.restFatGrams), targetWeeklyChangePounds: row.targetWeeklyChangePounds, dailyStepTarget: row.dailyStepTarget, weeklyCardioMinutes: row.weeklyCardioMinutes, rationale: row.rationale))
        }
    }

    private func apply(_ rows: [NutritionDayRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<NutritionDayLog>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(NutritionDayLog(id: row.id, date: DatabaseDay.date(row.localDay), status: NutritionDayStatus(rawValue: row.status) ?? .open, finishedAt: row.finishedAt))
        }
    }

    private func apply(_ rows: [FoodEntrySyncRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<FoodEntry>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(FoodEntry(id: row.id, date: row.loggedAt, name: row.name, source: FoodEntrySource(rawValue: row.source) ?? .manual, calories: row.calories, proteinGrams: row.proteinGrams, carbsGrams: row.carbsGrams, fatGrams: row.fatGrams, notes: row.notes, servingDescription: row.servingDescription, providerID: row.providerID, providerName: row.providerName, wasConfirmed: row.wasConfirmed))
        }
    }

    private func apply(_ rows: [WeightLogRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<WeightLog>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id && $0.source == .manual }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(WeightLog(id: row.id, date: row.measuredAt, weightPounds: row.weightPounds, source: .manual, sourceName: row.sourceName))
        }
        if let latest = rows.filter({ $0.deletedAt == nil }).max(by: { $0.measuredAt < $1.measuredAt }),
           let profile = try context.fetch(FetchDescriptor<UserProfile>()).first {
            profile.currentWeightPounds = latest.weightPounds
        }
    }

    private func apply(_ checkins: [BodyCheckinRow], measurements: [BodyMeasurementRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<BodyProgressCheckIn>())
        let allMeasurementsByCheckin = Dictionary(grouping: measurements.filter { $0.deletedAt == nil }, by: \.bodyCheckinID)
        for row in checkins {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            let values = Dictionary(uniqueKeysWithValues: (allMeasurementsByCheckin[row.id] ?? []).map { ($0.measurementKind, $0.valueInches) })
            context.insert(BodyProgressCheckIn(id: row.id, weightLogID: row.weightLogID, date: row.checkedInAt, weightPounds: row.weightPounds ?? 0, chestInches: values[BodyMeasurementKind.chest.rawValue], waistInches: values[BodyMeasurementKind.waist.rawValue], hipsInches: values[BodyMeasurementKind.hips.rawValue], armInches: values[BodyMeasurementKind.arm.rawValue], thighInches: values[BodyMeasurementKind.thigh.rawValue], notes: row.notes))
        }
        let changedParentIDs = Set(measurements.map(\.bodyCheckinID)).subtracting(checkins.map(\.id))
        guard !changedParentIDs.isEmpty else { return }
        for parentID in changedParentIDs {
            guard let old = existing.first(where: { $0.id == parentID }) else { continue }
            for measurement in measurements where measurement.bodyCheckinID == parentID {
                let value: Double? = measurement.deletedAt == nil ? measurement.valueInches : nil
                switch BodyMeasurementKind(rawValue: measurement.measurementKind) {
                case .chest: old.chestInches = value
                case .waist: old.waistInches = value
                case .hips: old.hipsInches = value
                case .arm: old.armInches = value
                case .thigh: old.thighInches = value
                case nil: break
                }
            }
        }
    }

    private func apply(_ rows: [DailyCheckinRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<DailyCheckIn>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(DailyCheckIn(id: row.id, date: DatabaseDay.date(row.localDay), note: row.note, energyLevel: row.energyLevel))
        }
    }

    private func apply(_ rows: [WorkoutSessionRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<WorkoutSessionLog>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(WorkoutSessionLog(id: row.id, date: DatabaseDay.date(row.localDay), prescriptionID: row.scheduleItemID?.uuidString ?? row.programSessionID?.uuidString ?? row.id.uuidString, title: row.title, startedAt: row.startedAt, completedAt: row.completedAt))
        }
    }

    private func apply(_ rows: [WorkoutExerciseRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<ExercisePerformanceLog>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(ExercisePerformanceLog(id: row.id, sessionID: row.workoutSessionID, itemID: row.itemKey, title: row.title, itemOrder: row.exerciseOrder, prescribedSets: row.prescribedSets, minimumReps: row.minimumReps, maximumReps: row.maximumReps, loadBasisRaw: row.loadBasis, progressionIncrementPounds: row.progressionIncrementPounds, statusRaw: row.status, reportedRepsInReserve: row.reportedRepsInReserve))
        }
    }

    private func apply(_ rows: [WorkoutSetRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<WorkoutSetLog>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(WorkoutSetLog(id: row.id, exerciseLogID: row.exerciseLogID, setIndex: row.setIndex, reps: row.reps, loadPounds: row.loadPounds))
        }
    }

    private func apply(_ rows: [WorkoutCompletionRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<WorkoutCompletion>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(WorkoutCompletion(id: row.id, date: DatabaseDay.date(row.localDay), itemID: row.itemKey, workoutTitle: row.workoutTitle, itemTitle: row.itemTitle, status: WorkoutCompletionStatus(rawValue: row.status) ?? .missed, completedAt: row.completedAt))
        }
    }

    private func apply(_ rows: [SubstitutionPreferenceRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<ExerciseSubstitutionPreference>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id || $0.originalExerciseID == row.originalExerciseID }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(ExerciseSubstitutionPreference(id: row.id, originalExerciseID: row.originalExerciseID, replacementExerciseID: row.replacementExerciseID, updatedAt: row.updatedAt, useCount: row.useCount))
        }
    }

    private func apply(_ rows: [ManualActivityRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<DailyActivitySummary>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id && $0.source == .reconFallback }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(DailyActivitySummary(id: row.id, date: DatabaseDay.date(row.localDay), steps: row.steps ?? 0, activeEnergyCalories: 0, cardioMinutes: row.minutes ?? 0, source: .reconFallback, hasStepData: row.steps != nil, hasActiveEnergyData: false, hasCardioData: row.minutes != nil, walkingRunningDistanceMiles: row.distanceMiles ?? 0, hasDistanceData: row.distanceMiles != nil))
        }
    }

    private func apply(_ rows: [WeeklyReviewRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<WeeklyProgressReview>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            let review = WeeklyProgressReview(id: row.id, periodStart: DatabaseDay.date(row.periodStart), periodEnd: DatabaseDay.date(row.periodEnd), createdAt: row.createdAt, observedWeeklyChangePounds: row.observedWeeklyChangePounds, targetWeeklyChangePounds: row.targetWeeklyChangePounds, loggingCoverage: row.loggingCoverage, calorieAdherence: row.calorieAdherence, proteinAdherence: row.proteinAdherence, trainingAdherence: row.trainingAdherence, activityAdherence: row.activityAdherence, confidence: ProgressConfidence(rawValue: row.confidence) ?? .low, recommendation: ReviewRecommendationKind(rawValue: row.recommendation) ?? .hold, decision: ReviewDecision(rawValue: row.decision) ?? .pending, proposedCalorieDelta: row.proposedCalorieDelta, proposedStepDelta: row.proposedStepDelta, title: row.title, detail: row.detail)
            review.decidedAt = row.decidedAt
            review.appliedRevisionID = row.appliedRevisionID
            context.insert(review)
        }
    }

    private func apply(_ rows: [PlanAdjustmentRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<TrainingPlanAdjustment>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id || $0.signature == row.signature }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            let adjustment = TrainingPlanAdjustment(id: row.id, signature: row.signature, createdAt: row.createdAt, effectiveDate: DatabaseDay.date(row.effectiveDate), kind: TrainingAdjustmentKind(rawValue: row.adjustmentKind) ?? .shortenSessions, decision: TrainingAdjustmentDecision(rawValue: row.decision) ?? .dismissed, title: row.title, evidence: row.evidence, proposedChange: row.proposedChange, currentSessionMinutes: row.currentSessionMinutes, proposedSessionMinutes: row.proposedSessionMinutes, fromWeekday: row.fromWeekday, toWeekday: row.toWeekday)
            adjustment.appliedAt = row.appliedAt
            context.insert(adjustment)
        }
    }

    private func apply(_ rows: [ProgressScoreRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<ProgressScoreRecord>())
        for row in rows {
            if let old = existing.first(where: { $0.id == row.id || $0.dayKey == row.localDay }) { context.delete(old) }
            guard row.deletedAt == nil else { continue }
            context.insert(ProgressScoreRecord(id: row.id, dayKey: row.localDay, date: DatabaseDay.date(row.localDay), createdAt: row.createdAt, updatedAt: row.updatedAt, policyVersion: row.policyVersion, planRevisionID: row.planRevisionID, evidenceStartDate: DatabaseDay.date(row.evidenceStartDate), evidenceEndDate: DatabaseDay.date(row.evidenceEndDate), physicalOutcomeProgress: row.physicalOutcomeProgress, executionProgress: row.executionProgress, performanceProgress: row.performanceProgress, rawCombinedProgress: row.rawCombinedProgress, combinedProgress: row.combinedProgress, isProvisional: row.isProvisional, confidenceRaw: row.confidence))
        }
    }

    private func apply(_ rows: [AchievementRow], context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<ProgressAchievement>())
        for row in rows {
            if row.deletedAt != nil { existing.filter { $0.id == row.id }.forEach(context.delete); continue }
            guard !existing.contains(where: { $0.id == row.id || $0.key == row.achievementKey }) else { continue }
            context.insert(ProgressAchievement(id: row.id, key: row.achievementKey, awardedAt: row.awardedAt, points: row.points))
        }
    }

    private func refreshMetadata(userID: UUID, context: ModelContext) throws {
        let rows = try localRows(userID: userID, context: context)
        let metadata = try context.fetch(FetchDescriptor<SyncRecordMetadata>())
        let byKey = Dictionary(uniqueKeysWithValues: metadata.map { ($0.compoundKey, $0) })
        for row in rows {
            if let meta = byKey[row.compoundKey] {
                meta.contentHash = Self.contentHash(row.payload)
                meta.deletedAt = nil
                meta.lastSyncedAt = .now
                meta.schemaVersion = 2
            }
        }
    }

    nonisolated fileprivate static func contentHash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func sanitizedErrorCode(_ error: Error) -> String {
        let value = String(describing: error).lowercased()
        if value.contains("immutable") { return "immutable_conflict" }
        if value.contains("network") || value.contains("offline") { return "network_unavailable" }
        if value.contains("jwt") || value.contains("unauthorized") { return "authentication_required" }
        if value.contains("foreign key") { return "dependency_missing" }
        return "sync_failed"
    }

    private static let tables = [
        ProfileRow.table,
        GoalCycleRow.table,
        TrainingDayRow.table,
        EquipmentRow.table,
        ActivityPreferenceRow.table,
        MusclePriorityRow.table,
        PlanRevisionRow.table,
        WorkoutProgramRow.table,
        ProgramSessionRow.table,
        ProgramExerciseRow.table,
        ProgramSubstitutionRow.table,
        ScheduleItemRow.table,
        NutritionDayRow.table,
        FoodEntrySyncRow.table,
        WeightLogRow.table,
        BodyCheckinRow.table,
        BodyMeasurementRow.table,
        DailyCheckinRow.table,
        WorkoutSessionRow.table,
        WorkoutExerciseRow.table,
        WorkoutSetRow.table,
        WorkoutCompletionRow.table,
        SubstitutionPreferenceRow.table,
        ManualActivityRow.table,
        WeeklyReviewRow.table,
        PlanAdjustmentRow.table,
        ProgressScoreRow.table,
        AchievementRow.table
    ]
}

private struct AnyLocalSyncRow: Sendable {
    var id: UUID
    var table: String
    var payload: Data
    var createdAt: Date
    var isImmutable: Bool
    var compoundKey: String { "\(table):\(id.uuidString.lowercased())" }
}

private actor SyncPayloadHasher {
    func hashes(_ rows: [AnyLocalSyncRow]) throws -> [String] {
        try rows.map {
            try Task.checkCancellation()
            return NormalizedSyncStore.contentHash($0.payload)
        }
    }
}

private struct SyncRowCollector {
    var rows: [AnyLocalSyncRow] = []
    let encoder: JSONEncoder
    let metadataDates: [String: Date]

    func metadataDate(table: String, id: UUID) -> Date? {
        metadataDates["\(table):\(id.uuidString.lowercased())"]
    }

    mutating func add<Row: NormalizedSyncRow>(_ row: Row) throws {
        rows.append(AnyLocalSyncRow(id: row.id, table: Row.table, payload: try encoder.encode(row), createdAt: row.createdAt, isImmutable: Row.isImmutable))
    }
}

private struct LocalExportArchive: Encodable {
    var exportedAt: Date
    var schemaVersion: Int
    var rows: [LocalExportRow]
}

private struct LocalExportRow: Encodable {
    var table: String
    var id: UUID
    var payload: Data
}

private struct DiagnosticInsert: Encodable {
    var id: UUID
    var userID: UUID
    var category: String
    var errorCode: String
    var operation: String
    var retryCount: Int
    var appVersion: String
    var metadata: [String: String]
    var schemaVersion: Int
}

private enum NormalizedSyncError: LocalizedError {
    case unsupportedTable(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedTable(let table): "Unsupported sync table: \(table)."
        }
    }
}
