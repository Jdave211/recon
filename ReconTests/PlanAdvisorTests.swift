import HealthKit
import SwiftData
import XCTest
@testable import Recon

final class ScheduleDateHelperTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testMonthGridUsesMondayFirstAndPadsCompleteWeeks() throws {
        let august2026 = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 1)))
        let dates = ScheduleDateHelper.monthGridDates(for: august2026, calendar: calendar)

        XCTAssertEqual(dates.count, 42)
        XCTAssertTrue(dates.prefix(5).allSatisfy { $0 == nil })
        XCTAssertEqual(calendar.component(.day, from: try XCTUnwrap(dates[5])), 1)
        XCTAssertEqual(calendar.component(.day, from: try XCTUnwrap(dates[35])), 31)
        XCTAssertTrue(dates.suffix(6).allSatisfy { $0 == nil })
    }

    func testCalendarUsesShortReadableWorkoutLabels() {
        XCTAssertEqual(ScheduleDateHelper.shortPlanLabel("Upper Strength", isTrainingDay: true), "Upper")
        XCTAssertEqual(ScheduleDateHelper.shortPlanLabel("Full Body Base", isTrainingDay: true), "Full body")
        XCTAssertEqual(ScheduleDateHelper.shortPlanLabel("Recovery and Activity", isTrainingDay: false), "Rest")
    }

    func testCalendarRangeModesGenerateStableDayWindows() throws {
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 30)))
        let threeDays = ScheduleDateHelper.days(starting: start, count: 3, calendar: calendar)
        let week = ScheduleDateHelper.days(starting: ScheduleDateHelper.startOfWeekMonday(for: start, calendar: calendar), count: 7, calendar: calendar)

        XCTAssertEqual(threeDays.count, 3)
        XCTAssertEqual(calendar.component(.day, from: try XCTUnwrap(threeDays.last)), 1)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(calendar.component(.weekday, from: try XCTUnwrap(week.first)), 2)
        XCTAssertEqual(ScheduleDateHelper.rangeTitle(threeDays, calendar: calendar), "Aug 30 - Sep 1")
    }

    func testCalendarExecutionLevelReflectsGoalProgress() {
        XCTAssertEqual(CalendarExecutionLevel(progress: 0, hasActivity: false), .none)
        XCTAssertEqual(CalendarExecutionLevel(progress: 0, hasActivity: true), .started)
        XCTAssertEqual(CalendarExecutionLevel(progress: 0.3, hasActivity: true), .building)
        XCTAssertEqual(CalendarExecutionLevel(progress: 0.5, hasActivity: true), .halfway)
        XCTAssertEqual(CalendarExecutionLevel(progress: 0.7, hasActivity: true), .strong)
        XCTAssertEqual(CalendarExecutionLevel(progress: 0.9, hasActivity: true), .nearlyThere)
        XCTAssertEqual(CalendarExecutionLevel(progress: 1, hasActivity: true), .complete)
        XCTAssertEqual(CalendarExecutionLevel(progress: 1, hasActivity: true, isRest: true), .rest)
    }

    func testCalendarObjectivesUseOnlyApplicableDailyGoals() {
        XCTAssertEqual(
            CalendarObjectiveScoring.combined(gym: 1, activity: 0.5, food: 0),
            0.5,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CalendarObjectiveScoring.combined(gym: nil, activity: 1, food: 1),
            1,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CalendarObjectiveScoring.combined(gym: nil, activity: 1, food: 0),
            0.5,
            accuracy: 0.001
        )
    }

    func testCalendarFoodObjectiveDistinguishesLoggingFromFinishedAdherence() {
        let target = MacroTarget(calories: 2_000, proteinGrams: 150, carbsGrams: 220, fatGrams: 60)

        XCTAssertEqual(
            CalendarObjectiveScoring.foodScore(
                calories: 800,
                proteinGrams: 50,
                target: target,
                isFinished: false,
                calorieFloor: 1_600,
                hasEntries: true
            ),
            0.25,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CalendarObjectiveScoring.foodScore(
                calories: 2_000,
                proteinGrams: 140,
                target: target,
                isFinished: true,
                calorieFloor: 1_600,
                hasEntries: true
            ),
            1,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CalendarObjectiveScoring.foodScore(
                calories: 1_200,
                proteinGrams: 140,
                target: target,
                isFinished: true,
                calorieFloor: 1_600,
                hasEntries: true
            ),
            0,
            accuracy: 0.001
        )
    }

    func testStrengthProgressExcludesStepsAndRecovery() {
        let bench = WorkoutItem(
            id: "bench",
            title: "Bench press",
            detail: "3 sets",
            category: "Strength",
            estimatedMinutes: 10,
            prescribedSets: 3,
            minimumReps: 6,
            maximumReps: 8
        )
        let row = WorkoutItem(
            id: "row",
            title: "Chest-supported row",
            detail: "3 sets",
            category: "Strength",
            estimatedMinutes: 10,
            prescribedSets: 3,
            minimumReps: 6,
            maximumReps: 8
        )
        let steps = WorkoutItem(id: "steps", title: "Daily steps", detail: "7,000", category: "Activity", estimatedMinutes: 0)
        let mobility = WorkoutItem(id: "mobility", title: "Mobility reset", detail: "Optional", category: "Recovery", estimatedMinutes: 10)
        let plan = WorkoutDayPlan(prescription: WorkoutPrescription(
            id: "strength",
            date: .now,
            title: "Full Body",
            focus: "Build",
            items: [bench, row, steps, mobility]
        ))

        XCTAssertEqual(plan.kind, .strength)
        XCTAssertEqual(plan.primaryItems.map(\.id), ["bench", "row"])
        XCTAssertEqual(plan.progress(completedItemIDs: ["bench", "row"]), 1)
        XCTAssertEqual(plan.progress(completedItemIDs: ["bench", "steps", "mobility"]), 0.5)
    }

    func testRestAndConditioningPlansHaveDistinctPrimaryWork() {
        let steps = WorkoutItem(id: "steps", title: "Daily steps", detail: "8,000", category: "Activity", estimatedMinutes: 0)
        let mobility = WorkoutItem(id: "mobility", title: "Mobility reset", detail: "Optional", category: "Recovery", estimatedMinutes: 10)
        let walk = WorkoutItem(id: "conditioning-walking", title: "Brisk walk", detail: "30 minutes", category: "Cardio", estimatedMinutes: 30)
        let rest = WorkoutDayPlan(prescription: WorkoutPrescription(
            id: "rest",
            date: .now,
            title: "Daily Movement",
            focus: "Recover",
            items: [steps, mobility]
        ))
        let conditioning = WorkoutDayPlan(prescription: WorkoutPrescription(
            id: "conditioning",
            date: .now,
            title: "Walking + Recovery",
            focus: "Easy",
            items: [steps, walk, mobility]
        ))

        XCTAssertEqual(rest.kind, .rest)
        XCTAssertTrue(rest.primaryItems.isEmpty)
        XCTAssertEqual(rest.calendarKinds, [.recovery])
        XCTAssertEqual(conditioning.kind, .conditioning)
        XCTAssertEqual(conditioning.primaryItems.map(\.id), ["conditioning-walking"])
        XCTAssertEqual(conditioning.calendarKinds, [.steps])
    }

    func testCalendarRecognizesImportedWorkoutKinds() {
        XCTAssertEqual(CalendarActivityKind.healthWorkoutKind(title: "Traditional strength training"), .strength)
        XCTAssertEqual(CalendarActivityKind.healthWorkoutKind(title: "Swimming"), .swimming)
        XCTAssertEqual(CalendarActivityKind.healthWorkoutKind(title: "Cycling"), .cycling)
        XCTAssertEqual(CalendarActivityKind.healthWorkoutKind(title: "Soccer"), .sport)
        XCTAssertEqual(CalendarActivityKind.healthWorkoutKind(title: "Walking"), .steps)
    }

    func testCalendarOnlyShowsPastActivityKindsForCompletedDays() throws {
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 20)))
        let past = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        let future = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        let kinds: [CalendarActivityKind] = [.strength, .running]

        XCTAssertTrue(CalendarActivityVisibility.displayedKinds(kinds, on: past, isComplete: false, today: today, calendar: calendar).isEmpty)
        XCTAssertEqual(CalendarActivityVisibility.displayedKinds(kinds, on: past, isComplete: true, today: today, calendar: calendar), kinds)
        XCTAssertEqual(CalendarActivityVisibility.displayedKinds(kinds, on: today, isComplete: false, today: today, calendar: calendar), kinds)
        XCTAssertEqual(CalendarActivityVisibility.displayedKinds(kinds, on: future, isComplete: false, today: today, calendar: calendar), kinds)
        XCTAssertEqual(
            CalendarActivityVisibility.displayedKinds([.recovery], on: past, isComplete: false, today: today, calendar: calendar),
            [.recovery]
        )
    }

    func testWorkoutLoggingWindowIncludesTodayAndYesterday() throws {
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 20, hour: 18)))
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        let twoDaysAgo = try XCTUnwrap(calendar.date(byAdding: .day, value: -2, to: today))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))

        XCTAssertTrue(WorkoutLoggingWindow.contains(today, today: today, calendar: calendar))
        XCTAssertTrue(WorkoutLoggingWindow.contains(yesterday, today: today, calendar: calendar))
        XCTAssertFalse(WorkoutLoggingWindow.contains(twoDaysAgo, today: today, calendar: calendar))
        XCTAssertFalse(WorkoutLoggingWindow.contains(tomorrow, today: today, calendar: calendar))
        XCTAssertEqual(
            WorkoutLoggingWindow.closesOn(yesterday, calendar: calendar),
            calendar.startOfDay(for: today)
        )
    }
}

final class PlanAdvisorTests: XCTestCase {
    func testCutTooSlowSuggestsCalorieReductionWhenAdherent() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        let today = Date()
        let weights = [
            WeightLog(date: DateHelpers.daysAgo(13, from: today), weightPounds: 200.0),
            WeightLog(date: DateHelpers.daysAgo(10, from: today), weightPounds: 200.1),
            WeightLog(date: DateHelpers.daysAgo(3, from: today), weightPounds: 200.0),
            WeightLog(date: today, weightPounds: 200.2)
        ]
        let completions = [
            WorkoutCompletion(date: today, itemID: "bench", workoutTitle: "Upper", itemTitle: "Bench", status: .done)
        ]

        let recommendation = PlanAdvisor.recommendation(profile: profile, foodEntries: [], weightLogs: weights, completions: completions, today: today)

        XCTAssertEqual(recommendation.title, "Cut needs a nudge")
        XCTAssertLessThan(recommendation.calorieDelta, 0)
    }

    func testBulkTooFastSuggestsCalorieReduction() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        let today = Date()
        let weights = [
            WeightLog(date: DateHelpers.daysAgo(13, from: today), weightPounds: 180.0),
            WeightLog(date: DateHelpers.daysAgo(10, from: today), weightPounds: 180.4),
            WeightLog(date: DateHelpers.daysAgo(3, from: today), weightPounds: 183.0),
            WeightLog(date: today, weightPounds: 183.4)
        ]

        let recommendation = PlanAdvisor.recommendation(profile: profile, foodEntries: [], weightLogs: weights, completions: [], today: today)

        XCTAssertEqual(recommendation.title, "Bulk is moving fast")
        XCTAssertLessThan(recommendation.calorieDelta, 0)
    }

    func testNotEnoughWeightLogsStartsFeedbackLoop() {
        let recommendation = PlanAdvisor.recommendation(profile: .preview, foodEntries: [], weightLogs: [], completions: [])

        XCTAssertEqual(recommendation.title, "Start the feedback loop")
        XCTAssertEqual(recommendation.calorieDelta, 0)
    }
}

final class TrainingAdaptationEngineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    func testRepeatedlyMissedWeekdayProducesRescheduleProposal() throws {
        let today = date(8, 24)
        var profile = ProfileSnapshot.preview
        profile.planStartDate = date(7, 1)
        profile.preferredTrainingWeekdays = [2, 4]
        let sessions = [5, 12, 19].map { day -> WorkoutSessionLog in
            let sessionDate = date(8, day)
            return WorkoutSessionLog(
                date: sessionDate,
                prescriptionID: "wednesday",
                title: "Full Body",
                startedAt: sessionDate,
                completedAt: calendar.date(byAdding: .minute, value: 55, to: sessionDate)
            )
        }

        let proposal = try XCTUnwrap(TrainingAdaptationEngine.proposal(
            profile: profile,
            sessions: sessions,
            completions: [],
            today: today,
            calendar: calendar
        ))

        XCTAssertEqual(proposal.kind, .rescheduleTrainingDay)
        XCTAssertEqual(proposal.fromWeekday, 2)
        XCTAssertNotEqual(proposal.toWeekday, 2)
        XCTAssertNotEqual(proposal.toWeekday, 4)
        XCTAssertTrue(proposal.evidence.contains("0 of"))
    }

    func testSessionsRunningLongProduceShorterPlanProposal() throws {
        let today = date(8, 24)
        var profile = ProfileSnapshot.preview
        profile.planStartDate = date(7, 1)
        profile.preferredTrainingWeekdays = [2]
        profile.gymSessionMinutes = 60
        let sessions = [3, 10, 17].map { day -> WorkoutSessionLog in
            let sessionDate = date(8, day)
            return WorkoutSessionLog(
                date: sessionDate,
                prescriptionID: "monday",
                title: "Full Body",
                startedAt: sessionDate,
                completedAt: calendar.date(byAdding: .minute, value: 75, to: sessionDate)
            )
        }

        let proposal = try XCTUnwrap(TrainingAdaptationEngine.proposal(
            profile: profile,
            sessions: sessions,
            completions: [],
            today: today,
            calendar: calendar
        ))

        XCTAssertEqual(proposal.kind, .shortenSessions)
        XCTAssertEqual(proposal.currentSessionMinutes, 60)
        XCTAssertEqual(proposal.proposedSessionMinutes, 45)
        XCTAssertTrue(proposal.proposedChange.contains("accessory"))
    }

    func testAcceptedAdjustmentBeginsOnEffectiveDate() {
        let today = date(8, 24)
        let tomorrow = date(8, 25)
        var profile = ProfileSnapshot.preview
        profile.gymSessionMinutes = 60
        let adjustment = TrainingPlanAdjustment(
            signature: "duration-test",
            createdAt: today,
            effectiveDate: tomorrow,
            kind: .shortenSessions,
            decision: .accepted,
            title: "Shorter workouts",
            evidence: "Recent sessions ran long.",
            proposedChange: "Use 45-minute sessions.",
            currentSessionMinutes: 60,
            proposedSessionMinutes: 45
        )

        let before = TrainingAdaptationEngine.effectiveProfile(
            base: profile,
            adjustments: [adjustment],
            on: today,
            calendar: calendar
        )
        let after = TrainingAdaptationEngine.effectiveProfile(
            base: profile,
            adjustments: [adjustment],
            on: tomorrow,
            calendar: calendar
        )

        XCTAssertEqual(before.gymSessionMinutes, 60)
        XCTAssertEqual(after.gymSessionMinutes, 45)
    }

    func testDismissedProposalIsNotRepeatedInTheSameReviewWeek() throws {
        let today = date(8, 24)
        var profile = ProfileSnapshot.preview
        profile.planStartDate = date(7, 1)
        profile.preferredTrainingWeekdays = [2]
        let sessions = [3, 10, 17].map { day -> WorkoutSessionLog in
            let sessionDate = date(8, day)
            return WorkoutSessionLog(
                date: sessionDate,
                prescriptionID: "monday",
                title: "Full Body",
                startedAt: sessionDate,
                completedAt: calendar.date(byAdding: .minute, value: 75, to: sessionDate)
            )
        }
        let first = try XCTUnwrap(TrainingAdaptationEngine.proposal(
            profile: profile,
            sessions: sessions,
            completions: [],
            today: today,
            calendar: calendar
        ))
        let dismissed = TrainingPlanAdjustment(
            signature: first.signature,
            createdAt: today,
            effectiveDate: calendar.date(byAdding: .day, value: 1, to: today)!,
            kind: first.kind,
            decision: .dismissed,
            title: first.title,
            evidence: first.evidence,
            proposedChange: first.proposedChange,
            currentSessionMinutes: first.currentSessionMinutes,
            proposedSessionMinutes: first.proposedSessionMinutes
        )

        XCTAssertNil(TrainingAdaptationEngine.proposal(
            profile: profile,
            sessions: sessions,
            completions: [],
            existingAdjustments: [dismissed],
            today: today,
            calendar: calendar
        ))
    }
}

final class BodyProgressAnalyzerTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testAnalysisCombinesCheckInsPhotosMeasurementsAndTrainingCoverage() {
        let today = Date(timeIntervalSince1970: 1_800_000_000)
        let baseline = BodyProgressCheckIn(
            date: calendar.date(byAdding: .day, value: -20, to: today)!,
            weightPounds: 180,
            waistInches: 34,
            armInches: 14
        )
        let latest = BodyProgressCheckIn(
            date: calendar.date(byAdding: .day, value: -4, to: today)!,
            weightPounds: 182,
            waistInches: 33.5,
            armInches: 14.5
        )
        let photos = [
            BodyProgressPhoto(checkInID: latest.id, date: latest.date, weightPounds: 182, pose: .front, imageData: Data([0x01])),
            BodyProgressPhoto(checkInID: latest.id, date: latest.date, weightPounds: 182, pose: .back, imageData: Data([0x02]))
        ]
        let completions = [
            WorkoutCompletion(date: calendar.date(byAdding: .day, value: -2, to: today)!, itemID: "bench", workoutTitle: "Upper", itemTitle: "Bench", status: .done),
            WorkoutCompletion(date: calendar.date(byAdding: .day, value: -1, to: today)!, itemID: "squat", workoutTitle: "Lower", itemTitle: "Squat", status: .done),
            WorkoutCompletion(date: calendar.date(byAdding: .day, value: -1, to: today)!, itemID: "calf", workoutTitle: "Lower", itemTitle: "Calf", status: .missed),
            WorkoutCompletion(date: calendar.date(byAdding: .day, value: -40, to: today)!, itemID: "ohp", workoutTitle: "Upper", itemTitle: "Press", status: .done)
        ]

        let analysis = BodyProgressAnalyzer.analyze(
            checkIns: [latest, baseline],
            photos: photos,
            completions: completions,
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(analysis.checkInCount, 2)
        XCTAssertEqual(analysis.latestPoseCount, 2)
        XCTAssertEqual(analysis.weightChangePounds, 2)
        XCTAssertEqual(analysis.measurementChanges.first(where: { $0.kind == .waist })?.changeInches, -0.5)
        XCTAssertEqual(analysis.measurementChanges.first(where: { $0.kind == .arm })?.changeInches, 0.5)
        XCTAssertEqual(analysis.muscleCoverage[.chest], 0.28)
        XCTAssertEqual(analysis.muscleCoverage[.quads], 0.25)
        XCTAssertEqual(analysis.muscleCoverage[.calves], 0)
        XCTAssertFalse(analysis.isCheckInDue)
    }

    func testMissingBaselineIsDueAndLegacyPhotosCountByDay() {
        let today = Date(timeIntervalSince1970: 1_800_000_000)
        let photoDate = calendar.date(byAdding: .day, value: -15, to: today)!
        let photos = [
            BodyProgressPhoto(date: photoDate, weightPounds: 180, pose: .front, imageData: Data([0x01])),
            BodyProgressPhoto(date: photoDate, weightPounds: 180, pose: .side, imageData: Data([0x02]))
        ]

        let analysis = BodyProgressAnalyzer.analyze(
            checkIns: [],
            photos: photos,
            completions: [],
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(analysis.checkInCount, 1)
        XCTAssertEqual(analysis.latestPoseCount, 2)
        XCTAssertTrue(analysis.isCheckInDue)
    }
}

final class EngagementPlannerTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private var today: Date {
        Date(timeIntervalSince1970: 1_800_000_000)
    }

    func testAnyMeaningfulActionSecuresTodaysStreak() {
        let food = foodEntry(on: today)
        let prescription = WorkoutPlanner.prescription(for: today, profile: .preview)

        let snapshot = EngagementPlanner.snapshot(
            on: today,
            foodEntries: [food],
            completions: [],
            weightLogs: [],
            prescription: prescription,
            profile: .preview,
            calendar: calendar
        )

        XCTAssertEqual(snapshot.streakDays, 1)
        XCTAssertTrue(snapshot.quests[0].isComplete)
        XCTAssertTrue(snapshot.quests[1].isComplete)
        XCTAssertEqual(snapshot.todayPoints, 20)
    }

    func testStreakUsesYesterdayUntilTodayHasEnded() {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: today)!
        let prescription = WorkoutPlanner.prescription(for: today, profile: .preview)

        let snapshot = EngagementPlanner.snapshot(
            on: today,
            foodEntries: [foodEntry(on: yesterday), foodEntry(on: twoDaysAgo)],
            completions: [],
            weightLogs: [],
            prescription: prescription,
            profile: .preview,
            calendar: calendar
        )

        XCTAssertEqual(snapshot.streakDays, 2)
    }

    func testFoodBasePointsAreCappedAtThreeEntriesPerDay() {
        let entries = (0..<5).map { _ in foodEntry(on: today) }
        let prescription = WorkoutPlanner.prescription(for: today, profile: .preview)

        let snapshot = EngagementPlanner.snapshot(
            on: today,
            foodEntries: entries,
            completions: [],
            weightLogs: [],
            prescription: prescription,
            profile: .preview,
            calendar: calendar
        )

        XCTAssertEqual(snapshot.todayPoints, 30)
        XCTAssertEqual(snapshot.totalPoints, 30)
    }

    func testDuplicateWorkoutCompletionDoesNotDoubleCount() {
        let prescription = WorkoutPrescription(
            id: "test",
            date: today,
            title: "Test plan",
            focus: "Test",
            items: [WorkoutItem(id: "squat", title: "Squat", detail: "3 sets", category: "Strength", estimatedMinutes: 10)]
        )
        let completion = WorkoutCompletion(
            date: today,
            itemID: "squat",
            workoutTitle: prescription.title,
            itemTitle: "Squat",
            status: .done
        )

        let snapshot = EngagementPlanner.snapshot(
            on: today,
            foodEntries: [],
            completions: [completion, completion],
            weightLogs: [],
            prescription: prescription,
            profile: .preview,
            calendar: calendar
        )

        XCTAssertEqual(snapshot.quests[2].progress, 1)
        XCTAssertEqual(snapshot.todayPoints, 40)
        XCTAssertEqual(snapshot.totalPoints, 40)
    }

    private func foodEntry(on date: Date) -> FoodEntry {
        FoodEntry(
            date: date,
            name: "Test food",
            source: .manual,
            calories: 300,
            proteinGrams: 20,
            carbsGrams: 30,
            fatGrams: 10
        )
    }
}

final class ProgressEngineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private var today: Date {
        calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    }

    func testDailyMedianAndBaselineTrendIgnoreDuplicateScaleNoise() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.startingWeightPounds = 200
        profile.currentWeightPounds = 190
        profile.targetWeightPounds = 180
        let logs = [
            WeightLog(date: date(-2), weightPounds: 191),
            WeightLog(date: date(-2), weightPounds: 189),
            WeightLog(date: date(-1), weightPounds: 190),
            WeightLog(date: today, weightPounds: 188)
        ]

        let snapshot = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: logs,
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(snapshot.uniqueRecentWeighInDays, 3)
        XCTAssertEqual(snapshot.trendWeightPounds, 190)
        XCTAssertEqual(snapshot.physicalOutcomeProgress, 0.5, accuracy: 0.001)
        XCTAssertEqual(snapshot.goalProgress, snapshot.combinedProgress, accuracy: 0.001)
        XCTAssertLessThan(snapshot.combinedProgress, snapshot.physicalOutcomeProgress)
        XCTAssertEqual(snapshot.confidence, .medium)
        XCTAssertTrue(snapshot.scoreHeadline.hasPrefix("10 lb down since "))
    }

    func testSnapshotIsStableAcrossTimesOnTheSameCalendarDay() {
        var profile = ProfileSnapshot.preview
        profile.planStartDate = date(-14)

        let morning = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: [],
            today: today.addingTimeInterval(8 * 3_600),
            calendar: calendar
        )
        let evening = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: [],
            today: today.addingTimeInterval(20 * 3_600),
            calendar: calendar
        )

        XCTAssertEqual(morning, evening)
    }

    func testUnifiedScoreMatchesPublishedExamplesAndGuardrails() {
        let stalled = ProgressEngine.combinedProgress(
            physicalOutcome: 0,
            execution: 1,
            performance: 1,
            hasBaseline: true,
            isGoalComplete: false
        )
        let balanced = ProgressEngine.combinedProgress(
            physicalOutcome: 0.5,
            execution: 0.8,
            performance: 0.6,
            hasBaseline: true,
            isGoalComplete: false
        )
        let nearGoal = ProgressEngine.combinedProgress(
            physicalOutcome: 0.9,
            execution: 1,
            performance: 1,
            hasBaseline: true,
            isGoalComplete: false
        )
        let provisional = ProgressEngine.combinedProgress(
            physicalOutcome: 0,
            execution: 0.8,
            performance: 0,
            hasBaseline: false,
            isGoalComplete: false
        )
        let complete = ProgressEngine.combinedProgress(
            physicalOutcome: 1,
            execution: 0,
            performance: 0,
            hasBaseline: true,
            isGoalComplete: true
        )

        XCTAssertEqual(stalled.raw, 0.55, accuracy: 0.001)
        XCTAssertEqual(stalled.score, 0.20, accuracy: 0.001)
        XCTAssertEqual(balanced.score, 0.645, accuracy: 0.001)
        XCTAssertEqual(nearGoal.score, 0.955, accuracy: 0.001)
        XCTAssertEqual(provisional.score, 0.08, accuracy: 0.001)
        XCTAssertEqual(complete.score, 1, accuracy: 0.001)
    }

    func testRobustVelocityKeepsSingleOutlierFromReversingCutTrend() {
        var logs: [WeightLog] = []
        for offset in stride(from: -16, through: 0, by: 2) {
            let normalWeight = 190 - Double(offset + 16) * 0.08
            logs.append(WeightLog(date: date(offset), weightPounds: offset == -8 ? 205 : normalWeight))
        }

        let velocity = ProgressEngine.robustWeeklyVelocity(
            weightLogs: logs,
            today: today,
            calendar: calendar
        )

        XCTAssertNotNil(velocity)
        XCTAssertLessThan(velocity ?? 0, -0.2)
        XCTAssertGreaterThan(velocity ?? -10, -2)
    }

    func testGoalRequiresSustainedTrendInsteadOfSingleTargetWeighIn() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.startingWeightPounds = 200
        profile.currentWeightPounds = 179.5
        profile.targetWeightPounds = 180
        profile.planStartDate = date(-60)
        let sustained = (-13...0).map { WeightLog(date: date($0), weightPounds: 179.5) }
        let oneDay = [WeightLog(date: today, weightPounds: 179.5)]

        XCTAssertTrue(
            ProgressEngine.snapshot(
                profile: profile,
                weightLogs: sustained,
                today: today,
                calendar: calendar
            ).isGoalComplete
        )
        XCTAssertFalse(
            ProgressEngine.snapshot(
                profile: profile,
                weightLogs: oneDay,
                today: today,
                calendar: calendar
            ).isGoalComplete
        )
    }

    func testOnlyFinishedFoodDaysCountTowardAdherence() {
        var profile = ProfileSnapshot.preview
        profile.planStartDate = date(-30)
        let target = NutritionCalculator.target(for: profile, on: today).macros
        let entries = [
            FoodEntry(
                date: today,
                name: "Complete day",
                source: .manual,
                calories: target.calories,
                proteinGrams: Double(target.proteinGrams),
                carbsGrams: Double(target.carbsGrams),
                fatGrams: Double(target.fatGrams)
            ),
            FoodEntry(
                date: date(-1),
                name: "Partial day",
                source: .manual,
                calories: 100,
                proteinGrams: 0,
                carbsGrams: 0,
                fatGrams: 0
            )
        ]
        let days = [NutritionDayLog(date: today, status: .finished, finishedAt: today)]

        let snapshot = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: [],
            foodEntries: entries,
            nutritionDays: days,
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(snapshot.adherence.loggingCoverage ?? 0, 1.0 / 7.0, accuracy: 0.001)
        XCTAssertEqual(snapshot.adherence.calorieAdherence, 1)
        XCTAssertEqual(snapshot.adherence.proteinAdherence, 1)
    }

    func testNutritionScoreUsesContinuousCaloriesAndFinishedDayCoverage() {
        var profile = ProfileSnapshot.preview
        profile.planStartDate = today
        let target = NutritionCalculator.target(for: profile, on: today).macros
        let calories = Int((Double(target.calories) * 1.175).rounded())
        let entries = [
            FoodEntry(
                date: today,
                name: "Finished day",
                source: .manual,
                calories: calories,
                proteinGrams: Double(target.proteinGrams),
                carbsGrams: 0,
                fatGrams: 0
            )
        ]
        let snapshot = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: [],
            foodEntries: entries,
            nutritionDays: [NutritionDayLog(date: today, status: .finished, finishedAt: today)],
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(snapshot.executionBreakdown.calorieAccuracy, 0.5, accuracy: 0.02)
        XCTAssertEqual(snapshot.executionBreakdown.proteinAccuracy, 1, accuracy: 0.001)
        XCTAssertEqual(snapshot.executionBreakdown.nutrition, 0.675, accuracy: 0.02)
    }

    func testQuickCompletedStrengthEarnsAttendanceWithoutSetCredit() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.planStartDate = today
        profile.preferredTrainingWeekdays = [DateHelpers.weekday(for: today)]
        profile.wantsCardio = false
        let prescription = WorkoutPlanner.prescription(for: today, profile: profile)
        let strengthItems = prescription.items.filter(\.supportsSetLogging)
        let completions = strengthItems.map {
            WorkoutCompletion(
                date: today,
                itemID: $0.id,
                workoutTitle: prescription.title,
                itemTitle: $0.title,
                status: .done
            )
        }

        let snapshot = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: [],
            completions: completions,
            today: today,
            calendar: calendar
        )

        XCTAssertFalse(strengthItems.isEmpty)
        XCTAssertEqual(snapshot.executionBreakdown.strengthAttendance, 1, accuracy: 0.001)
        XCTAssertEqual(snapshot.executionBreakdown.setLoggingCoverage, 0, accuracy: 0.001)
        XCTAssertEqual(snapshot.executionBreakdown.training, 0.8, accuracy: 0.001)
    }

    func testActivityScoreIsProportionalAndDoesNotRewardExcess() {
        var profile = ProfileSnapshot.preview
        profile.planStartDate = today
        profile.wantsCardio = false
        let target = WorkoutPlanner.trainingPlan(for: profile, on: today).dailyStepTarget
        let summary = DailyActivitySummary(
            date: today,
            steps: target / 2,
            activeEnergyCalories: 0,
            cardioMinutes: 0,
            source: .appleHealth
        )
        let snapshot = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: [],
            activity: [summary],
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(snapshot.executionBreakdown.stepCompletion, 0.5, accuracy: 0.01)
        XCTAssertEqual(snapshot.executionBreakdown.activity, 0.5, accuracy: 0.01)
    }

    func testBulkPerformanceUsesComparableExerciseBaselines() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        let bench = performanceItem(id: "bench", title: "Bench press")
        let squat = performanceItem(id: "squat", title: "Back squat")
        let sessions = [
            WorkoutSessionLog(date: date(-7), prescriptionID: "one", title: "One", completedAt: date(-7)),
            WorkoutSessionLog(date: today, prescriptionID: "two", title: "Two", completedAt: today)
        ]
        var exercises: [ExercisePerformanceLog] = []
        var sets: [WorkoutSetLog] = []
        for session in sessions {
            for item in [bench, squat] {
                let exercise = ExercisePerformanceLog(sessionID: session.id, item: item, itemOrder: 0)
                exercises.append(exercise)
                sets.append(WorkoutSetLog(exerciseLogID: exercise.id, setIndex: 0, reps: 6, loadPounds: 100))
            }
        }
        let snapshot = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: [],
            sessions: sessions,
            exerciseLogs: exercises,
            setLogs: sets,
            today: today,
            calendar: calendar
        )

        XCTAssertFalse(snapshot.performanceIsProvisional)
        XCTAssertEqual(snapshot.performanceProgress, 0.5, accuracy: 0.001)
    }

    func testWeeklyReviewDoesNotAdjustWithoutReliableSignal() {
        var profile = ProfileSnapshot.preview
        profile.planStartDate = date(-20)
        let snapshot = ProgressEngine.snapshot(
            profile: profile,
            weightLogs: [],
            today: today,
            calendar: calendar
        )

        let review = WeeklyReviewEngine.reviewIfDue(
            snapshot: snapshot,
            profile: profile,
            reviews: [],
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(review?.recommendation, .improveLogging)
        XCTAssertEqual(review?.proposedCalorieDelta, 0)
    }

    func testMaintenanceReviewHoldsSteadyWeightAndCorrectsDriftInBothDirections() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.trainingGoalIntent = .liftHeavier
        profile.planStartDate = date(-20)
        for (observed, expected) in [(0.1, 0), (1.0, -100), (-1.0, 100)] {
            let review = WeeklyReviewEngine.reviewIfDue(
                snapshot: reviewSnapshot(observed: observed, target: 0, activity: 1),
                profile: profile, reviews: [], today: today, calendar: calendar)
            XCTAssertEqual(review?.proposedCalorieDelta, expected)
        }
    }

    func testStrengthGoalDoesNotCompleteBecauseBodyWeightIsSteady() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.trainingGoalIntent = .liftHeavier
        profile.planStartDate = date(-20)
        profile.startingWeightPounds = 180
        profile.currentWeightPounds = 180
        profile.targetWeightPounds = 180
        let logs = (-14...0).map { WeightLog(date: date($0), weightPounds: 180) }
        let progress = ProgressEngine.snapshot(profile: profile, weightLogs: logs, today: today, calendar: calendar)
        XCTAssertFalse(progress.isGoalComplete)
        XCTAssertEqual(progress.state, .onPace)
    }

    func testTooFastCutReviewAddsCaloriesConservatively() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.planStartDate = date(-20)
        let review = WeeklyReviewEngine.reviewIfDue(
            snapshot: reviewSnapshot(observed: -2, target: -1, activity: 1),
            profile: profile,
            reviews: [],
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(review?.recommendation, .increaseCalories)
        XCTAssertEqual(review?.proposedCalorieDelta, 100)
    }

    func testSlowAdherentCutRaisesStepsBeforeReducingCalories() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.planStartDate = date(-20)
        let review = WeeklyReviewEngine.reviewIfDue(
            snapshot: reviewSnapshot(observed: -0.3, target: -1, activity: 0.5),
            profile: profile,
            reviews: [],
            today: today,
            calendar: calendar
        )

        XCTAssertEqual(review?.recommendation, .increaseSteps)
        XCTAssertEqual(review?.proposedStepDelta, 1_000)
        XCTAssertEqual(review?.proposedCalorieDelta, 0)
    }

    private func reviewSnapshot(observed: Double, target: Double, activity: Double) -> ProgressSnapshot {
        ProgressSnapshot(
            state: .needsReview,
            confidence: .high,
            goalProgress: 0.4,
            trendWeightPounds: 190,
            expectedWeightPounds: 189,
            observedWeeklyChangePounds: observed,
            targetWeeklyChangePounds: target,
            projectedCompletionDate: nil,
            uniqueRecentWeighInDays: 6,
            weighInsNeededForBaseline: 0,
            hasReliableTrend: true,
            isGoalComplete: false,
            nextAction: "Review",
            trendPoints: [],
            adherence: AdherenceSummary(
                loggingCoverage: 1,
                calorieAdherence: 1,
                proteinAdherence: 1,
                trainingAdherence: 1,
                activityAdherence: activity
            ),
            executionProgress: 1,
            executionBreakdown: ExecutionScoreBreakdown(
                nutrition: 1,
                training: 1,
                activity: activity,
                weighIns: 1
            )
        )
    }

    private func performanceItem(id: String, title: String) -> WorkoutItem {
        WorkoutItem(
            id: id,
            title: title,
            detail: "3 x 4-6",
            category: "Strength",
            estimatedMinutes: 10,
            prescribedSets: 1,
            minimumReps: 4,
            maximumReps: 6,
            loadBasis: .total,
            progressionIncrementPounds: 5
        )
    }

    private func date(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: today)!
    }
}

final class TrainingProgressionEngineTests: XCTestCase {
    func testOneMissedFirstWorkoutReducesTheStartingEstimate() {
        let history = performanceHistory(reps: 3, load: 100)
        let result = TrainingProgressionEngine.suggestion(for: testItem, sessions: Array(history.sessions.prefix(1)),
                                                          exercises: history.exercises, sets: history.sets)
        XCTAssertEqual(result.kind, .deload)
        XCTAssertLessThan(result.suggestedLoadPounds ?? 100, 100)
    }

    func testWeightedZeroLogsCannotBecomeAPersonalizedBaseline() {
        let history = performanceHistory(reps: 6, load: 0)
        var item = testItem
        item.startingLoadPounds = 35
        let result = TrainingProgressionEngine.suggestion(for: item, sessions: history.sessions, exercises: history.exercises, sets: history.sets)
        XCTAssertEqual(result.kind, .establishBaseline)
        XCTAssertEqual(result.suggestedLoadPounds, 35)
    }

    func testHigherRepBlockReducesLoadInsteadOfReusingTheHeavyDay() {
        let history = performanceHistory(reps: 6, load: 100)
        var item = testItem
        item.minimumReps = 12
        item.maximumReps = 12
        let result = TrainingProgressionEngine.suggestion(for: item, sessions: history.sessions, exercises: history.exercises, sets: history.sets)
        XCTAssertEqual(result.suggestedReps, 12)
        XCTAssertLessThan(result.suggestedLoadPounds ?? 100, 100)
    }

    func testStrengthAndVolumeDaysUseSeparateComparableHistories() {
        let history = performanceHistory(reps: 6, load: 100)
        var volumeItem = testItem
        volumeItem.minimumReps = 10
        volumeItem.maximumReps = 10
        let volumeSession = WorkoutSessionLog(date: .distantFuture, prescriptionID: "volume", title: "Volume", completedAt: .now)
        let volume = ExercisePerformanceLog(sessionID: volumeSession.id, item: volumeItem, itemOrder: 0)
        volume.reportedRepsInReserve = 3
        let volumeSets = (0..<3).map { WorkoutSetLog(exerciseLogID: volume.id, setIndex: $0, reps: 10, loadPounds: 80) }
        let suggestion = TrainingProgressionEngine.suggestion(for: testItem, sessions: history.sessions + [volumeSession], exercises: history.exercises + [volume], sets: history.sets + volumeSets)
        XCTAssertEqual(suggestion.kind, .addLoad)
        XCTAssertEqual(suggestion.suggestedLoadPounds, 105)
    }

    func testPartialSetsCannotTriggerProgression() {
        let history = performanceHistory(reps: 6, load: 100)
        let partial = history.sets.filter { $0.setIndex == 0 }
        XCTAssertEqual(TrainingProgressionEngine.suggestion(for: testItem, sessions: history.sessions, exercises: history.exercises, sets: partial).kind, .repeatLoad)
    }

    func testUnknownEffortDoesNotTriggerProgression() {
        let history = performanceHistory(reps: 6, load: 100)
        history.exercises.forEach { $0.reportedRepsInReserve = nil }
        XCTAssertEqual(TrainingProgressionEngine.suggestion(for: testItem, sessions: history.sessions, exercises: history.exercises, sets: history.sets).kind, .repeatLoad)
    }

    func testFailureEffortDoesNotTriggerProgression() {
        let history = performanceHistory(reps: 6, load: 100)
        history.exercises.forEach { $0.reportedRepsInReserve = 0 }
        XCTAssertEqual(TrainingProgressionEngine.suggestion(for: testItem, sessions: history.sessions, exercises: history.exercises, sets: history.sets).kind, .repeatLoad)
    }

    func testNewBlockCannotBorrowSuccessFromAnEasierPrescription() {
        let history = performanceHistory(reps: 6, load: 100)
        var nextBlock = testItem
        nextBlock.minimumReps = 6
        nextBlock.maximumReps = 6
        nextBlock.prescribedSets = 4
        XCTAssertEqual(TrainingProgressionEngine.suggestion(for: nextBlock, sessions: history.sessions, exercises: history.exercises, sets: history.sets).kind, .repeatLoad)
    }

    func testIncompleteSessionsDoNotCountAsPerformanceHistory() {
        let history = performanceHistory(reps: 6, load: 100)
        history.sessions.forEach { $0.completedAt = nil }
        XCTAssertEqual(TrainingProgressionEngine.suggestion(for: testItem, sessions: history.sessions, exercises: history.exercises, sets: history.sets).kind, .establishBaseline)
    }

    func testTwoTopRangeSessionsSuggestConfiguredLoadIncrease() {
        let item = testItem
        let history = performanceHistory(reps: 6, load: 100)

        let suggestion = TrainingProgressionEngine.suggestion(
            for: item,
            sessions: history.sessions,
            exercises: history.exercises,
            sets: history.sets
        )

        XCTAssertEqual(suggestion.kind, .addLoad)
        XCTAssertEqual(suggestion.suggestedLoadPounds, 105)
    }

    func testTwoBelowRangeSessionsSuggestTechniqueReset() {
        let history = performanceHistory(reps: 3, load: 100)

        let suggestion = TrainingProgressionEngine.suggestion(
            for: testItem,
            sessions: history.sessions,
            exercises: history.exercises,
            sets: history.sets
        )

        XCTAssertEqual(suggestion.kind, .deload)
        XCTAssertEqual(suggestion.suggestedLoadPounds, 92.5)
    }

    private var testItem: WorkoutItem {
        WorkoutItem(
            id: "bench",
            title: "Bench press",
            detail: "3 x 4-6",
            category: "Strength",
            estimatedMinutes: 12,
            prescribedSets: 3,
            minimumReps: 4,
            maximumReps: 6,
            loadBasis: .total,
            progressionIncrementPounds: 5
        )
    }

    private func performanceHistory(reps: Int, load: Double) -> (
        sessions: [WorkoutSessionLog],
        exercises: [ExercisePerformanceLog],
        sets: [WorkoutSetLog]
    ) {
        let firstSession = WorkoutSessionLog(date: Date(timeIntervalSince1970: 1_799_000_000), prescriptionID: "upper", title: "Upper", completedAt: .now)
        let secondSession = WorkoutSessionLog(date: Date(timeIntervalSince1970: 1_799_600_000), prescriptionID: "upper", title: "Upper", completedAt: .now)
        let firstExercise = ExercisePerformanceLog(sessionID: firstSession.id, item: testItem, itemOrder: 0)
        let secondExercise = ExercisePerformanceLog(sessionID: secondSession.id, item: testItem, itemOrder: 0)
        firstExercise.reportedRepsInReserve = 3
        secondExercise.reportedRepsInReserve = 3
        let sets = [firstExercise, secondExercise].flatMap { exercise in
            (0..<3).map {
                WorkoutSetLog(exerciseLogID: exercise.id, setIndex: $0, reps: reps, loadPounds: load)
            }
        }
        return ([firstSession, secondSession], [firstExercise, secondExercise], sets)
    }
}

@MainActor
final class HealthDataServiceTests: XCTestCase {
    @MainActor
    private final class AuthorizedButUnavailableHealthService: HealthDataService {
        let isAvailable = true

        func authorizationRequestState() async throws -> HealthAuthorizationRequestState {
            .shouldRequest
        }

        func requestAuthorization() async throws {}

        func activityBatch(from startDate: Date, through endDate: Date) async throws -> HealthSyncResult {
            throw HealthDataServiceError.queryFailed
        }
    }

    func testMockHealthServiceFiltersRequestedRange() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = now.addingTimeInterval(-40 * 86_400)
        let service = MockHealthDataService(values: [
            HealthActivityValue(date: old, steps: 1_000, activeEnergyCalories: 100, cardioMinutes: 0),
            HealthActivityValue(date: now, steps: 9_000, activeEnergyCalories: 500, cardioMinutes: 25)
        ])

        try await service.requestAuthorization()
        let values = try await service.summaries(from: now.addingTimeInterval(-7 * 86_400), through: now)

        XCTAssertEqual(values.count, 1)
        XCTAssertEqual(values.first?.steps, 9_000)
    }

    func testAppleHealthRequestsOnlyStepsAndWorkouts() throws {
        let readTypes = try AppleHealthDataService.requestedReadTypes()

        XCTAssertEqual(readTypes.count, 2)
        XCTAssertTrue(readTypes.contains(HKObjectType.workoutType()))
        XCTAssertTrue(readTypes.contains(try XCTUnwrap(HKObjectType.quantityType(forIdentifier: .stepCount))))
    }

    func testMockHealthServicePreservesPartialMetricResult() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let service = MockHealthDataService(
            values: [
                HealthActivityValue(
                    date: now,
                    steps: 8_500,
                    activeEnergyCalories: 0,
                    cardioMinutes: 20,
                    availableMetrics: [.steps, .cardio]
                )
            ],
            availableMetrics: [.steps, .cardio],
            failedMetrics: [.activeEnergy]
        )

        let result = try await service.activityBatch(from: now.addingTimeInterval(-86_400), through: now)

        XCTAssertTrue(result.isPartial)
        XCTAssertEqual(result.availableMetrics, [.steps, .cardio])
        XCTAssertEqual(result.failedMetrics, [.activeEnergy])
    }

    func testConnectionSyncPersistsOnlyReturnedMetrics() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let container = try ModelContainer(
            for: AppleHealthConnection.self, DailyActivitySummary.self, WeightLog.self,
            HealthBodyMeasurement.self, HealthWorkoutRecord.self,
            HealthRecoverySummary.self, HealthNutritionSummary.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let connection = AppleHealthConnection()
        context.insert(connection)
        let service = MockHealthDataService(
            values: [
                HealthActivityValue(
                    date: now,
                    steps: 10_250,
                    activeEnergyCalories: 0,
                    cardioMinutes: 35,
                    availableMetrics: [.steps, .cardio]
                )
            ],
            availableMetrics: [.steps, .cardio],
            failedMetrics: [.activeEnergy]
        )

        let result = try await AppleHealthSyncCoordinator.connect(
            connection: connection,
            existingSummaries: [],
            modelContext: context,
            service: service,
            now: now
        )
        let summaries = try context.fetch(FetchDescriptor<DailyActivitySummary>())

        XCTAssertTrue(connection.isEnabled)
        XCTAssertEqual(result.failedMetrics, [.activeEnergy])
        XCTAssertEqual(summaries.first?.steps, 10_250)
        XCTAssertEqual(summaries.first?.cardioMinutes, 35)
        XCTAssertEqual(summaries.first?.hasStepData, true)
        XCTAssertEqual(summaries.first?.hasCardioData, true)
        XCTAssertEqual(summaries.first?.hasActiveEnergyData, false)
    }

    func testSuccessfulAuthorizationPersistsConnectionWhenInitialSyncFails() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let container = try ModelContainer(
            for: AppleHealthConnection.self, DailyActivitySummary.self, WeightLog.self,
            HealthBodyMeasurement.self, HealthWorkoutRecord.self,
            HealthRecoverySummary.self, HealthNutritionSummary.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let connection = AppleHealthConnection()
        context.insert(connection)

        do {
            _ = try await AppleHealthSyncCoordinator.connect(
                connection: connection,
                existingSummaries: [],
                modelContext: context,
                service: AuthorizedButUnavailableHealthService(),
                now: now
            )
            XCTFail("Expected the initial Health sync to fail")
        } catch HealthDataServiceError.queryFailed {
            // Authorization is independent from whether Health returns readable records.
        }

        XCTAssertTrue(connection.isEnabled)
        XCTAssertEqual(connection.connectedAt, now)

        let persisted = try context.fetch(FetchDescriptor<AppleHealthConnection>())
        XCTAssertEqual(persisted.count, 1)
        XCTAssertTrue(persisted[0].isEnabled)
    }

    func testHealthImportPersistsOnlyStepsAndWorkoutRecognition() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let container = try ModelContainer(
            for: AppleHealthConnection.self, DailyActivitySummary.self, WeightLog.self,
            HealthBodyMeasurement.self, HealthWorkoutRecord.self,
            HealthRecoverySummary.self, HealthNutritionSummary.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let connection = AppleHealthConnection()
        context.insert(connection)
        let service = MockHealthDataService(
            values: [HealthActivityValue(date: now, steps: 8_000, activeEnergyCalories: 420, cardioMinutes: 45)],
            availableMetrics: Set(HealthMetric.allCases),
            workouts: [HealthWorkoutValue(externalID: "workout-1", activityTypeRaw: 50, title: "Traditional strength training", startDate: now, endDate: now.addingTimeInterval(3_600), durationMinutes: 60, activeEnergyCalories: 350, distanceMiles: nil, averageHeartRate: 122, minimumHeartRate: 88, maximumHeartRate: 158, sourceName: "Apple Watch")],
            recovery: [HealthRecoveryValue(date: now, sleepHours: 7.5, restingHeartRate: 54, heartRateVariabilityMilliseconds: 62, respiratoryRate: nil, vo2Max: 48, walkingHeartRate: 82, oneMinuteHeartRateRecovery: 31)]
        )

        _ = try await AppleHealthSyncCoordinator.connect(connection: connection, existingSummaries: [], modelContext: context, service: service, now: now)
        let firstSummaries = try context.fetch(FetchDescriptor<DailyActivitySummary>())
        _ = try await AppleHealthSyncCoordinator.sync(connection: connection, existingSummaries: firstSummaries, modelContext: context, service: service, now: now.addingTimeInterval(3_601))

        XCTAssertTrue(try context.fetch(FetchDescriptor<WeightLog>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<HealthBodyMeasurement>()).isEmpty)
        XCTAssertEqual(try context.fetch(FetchDescriptor<HealthWorkoutRecord>()).count, 1)
        XCTAssertTrue(try context.fetch(FetchDescriptor<HealthRecoverySummary>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<HealthNutritionSummary>()).isEmpty)
        XCTAssertFalse(firstSummaries[0].hasActiveEnergyData)
        XCTAssertNil(try context.fetch(FetchDescriptor<HealthWorkoutRecord>()).first?.activeEnergyCalories)

        try AppleHealthSyncCoordinator.disconnect(connection: connection, summaries: firstSummaries, modelContext: context)
        XCTAssertFalse(connection.isEnabled)
        XCTAssertTrue(try context.fetch(FetchDescriptor<WeightLog>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<HealthWorkoutRecord>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<HealthRecoverySummary>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<HealthNutritionSummary>()).isEmpty)
    }

    func testSyncPurgesHealthCategoriesReconNoLongerReads() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let container = try ModelContainer(
            for: AppleHealthConnection.self, DailyActivitySummary.self, WeightLog.self,
            HealthBodyMeasurement.self, HealthWorkoutRecord.self,
            HealthRecoverySummary.self, HealthNutritionSummary.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let connection = AppleHealthConnection(isEnabled: true)
        let activity = DailyActivitySummary(
            date: now,
            steps: 5_000,
            activeEnergyCalories: 250,
            cardioMinutes: 0,
            source: .appleHealth,
            flightsClimbed: 12,
            basalEnergyCalories: 1_800,
            standHours: 10,
            hasFlightsData: true,
            hasBasalEnergyData: true,
            hasStandData: true
        )
        let workout = HealthWorkoutRecord(
            externalID: "workout-1",
            activityTypeRaw: 50,
            title: "Strength training",
            startDate: now,
            endDate: now.addingTimeInterval(3_600),
            durationMinutes: 60,
            activeEnergyCalories: 300,
            distanceMiles: nil,
            averageHeartRate: 125,
            minimumHeartRate: 90,
            maximumHeartRate: 160,
            sourceName: "Apple Watch"
        )
        let recovery = HealthRecoverySummary(date: now, respiratoryRate: 14)
        context.insert(connection)
        context.insert(activity)
        context.insert(workout)
        context.insert(recovery)
        let service = MockHealthDataService(
            values: [HealthActivityValue(date: now, steps: 5_100, activeEnergyCalories: 260, cardioMinutes: 0)],
            availableMetrics: [.steps, .activeEnergy]
        )

        _ = try await AppleHealthSyncCoordinator.sync(
            connection: connection,
            existingSummaries: [activity],
            modelContext: context,
            service: service,
            now: now
        )

        XCTAssertEqual(activity.flightsClimbed, 0)
        XCTAssertFalse(activity.hasFlightsData)
        XCTAssertEqual(activity.basalEnergyCalories, 0)
        XCTAssertFalse(activity.hasBasalEnergyData)
        XCTAssertEqual(activity.standHours, 0)
        XCTAssertFalse(activity.hasStandData)
        XCTAssertEqual(activity.activeEnergyCalories, 0)
        XCTAssertFalse(activity.hasActiveEnergyData)
        XCTAssertNil(workout.averageHeartRate)
        XCTAssertNil(workout.minimumHeartRate)
        XCTAssertNil(workout.maximumHeartRate)
        XCTAssertNil(workout.activeEnergyCalories)
        XCTAssertTrue(try context.fetch(FetchDescriptor<HealthRecoverySummary>()).isEmpty)
    }

    func testAutoRefreshUsesOneHourThrottle() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let connection = AppleHealthConnection(isEnabled: true, lastSyncAttemptAt: now.addingTimeInterval(-3_601))
        XCTAssertTrue(AppleHealthSyncCoordinator.shouldAutoRefresh(connection, now: now))

        connection.lastSyncAttemptAt = now.addingTimeInterval(-300)
        XCTAssertFalse(AppleHealthSyncCoordinator.shouldAutoRefresh(connection, now: now))
    }
}
