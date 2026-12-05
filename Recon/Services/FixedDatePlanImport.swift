import CryptoKit
import Foundation
import SwiftData

/// A portable, user-owned plan format. Dates are calendar days, not timestamps.
struct FixedDatePlanImport: Decodable {
    var schemaVersion: Int
    var title: String
    var sourceURL: URL?
    var startDate: String
    var endDate: String
    var timeZone: String
    var sessionMinutes: Int
    var workouts: [Workout]
    var runs: [Run]

    struct Workout: Decodable {
        var date: String
        var title: String
        var sourceURL: URL?
        var runContext: String?
        var effort: String?
        var exercises: [Exercise]
    }

    struct Exercise: Decodable {
        var catalogExerciseID: String
        var title: String
        var sets: Int
        var reps: Int
        var loadPounds: Double
        var loadBasis: WorkoutLoadBasis
        var loadDescription: String?
    }

    struct Run: Decodable {
        var date: String
        var title: String
        var distanceKm: Double?
        var readOnly: Bool
    }
}

enum FixedDatePlanImportError: LocalizedError {
    case invalidFile(String)

    var errorDescription: String? {
        switch self {
        case .invalidFile(let reason): "The plan could not be imported: \(reason)"
        }
    }
}

enum FixedDatePlanImporter {
    static func decode(_ data: Data) throws -> FixedDatePlanImport {
        do {
            return try JSONDecoder().decode(FixedDatePlanImport.self, from: data)
        } catch {
            throw FixedDatePlanImportError.invalidFile("the JSON format is not supported")
        }
    }

    static func program(from data: Data, profileID: UUID) throws -> GeneratedWorkoutProgram {
        let input = try decode(data)
        guard input.schemaVersion == 1 else {
            throw FixedDatePlanImportError.invalidFile("unsupported version \(input.schemaVersion)")
        }
        guard let zone = TimeZone(identifier: input.timeZone),
              let start = PlanCalendarDay.date(input.startDate, in: zone),
              let end = PlanCalendarDay.date(input.endDate, in: zone),
              start <= end else {
            throw FixedDatePlanImportError.invalidFile("invalid dates or time zone")
        }
        guard (20...180).contains(input.sessionMinutes), !input.workouts.isEmpty else {
            throw FixedDatePlanImportError.invalidFile("a session length and at least one workout are required")
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var workoutDays = Set<String>()
        var runDays = Set<String>()
        var sessionsByWeek: [Int: [GeneratedProgramSession]] = [:]
        var activitiesByWeek: [Int: [ExternalPlanActivity]] = [:]
        var weekdays = Set<Int>()
        let span = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        let durationWeeks = span / 7 + 1
        guard durationWeeks <= 104 else {
            throw FixedDatePlanImportError.invalidFile("the plan exceeds two years")
        }

        for workout in input.workouts {
            guard let date = PlanCalendarDay.date(workout.date, in: zone),
                  start <= date, date <= end,
                  workoutDays.insert(workout.date).inserted,
                  !workout.exercises.isEmpty else {
                throw FixedDatePlanImportError.invalidFile("workout dates must be unique and inside the plan")
            }
            let week = (calendar.dateComponents([.day], from: start, to: date).day ?? 0) / 7 + 1
            weekdays.insert(calendar.component(.weekday, from: date))
            let effort = workout.effort ?? ""
            let repsInReserve = effort.contains("3–4") || effort.contains("4 reps") ? 4
                : effort.contains("2–3") ? 3 : 2
            var exercises: [GeneratedProgramExercise] = []
            for (index, item) in workout.exercises.enumerated() {
                guard ExerciseCatalogService.exercise(id: item.catalogExerciseID) != nil,
                      (1...20).contains(item.sets), (1...200).contains(item.reps),
                      item.loadPounds.isFinite, (0...1000).contains(item.loadPounds) else {
                    throw FixedDatePlanImportError.invalidFile("invalid exercise in \(workout.date)")
                }
                let rest = index < 3 ? 90 : 60
                let detail = "\(item.sets) × \(item.reps) · \(item.loadDescription ?? "planned load")"
                exercises.append(GeneratedProgramExercise(
                    slotID: "\(workout.date)-\(index)",
                    catalogExerciseID: item.catalogExerciseID,
                    title: item.title,
                    category: "Hypertrophy",
                    detail: detail,
                    estimatedMinutes: max(2, item.sets * 2 + 1),
                    prescribedSets: item.sets,
                    minimumReps: item.reps,
                    maximumReps: item.reps,
                    targetRepsInReserve: repsInReserve,
                    role: index < 3 ? .anchor : .support,
                    loadBasis: item.loadBasis,
                    progressionIncrementPounds: item.loadBasis == .perHand ? 2.5 :
                        item.loadBasis == .total ? 5 : 0,
                    substitutionIDs: [],
                    selectionReason: "Imported from a fixed-date plan",
                    startingLoadsPounds: [item.catalogExerciseID: item.loadPounds],
                    restSeconds: rest
                ))
            }
            sessionsByWeek[week, default: []].append(GeneratedProgramSession(
                id: "fixed-\(workout.date)",
                title: workout.title,
                exercises: exercises,
                scheduledDay: workout.date,
                sourceURL: workout.sourceURL,
                contextNote: [workout.runContext, workout.effort].compactMap { $0 }.joined(separator: " · ")
            ))
        }

        for run in input.runs {
            let validDistance = run.distanceKm.map { $0.isFinite && $0 > 0 } ?? true
            guard run.readOnly,
                  let date = PlanCalendarDay.date(run.date, in: zone),
                  start <= date, date <= end,
                  runDays.insert(run.date).inserted,
                  validDistance else {
                throw FixedDatePlanImportError.invalidFile("run references must be read-only and have valid dates")
            }
            let week = (calendar.dateComponents([.day], from: start, to: date).day ?? 0) / 7 + 1
            activitiesByWeek[week, default: []].append(ExternalPlanActivity(
                id: "run-\(run.date)",
                scheduledDay: run.date,
                title: run.title,
                distanceKilometers: run.distanceKm,
                sourceName: "Runna"
            ))
        }

        let weekdayOrder: (Int) -> Int = { $0 == 1 ? 7 : $0 - 1 }
        let blocks = (1...durationWeeks).map { week in
            GeneratedProgramBlock(
                id: "fixed-week-\(week)",
                title: "Week \(week)",
                focus: "Follow the listed loads; repeat a weight if the last session was too hard.",
                kind: week <= 2 ? .onRamp : week == durationWeeks ? .recovery : .accumulation,
                weekStart: week,
                weekEnd: week,
                isRecovery: week == durationWeeks,
                sessions: (sessionsByWeek[week] ?? []).sorted {
                    let left = PlanCalendarDay.date($0.scheduledDay ?? "", in: zone).map { calendar.component(.weekday, from: $0) } ?? 1
                    let right = PlanCalendarDay.date($1.scheduledDay ?? "", in: zone).map { calendar.component(.weekday, from: $0) } ?? 1
                    return weekdayOrder(left) < weekdayOrder(right)
                },
                sessionMinutes: input.sessionMinutes,
                externalActivities: (activitiesByWeek[week] ?? []).sorted { $0.scheduledDay < $1.scheduledDay },
                scheduledWeekStartDay: calendar.date(byAdding: .day, value: (week - 1) * 7, to: start)
                    .map { PlanCalendarDay.string($0, calendar: calendar) }
            )
        }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return GeneratedWorkoutProgram(
            id: StableSyncID.make("fixed-plan", profileID.uuidString, hash),
            profileID: profileID,
            createdAt: .now,
            effectiveDate: start,
            policyVersion: PlanningPolicy.current.version,
            catalogVersion: ExerciseCatalogService.catalogVersion,
            model: "user-import",
            providerRequestID: nil,
            requestHash: hash,
            programID: .bodyRecomp,
            durationWeeks: durationWeeks,
            splitID: "fixed-date",
            splitName: input.title,
            trainingWeekdays: weekdays.sorted { weekdayOrder($0) < weekdayOrder($1) },
            sessions: blocks.first?.sessions ?? [],
            blocks: blocks,
            rationale: "Imported fixed-date workouts with external runs as references.",
            sourceIDs: input.sourceURL.map { [$0.absoluteString] } ?? []
        )
    }
}

@MainActor
enum FixedDatePlanInstaller {
    static func install(
        _ program: GeneratedWorkoutProgram,
        for profile: UserProfile,
        records: [WorkoutProgramRecord],
        in context: ModelContext
    ) throws {
        for record in records where record.profileID == profile.id && record.isActive {
            record.isActive = false
        }
        if let existing = records.first(where: { $0.id == program.id }) {
            existing.isActive = true
        } else {
            context.insert(try WorkoutProgramRecord(program: program))
        }
        profile.preferredTrainingWeekdaysRaw = program.trainingWeekdays.map(String.init).joined(separator: ",")
        try context.save()
    }
}
