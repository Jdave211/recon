import XCTest
@testable import Recon

final class WorkoutPlannerTests: XCTestCase {
    func testWorkoutSequenceAlternatesSetsAndRestWithoutATrailingRest() {
        let item = WorkoutItem(id: "press", title: "Press", detail: "", category: "Strength", estimatedMinutes: 5,
            prescribedSets: 2, minimumReps: 8, maximumReps: 8, restSeconds: 90)
        var second = item
        second.id = "row"
        second.prescribedSets = 1
        let sequence = WorkoutSessionSequence.steps(for: [item, second])
        XCTAssertEqual(sequence.map(\.kind), [.set(0), .rest(90), .set(1), .rest(90), .set(0)])
        XCTAssertEqual(sequence.map(\.itemID), ["press", "press", "press", "press", "row"])
        XCTAssertEqual(Set(sequence.map(\.id)).count, sequence.count)
        XCTAssertTrue(WorkoutSessionSequence.steps(for: []).isEmpty)
    }

    func testRestCheckpointUsesWallClockAndCanPauseAndResume() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        var rest = WorkoutRestCheckpoint(afterStepID: "press-set-0", endsAt: start.addingTimeInterval(90))
        XCTAssertEqual(rest.remaining(at: start.addingTimeInterval(35)), 55)
        rest.togglePause(at: start.addingTimeInterval(35))
        XCTAssertEqual(rest.remaining(at: start.addingTimeInterval(200)), 55)
        let reloaded = try JSONDecoder().decode(WorkoutRestCheckpoint.self, from: JSONEncoder().encode(rest))
        XCTAssertEqual(reloaded, rest)
        rest.togglePause(at: start.addingTimeInterval(200))
        XCTAssertEqual(rest.remaining(at: start.addingTimeInterval(220)), 35)
        XCTAssertEqual(rest.remaining(at: start.addingTimeInterval(300)), 0)
    }

    func testDifficultyChangesDemandWithoutDeclaringExperience() {
        XCTAssertEqual(GoalPaceDifficulty.easy.trainingDemand.recommendedStrengthDays, 2)
        XCTAssertEqual(GoalPaceDifficulty.medium.trainingDemand.recommendedStrengthDays, 3)
        XCTAssertEqual(GoalPaceDifficulty.hard.trainingDemand.recommendedStrengthDays, 3)
        XCTAssertEqual(GoalPaceDifficulty.elite.trainingDemand.sessionMinutes, 60)
        XCTAssertGreaterThan(
            GoalPaceDifficulty.elite.trainingDemand.weeklySetsPerMuscle,
            GoalPaceDifficulty.easy.trainingDemand.weeklySetsPerMuscle
        )
    }

    func testDietDifficultyDoesNotIncreaseTrainingCapacity() {
        var profile = ProfileSnapshot.preview
        profile.experience = .intermediate
        profile.preferredTrainingWeekdays = []

        profile.paceDifficulty = .easy
        let easy = WorkoutPlanner.recommendedTrainingPlan(for: profile)

        profile.paceDifficulty = .elite
        let intense = WorkoutPlanner.recommendedTrainingPlan(for: profile)

        XCTAssertEqual(easy.gymWeekdays, intense.gymWeekdays)
        XCTAssertEqual(easy.sessionMinutes, intense.sessionMinutes)
        XCTAssertLessThanOrEqual(intense.targetWeeklySetsPerMuscle, easy.targetWeeklySetsPerMuscle)
    }

    func testTrainingDemandAdaptsToFocusAndPreferredMovement() {
        var focusedBulk = ProfileSnapshot.preview
        focusedBulk.goal = .bulk
        focusedBulk.paceDifficulty = .medium
        focusedBulk.preferredConditioning = []
        focusedBulk.preferredSports = []
        focusedBulk.anatomyPriorities = [
            .chest: .prioritize,
            .shoulders: .prioritize,
            .arms: .prioritize
        ]

        let focusedDemand = WorkoutPlanner.resolvedTrainingDemand(for: focusedBulk)
        XCTAssertEqual(focusedDemand.recommendedStrengthDays, 3)
        XCTAssertEqual(focusedDemand.weeklySetsPerMuscle, 9)

        var mixedTraining = focusedBulk
        mixedTraining.goal = .cut
        mixedTraining.paceDifficulty = .hard
        mixedTraining.preferredConditioning = [.running, .sport]
        mixedTraining.preferredSports = [.basketball, .soccer]

        let mixedDemand = WorkoutPlanner.resolvedTrainingDemand(for: mixedTraining)
        XCTAssertEqual(mixedDemand.recommendedStrengthDays, 2)
        XCTAssertEqual(mixedDemand.maximumStrengthDays, 3)
        XCTAssertLessThanOrEqual(mixedDemand.weeklySetsPerMuscle, 10)
    }

    func testCutWithGymAddsCardioGuidance() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.equipment = [.fullGym, .cardio]
        profile.preferredTrainingWeekdays = [2, 4, 6]
        let plan = WorkoutPlanner.trainingPlan(for: profile)
        guard let conditioningDay = plan.conditioningWeekdays.first else {
            return XCTFail("Expected conditioning in a cut plan")
        }

        let gymPrescription = WorkoutPlanner.prescription(for: date(weekday: 2), profile: profile)
        let conditioningPrescription = WorkoutPlanner.prescription(for: date(weekday: conditioningDay), profile: profile)

        XCTAssertTrue(gymPrescription.items.contains { $0.category == "Strength" })
        XCTAssertTrue(conditioningPrescription.items.contains { $0.category == "Cardio" })
    }

    func testConditioningIsSpreadAcrossWeekInsteadOfFillingWeekdaysFirst() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.targetWeightPounds = profile.currentWeightPounds + 10
        profile.experience = .beginner
        profile.preferredTrainingWeekdays = [2, 4, 6]
        profile.preferredConditioning = [.walking]
        profile.wantsCardio = true

        let plan = WorkoutPlanner.trainingPlan(for: profile)

        XCTAssertEqual(plan.gymWeekdays, [2, 4, 6])
        XCTAssertEqual(plan.conditioningWeekdays, [3, 7])
        XCTAssertFalse(plan.conditioningWeekdays.contains(5))
    }

    func testRestDayPrescribesRecoveryAndActivity() {
        var profile = ProfileSnapshot.preview
        let weekday = DateHelpers.weekday(for: Date())
        profile.preferredTrainingWeekdays = Set([1, 2, 3, 4, 5, 6, 7].filter { $0 != weekday })

        let prescription = WorkoutPlanner.prescription(profile: profile)

        XCTAssertFalse(prescription.title.isEmpty)
        XCTAssertTrue(prescription.items.contains { $0.id == "steps" })
    }

    func testBodyweightProfileAvoidsGymSpecificMainLifts() {
        var profile = ProfileSnapshot.preview
        profile.equipment = [.bodyweight]
        profile.preferredTrainingWeekdays = [DateHelpers.weekday(for: Date())]

        let prescription = WorkoutPlanner.prescription(profile: profile)

        XCTAssertTrue(prescription.title.contains("Bodyweight"))
        XCTAssertFalse(prescription.items.contains { $0.title == "Bench press" })
    }

    func testAggressiveCutIncreasesActivityPrescription() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 220
        profile.targetWeightPounds = 190
        profile.desiredTimelineWeeks = 8
        profile.paceDifficulty = nil
        profile.preferredTrainingWeekdays = []

        let weekday = DateHelpers.weekday(for: Date())
        profile.preferredTrainingWeekdays = Set([1, 2, 3, 4, 5, 6, 7].filter { $0 != weekday })

        let prescription = WorkoutPlanner.prescription(profile: profile)

        XCTAssertTrue(prescription.focus.contains("Week"))
        XCTAssertLessThanOrEqual(prescription.dailyStepTarget, 8_000)
        XCTAssertTrue(prescription.items.contains { $0.id == "steps" })
    }

    func testThreeGymDaysUseFullBodyRotation() {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.preferredTrainingWeekdays = [2, 4, 6]

        let monday = date(weekday: 2)
        let wednesday = date(weekday: 4)
        let friday = date(weekday: 6)

        XCTAssertEqual(WorkoutPlanner.prescription(for: monday, profile: profile).title, "Full Body A")
        XCTAssertEqual(WorkoutPlanner.prescription(for: wednesday, profile: profile).title, "Full Body B")
        XCTAssertEqual(WorkoutPlanner.prescription(for: friday, profile: profile).title, "Full Body C")
        XCTAssertEqual(WorkoutPlanner.trainingPlan(for: profile).splitName, "Full body A/B/C")
    }

    func testShortGymSessionTrimsExerciseCountAndReportsDuration() {
        var profile = ProfileSnapshot.preview
        profile.gymSessionMinutes = 30
        profile.preferredTrainingWeekdays = [DateHelpers.weekday(for: .now)]

        let prescription = WorkoutPlanner.prescription(profile: profile)
        let strengthItems = prescription.items.filter(\.supportsSetLogging)

        XCTAssertEqual(prescription.plannedSessionMinutes, 30)
        XCTAssertEqual(strengthItems.count, 3)
    }

    func testRecommendedPlanIsGeneratedBeforeAvailabilityConstraints() {
        var profile = ProfileSnapshot.preview
        profile.experience = .beginner
        profile.preferredTrainingWeekdays = [2, 5]
        profile.gymSessionMinutes = 30

        let recommendation = WorkoutPlanner.recommendedTrainingPlan(for: profile)

        XCTAssertEqual(recommendation.gymWeekdays.count, 2)
        XCTAssertEqual(recommendation.sessionMinutes, 45)
    }

    func testTwoDayConstraintRegeneratesSplitAndSchedule() {
        var profile = ProfileSnapshot.preview
        profile.experience = .intermediate
        profile.preferredTrainingWeekdays = [2, 5]
        profile.gymSessionMinutes = 45

        let adjusted = WorkoutPlanner.trainingPlan(for: profile)

        XCTAssertEqual(adjusted.gymWeekdays, [2, 5])
        XCTAssertEqual(adjusted.splitName, "Full body A/B")
        XCTAssertEqual(adjusted.sessionMinutes, 45)
    }

    func testExplicitThreeDayScheduleIsNotReducedByEasyDifficulty() {
        var profile = ProfileSnapshot.preview
        profile.paceDifficulty = .easy
        profile.preferredTrainingWeekdays = [3, 4, 6]

        let plan = WorkoutPlanner.trainingPlan(for: profile)

        XCTAssertEqual(plan.gymWeekdays, [3, 4, 6])
        XCTAssertEqual(plan.gymWeekdays.count, 3)
        XCTAssertEqual(plan.splitName, "Full body A/B/C")
    }

    func testExplicitProfileScheduleRepairsOlderProgramWithTooFewDays() {
        var profile = ProfileSnapshot.preview
        profile.preferredTrainingWeekdays = [3, 4, 6]
        let program = GeneratedWorkoutProgram(
            id: UUID(),
            profileID: UUID(),
            createdAt: .now,
            effectiveDate: .now,
            policyVersion: PlanningPolicy.current.version,
            catalogVersion: PlanBlueprintBuilder.catalogVersion,
            model: "test",
            providerRequestID: nil,
            requestHash: "test",
            splitID: "full-body-ab",
            splitName: "Full body A/B",
            trainingWeekdays: [4, 6],
            sessions: [],
            rationale: "Regression fixture",
            sourceIDs: ["test"]
        )

        XCTAssertEqual(
            WorkoutPlanner.resolvedTrainingWeekdays(profile: profile, program: program),
            [3, 4, 6]
        )
    }

    func testTrainingDaysDoNotBeginBeforeSelectedPlanStart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = calendar.date(from: DateComponents(year: 2026, month: 9, day: 7))!
        let priorWednesday = calendar.date(from: DateComponents(year: 2026, month: 9, day: 2))!
        let firstTuesday = calendar.date(from: DateComponents(year: 2026, month: 9, day: 8))!

        XCTAssertFalse(
            WorkoutPlanner.isScheduledTrainingDay(
                priorWednesday,
                weekdays: [3, 4, 6],
                startingOn: start,
                calendar: calendar
            )
        )
        XCTAssertTrue(
            WorkoutPlanner.isScheduledTrainingDay(
                firstTuesday,
                weekdays: [3, 4, 6],
                startingOn: start,
                calendar: calendar
            )
        )
    }

    func testCutUsesHigherStepTargetThanComparableBulk() {
        var cut = ProfileSnapshot.preview
        cut.goal = .cut
        cut.activityLevel = .light
        var bulk = cut
        bulk.goal = .bulk
        bulk.targetWeightPounds = bulk.currentWeightPounds + 10

        let cutPlan = WorkoutPlanner.trainingPlan(for: cut)
        let bulkPlan = WorkoutPlanner.trainingPlan(for: bulk)

        XCTAssertGreaterThan(cutPlan.dailyStepTarget, bulkPlan.dailyStepTarget)
        XCTAssertLessThanOrEqual(bulkPlan.dailyStepTarget, 9_000)
    }

    func testObservedStepBaselineDoesNotJumpByMoreThanTwoThousand() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.desiredTimelineWeeks = 4
        let context = TrainingAdaptationContext(
            recentAverageSteps: 4_500,
            strengthAdherence: nil,
            weeklyConditioningMinutes: nil,
            recoveryIsLimited: false
        )

        let plan = WorkoutPlanner.trainingPlan(for: profile, context: context)

        XCTAssertLessThanOrEqual(plan.dailyStepTarget, 6_500)
    }

    func testActivitySummariesCreateRecentStepAndConditioningContext() {
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        let summaries = [
            DailyActivitySummary(
                date: calendar.date(byAdding: .day, value: -2, to: today)!,
                steps: 6_000,
                activeEnergyCalories: 300,
                cardioMinutes: 20,
                source: .appleHealth
            ),
            DailyActivitySummary(
                date: calendar.date(byAdding: .day, value: -1, to: today)!,
                steps: 8_000,
                activeEnergyCalories: 350,
                cardioMinutes: 30,
                source: .appleHealth
            )
        ]

        let context = WorkoutPlanner.adaptationContext(from: summaries, on: today, calendar: calendar)

        XCTAssertEqual(context.recentAverageSteps, 7_000)
        XCTAssertEqual(context.weeklyConditioningMinutes, 50)
        XCTAssertNil(context.strengthAdherence)
    }

    func testSwimmingPreferenceCreatesSwimOnNonGymDay() {
        var profile = ProfileSnapshot.preview
        profile.preferredTrainingWeekdays = [2, 4, 6]
        profile.preferredConditioning = [.swimming]
        profile.wantsCardio = true
        let plan = WorkoutPlanner.trainingPlan(for: profile)
        guard let conditioningDay = plan.conditioningWeekdays.first else {
            return XCTFail("Expected a conditioning day")
        }

        let prescription = WorkoutPlanner.prescription(for: date(weekday: conditioningDay), profile: profile)

        XCTAssertFalse(plan.gymWeekdays.contains(conditioningDay))
        XCTAssertTrue(prescription.items.contains { $0.id == "conditioning-swimming" && $0.title == "Swim" })
    }

    func testSeveralSelectedActivitiesRotateAcrossConditioningDays() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.preferredTrainingWeekdays = [2, 4, 6]
        profile.preferredConditioning = [.walking, .cycling, .swimming]
        profile.wantsCardio = true

        let plan = WorkoutPlanner.trainingPlan(for: profile)
        let scheduled = Set(plan.conditioningSchedule.values)

        XCTAssertTrue(scheduled.contains(.walking))
        XCTAssertTrue(scheduled.contains(.cycling))
        XCTAssertTrue(scheduled.contains(.swimming))
    }

    func testOpenSuggestionsAddsLowImpactOptionToRunningOnlyPlan() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.preferredConditioning = [.running]
        profile.openToConditioningSuggestions = true
        let openPlan = WorkoutPlanner.trainingPlan(for: profile)

        profile.openToConditioningSuggestions = false
        let strictPlan = WorkoutPlanner.trainingPlan(for: profile)

        XCTAssertTrue(openPlan.conditioningSchedule.values.contains(.walking))
        XCTAssertEqual(Set(strictPlan.conditioningSchedule.values), [.running])
    }

    func testLowAdherenceReducesGymFrequencyWithoutDroppingBelowTwoDays() {
        var profile = ProfileSnapshot.preview
        profile.experience = .advanced
        profile.preferredTrainingWeekdays = [2, 3, 4, 5, 6, 7]
        let normal = WorkoutPlanner.trainingPlan(for: profile)
        let reduced = WorkoutPlanner.trainingPlan(
            for: profile,
            context: TrainingAdaptationContext(
                recentAverageSteps: nil,
                strengthAdherence: 0.4,
                weeklyConditioningMinutes: nil,
                recoveryIsLimited: false
            )
        )

        XCTAssertEqual(normal.gymWeekdays.count, 3)
        XCTAssertEqual(reduced.gymWeekdays.count, 2)
    }

    func testCardioOptOutKeepsStepsButRemovesStructuredConditioning() {
        var profile = ProfileSnapshot.preview
        profile.wantsCardio = false
        let plan = WorkoutPlanner.trainingPlan(for: profile)
        let restDay = Set(1...7).subtracting(plan.gymWeekdays).first ?? 1
        let prescription = WorkoutPlanner.prescription(for: date(weekday: restDay), profile: profile)

        XCTAssertEqual(plan.weeklyConditioningMinutes, 0)
        XCTAssertTrue(prescription.items.contains { $0.id == "steps" })
        XCTAssertFalse(prescription.items.contains { $0.category == "Cardio" })
    }

    func testStrengthPrescriptionUsesStableCatalogExerciseVariants() throws {
        var profile = ProfileSnapshot.preview
        profile.equipment = [.fullGym]
        profile.preferredTrainingWeekdays = [DateHelpers.weekday(for: .now)]

        let prescription = WorkoutPlanner.prescription(profile: profile)
        let catalogIDs = Set(ExerciseCatalogService.loadCatalog().map(\.id))
        let strengthItems = prescription.items.filter(\.supportsSetLogging)

        XCTAssertFalse(strengthItems.isEmpty)
        XCTAssertTrue(strengthItems.allSatisfy { catalogIDs.contains($0.id) })
        XCTAssertTrue(strengthItems.allSatisfy { ExerciseCatalogService.displayExercise(for: $0, profile: profile)?.id == $0.id })
    }

    func testSavedSubstitutionReplacesOnlyTheSelectedVariant() throws {
        var profile = ProfileSnapshot.preview
        profile.equipment = [.fullGym]
        profile.preferredTrainingWeekdays = [DateHelpers.weekday(for: .now)]
        let original = WorkoutPlanner.prescription(profile: profile)
        let item = try XCTUnwrap(original.items.first(where: \.supportsSetLogging))
        let replacement = try XCTUnwrap(WorkoutSubstitutionEngine.alternatives(for: item, in: original.items,
            profile: profile, equipment: .gym).first?.exercise)

        let updated = WorkoutPlanner.prescription(
            profile: profile,
            substitutions: [item.id: replacement.id]
        )

        XCTAssertTrue(updated.items.contains { $0.id == replacement.id })
        XCTAssertFalse(updated.items.contains { $0.id == item.id })
    }

    @MainActor
    func testFixedDatePlanKeepsGymLoadsAndExternalRunOnExactDays() throws {
        let json = #"""
        {
          "schemaVersion": 1,
          "title": "Run and lift",
          "startDate": "2026-10-25",
          "endDate": "2026-10-31",
          "timeZone": "America/Regina",
          "sessionMinutes": 50,
          "workouts": [{
            "date": "2026-10-25", "title": "Chest day",
            "exercises": [{
              "catalogExerciseID": "Dumbbell_Bench_Press", "title": "Flat press",
              "sets": 2, "reps": 10, "loadPounds": 20,
              "loadBasis": "perHand", "loadDescription": "20 lb per hand"
            }]
          }],
          "runs": [{
            "date": "2026-10-26", "title": "4 km easy run",
            "distanceKm": 4, "readOnly": true
          }]
        }
        """#
        let program = try FixedDatePlanImporter.program(from: Data(json.utf8), profileID: UUID())
        XCTAssertTrue(program.hasFixedDates)
        XCTAssertEqual(program.sessions(forWeek: 1).first?.exercises.first?.startingLoadsPounds?["Dumbbell_Bench_Press"], 20)

        let zone = try XCTUnwrap(TimeZone(identifier: "America/Regina"))
        let gymDay = try XCTUnwrap(PlanCalendarDay.date("2026-10-25", in: zone))
        let runDay = try XCTUnwrap(PlanCalendarDay.date("2026-10-26", in: zone))
        let restDay = try XCTUnwrap(PlanCalendarDay.date("2026-10-27", in: zone))
        let profile = ProfileSnapshot.preview
        let gym = WorkoutPlanner.prescription(for: gymDay, profile: profile, program: program)
        let run = WorkoutPlanner.prescription(for: runDay, profile: profile, program: program)
        let rest = WorkoutPlanner.prescription(for: restDay, profile: profile, program: program)

        XCTAssertEqual(gym.title, "Chest day")
        XCTAssertEqual(gym.items.filter(\.supportsSetLogging).count, 1)
        XCTAssertEqual(gym.plannedSessionMinutes, 50)
        XCTAssertEqual(run.title, "4 km easy run")
        XCTAssertTrue(run.items.contains { $0.category == "Cardio" })
        XCTAssertFalse(rest.items.contains { $0.supportsSetLogging })
        XCTAssertFalse(rest.items.contains { $0.category == "Cardio" })

        let reloadedBlocks = try JSONDecoder().decode(
            [GeneratedProgramBlock].self,
            from: JSONEncoder().encode(program.blocks)
        )
        XCTAssertEqual(reloadedBlocks, program.blocks)

        let sameDayJSON = json.replacingOccurrences(of: "\"date\": \"2026-10-26\"", with: "\"date\": \"2026-10-25\"")
        let combinedProgram = try FixedDatePlanImporter.program(from: Data(sameDayJSON.utf8), profileID: UUID())
        let combined = WorkoutPlanner.prescription(for: gymDay, profile: profile, program: combinedProgram)
        XCTAssertEqual(combined.items.filter(\.supportsSetLogging).count, 1)
        XCTAssertEqual(combined.items.filter { $0.category == "Cardio" }.count, 1)
        XCTAssertEqual(combined.plannedSessionMinutes, 95)
    }

    private func date(weekday: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        let current = calendar.component(.weekday, from: start)
        let offset = (weekday - current + 7) % 7
        return calendar.date(byAdding: .day, value: offset, to: start) ?? start
    }
}
