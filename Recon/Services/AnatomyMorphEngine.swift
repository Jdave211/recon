import Foundation

struct AnatomyRenderState: Codable, Equatable, Sendable {
    var torsoWidth: Double
    var waistWidth: Double
    var hipWidth: Double
    var armWidth: Double
    var thighWidth: Double
    var calfWidth: Double
    var highlights: [String: Int]
}

enum AnatomyMorphEngine {
    static func profileEstimatedMeasurements(
        heightInches: Double,
        weightPounds: Double,
        sex: BiologicalSex = .male
    ) -> [BodyScanMeasurementValue] {
        let heightMM = max(heightInches * 25.4, 1)
        let weightFactor = min(max(weightPounds / max(heightInches, 1), 1.6), 3.6)
        let ratios: (bust: Double, waist: Double, hips: Double, arm: Double, thigh: Double, calf: Double)
        switch sex {
        case .male:
            ratios = (0.47, 0.36, 0.48, 0.14, 0.27, 0.18)
        case .female:
            ratios = (0.45, 0.34, 0.51, 0.13, 0.285, 0.175)
        case .nonBinary, .preferNotToSay:
            ratios = (0.46, 0.35, 0.495, 0.135, 0.2775, 0.1775)
        }
        return [
            BodyScanMeasurementValue(name: "bustGirth", value: heightMM * (ratios.bust + weightFactor * 0.025), unit: "mm"),
            BodyScanMeasurementValue(name: "waistGirth", value: heightMM * (ratios.waist + weightFactor * 0.035), unit: "mm"),
            BodyScanMeasurementValue(name: "hipGirth", value: heightMM * (ratios.hips + weightFactor * 0.022), unit: "mm"),
            BodyScanMeasurementValue(name: "upperArmGirthR", value: heightMM * (ratios.arm + weightFactor * 0.008), unit: "mm"),
            BodyScanMeasurementValue(name: "thighGirthR", value: heightMM * (ratios.thigh + weightFactor * 0.012), unit: "mm"),
            BodyScanMeasurementValue(name: "calfGirthR", value: heightMM * (ratios.calf + weightFactor * 0.006), unit: "mm")
        ]
    }

    static let rescanIntervalDays = 28

    static func capped(_ settings: AnatomyMorphSettings) -> AnatomyMorphSettings {
        AnatomyMorphSettings(
            leanerTorso: clamp(settings.leanerTorso),
            upperBodyDevelopment: clampSigned(settings.upperBodyDevelopment),
            lowerBodyDevelopment: clampSigned(settings.lowerBodyDevelopment),
            shoulderDevelopment: clampSigned(settings.shoulderDevelopment),
            chestDevelopment: clampSigned(settings.chestDevelopment),
            backDevelopment: clampSigned(settings.backDevelopment),
            armDevelopment: clampSigned(settings.armDevelopment),
            gluteDevelopment: clampSigned(settings.gluteDevelopment),
            thighDevelopment: clampSigned(settings.thighDevelopment),
            calfDevelopment: clampSigned(settings.calfDevelopment)
        )
    }

    static func measurementAdjustments(
        settings: AnatomyMorphSettings,
        priorities: [MuscleRegion: AnatomyPriority]
    ) -> [AnatomyMeasurementAdjustment] {
        let settings = capped(settings)
        var values: [String: Double] = [
            "waistGirth": -8 * settings.leanerTorso,
            "bustGirth": 4 * settings.upperBodyDevelopment
                + 2 * settings.shoulderDevelopment
                + 3 * settings.chestDevelopment
                + 2 * settings.backDevelopment,
            "upperArmGirthR": 6 * settings.armDevelopment,
            "hipGirth": 4 * settings.lowerBodyDevelopment + 4 * settings.gluteDevelopment,
            "thighGirthR": 4 * settings.lowerBodyDevelopment + 6 * settings.thighDevelopment,
            "calfGirthR": 6 * settings.calfDevelopment
        ]
        values["upperArmGirthR", default: 0] += priorityPercent(for: priorities[.arms] ?? .maintain)
        values["bustGirth", default: 0] += priorityPercent(for: maxPriority(priorities[.chest], priorities[.back], priorities[.shoulders]))
        values["thighGirthR", default: 0] += priorityPercent(for: maxPriority(priorities[.quads], priorities[.hamstrings], priorities[.glutes]))
        values["calfGirthR", default: 0] += priorityPercent(for: priorities[.calves] ?? .maintain)
        return values
            .filter { abs($0.value) >= 0.05 }
            .map { AnatomyMeasurementAdjustment(name: $0.key, percentage: min(max($0.value, -10), 8)) }
            .sorted { $0.name < $1.name }
    }

    static func renderState(
        measurements: [BodyScanMeasurementValue],
        heightInches: Double,
        weightPounds: Double,
        sex: BiologicalSex = .male,
        settings: AnatomyMorphSettings = .neutral,
        priorities: [MuscleRegion: AnatomyPriority] = [:],
        isGoal: Bool = false
    ) -> AnatomyRenderState {
        let heightMM = max(heightInches * 25.4, 1)
        let byName = Dictionary(uniqueKeysWithValues: measurements.map { ($0.name, $0.value) })
        let bodyMassScale = min(max(weightPounds / max(heightInches, 1) / 2.5, 0.72), 1.35)
        let settings = capped(settings)
        let fallback: (torso: Double, waist: Double, hips: Double, arms: Double, thighs: Double, calves: Double)
        switch sex {
        case .male:
            fallback = (0.52, 0.44, 0.50, 0.17, 0.29, 0.20)
        case .female:
            fallback = (0.48, 0.40, 0.55, 0.15, 0.31, 0.19)
        case .nonBinary, .preferNotToSay:
            fallback = (0.50, 0.42, 0.525, 0.16, 0.30, 0.195)
        }

        func ratio(_ name: String, fallback: Double, range: ClosedRange<Double>) -> Double {
            let raw = (byName[name] ?? heightMM * fallback) / heightMM
            return min(max(raw, range.lowerBound), range.upperBound)
        }

        let highlightMap = Dictionary(uniqueKeysWithValues: MuscleRegion.allCases.map { region in
            let priority = priorities[region] ?? .maintain
            return (region.rawValue, isGoal ? priority.extraWeeklySets : 0)
        })

        let upperShape = settings.upperBodyDevelopment * 0.06
            + max(settings.shoulderDevelopment, max(settings.chestDevelopment, settings.backDevelopment)) * 0.07
        let lowerShape = settings.lowerBodyDevelopment * 0.05

        return AnatomyRenderState(
            torsoWidth: ratio("bustGirth", fallback: fallback.torso * bodyMassScale, range: 0.38...0.78) * (1 + upperShape),
            waistWidth: ratio("waistGirth", fallback: fallback.waist * bodyMassScale, range: 0.3...0.75) * (1 - settings.leanerTorso * 0.1),
            hipWidth: ratio("hipGirth", fallback: fallback.hips * bodyMassScale, range: 0.38...0.78) * (1 + lowerShape + settings.gluteDevelopment * 0.08),
            armWidth: ratio("upperArmGirthR", fallback: fallback.arms * bodyMassScale, range: 0.1...0.3) * (1 + settings.upperBodyDevelopment * 0.04 + settings.armDevelopment * 0.12),
            thighWidth: ratio("thighGirthR", fallback: fallback.thighs * bodyMassScale, range: 0.2...0.45) * (1 + lowerShape + settings.thighDevelopment * 0.12),
            calfWidth: ratio("calfGirthR", fallback: fallback.calves * bodyMassScale, range: 0.13...0.3) * (1 + settings.calfDevelopment * 0.12),
            highlights: highlightMap
        )
    }

    static func applyingWeeklyPriorities(
        to items: [WorkoutItem],
        profile: ProfileSnapshot,
        trainingIndex: Int,
        trainingDayCount: Int
    ) -> [WorkoutItem] {
        guard !profile.anatomyPriorities.isEmpty else { return items }
        let workoutCap: Int
        switch profile.experience {
        case .beginner: workoutCap = 2
        case .intermediate: workoutCap = 3
        case .advanced: workoutCap = 4
        }

        var remaining = workoutCap
        var adjusted = items
        for region in MuscleRegion.allCases {
            guard remaining > 0,
                  let priority = profile.anatomyPriorities[region],
                  priority.extraWeeklySets > 0,
                  allocationIndex(for: region, trainingDayCount: trainingDayCount) == trainingIndex,
                  let itemIndex = adjusted.firstIndex(where: { regions(for: $0.id).contains(region) && $0.prescribedSets != nil }) else {
                continue
            }
            let addition = min(priority.extraWeeklySets, remaining, 2)
            adjusted[itemIndex].prescribedSets = (adjusted[itemIndex].prescribedSets ?? 0) + addition
            adjusted[itemIndex].detail += " · +\(addition) goal set\(addition == 1 ? "" : "s")"
            remaining -= addition
        }
        return adjusted
    }

    private static func allocationIndex(for region: MuscleRegion, trainingDayCount: Int) -> Int {
        let count = max(trainingDayCount, 1)
        switch region {
        case .chest, .shoulders, .arms, .back:
            return min(count >= 3 ? 2 : 0, count - 1)
        case .calves:
            return min(count >= 2 ? 1 : 0, count - 1)
        case .core, .glutes, .quads, .hamstrings:
            return min(count >= 4 ? 3 : (count >= 2 ? 1 : 0), count - 1)
        }
    }

    private static func regions(for itemID: String) -> Set<MuscleRegion> {
        switch itemID {
        case "bench", "incline-db", "db-press", "pushup": [.chest, .shoulders, .arms]
        case "row", "pulldown", "cable-row", "db-row", "inverted-row": [.back, .arms]
        case "ohp", "lateral-raise": [.shoulders, .arms]
        case "curl-triceps": [.arms]
        case "squat", "leg-press", "goblet-squat", "split-squat", "bulgarian": [.quads, .glutes]
        case "rdl", "deadlift", "hamstring-curl": [.hamstrings, .glutes, .back]
        case "calf": [.calves]
        case "plank", "cable-crunch": [.core]
        default: []
        }
    }

    private static func maxPriority(_ priorities: AnatomyPriority?...) -> AnatomyPriority {
        priorities.compactMap { $0 }.max { $0.extraWeeklySets < $1.extraWeeklySets } ?? .maintain
    }

    private static func priorityPercent(for priority: AnatomyPriority) -> Double {
        Double(priority.extraWeeklySets) * 2
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private static func clampSigned(_ value: Double) -> Double {
        min(max(value, -1), 1)
    }
}
