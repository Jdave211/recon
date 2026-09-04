import Foundation

enum BodyProgressAnalyzer {
    static let recommendedCheckInIntervalDays = 14
    static let trainingCoverageWindowDays = 28

    static func analyze(
        checkIns: [BodyProgressCheckIn],
        photos: [BodyProgressPhoto],
        completions: [WorkoutCompletion],
        today: Date = .now,
        calendar: Calendar = .current
    ) -> BodyProgressAnalysis {
        let orderedCheckIns = checkIns.sorted { $0.date < $1.date }
        let explicitDays = Set(orderedCheckIns.map { calendar.startOfDay(for: $0.date) })
        let legacyDays = Set(
            photos
                .filter { $0.checkInID == nil }
                .map { calendar.startOfDay(for: $0.date) }
        ).subtracting(explicitDays)

        let latestCheckIn = orderedCheckIns.last
        let latestDate = latestCheckIn?.date ?? photos.max(by: { $0.date < $1.date })?.date
        let nextDate = latestDate.flatMap {
            calendar.date(byAdding: .day, value: recommendedCheckInIntervalDays, to: $0)
        }

        return BodyProgressAnalysis(
            checkInCount: orderedCheckIns.count + legacyDays.count,
            latestCheckInDate: latestDate,
            nextRecommendedCheckInDate: nextDate,
            isCheckInDue: nextDate.map { today >= $0 } ?? true,
            weightChangePounds: weightChange(in: orderedCheckIns),
            latestPoseCount: poseCount(for: latestCheckIn, photos: photos, calendar: calendar),
            measurementChanges: measurementChanges(in: orderedCheckIns),
            muscleCoverage: muscleCoverage(completions: completions, today: today, calendar: calendar)
        )
    }

    static func muscleCoverage(
        completions: [WorkoutCompletion],
        today: Date = .now,
        calendar: Calendar = .current
    ) -> [MuscleRegion: Double] {
        let startDate = calendar.date(byAdding: .day, value: -(trainingCoverageWindowDays - 1), to: today) ?? today
        var scores = Dictionary(uniqueKeysWithValues: MuscleRegion.allCases.map { ($0, 0.0) })

        for completion in completions where completion.status == .done && completion.date >= startDate && completion.date <= today {
            for (region, score) in coverageWeights(for: completion.itemID) {
                scores[region, default: 0] += score
            }
        }

        return scores.mapValues { min(max($0, 0), 1) }
    }

    private static func weightChange(in checkIns: [BodyProgressCheckIn]) -> Double? {
        guard let first = checkIns.first, let latest = checkIns.last, first.id != latest.id else { return nil }
        return latest.weightPounds - first.weightPounds
    }

    private static func poseCount(
        for latestCheckIn: BodyProgressCheckIn?,
        photos: [BodyProgressPhoto],
        calendar: Calendar
    ) -> Int {
        let matchingPhotos: [BodyProgressPhoto]
        if let latestCheckIn {
            matchingPhotos = photos.filter {
                $0.checkInID == latestCheckIn.id
                    || ($0.checkInID == nil && calendar.isDate($0.date, inSameDayAs: latestCheckIn.date))
            }
        } else if let latestPhoto = photos.max(by: { $0.date < $1.date }) {
            matchingPhotos = photos.filter { calendar.isDate($0.date, inSameDayAs: latestPhoto.date) }
        } else {
            matchingPhotos = []
        }
        return Set(matchingPhotos.map(\.pose)).count
    }

    private static func measurementChanges(in checkIns: [BodyProgressCheckIn]) -> [BodyMeasurementChange] {
        BodyMeasurementKind.allCases.compactMap { kind in
            let values = checkIns.compactMap { checkIn in
                checkIn.measurement(for: kind).map { (checkIn.id, $0) }
            }
            guard let first = values.first, let latest = values.last, first.0 != latest.0 else { return nil }
            return BodyMeasurementChange(kind: kind, changeInches: latest.1 - first.1)
        }
    }

    private static func coverageWeights(for itemID: String) -> [MuscleRegion: Double] {
        switch itemID {
        case "bench", "incline-db", "db-press", "pushup":
            [.chest: 0.28, .shoulders: 0.1, .arms: 0.1]
        case "ohp":
            [.shoulders: 0.28, .arms: 0.1]
        case "lateral-raise":
            [.shoulders: 0.24]
        case "row", "pulldown", "cable-row", "db-row", "inverted-row":
            [.back: 0.28, .arms: 0.08]
        case "curl-triceps":
            [.arms: 0.28]
        case "squat", "leg-press", "goblet-squat":
            [.quads: 0.25, .glutes: 0.18, .core: 0.06]
        case "split-squat", "bulgarian":
            [.quads: 0.22, .glutes: 0.2, .hamstrings: 0.08]
        case "rdl", "hamstring-curl":
            [.hamstrings: 0.27, .glutes: 0.16, .back: 0.06]
        case "deadlift":
            [.hamstrings: 0.18, .glutes: 0.18, .back: 0.2, .core: 0.08]
        case "calf":
            [.calves: 0.3]
        case "plank", "cable-crunch":
            [.core: 0.3]
        default:
            [:]
        }
    }
}
