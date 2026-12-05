import Foundation
import SwiftData

/// Completion is an acknowledgement, never an invented set/weight measurement.
@MainActor
struct WorkoutSessionRecorder {
    let context: ModelContext

    enum RecordingError: Error { case loggingClosed, invalidSet, unknownExercise }

    func saveSwap(source: WorkoutItem, current: WorkoutItem, replacement: WorkoutItem?,
                  profileID: UUID, profile: ProfileSnapshot, in prescription: WorkoutPrescription) throws {
        guard Calendar.current.startOfDay(for: prescription.date) >= Calendar.current.startOfDay(for: .now),
              prescription.items.contains(where: { $0.id == current.id }) else { throw RecordingError.loggingClosed }
        let completed = try context.fetch(FetchDescriptor<WorkoutCompletion>()).contains {
            $0.itemID == current.id && $0.status == .done && DateHelpers.isSameDay($0.date, prescription.date)
        }
        let sessionIDs = Set(try context.fetch(FetchDescriptor<WorkoutSessionLog>()).filter {
            $0.prescriptionID == prescription.id && DateHelpers.isSameDay($0.date, prescription.date)
        }.map(\.id))
        let logIDs = Set(try context.fetch(FetchDescriptor<ExercisePerformanceLog>()).filter {
            sessionIDs.contains($0.sessionID) && $0.itemID == current.id
        }.map(\.id))
        let hasSets = try context.fetch(FetchDescriptor<WorkoutSetLog>()).contains { logIDs.contains($0.exerciseLogID) }
        guard !completed, !hasSets else { throw RecordingError.invalidSet }
        if let replacement {
            let eligible = WorkoutSwapEquipment.allCases.flatMap {
                WorkoutSubstitutionEngine.alternatives(for: source, in: prescription.items, profile: profile, equipment: $0)
            }
            guard eligible.contains(where: { $0.id == replacement.id }), replacement.originalExerciseID == source.id else {
                throw RecordingError.unknownExercise
            }
        } else if prescription.items.contains(where: { $0.id == source.id && $0.id != current.id }) {
            throw RecordingError.unknownExercise
        }
        try context.transaction {
            let existing = try context.fetch(FetchDescriptor<WorkoutExerciseSwap>()).filter {
                $0.profileID == profileID && $0.prescriptionID == prescription.id
                    && DateHelpers.isSameDay($0.date, prescription.date) && $0.originalExerciseID == source.id
            }
            for record in existing { context.delete(record) }
            if let replacement {
                context.insert(try WorkoutExerciseSwap(profileID: profileID, prescription: prescription,
                    originalExerciseID: source.id, replacement: replacement))
            }
            try context.save()
        }
    }

    func setCompletion(_ items: [WorkoutItem], complete: Bool, in prescription: WorkoutPrescription) throws {
        guard WorkoutLoggingWindow.contains(prescription.date) else { throw RecordingError.loggingClosed }
        guard items.allSatisfy({ item in prescription.items.contains(where: { $0.id == item.id }) }) else {
            throw RecordingError.unknownExercise
        }
        try context.transaction {
            for item in items { try updateCompletion(item, complete: complete, in: prescription) }
            try updateSessionCompletion(prescription)
            try context.save()
        }
    }

    func recordSet(item: WorkoutItem, index: Int, reps: Int, loadPounds: Double,
                   repsInReserve: Int?, in prescription: WorkoutPrescription) throws {
        guard WorkoutLoggingWindow.contains(prescription.date) else { throw RecordingError.loggingClosed }
        guard let order = prescription.items.firstIndex(where: { $0.id == item.id }) else { throw RecordingError.unknownExercise }
        guard item.supportsSetLogging, index >= 0, index < (item.prescribedSets ?? 0), reps > 0,
              loadPounds.isFinite, item.loadBasis == .bodyweight ? loadPounds == 0 : loadPounds > 0,
              repsInReserve.map({ (0...5).contains($0) }) ?? true else { throw RecordingError.invalidSet }
        try context.transaction {
            let session = try session(for: prescription)
            let logs = try context.fetch(FetchDescriptor<ExercisePerformanceLog>())
            let exercise = logs.first { $0.sessionID == session.id && $0.itemID == item.id }
                ?? ExercisePerformanceLog(sessionID: session.id, item: item, itemOrder: order)
            if !logs.contains(where: { $0.id == exercise.id }) { context.insert(exercise) }
            if let repsInReserve {
                exercise.reportedRepsInReserve = min(exercise.reportedRepsInReserve ?? repsInReserve, repsInReserve)
            }
            let sets = try context.fetch(FetchDescriptor<WorkoutSetLog>()).filter { $0.exerciseLogID == exercise.id }
            if let existing = sets.first(where: { $0.setIndex == index }) {
                existing.reps = reps
                existing.loadPounds = loadPounds
            } else {
                context.insert(WorkoutSetLog(exerciseLogID: exercise.id, setIndex: index, reps: reps, loadPounds: loadPounds))
            }
            let recordedIndices = Set(sets.map(\.setIndex)).union([index])
            if Set(0..<(item.prescribedSets ?? 0)).isSubset(of: recordedIndices) {
                exercise.statusRaw = WorkoutCompletionStatus.done.rawValue
                try updateCompletion(item, complete: true, in: prescription)
            }
            try updateSessionCompletion(prescription)
            try context.save()
        }
    }

    private func session(for prescription: WorkoutPrescription) throws -> WorkoutSessionLog {
        let sessions = try context.fetch(FetchDescriptor<WorkoutSessionLog>())
        if let existing = sessions.first(where: {
            $0.prescriptionID == prescription.id && DateHelpers.isSameDay($0.date, prescription.date)
        }) { return existing }
        let session = WorkoutSessionLog(date: Calendar.current.startOfDay(for: prescription.date),
            prescriptionID: prescription.id, title: prescription.title)
        context.insert(session)
        return session
    }

    private func updateCompletion(_ item: WorkoutItem, complete: Bool, in prescription: WorkoutPrescription) throws {
        let matches = try context.fetch(FetchDescriptor<WorkoutCompletion>()).filter {
            $0.itemID == item.id && DateHelpers.isSameDay($0.date, prescription.date)
        }
        if complete, let first = matches.first {
            first.statusRaw = WorkoutCompletionStatus.done.rawValue
            matches.dropFirst().forEach(context.delete)
        } else {
            matches.forEach(context.delete)
            if complete {
                context.insert(WorkoutCompletion(date: prescription.date, itemID: item.id,
                    workoutTitle: prescription.title, itemTitle: item.title, status: .done))
            }
        }
    }

    private func updateSessionCompletion(_ prescription: WorkoutPrescription) throws {
        let done = Set(try context.fetch(FetchDescriptor<WorkoutCompletion>()).filter {
            $0.status == .done && DateHelpers.isSameDay($0.date, prescription.date)
        }.map(\.itemID))
        let session = try session(for: prescription)
        let allDone = !prescription.items.isEmpty && prescription.items.allSatisfy { done.contains($0.id) }
        session.completedAt = allDone ? (session.completedAt ?? .now) : nil
    }
}

struct WorkoutSequenceStep: Identifiable, Equatable {
    enum Kind: Equatable { case set(Int), activity, rest(Int) }
    let id: String
    let itemID: String
    let kind: Kind
}

enum WorkoutSessionSequence {
    static func steps(for items: [WorkoutItem]) -> [WorkoutSequenceStep] {
        var result: [WorkoutSequenceStep] = []
        for (itemIndex, item) in items.enumerated() {
            let count = item.supportsSetLogging ? max(item.prescribedSets ?? 1, 1) : 1
            for index in 0..<count {
                let id = "\(item.id)-set-\(index)"
                result.append(WorkoutSequenceStep(id: id, itemID: item.id, kind: item.supportsSetLogging ? .set(index) : .activity))
                if item.supportsSetLogging && (index < count - 1 || itemIndex < items.count - 1) {
                    result.append(WorkoutSequenceStep(id: "\(id)-rest", itemID: item.id, kind: .rest(item.recommendedRestSeconds)))
                }
            }
        }
        return result
    }
}

/// Wall-clock rest survives backgrounding; explicit pause preserves remaining time.
struct WorkoutRestCheckpoint: Codable, Equatable {
    let afterStepID: String
    var endsAt: Date
    var pausedSeconds: Int?

    func remaining(at date: Date) -> Int {
        pausedSeconds ?? max(0, Int(ceil(endsAt.timeIntervalSince(date))))
    }

    mutating func togglePause(at date: Date) {
        if let pausedSeconds {
            endsAt = date.addingTimeInterval(Double(pausedSeconds))
            self.pausedSeconds = nil
        } else { pausedSeconds = remaining(at: date) }
    }
}
