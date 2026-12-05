import Foundation
import SwiftData
import Supabase

@MainActor
enum PlanRestart {
    /// Discards the plan and its stale sync queue while retaining recorded activity.
    /// The caller must first reconcile the account's remote planning records.
    static func clearPlanningData(_ context: ModelContext, defaults: UserDefaults = .standard) throws {
        try context.delete(model: WorkoutProgramRecord.self)
        try context.delete(model: PlanRevision.self)
        try context.delete(model: TrainingPlanAdjustment.self)
        try context.delete(model: ExerciseSubstitutionPreference.self)
        try context.delete(model: WorkoutExerciseSwap.self)
        try context.delete(model: GoalCycle.self)
        try context.delete(model: UserProfile.self)
        try context.delete(model: SyncOutboxEntry.self)
        try context.delete(model: SyncRecordMetadata.self)
        try context.save()
        OnboardingDraftStore.clear(defaults: defaults)
        for key in ["recon.liftingOnboardingDraft.v1", "recon.liftingOnboardingDraft.v2", "recon.liftingOnboardingDraft.v3"] {
            defaults.removeObject(forKey: key)
        }
    }
}

@MainActor
final class SyncEngine: ObservableObject {
    @Published private(set) var state: SyncState = .idle
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var lastError: String?

    private let normalizedStore = NormalizedSyncStore()
    private var isRunning = false

    func sync(userID: UUID, email: String?, client: SupabaseClient, modelContext: ModelContext) async {
        guard !isRunning else { return }
        isRunning = true
        state = .syncing
        lastError = nil
        let account = account(for: userID, email: email, context: modelContext)
        account.state = .syncing

        do {
            try await normalizedStore.prepareDevice(userID: userID, account: account, client: client)
            try await normalizedStore.captureLocalChanges(userID: userID, context: modelContext)
            try await normalizedStore.flushOutbox(userID: userID, client: client, context: modelContext)
            try await normalizedStore.pullRemote(userID: userID, account: account, client: client, context: modelContext)
            try modelContext.save()
            let now = Date.now
            account.state = .idle
            account.lastSyncAt = now
            account.lastError = nil
            lastSyncAt = now
            state = .idle
#if DEBUG
            UserDefaults.standard.set("complete", forKey: "recon.syncDiagnostic")
#endif
        } catch {
#if DEBUG
            let diagnostic: String
            switch error {
            case DecodingError.keyNotFound(let key, let context): diagnostic = "missing key: " + (context.codingPath.map(\.stringValue) + [key.stringValue]).joined(separator: ".")
            case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context), DecodingError.dataCorrupted(let context): diagnostic = "decode: " + context.codingPath.map(\.stringValue).joined(separator: ".") + "; " + context.debugDescription
            default: diagnostic = String(describing: type(of: error)) + ": " + String((error as NSError).code)
            }
            UserDefaults.standard.set(diagnostic, forKey: "recon.syncDiagnostic")
#endif
            await normalizedStore.recordSyncFailure(userID: userID, operation: "full_sync", retryCount: 0, error: error, client: client)
            let message = userFacingMessage(for: error)
            account.state = .failed
            account.lastError = message
            lastError = message
            state = .failed
            try? modelContext.save()
        }
        isRunning = false
    }

    func pendingChangeCount(_ context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<SyncOutboxEntry>())) ?? 0
    }

    func discardPendingChanges(_ context: ModelContext) throws {
        try context.delete(model: SyncOutboxEntry.self)
        try context.save()
    }

    func exportData(userID: UUID, context: ModelContext) throws -> Data {
        try normalizedStore.exportData(userID: userID, context: context)
    }

    func exportAccountData(client: SupabaseClient) async throws -> Data {
        let response: AnyJSON = try await client.functions.invoke("account-export")
        return try JSONEncoder().encode(response)
    }

    func deleteAccount(client: SupabaseClient) async throws {
        try await client.functions.invoke("delete-account", options: .init(method: .delete))
    }

    func clearSyncedLocalData(_ context: ModelContext) throws {
        try context.delete(model: LocalSchemaState.self)
        try context.delete(model: FoodEntry.self)
        try context.delete(model: WorkoutCompletion.self)
        try context.delete(model: WeightLog.self)
        try context.delete(model: NutritionDayLog.self)
        try context.delete(model: PlanRevision.self)
        try context.delete(model: WeeklyProgressReview.self)
        try context.delete(model: WorkoutSessionLog.self)
        try context.delete(model: ExercisePerformanceLog.self)
        try context.delete(model: WorkoutSetLog.self)
        try context.delete(model: ExerciseSubstitutionPreference.self)
        try context.delete(model: WorkoutExerciseSwap.self)
        try context.delete(model: TrainingPlanAdjustment.self)
        try context.delete(model: ProgressScoreRecord.self)
        try context.delete(model: ProgressAchievement.self)
        try context.delete(model: WorkoutProgramRecord.self)
        try context.delete(model: GoalCycle.self)
        try context.delete(model: BodyProgressCheckIn.self)
        try context.delete(model: DailyCheckIn.self)
        try context.delete(model: DailyActivitySummary.self)
        try context.delete(model: UserProfile.self)
        try context.delete(model: SyncRecordMetadata.self)
        try context.delete(model: SyncOutboxEntry.self)
        try context.delete(model: ReconAccount.self)
        try context.save()
    }

    private func account(for userID: UUID, email: String?, context: ModelContext) -> ReconAccount {
        let accounts = (try? context.fetch(FetchDescriptor<ReconAccount>())) ?? []
        if let existing = accounts.first(where: { $0.userID == userID }) {
            existing.email = email ?? existing.email
            return existing
        }
        let account = ReconAccount(userID: userID, email: email)
        context.insert(account)
        return account
    }

    private func userFacingMessage(for error: Error) -> String {
        let value = String(describing: error).lowercased()
        if value.contains("immutable") {
            return "This history changed on another device. Your local copy is intact; retry after refreshing."
        }
        if value.contains("jwt") || value.contains("unauthorized") {
            return "Sign in again to continue syncing."
        }
        if value.contains("network") || value.contains("offline") {
            return "Recon is offline. Your changes are saved and will retry."
        }
        return "Recon could not sync right now. Your changes remain on this device."
    }
}
