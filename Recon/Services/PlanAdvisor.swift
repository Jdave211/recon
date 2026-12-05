import Foundation

enum PlanAdvisor {
    static func recommendation(
        profile: ProfileSnapshot,
        foodEntries: [FoodEntry],
        weightLogs: [WeightLog],
        completions: [WorkoutCompletion],
        today: Date = .now
    ) -> PlanRecommendation {
        let recentWeights = weightLogs
            .filter { $0.date >= DateHelpers.daysAgo(14, from: today) }
            .sorted { $0.date < $1.date }

        guard recentWeights.count >= 2 else {
            return PlanRecommendation(
                severity: .steady,
                title: "Start the feedback loop",
                detail: "Log weight and macros for a few days so Recon can judge the trend.",
                calorieDelta: 0
            )
        }

        let first = recentWeights.prefix(max(1, recentWeights.count / 2)).map(\.weightPounds).average
        let second = recentWeights.suffix(max(1, recentWeights.count / 2)).map(\.weightPounds).average
        let weeklyChange = second - first
        let completionRate = workoutCompletionRate(completions: completions, today: today)

        switch profile.goal {
        case .cut:
            if weeklyChange < -1.8 {
                return PlanRecommendation(severity: .adjust, title: "Cut is moving fast", detail: "Consider adding 100-200 calories or easing cardio if training performance is dropping.", calorieDelta: 150)
            }
            if weeklyChange > -0.3 {
                let detail = completionRate < 0.7 ? "Weight is not moving much and workout completion is low. Tighten adherence before cutting calories harder." : "Weight is barely moving. If macros were consistent, trim 100-200 calories."
                return PlanRecommendation(severity: .adjust, title: "Cut needs a nudge", detail: detail, calorieDelta: completionRate < 0.7 ? 0 : -150)
            }
            return PlanRecommendation(severity: .steady, title: "Cut is on track", detail: "Keep calories steady and keep lifting performance as high as possible.", calorieDelta: 0)
        case .bulk:
            if weeklyChange > 1.2 {
                return PlanRecommendation(severity: .adjust, title: "Bulk is moving fast", detail: "Reduce 100-200 calories to keep the surplus cleaner.", calorieDelta: -150)
            }
            if weeklyChange < 0.2 {
                let detail = completionRate < 0.7 ? "Weight is flat and training consistency is low. Complete the prescribed work before adding food." : "Weight is flat. Add 100-200 calories if performance is not climbing."
                return PlanRecommendation(severity: .adjust, title: "Bulk needs more signal", detail: detail, calorieDelta: completionRate < 0.7 ? 0 : 150)
            }
            return PlanRecommendation(severity: .steady, title: "Bulk is on track", detail: "Keep progressing lifts and avoid chasing scale jumps.", calorieDelta: 0)
        }
    }

    private static func workoutCompletionRate(completions: [WorkoutCompletion], today: Date) -> Double {
        let recent = completions.filter { $0.date >= DateHelpers.daysAgo(7, from: today) }
        guard !recent.isEmpty else { return 1 }
        let done = recent.filter { $0.status == .done }.count
        return Double(done) / Double(recent.count)
    }
}

private extension Array where Element == Double {
    var average: Double {
        guard !isEmpty else { return 0 }
        return reduce(0, +) / Double(count)
    }
}

enum TrainingAdaptationEngine {
    static func proposal(
        profile: ProfileSnapshot,
        sessions: [WorkoutSessionLog],
        completions: [WorkoutCompletion],
        existingAdjustments: [TrainingPlanAdjustment] = [],
        program: GeneratedWorkoutProgram? = nil,
        today: Date = .now,
        calendar: Calendar = .current
    ) -> TrainingAdaptationProposal? {
        let todayStart = calendar.startOfDay(for: today)
        let elapsedDays = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: profile.planStartDate),
            to: todayStart
        ).day ?? 0
        guard elapsedDays >= 14 else { return nil }

        let weekStart = startOfWeekMonday(for: todayStart, calendar: calendar)
        let signatureDate = Int(weekStart.timeIntervalSince1970)

        if let scheduleProposal = scheduleProposal(
            profile: profile,
            sessions: sessions,
            completions: completions,
            program: program,
            signatureDate: signatureDate,
            today: todayStart,
            calendar: calendar
        ), !existingAdjustments.contains(where: { $0.signature == scheduleProposal.signature }) {
            return scheduleProposal
        }

        if let durationProposal = durationProposal(
            profile: profile,
            sessions: sessions,
            signatureDate: signatureDate,
            today: todayStart,
            calendar: calendar
        ), !existingAdjustments.contains(where: { $0.signature == durationProposal.signature }) {
            return durationProposal
        }

        return nil
    }

    static func effectiveProfile(
        base profile: ProfileSnapshot,
        adjustments: [TrainingPlanAdjustment],
        on date: Date,
        calendar: Calendar = .current
    ) -> ProfileSnapshot {
        adjustments
            .filter {
                $0.decision == .accepted
                    && calendar.startOfDay(for: $0.effectiveDate) <= calendar.startOfDay(for: date)
            }
            .sorted { $0.effectiveDate < $1.effectiveDate }
            .reduce(profile) { applying($1, to: $0) }
    }

    static func applying(_ proposal: TrainingAdaptationProposal, to profile: ProfileSnapshot) -> ProfileSnapshot {
        var updated = profile
        switch proposal.kind {
        case .shortenSessions:
            if let minutes = proposal.proposedSessionMinutes {
                updated.gymSessionMinutes = min(max(minutes, 30), 90)
            }
        case .rescheduleTrainingDay:
            guard let from = proposal.fromWeekday, let to = proposal.toWeekday else { return updated }
            updated.preferredTrainingWeekdays.remove(from)
            updated.preferredTrainingWeekdays.insert(to)
        }
        return updated
    }

    static func applying(_ adjustment: TrainingPlanAdjustment, to profile: ProfileSnapshot) -> ProfileSnapshot {
        applying(
            TrainingAdaptationProposal(
                signature: adjustment.signature,
                kind: adjustment.kind,
                title: adjustment.title,
                evidence: adjustment.evidence,
                proposedChange: adjustment.proposedChange,
                currentSessionMinutes: adjustment.currentSessionMinutes,
                proposedSessionMinutes: adjustment.proposedSessionMinutes,
                fromWeekday: adjustment.fromWeekday,
                toWeekday: adjustment.toWeekday
            ),
            to: profile
        )
    }

    private static func scheduleProposal(
        profile: ProfileSnapshot,
        sessions: [WorkoutSessionLog],
        completions: [WorkoutCompletion],
        program: GeneratedWorkoutProgram?,
        signatureDate: Int,
        today: Date,
        calendar: Calendar
    ) -> TrainingAdaptationProposal? {
        let weekdays = program.map { WorkoutPlanner.programWeekdays(on: today, program: $0, profile: profile) }
            ?? WorkoutPlanner.trainingPlan(for: profile, on: today).gymWeekdays
        guard weekdays.count >= 2 else { return nil }
        let windowStart = max(
            calendar.startOfDay(for: profile.planStartDate),
            calendar.date(byAdding: .day, value: -28, to: today) ?? today
        )
        var dueByWeekday: [Int: Int] = [:]
        var completedByWeekday: [Int: Int] = [:]
        var day = windowStart
        while day < today {
            let weekday = calendar.component(.weekday, from: day)
            // Without a stored program, evaluate the recurring schedule in the same
            // calendar used for the review window and completion counts.
            let isDue = program.map { WorkoutPlanner.hasPlannedSession(on: day, profile: profile, program: $0) }
                ?? WorkoutPlanner.isScheduledTrainingDay(day, weekdays: weekdays,
                    startingOn: profile.planStartDate, calendar: calendar)
            if isDue {
                let itemIDs = Set(WorkoutPlanner.prescription(for: day, profile: profile, program: program)
                    .items.filter(\.supportsSetLogging).map(\.id))
                dueByWeekday[weekday, default: 0] += 1
                if completedWorkout(
                    on: day,
                    strengthItemIDs: itemIDs,
                    sessions: sessions,
                    completions: completions,
                    calendar: calendar
                ) {
                    completedByWeekday[weekday, default: 0] += 1
                }
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? today
        }

        let weakest = weekdays
            .compactMap { weekday -> (weekday: Int, due: Int, completion: Double)? in
                let due = dueByWeekday[weekday, default: 0]
                guard due >= 3 else { return nil }
                return (weekday, due, Double(completedByWeekday[weekday, default: 0]) / Double(due))
            }
            .filter { $0.completion <= 0.5 }
            .sorted { lhs, rhs in
                lhs.completion == rhs.completion ? lhs.due > rhs.due : lhs.completion < rhs.completion
            }
            .first
        guard let weakest else { return nil }

        let remaining = weekdays.subtracting([weakest.weekday])
        let candidates = Set(1...7).subtracting(weekdays)
        guard let replacement = candidates.max(by: {
            distributionScore($0, around: remaining) < distributionScore($1, around: remaining)
        }) else { return nil }

        let fromName = weekdayName(weakest.weekday, calendar: calendar)
        let toName = weekdayName(replacement, calendar: calendar)
        let completed = completedByWeekday[weakest.weekday, default: 0]
        return TrainingAdaptationProposal(
            signature: "training-v1-reschedule-\(signatureDate)-\(weakest.weekday)-\(replacement)",
            kind: .rescheduleTrainingDay,
            title: "Move your \(fromName) workout",
            evidence: "You completed \(completed) of \(weakest.due) scheduled \(fromName) sessions in the last four weeks.",
            proposedChange: "Move that recurring workout to \(toName) and keep the same weekly training volume.",
            fromWeekday: weakest.weekday,
            toWeekday: replacement
        )
    }

    private static func durationProposal(
        profile: ProfileSnapshot,
        sessions: [WorkoutSessionLog],
        signatureDate: Int,
        today: Date,
        calendar: Calendar
    ) -> TrainingAdaptationProposal? {
        let cutoff = calendar.date(byAdding: .day, value: -28, to: today) ?? today
        let durations = sessions.compactMap { session -> Double? in
            guard session.date >= cutoff,
                  let completedAt = session.completedAt,
                  completedAt > session.startedAt else { return nil }
            let minutes = completedAt.timeIntervalSince(session.startedAt) / 60
            return (10...180).contains(minutes) ? minutes : nil
        }.sorted()
        guard durations.count >= 3 else { return nil }
        let median = durations.count.isMultiple(of: 2)
            ? (durations[durations.count / 2 - 1] + durations[durations.count / 2]) / 2
            : durations[durations.count / 2]
        guard median >= Double(profile.gymSessionMinutes + 10), profile.gymSessionMinutes > 30 else { return nil }

        let proposed = max(profile.gymSessionMinutes - 15, 30)
        return TrainingAdaptationProposal(
            signature: "training-v1-duration-\(signatureDate)-\(profile.gymSessionMinutes)-\(proposed)",
            kind: .shortenSessions,
            title: "Fit the workout to your time",
            evidence: "Your last \(durations.count) completed sessions took a median of \(Int(median.rounded())) minutes against a \(profile.gymSessionMinutes)-minute plan.",
            proposedChange: "Build future sessions for \(proposed) minutes by trimming lower-priority accessory work first.",
            currentSessionMinutes: profile.gymSessionMinutes,
            proposedSessionMinutes: proposed
        )
    }

    private static func completedWorkout(
        on date: Date,
        strengthItemIDs: Set<String>,
        sessions: [WorkoutSessionLog],
        completions: [WorkoutCompletion],
        calendar: Calendar
    ) -> Bool {
        if sessions.contains(where: { $0.completedAt != nil && calendar.isDate($0.date, inSameDayAs: date) }) {
            return true
        }
        guard !strengthItemIDs.isEmpty else { return false }
        let doneIDs = Set(completions.filter {
            $0.status == .done && calendar.isDate($0.date, inSameDayAs: date)
        }.map(\.itemID))
        return strengthItemIDs.isSubset(of: doneIDs)
    }

    private static func distributionScore(_ weekday: Int, around existing: Set<Int>) -> Int {
        guard !existing.isEmpty else { return 7 }
        return existing.map { other in
            let distance = abs(weekday - other)
            return min(distance, 7 - distance)
        }.min() ?? 0
    }

    private static func weekdayName(_ weekday: Int, calendar: Calendar) -> String {
        let symbols = calendar.weekdaySymbols
        guard symbols.indices.contains(weekday - 1) else { return "training day" }
        return symbols[weekday - 1]
    }

    private static func startOfWeekMonday(for date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let daysSinceMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: day) ?? day
    }
}
