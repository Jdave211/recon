import Foundation

enum WorkoutPlanner {
    static func prescription(for date: Date = .now, profile: ProfileSnapshot) -> WorkoutPrescription {
        let weekday = DateHelpers.weekday(for: date)
        let preferredDays = profile.preferredTrainingWeekdays.isEmpty ? defaultTrainingDays(for: profile) : profile.preferredTrainingWeekdays
        let timeline = NutritionCalculator.goalTimeline(for: profile, on: date)
        let phase = timeline.phases.first { timeline.currentWeek >= $0.weekStart && timeline.currentWeek <= $0.weekEnd }

        guard preferredDays.contains(weekday) else {
            return recoveryPrescription(for: date, profile: profile, timeline: timeline, phase: phase)
        }

        let trainingIndex = preferredDays.sorted().firstIndex(of: weekday) ?? 0
        let title: String
        let focus: String
        let items: [WorkoutItem]

        if profile.equipment.contains(.fullGym) {
            let split = gymSplit(for: profile, index: trainingIndex, timeline: timeline, phase: phase)
            title = split.title
            focus = split.focus
            items = split.items + accessoryActivity(for: profile, timeline: timeline)
        } else if profile.equipment.contains(.dumbbells) {
            title = "Dumbbell Strength"
            focus = phaseFocus(defaultFocus: "Keep the main lifts controlled and close to failure.", phase: phase)
            items = [
                item("goblet-squat", "Goblet squat", "3 sets x 8-12 reps, 90 sec rest", "Strength", 15),
                item("db-press", "Dumbbell press", "3 sets x 8-12 reps, 90 sec rest", "Strength", 15),
                item("db-row", "One-arm dumbbell row", "3 sets x 10-12 reps each side", "Strength", 12),
                item("rdl", "Dumbbell Romanian deadlift", "3 sets x 8-10 reps", "Strength", 12)
            ] + accessoryActivity(for: profile, timeline: timeline)
        } else {
            title = "Bodyweight Base"
            focus = phaseFocus(defaultFocus: "Build consistency with hard sets and clean movement.", phase: phase)
            items = [
                item("pushup", "Push-ups", "4 sets, stop 1-2 reps before failure", "Strength", 12),
                item("split-squat", "Split squats", "3 sets x 10-15 reps each leg", "Strength", 12),
                item("inverted-row", "Table or towel rows", "4 sets x 8-12 reps", "Strength", 12),
                item("plank", "Plank", "3 rounds x 45-60 sec", "Core", 8)
            ] + accessoryActivity(for: profile, timeline: timeline)
        }

        let weekLabel = "Week \(timeline.currentWeek)/\(timeline.effectiveWeeks)"
        return WorkoutPrescription(id: "workout-\(weekday)-\(profile.goal.rawValue)", date: date, title: title, focus: "\(weekLabel): \(focus)", items: items)
    }

    static func defaultTrainingDays(for profile: ProfileSnapshot) -> Set<Int> {
        switch profile.experience {
        case .beginner: [2, 4, 6]
        case .intermediate: [2, 3, 5, 7]
        case .advanced: [2, 3, 4, 6, 7]
        }
    }

    private static func gymSplit(for profile: ProfileSnapshot, index: Int, timeline: GoalTimelinePlan, phase: GoalPlanPhase?) -> WorkoutPrescription {
        let cutSuffix = profile.goal == .cut ? "Keep load heavy, leave one rep in reserve." : "Add reps or load when all sets feel clean."
        let intensityNote: String
        switch timeline.safetyStatus {
        case .recommended:
            intensityNote = cutSuffix
        case .intensified:
            intensityNote = profile.goal == .cut ? "Keep top sets heavy, trim junk volume, and finish the activity work." : "Push progression on the first two lifts before adding calories."
        case .maxSafe, .unsafe:
            intensityNote = profile.goal == .cut ? "Prioritize strength retention and recovery; no extra failure work." : "Use controlled extra volume, not sloppy max-effort sets."
        }
        let templates: [(String, String, [WorkoutItem])] = [
            (
                "Upper Strength",
                intensityNote,
                [
                    item("bench", "Bench press", "4 sets x 4-6 reps, 2-3 min rest", "Strength", 18),
                    item("row", "Chest-supported row", "4 sets x 6-8 reps", "Strength", 14),
                    item("ohp", "Overhead press", "3 sets x 6-8 reps", "Strength", 12),
                    item("pulldown", "Lat pulldown", "3 sets x 8-10 reps", "Strength", 12)
                ]
            ),
            (
                "Lower Strength",
                intensityNote,
                [
                    item("squat", "Back squat", "4 sets x 4-6 reps, 2-3 min rest", "Strength", 18),
                    item("rdl", "Romanian deadlift", "3 sets x 6-8 reps", "Strength", 14),
                    item("leg-press", "Leg press", "3 sets x 10-12 reps", "Strength", 12),
                    item("calf", "Standing calf raise", "3 sets x 10-15 reps", "Accessory", 8)
                ]
            ),
            (
                "Upper Volume",
                "Accumulate quality volume without chasing failure too early.",
                [
                    item("incline-db", "Incline dumbbell press", "3 sets x 8-12 reps", "Hypertrophy", 14),
                    item("cable-row", "Seated cable row", "3 sets x 8-12 reps", "Hypertrophy", 12),
                    item("lateral-raise", "Lateral raise", "3 sets x 12-20 reps", "Accessory", 8),
                    item("curl-triceps", "Curl + triceps pressdown", "3 supersets x 10-15 reps", "Accessory", 12)
                ]
            ),
            (
                "Lower Volume",
                "Use stable reps and controlled eccentrics.",
                [
                    item("deadlift", "Deadlift or trap-bar deadlift", "3 sets x 3-5 reps", "Strength", 16),
                    item("bulgarian", "Bulgarian split squat", "3 sets x 8-10 reps each leg", "Hypertrophy", 14),
                    item("hamstring-curl", "Hamstring curl", "3 sets x 10-15 reps", "Accessory", 8),
                    item("cable-crunch", "Cable crunch", "3 sets x 10-15 reps", "Core", 8)
                ]
            )
        ]

        let selected = templates[index % templates.count]
        return WorkoutPrescription(id: selected.0, date: .now, title: selected.0, focus: phaseFocus(defaultFocus: selected.1, phase: phase), items: selected.2)
    }

    private static func recoveryPrescription(for date: Date, profile: ProfileSnapshot, timeline: GoalTimelinePlan, phase: GoalPlanPhase?) -> WorkoutPrescription {
        let stepDetail: String
        switch (profile.goal, timeline.safetyStatus) {
        case (.cut, .recommended):
            stepDetail = "Hit 8,000-10,000 steps"
        case (.cut, _):
            stepDetail = "Hit 10,000-12,000 steps if recovery is normal"
        case (.bulk, .recommended):
            stepDetail = "Hit 6,000-8,000 easy steps"
        case (.bulk, _):
            stepDetail = "Hit 6,000-8,000 steps and keep recovery high"
        }

        var items = [
            item("steps", "Steps", stepDetail, "Activity", 35),
            item("mobility", "Mobility", "10 minutes for hips, upper back, and ankles", "Recovery", 10)
        ]

        if profile.wantsCardio || profile.goal == .cut {
            let minutes = timeline.safetyStatus == .recommended ? "20-30" : "30-40"
            items.append(item("zone2", "Easy cardio", "\(minutes) minutes at conversational pace", "Cardio", 25))
        }

        return WorkoutPrescription(
            id: "recovery-\(DateHelpers.weekday(for: date))",
            date: date,
            title: "Recovery and Activity",
            focus: phaseFocus(defaultFocus: "Week \(timeline.currentWeek)/\(timeline.effectiveWeeks): Move enough to support the goal without turning recovery into a hard workout.", phase: phase),
            items: items
        )
    }

    private static func accessoryActivity(for profile: ProfileSnapshot, timeline: GoalTimelinePlan) -> [WorkoutItem] {
        guard profile.goal == .cut || profile.wantsCardio else { return [] }

        if profile.goal == .cut {
            let minutes = timeline.safetyStatus == .recommended ? "12-20" : "20-30"
            return [item("post-lift-cardio", "Post-lift incline walk", "\(minutes) minutes easy pace", "Cardio", 15)]
        }

        return [item("steps", "Steps", "6,000-8,000 total steps today", "Activity", 20)]
    }

    private static func phaseFocus(defaultFocus: String, phase: GoalPlanPhase?) -> String {
        guard let phase else { return defaultFocus }
        return "\(phase.title): \(defaultFocus) \(phase.trainingFocus)"
    }

    private static func item(_ id: String, _ title: String, _ detail: String, _ category: String, _ minutes: Int) -> WorkoutItem {
        WorkoutItem(id: id, title: title, detail: detail, category: category, estimatedMinutes: minutes)
    }
}
