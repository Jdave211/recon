import Foundation
@preconcurrency import HealthKit
import SwiftData

enum HealthMetric: String, CaseIterable, Hashable, Sendable {
    case steps
    case activeEnergy
    case cardio
    case distance
    case exerciseMinutes
    case workoutHistory
    case sleep
    case restingHeartRate
    case heartRateVariability
    case cardioFitness

    var title: String {
        switch self {
        case .steps: "Steps"
        case .activeEnergy: "Active energy"
        case .cardio: "Workouts"
        case .distance: "Distance"
        case .exerciseMinutes: "Exercise minutes"
        case .workoutHistory: "Workout history"
        case .sleep: "Sleep"
        case .restingHeartRate: "Resting heart rate"
        case .heartRateVariability: "Heart-rate variability"
        case .cardioFitness: "Cardio fitness"
        }
    }

    static let coreActivity: Set<HealthMetric> = [.steps, .cardio, .workoutHistory]
}

enum HealthAuthorizationRequestState: Equatable, Sendable {
    case shouldRequest
    case unnecessary
    case unknown
}

struct HealthActivityValue: Equatable, Sendable {
    var date: Date
    var steps: Int
    var activeEnergyCalories: Double
    var cardioMinutes: Double
    var walkingRunningDistanceMiles: Double
    var flightsClimbed: Double
    var exerciseMinutes: Double
    var basalEnergyCalories: Double
    var standHours: Double
    var availableMetrics: Set<HealthMetric>

    init(
        date: Date,
        steps: Int,
        activeEnergyCalories: Double,
        cardioMinutes: Double,
        walkingRunningDistanceMiles: Double = 0,
        flightsClimbed: Double = 0,
        exerciseMinutes: Double = 0,
        basalEnergyCalories: Double = 0,
        standHours: Double = 0,
        availableMetrics: Set<HealthMetric> = HealthMetric.coreActivity
    ) {
        self.date = date
        self.steps = steps
        self.activeEnergyCalories = activeEnergyCalories
        self.cardioMinutes = cardioMinutes
        self.walkingRunningDistanceMiles = walkingRunningDistanceMiles
        self.flightsClimbed = flightsClimbed
        self.exerciseMinutes = exerciseMinutes
        self.basalEnergyCalories = basalEnergyCalories
        self.standHours = standHours
        self.availableMetrics = availableMetrics
    }
}

struct HealthWorkoutValue: Equatable, Sendable {
    var externalID: String
    var activityTypeRaw: UInt
    var title: String
    var startDate: Date
    var endDate: Date
    var durationMinutes: Double
    var activeEnergyCalories: Double?
    var distanceMiles: Double?
    var averageHeartRate: Double?
    var minimumHeartRate: Double?
    var maximumHeartRate: Double?
    var sourceName: String
}

struct HealthRecoveryValue: Equatable, Sendable {
    var date: Date
    var sleepHours: Double?
    var restingHeartRate: Double?
    var heartRateVariabilityMilliseconds: Double?
    var respiratoryRate: Double?
    var vo2Max: Double?
    var walkingHeartRate: Double?
    var oneMinuteHeartRateRecovery: Double?
}

struct HealthSyncResult: Equatable, Sendable {
    var values: [HealthActivityValue]
    var availableMetrics: Set<HealthMetric>
    var failedMetrics: Set<HealthMetric>
    var workouts: [HealthWorkoutValue] = []
    var recovery: [HealthRecoveryValue] = []

    var isPartial: Bool { !failedMetrics.isEmpty && !availableMetrics.isEmpty }
}

enum HealthDataServiceError: LocalizedError {
    case unavailable
    case dataTypeUnavailable
    case queryFailed

    var errorDescription: String? {
        switch self {
        case .unavailable: "Apple Health data is unavailable on this device."
        case .dataTypeUnavailable: "The requested Apple Health data type is unavailable."
        case .queryFailed: "Apple Health could not return activity data right now."
        }
    }
}

@MainActor
protocol HealthDataService {
    var isAvailable: Bool { get }
    func authorizationRequestState() async throws -> HealthAuthorizationRequestState
    func requestAuthorization() async throws
    func activityBatch(from startDate: Date, through endDate: Date) async throws -> HealthSyncResult
}

extension HealthDataService {
    func summaries(from startDate: Date, through endDate: Date) async throws -> [HealthActivityValue] {
        try await activityBatch(from: startDate, through: endDate).values
    }
}

@MainActor
final class AppleHealthDataService: HealthDataService {
    private let store: HKHealthStore
    private let calendar: Calendar

    init(store: HKHealthStore = HKHealthStore(), calendar: Calendar = .current) {
        self.store = store
        self.calendar = calendar
    }

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func authorizationRequestState() async throws -> HealthAuthorizationRequestState {
        guard isAvailable else { throw HealthDataServiceError.unavailable }
        let status = try await store.statusForAuthorizationRequest(toShare: [], read: try Self.requestedReadTypes())
        switch status {
        case .shouldRequest: return .shouldRequest
        case .unnecessary: return .unnecessary
        case .unknown: return .unknown
        @unknown default: return .unknown
        }
    }

    func requestAuthorization() async throws {
        guard isAvailable else { throw HealthDataServiceError.unavailable }
        try await store.requestAuthorization(toShare: [], read: try Self.requestedReadTypes())
    }

    func activityBatch(from startDate: Date, through endDate: Date) async throws -> HealthSyncResult {
        guard isAvailable else { throw HealthDataServiceError.unavailable }

        var stepValues: [Date: Double] = [:]
        var cardioValues: [Date: Double] = [:]
        var workouts: [HealthWorkoutValue] = []
        var availableMetrics: Set<HealthMetric> = []
        var failedMetrics: Set<HealthMetric> = []

        do {
            stepValues = try await cumulativeValues(
                identifier: .stepCount,
                unit: .count(),
                from: startDate,
                through: endDate
            )
            availableMetrics.insert(.steps)
        } catch {
            failedMetrics.insert(.steps)
        }

        do {
            workouts = try await workoutValues(from: startDate, through: endDate)
            for workout in workouts where Self.cardioActivityTypes.contains(workout.activityTypeRaw) {
                let day = calendar.startOfDay(for: workout.startDate)
                cardioValues[day, default: 0] += workout.durationMinutes
            }
            availableMetrics.insert(.cardio)
            availableMetrics.insert(.workoutHistory)
        } catch {
            failedMetrics.insert(.cardio)
            failedMetrics.insert(.workoutHistory)
        }

        guard !availableMetrics.isEmpty else { throw HealthDataServiceError.queryFailed }

        let days = Set(stepValues.keys)
            .union(cardioValues.keys)
        let activityMetrics = availableMetrics.intersection([.steps, .cardio])
        let values = days.sorted().map { day in
            HealthActivityValue(
                date: day,
                steps: Int((stepValues[day] ?? 0).rounded()),
                activeEnergyCalories: 0,
                cardioMinutes: cardioValues[day] ?? 0,
                availableMetrics: activityMetrics
            )
        }
        return HealthSyncResult(
            values: values,
            availableMetrics: availableMetrics,
            failedMetrics: failedMetrics,
            workouts: workouts,
            recovery: []
        )
    }

    static func requestedReadTypes() throws -> Set<HKObjectType> {
        guard let steps = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            throw HealthDataServiceError.dataTypeUnavailable
        }
        return [steps, HKObjectType.workoutType()]
    }

    private func cumulativeValues(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        from startDate: Date,
        through endDate: Date
    ) async throws -> [Date: Double] {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else {
            throw HealthDataServiceError.dataTypeUnavailable
        }
        let interval = DateComponents(day: 1)
        let anchor = calendar.startOfDay(for: startDate)
        let predicate = HKQuery.predicateForSamples(
            withStart: anchor,
            end: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)),
            options: .strictStartDate
        )

        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: anchor,
                intervalComponents: interval
            )
            query.initialResultsHandler = { [calendar] _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var values: [Date: Double] = [:]
                collection?.enumerateStatistics(from: anchor, to: endDate) { statistics, _ in
                    guard let quantity = statistics.sumQuantity() else { return }
                    let day = calendar.startOfDay(for: statistics.startDate)
                    values[day] = quantity.doubleValue(for: unit)
                }
                continuation.resume(returning: values)
            }
            store.execute(query)
        }
    }

    private static let cardioActivityTypes: Set<UInt> = Set([
        HKWorkoutActivityType.walking, .running, .cycling, .swimming, .rowing,
        .elliptical, .stairClimbing, .hiking, .highIntensityIntervalTraining
    ].map(\.rawValue))

    private func workoutValues(from startDate: Date, through endDate: Date) async throws -> [HealthWorkoutValue] {
        let healthWorkouts = try await rawWorkouts(from: startDate, through: endDate)
        return healthWorkouts.map { workout in
            HealthWorkoutValue(
                externalID: workout.uuid.uuidString,
                activityTypeRaw: workout.workoutActivityType.rawValue,
                title: Self.workoutTitle(workout.workoutActivityType),
                startDate: workout.startDate,
                endDate: workout.endDate,
                durationMinutes: workout.duration / 60,
                activeEnergyCalories: nil,
                distanceMiles: nil,
                averageHeartRate: nil,
                minimumHeartRate: nil,
                maximumHeartRate: nil,
                sourceName: workout.sourceRevision.source.name
            )
        }
    }

    private func rawWorkouts(from startDate: Date, through endDate: Date) async throws -> [HKWorkout] {
        let predicate = HKQuery.predicateForSamples(
            withStart: calendar.startOfDay(for: startDate),
            end: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)),
            options: .strictStartDate
        )
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            store.execute(query)
        }
    }

    private static func workoutTitle(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .traditionalStrengthTraining: "Traditional strength training"
        case .functionalStrengthTraining: "Functional strength training"
        case .running: "Running"
        case .walking: "Walking"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .rowing: "Rowing"
        case .elliptical: "Elliptical"
        case .stairClimbing: "Stair climbing"
        case .hiking: "Hiking"
        case .highIntensityIntervalTraining: "HIIT"
        case .coreTraining: "Core training"
        case .flexibility: "Flexibility"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .crossTraining: "Cross training"
        case .soccer: "Soccer"
        case .basketball: "Basketball"
        case .tennis: "Tennis"
        case .pickleball: "Pickleball"
        case .volleyball: "Volleyball"
        case .baseball: "Baseball"
        case .softball: "Softball"
        case .hockey: "Hockey"
        case .rugby: "Rugby"
        case .golf: "Golf"
        case .boxing: "Boxing"
        case .kickboxing: "Kickboxing"
        case .martialArts: "Martial arts"
        case .dance: "Dance"
        case .paddleSports: "Paddle sports"
        default: "Workout"
        }
    }
}

@MainActor
final class MockHealthDataService: HealthDataService {
    var isAvailable: Bool
    var values: [HealthActivityValue]
    var availableMetrics: Set<HealthMetric>
    var failedMetrics: Set<HealthMetric>
    var workouts: [HealthWorkoutValue]
    var recovery: [HealthRecoveryValue]
    var requestState: HealthAuthorizationRequestState
    var error: Error?

    init(
        isAvailable: Bool = true,
        values: [HealthActivityValue] = [],
        availableMetrics: Set<HealthMetric> = HealthMetric.coreActivity,
        failedMetrics: Set<HealthMetric> = [],
        workouts: [HealthWorkoutValue] = [],
        recovery: [HealthRecoveryValue] = [],
        requestState: HealthAuthorizationRequestState = .shouldRequest,
        error: Error? = nil
    ) {
        self.isAvailable = isAvailable
        self.values = values
        self.availableMetrics = availableMetrics
        self.failedMetrics = failedMetrics
        self.workouts = workouts
        self.recovery = recovery
        self.requestState = requestState
        self.error = error
    }

    func authorizationRequestState() async throws -> HealthAuthorizationRequestState {
        if let error { throw error }
        if !isAvailable { throw HealthDataServiceError.unavailable }
        return requestState
    }

    func requestAuthorization() async throws {
        if let error { throw error }
        if !isAvailable { throw HealthDataServiceError.unavailable }
        requestState = .unnecessary
    }

    func activityBatch(from startDate: Date, through endDate: Date) async throws -> HealthSyncResult {
        if let error { throw error }
        if !isAvailable { throw HealthDataServiceError.unavailable }
        return HealthSyncResult(
            values: values.filter { $0.date >= startDate && $0.date <= endDate },
            availableMetrics: availableMetrics,
            failedMetrics: failedMetrics,
            workouts: workouts.filter { $0.startDate >= startDate && $0.startDate <= endDate },
            recovery: recovery.filter { $0.date >= startDate && $0.date <= endDate }
        )
    }
}

@MainActor
enum AppleHealthSyncCoordinator {
    static let refreshInterval: TimeInterval = 60 * 60

    static func purgeRetiredData(
        existingSummaries: [DailyActivitySummary],
        modelContext: ModelContext
    ) throws {
        for summary in existingSummaries where summary.source == .appleHealth {
            summary.activeEnergyCalories = 0
            summary.hasActiveEnergyData = false
            summary.walkingRunningDistanceMiles = 0
            summary.hasDistanceData = false
            summary.exerciseMinutes = 0
            summary.hasExerciseMinutesData = false
            summary.flightsClimbed = 0
            summary.hasFlightsData = false
            summary.basalEnergyCalories = 0
            summary.hasBasalEnergyData = false
            summary.standHours = 0
            summary.hasStandData = false
        }
        let workouts = try modelContext.fetch(FetchDescriptor<HealthWorkoutRecord>())
        for workout in workouts {
            workout.activeEnergyCalories = nil
            workout.distanceMiles = nil
            workout.averageHeartRate = nil
            workout.minimumHeartRate = nil
            workout.maximumHeartRate = nil
        }
        try modelContext.fetch(FetchDescriptor<HealthRecoverySummary>())
            .forEach(modelContext.delete)
        try modelContext.fetch(FetchDescriptor<WeightLog>())
            .filter { $0.source == .appleHealth }
            .forEach(modelContext.delete)
        try modelContext.fetch(FetchDescriptor<HealthBodyMeasurement>())
            .forEach(modelContext.delete)
        try modelContext.fetch(FetchDescriptor<HealthNutritionSummary>())
            .forEach(modelContext.delete)
        try modelContext.save()
    }

    static func shouldAutoRefresh(_ connection: AppleHealthConnection, now: Date = .now) -> Bool {
        guard connection.isEnabled else { return false }
        guard let lastAttempt = connection.lastSyncAttemptAt else { return true }
        return now.timeIntervalSince(lastAttempt) >= refreshInterval
    }

    static func connect(
        connection: AppleHealthConnection,
        existingSummaries: [DailyActivitySummary],
        modelContext: ModelContext,
        service: any HealthDataService,
        now: Date = .now
    ) async throws -> HealthSyncResult {
        guard service.isAvailable else { throw HealthDataServiceError.unavailable }
        try await service.requestAuthorization()
        connection.isEnabled = true
        connection.connectedAt = connection.connectedAt ?? now
        try modelContext.save()
        return try await sync(
            connection: connection,
            existingSummaries: existingSummaries,
            modelContext: modelContext,
            service: service,
            now: now
        )
    }

    static func sync(
        connection: AppleHealthConnection,
        existingSummaries: [DailyActivitySummary],
        modelContext: ModelContext,
        service: any HealthDataService,
        now: Date = .now
    ) async throws -> HealthSyncResult {
        guard service.isAvailable else { throw HealthDataServiceError.unavailable }
        connection.lastSyncAttemptAt = now
        let end = now
        let lookbackDays = connection.lastSuccessfulSyncAt == nil ? -1_095 : -27
        let start = Calendar.current.date(byAdding: .day, value: lookbackDays, to: end) ?? end
        let result = try await service.activityBatch(from: start, through: end)

        try purgeRetiredData(existingSummaries: existingSummaries, modelContext: modelContext)

        for value in result.values {
            let summary = existingSummaries.first {
                $0.source == .appleHealth && Calendar.current.isDate($0.date, inSameDayAs: value.date)
            } ?? DailyActivitySummary(
                date: Calendar.current.startOfDay(for: value.date),
                steps: 0,
                activeEnergyCalories: 0,
                cardioMinutes: 0,
                source: .appleHealth,
                hasStepData: false,
                hasActiveEnergyData: false,
                hasCardioData: false
            )
            if summary.modelContext == nil {
                modelContext.insert(summary)
            }
            if value.availableMetrics.contains(.steps) {
                summary.steps = value.steps
                summary.hasStepData = true
            }
            if value.availableMetrics.contains(.cardio) {
                summary.cardioMinutes = value.cardioMinutes
                summary.hasCardioData = true
            }
        }

        let existingWorkouts = try modelContext.fetch(FetchDescriptor<HealthWorkoutRecord>())
        for workout in existingWorkouts {
            workout.averageHeartRate = nil
            workout.minimumHeartRate = nil
            workout.maximumHeartRate = nil
        }
        for value in result.workouts {
            let workout = existingWorkouts.first { $0.externalID == value.externalID } ?? HealthWorkoutRecord(
                externalID: value.externalID,
                activityTypeRaw: value.activityTypeRaw,
                title: value.title,
                startDate: value.startDate,
                endDate: value.endDate,
                durationMinutes: value.durationMinutes,
                activeEnergyCalories: nil,
                distanceMiles: nil,
                averageHeartRate: nil,
                minimumHeartRate: nil,
                maximumHeartRate: nil,
                sourceName: value.sourceName
            )
            if workout.modelContext == nil { modelContext.insert(workout) }
            workout.activityTypeRaw = value.activityTypeRaw
            workout.title = value.title
            workout.startDate = value.startDate
            workout.endDate = value.endDate
            workout.durationMinutes = value.durationMinutes
            workout.activeEnergyCalories = nil
            workout.distanceMiles = nil
            workout.averageHeartRate = nil
            workout.minimumHeartRate = nil
            workout.maximumHeartRate = nil
            workout.sourceName = value.sourceName
        }

        connection.availableMetrics = result.availableMetrics.intersection(HealthMetric.coreActivity)
        connection.failedMetrics = result.failedMetrics.intersection(HealthMetric.coreActivity)
        connection.lastSuccessfulSyncAt = now
        let importedDates = result.values.map(\.date)
            + result.workouts.map(\.startDate)
        if let lastDataDate = importedDates.max() {
            connection.lastDataDate = max(connection.lastDataDate ?? lastDataDate, lastDataDate)
        }
        try modelContext.save()
        return result
    }

    static func disconnect(
        connection: AppleHealthConnection,
        summaries: [DailyActivitySummary],
        modelContext: ModelContext
    ) throws {
        connection.isEnabled = false
        connection.availableMetrics = []
        connection.failedMetrics = []
        connection.lastDataDate = nil
        summaries.filter { $0.source == .appleHealth }.forEach(modelContext.delete)
        try modelContext.fetch(FetchDescriptor<WeightLog>()).filter { $0.source == .appleHealth }.forEach(modelContext.delete)
        try modelContext.fetch(FetchDescriptor<HealthBodyMeasurement>()).forEach(modelContext.delete)
        try modelContext.fetch(FetchDescriptor<HealthWorkoutRecord>()).forEach(modelContext.delete)
        try modelContext.fetch(FetchDescriptor<HealthRecoverySummary>()).forEach(modelContext.delete)
        try modelContext.fetch(FetchDescriptor<HealthNutritionSummary>()).forEach(modelContext.delete)
        try modelContext.save()
    }
}
