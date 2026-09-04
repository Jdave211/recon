import Foundation
import SwiftData

enum SyncOperation: String, Codable {
    case upsert
    case delete
}

enum SyncState: String, Codable {
    case idle
    case syncing
    case failed
}

struct SyncCursor: Codable, Equatable {
    var serverUpdatedAt: Date
    var id: UUID
}

@Model
final class LocalSchemaState {
    @Attribute(.unique) var key: String
    var version: Int
    var migratedAt: Date

    init(key: String = "recon-local-schema", version: Int, migratedAt: Date = .now) {
        self.key = key
        self.version = version
        self.migratedAt = migratedAt
    }
}

@MainActor
enum LocalDataMigrator {
    static let currentVersion = 2

    static func migrate(_ context: ModelContext) throws {
        let states = try context.fetch(FetchDescriptor<LocalSchemaState>())
        let state: LocalSchemaState
        if let existing = states.first(where: { $0.key == "recon-local-schema" }) {
            state = existing
        } else {
            state = LocalSchemaState(version: 1)
            context.insert(state)
        }

        if state.version < currentVersion {
            state.version = currentVersion
            state.migratedAt = .now
        }

        let goals = try context.fetch(FetchDescriptor<GoalCycle>())
        if goals.first(where: { $0.status == .active }) == nil,
           let profile = try context.fetch(FetchDescriptor<UserProfile>()).first,
           let targetWeight = profile.targetWeightPounds {
            context.insert(GoalCycle(
                id: profile.id,
                profileID: profile.id,
                goal: profile.snapshot.goal,
                difficulty: profile.snapshot.paceDifficulty,
                startingWeightPounds: profile.startingWeightPounds,
                targetWeightPounds: targetWeight,
                planStartDate: profile.planStartDate ?? profile.createdAt,
                desiredTimelineWeeks: profile.desiredTimelineWeeks
            ))
        }
        try context.save()
    }
}

@Model
final class ReconAccount {
    @Attribute(.unique) var userID: UUID
    var email: String?
    var linkedAt: Date
    var lastSyncAt: Date?
    var stateRaw: String
    var lastError: String?
    var installationID: UUID = UUID()
    var syncCursorsJSON: String = "{}"

    init(userID: UUID, email: String?, linkedAt: Date = .now, lastSyncAt: Date? = nil, state: SyncState = .idle, lastError: String? = nil, installationID: UUID = UUID(), syncCursorsJSON: String = "{}") {
        self.userID = userID
        self.email = email
        self.linkedAt = linkedAt
        self.lastSyncAt = lastSyncAt
        self.stateRaw = state.rawValue
        self.lastError = lastError
        self.installationID = installationID
        self.syncCursorsJSON = syncCursorsJSON
    }

    var state: SyncState {
        get { SyncState(rawValue: stateRaw) ?? .idle }
        set { stateRaw = newValue.rawValue }
    }

    var syncCursors: [String: SyncCursor] {
        get {
            guard let data = syncCursorsJSON.data(using: .utf8) else { return [:] }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode([String: SyncCursor].self, from: data)) ?? [:]
        }
        set {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(newValue), let value = String(data: data, encoding: .utf8) else { return }
            syncCursorsJSON = value
        }
    }
}

@Model
final class SyncRecordMetadata {
    @Attribute(.unique) var compoundKey: String
    var recordID: UUID
    var recordType: String
    var contentHash: String
    var updatedAt: Date
    var deletedAt: Date?
    var lastSyncedAt: Date?
    var schemaVersion: Int

    init(recordID: UUID, recordType: String, contentHash: String, updatedAt: Date = .now, deletedAt: Date? = nil, lastSyncedAt: Date? = nil, schemaVersion: Int = 1) {
        self.compoundKey = "\(recordType):\(recordID.uuidString.lowercased())"
        self.recordID = recordID
        self.recordType = recordType
        self.contentHash = contentHash
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.lastSyncedAt = lastSyncedAt
        self.schemaVersion = schemaVersion
    }
}

@Model
final class SyncOutboxEntry {
    var id: UUID
    var recordID: UUID
    var recordType: String
    var operationRaw: String
    @Attribute(.externalStorage) var payload: Data
    var createdAt: Date
    var attemptCount: Int
    var lastAttemptAt: Date?
    var lastError: String?

    init(id: UUID = UUID(), recordID: UUID, recordType: String, operation: SyncOperation, payload: Data, createdAt: Date = .now, attemptCount: Int = 0) {
        self.id = id
        self.recordID = recordID
        self.recordType = recordType
        self.operationRaw = operation.rawValue
        self.payload = payload
        self.createdAt = createdAt
        self.attemptCount = attemptCount
    }

    var operation: SyncOperation {
        SyncOperation(rawValue: operationRaw) ?? .upsert
    }
}
