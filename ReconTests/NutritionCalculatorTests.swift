import XCTest
@testable import Recon

final class NutritionCalculatorTests: XCTestCase {
    func testMuscleGainUsesTrainingReviewInsteadOfAnInventedScaleDeadline() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.trainingGoalIntent = .buildMuscle
        profile.targetWeightPounds = nil
        profile.paceDifficulty = nil
        profile.desiredTimelineWeeks = 12
        let plan = NutritionCalculator.plan(for: profile)
        XCTAssertEqual(plan.timeline.effectiveWeeks, 12)
        XCTAssertFalse(plan.timeline.hasWeightChangeProjection)
        XCTAssertGreaterThan(plan.calorieDelta, 0)
        XCTAssertLessThanOrEqual(plan.calorieDelta, 200)
        XCTAssertTrue(plan.summary.contains("Review training after 12 weeks"))
    }

    func testReevaluatingRoundedCutCaloriesDoesNotAddAnotherWeek() {
        var profile = ProfileSnapshot.preview
        profile.age = 39
        profile.heightInches = 71
        profile.currentWeightPounds = 210
        profile.targetWeightPounds = 190
        profile.trainingGoalIntent = .cut
        profile.goal = .cut
        profile.paceDifficulty = nil
        profile.activityLevel = .moderate
        let resolved = NutritionCalculator.programWeeks(for: profile, requested: 16)
        XCTAssertEqual(resolved, 17)
        profile.desiredTimelineWeeks = resolved
        XCTAssertEqual(NutritionCalculator.programWeeks(for: profile, requested: resolved), resolved)
        XCTAssertEqual(NutritionCalculator.goalTimeline(for: profile).effectiveWeeks, resolved)
        XCTAssertEqual(NutritionCalculator.plan(for: profile).weeklyAverageMacros.calories, 2340)
    }

    func testWeightGoalAndWorkoutTimelineAlignWithoutRoundingDrift() {
        var profile = ProfileSnapshot.preview
        profile.age = 30
        profile.trainingGoalIntent = .cut
        profile.paceDifficulty = nil
        profile.desiredTimelineWeeks = 12
        let weeks = NutritionCalculator.programWeeks(for: profile, requested: 12)
        XCTAssertEqual(weeks, 13)
        profile.desiredTimelineWeeks = weeks
        XCTAssertEqual(NutritionCalculator.programWeeks(for: profile, requested: weeks), weeks)
        XCTAssertEqual(NutritionCalculator.goalTimeline(for: profile).effectiveWeeks, weeks)
        XCTAssertEqual(PlanBlueprintBuilder.make(for: profile).durationWeeks, weeks)
    }

    func testNutritionMatchesDeliveredCaloriesAcrossGoalAndBodySizeMatrix() {
        for goal in GoalType.allCases {
            for sex in [BiologicalSex.female, .male] {
                for weight in [110.0, 180.0, 300.0] {
                    for days in 2...5 {
                        var profile = ProfileSnapshot.preview
                        profile.goal = goal
                        profile.sex = sex
                        profile.currentWeightPounds = weight
                        profile.startingWeightPounds = weight
                        profile.targetWeightPounds = weight + (goal == .cut ? -10 : 10)
                        profile.activityLevel = .sedentary
                        profile.preferredTrainingWeekdays = Set([2, 3, 4, 5, 6].prefix(days))
                        let plan = NutritionCalculator.plan(for: profile)
                        XCTAssertEqual(plan.trainingDayMacros.calories * days + plan.restDayMacros.calories * (7 - days),
                                       plan.weeklyAverageMacros.calories * 7)
                        for macros in [plan.trainingDayMacros, plan.restDayMacros, plan.weeklyAverageMacros] {
                            let energy = macros.proteinGrams * 4 + macros.carbsGrams * 4 + macros.fatGrams * 9
                            XCTAssertLessThanOrEqual(abs(energy - macros.calories), 3)
                            XCTAssertGreaterThan(macros.carbsGrams, 0)
                            XCTAssertGreaterThanOrEqual(macros.calories, PlanningPolicy.current.calorieFloor(for: sex))
                        }
                        if plan.calorieDelta < 0 || goal == .bulk {
                            XCTAssertEqual(plan.weeklyWeightChangePounds, Double(plan.calorieDelta) / 500, accuracy: 0.002)
                        }
                    }
                }
            }
        }
    }

    func testStrengthGoalMaintainsWeightAndDoesNotForceASurplus() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.trainingGoalIntent = .liftHeavier
        let plan = NutritionCalculator.plan(for: profile)
        XCTAssertEqual(plan.calorieDelta, 0)
        XCTAssertEqual(plan.weeklyWeightChangePounds, 0)
        XCTAssertEqual(plan.timeline.totalWeightChangePounds, 0)
    }

    func testMuscleGoalDoesNotTreatShorterTrainingBlockAsFasterWeightGain() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.trainingGoalIntent = .buildMuscle
        profile.desiredTimelineWeeks = 6
        let short = NutritionCalculator.plan(for: profile)
        profile.desiredTimelineWeeks = 24
        let long = NutritionCalculator.plan(for: profile)
        XCTAssertEqual(short.weeklyAverageMacros, long.weeklyAverageMacros)
        XCTAssertLessThanOrEqual(short.calorieDelta, 200)
    }

    func testReachedWeightGoalDoesNotContinueDietingOrForceBulkCalories() {
        for goal in GoalType.allCases {
            var profile = ProfileSnapshot.preview
            profile.goal = goal
            profile.startingWeightPounds = goal == .cut ? 200 : 160
            profile.currentWeightPounds = 180
            profile.targetWeightPounds = 180
            let plan = NutritionCalculator.plan(for: profile)
            XCTAssertEqual(plan.calorieDelta, 0)
            XCTAssertEqual(plan.weeklyWeightChangePounds, 0)
        }
    }

    func testCardioPreferenceDoesNotChangeNutritionPace() {
        var profile = ProfileSnapshot.preview
        profile.paceDifficulty = nil
        profile.wantsCardio = false
        let first = NutritionCalculator.plan(for: profile)
        profile.wantsCardio = true
        XCTAssertEqual(first.weeklyAverageMacros, NutritionCalculator.plan(for: profile).weeklyAverageMacros)
    }

    func testNutritionRailKeepsTodayFirstAndMovesItBackAsDaysPass() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_788_307_200))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        let loggedToday = NutritionAdherenceDay(date: today, calories: 900, target: 1_000)

        let currentDisplay = NutritionRailDisplay(
            days: [loggedToday],
            dayCount: 8,
            referenceDate: today
        )
        XCTAssertEqual(currentDisplay.todayIndex, 0)
        XCTAssertEqual(currentDisplay.levels[0], loggedToday.level)

        let nextDayDisplay = NutritionRailDisplay(
            days: [loggedToday],
            dayCount: 8,
            referenceDate: tomorrow
        )
        XCTAssertEqual(nextDayDisplay.todayIndex, 0)
        XCTAssertEqual(nextDayDisplay.levels[0], 0)
        XCTAssertEqual(nextDayDisplay.levels[1], loggedToday.level)
    }

    func testNutritionRailPreviewShowsActivityInsideTodayOutline() {
        let display = NutritionRailDisplay(days: [], dayCount: 8)

        XCTAssertEqual(display.todayIndex, 0)
        XCTAssertGreaterThan(display.levels[0], 0)
    }

    func testNutritionRailCanPreviewTodayAlongsideOlderRealHistory() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_788_307_200))
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        let olderLog = NutritionAdherenceDay(date: yesterday, calories: 900, target: 1_000)

        let display = NutritionRailDisplay(
            days: [olderLog],
            dayCount: 8,
            referenceDate: today,
            previewToday: true
        )

        XCTAssertEqual(display.todayIndex, 0)
        XCTAssertGreaterThan(display.levels[0], 0)
        XCTAssertEqual(display.levels[1], olderLog.level)
    }

    func testCutTargetCreatesDeficitAndFullMacros() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 200

        let target = NutritionCalculator.target(for: profile)

        XCTAssertLessThan(target.macros.calories, target.maintenanceCalories)
        XCTAssertGreaterThanOrEqual(target.macros.proteinGrams, 150)
        XCTAssertGreaterThan(target.macros.carbsGrams, 0)
        XCTAssertGreaterThanOrEqual(target.macros.fatGrams, 45)
    }

    func testBulkTargetCreatesModestSurplus() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk

        let plan = NutritionCalculator.plan(for: profile)

        XCTAssertGreaterThan(plan.weeklyAverageMacros.calories, plan.maintenanceCalories)
        XCTAssertLessThanOrEqual(plan.weeklyAverageMacros.calories - plan.maintenanceCalories, 500)
        XCTAssertGreaterThanOrEqual(plan.weeklyAverageMacros.calories - plan.maintenanceCalories, 150)
    }

    func testCutPlanIncludesExpectedRateAndGuidance() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 200
        profile.experience = .intermediate

        let plan = NutritionCalculator.plan(for: profile)

        XCTAssertEqual(plan.goal, .cut)
        XCTAssertLessThan(plan.calorieDelta, 0)
        XCTAssertLessThan(plan.weeklyWeightChangePounds, 0)
        XCTAssertEqual(plan.adjustmentWindowDays, 14)
        XCTAssertFalse(plan.nutritionGuidance.isEmpty)
        XCTAssertFalse(plan.trainingGuidance.isEmpty)
    }

    func testBulkPlanUsesConservativeSurplusAndProteinRange() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.currentWeightPounds = 180
        profile.experience = .advanced

        let plan = NutritionCalculator.plan(for: profile)

        XCTAssertEqual(plan.goal, .bulk)
        XCTAssertGreaterThan(plan.calorieDelta, 0)
        XCTAssertGreaterThan(plan.weeklyWeightChangePounds, 0)
        XCTAssertLessThanOrEqual(plan.calorieDelta, 500)
        XCTAssertTrue(plan.proteinRange.contains(plan.targetMacros.proteinGrams))
    }

    func testDailyTotalsOnlyUseSelectedDay() {
        let today = Date()
        let entries = [
            FoodEntry(date: today, name: "Shake", source: .manual, calories: 300, proteinGrams: 40, carbsGrams: 20, fatGrams: 6),
            FoodEntry(date: DateHelpers.daysAgo(1, from: today), name: "Old", source: .manual, calories: 900, proteinGrams: 10, carbsGrams: 10, fatGrams: 10)
        ]

        let totals = NutritionCalculator.totals(for: entries, on: today)

        XCTAssertEqual(totals.calories, 300)
        XCTAssertEqual(totals.proteinGrams, 40)
    }

    func testTargetTimelineUsesRecommendedWeeksWhenNoUserTimeline() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 200
        profile.startingWeightPounds = 200
        profile.targetWeightPounds = 190
        profile.desiredTimelineWeeks = nil
        profile.paceDifficulty = nil

        let timeline = NutritionCalculator.goalTimeline(for: profile)

        XCTAssertEqual(timeline.safetyStatus, .recommended)
        XCTAssertGreaterThan(timeline.recommendedWeeks, 1)
        XCTAssertEqual(timeline.effectiveWeeks, timeline.recommendedWeeks)
        XCTAssertLessThan(timeline.weeklyWeightChangePounds, 0)
    }

    func testUnsafeCutTimelineIsCappedToSafeEffectiveWeeks() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 200
        profile.targetWeightPounds = 180
        profile.desiredTimelineWeeks = 2
        profile.paceDifficulty = nil

        let timeline = NutritionCalculator.goalTimeline(for: profile)

        XCTAssertEqual(timeline.safetyStatus, .unsafe)
        XCTAssertGreaterThan(timeline.effectiveWeeks, 2)
        XCTAssertLessThanOrEqual(timeline.weeklyWeightChangePercent, 0.0125 + 0.001)
    }

    func testBulkIntensityTiersAreDistinctForFivePoundGoal() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.currentWeightPounds = 180
        profile.startingWeightPounds = 180
        profile.targetWeightPounds = 185
        profile.experience = .intermediate

        let easy = NutritionCalculator.timelineWeeks(for: .easy, profile: profile)
        let medium = NutritionCalculator.timelineWeeks(for: .medium, profile: profile)
        let hard = NutritionCalculator.timelineWeeks(for: .hard, profile: profile)
        let elite = NutritionCalculator.timelineWeeks(for: .elite, profile: profile)

        XCTAssertGreaterThan(easy, medium)
        XCTAssertGreaterThan(medium, hard)
        XCTAssertGreaterThan(hard, elite)
        XCTAssertEqual(easy, 14)
        XCTAssertEqual(medium, 10)
        XCTAssertEqual(hard, 8)
        XCTAssertEqual(elite, 7)
    }

    func testAdvancedBulkElitePaceDoesNotExceedPointThreeFivePercentPerWeek() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.currentWeightPounds = 180
        profile.targetWeightPounds = 190
        profile.experience = .advanced

        let weeks = NutritionCalculator.timelineWeeks(for: .elite, profile: profile)
        let weeklyRate = 10 / Double(weeks)

        XCTAssertLessThanOrEqual(weeklyRate / profile.currentWeightPounds, 0.0035 + 0.0001)
    }

    func testSemanticBulkDifficultyRecalculatesAfterExperienceChanges() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.currentWeightPounds = 180
        profile.targetWeightPounds = 190
        profile.desiredTimelineWeeks = nil
        profile.paceDifficulty = .elite
        profile.experience = .beginner

        let beginnerTimeline = NutritionCalculator.goalTimeline(for: profile)
        profile.experience = .advanced
        let advancedTimeline = NutritionCalculator.goalTimeline(for: profile)

        XCTAssertGreaterThan(advancedTimeline.effectiveWeeks, beginnerTimeline.effectiveWeeks)
        XCTAssertGreaterThanOrEqual(
            advancedTimeline.effectiveWeeks,
            NutritionCalculator.timelineWeeks(for: .elite, profile: profile)
        )
        XCTAssertEqual(advancedTimeline.weeklyWeightChangePounds,
                       Double(NutritionCalculator.plan(for: profile).calorieDelta) / 500, accuracy: 0.051)
    }

    func testLegacyFixedTimelineStillWorksWithoutSemanticDifficulty() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 200
        profile.targetWeightPounds = 190
        profile.paceDifficulty = nil
        profile.desiredTimelineWeeks = 12

        let timeline = NutritionCalculator.goalTimeline(for: profile)

        XCTAssertEqual(timeline.requestedWeeks, 12)
    }

    func testCutElitePaceDoesNotExceedOnePercentOrTwoPoundsPerWeek() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 180
        profile.targetWeightPounds = 160
        profile.experience = .beginner
        profile.wantsCardio = true

        let weeks = NutritionCalculator.timelineWeeks(for: .elite, profile: profile)
        let weeklyRate = 20 / Double(weeks)

        XCTAssertLessThanOrEqual(weeklyRate / profile.currentWeightPounds, 0.01 + 0.0001)
        XCTAssertLessThanOrEqual(weeklyRate, 2.0)
    }

    func testCutTargetBoundsRejectImplausiblyLowWeight() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.heightInches = 70
        profile.currentWeightPounds = 185

        let bounds = NutritionCalculator.targetWeightBounds(for: profile)

        XCTAssertTrue(bounds.isFeasible)
        XCTAssertFalse(bounds.contains(10))
        XCTAssertGreaterThanOrEqual(bounds.minimumPounds, 129)
        XCTAssertLessThan(bounds.maximumPounds, profile.currentWeightPounds)
    }

    func testCutBoundsAllowAHighWeightUserToReachHealthyScreeningRange() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.heightInches = 70
        profile.currentWeightPounds = 300

        let bounds = NutritionCalculator.targetWeightBounds(for: profile)

        XCTAssertTrue(bounds.contains(180))
        XCTAssertEqual(bounds.minimumPounds, 129, accuracy: 0.5)
        XCTAssertEqual(bounds.suggestedPounds, bounds.healthyMaximumPounds, accuracy: 0.5)
    }

    func testCutBoundsDoNotAllowUnderweightTarget() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.heightInches = 70
        profile.currentWeightPounds = 180

        let bounds = NutritionCalculator.targetWeightBounds(for: profile)

        XCTAssertFalse(bounds.contains(120))
        XCTAssertGreaterThanOrEqual(bounds.minimumPounds, 129)
    }

    func testBulkBoundsRejectExtremeGain() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.heightInches = 70
        profile.currentWeightPounds = 180

        let bounds = NutritionCalculator.targetWeightBounds(for: profile)

        XCTAssertTrue(bounds.isFeasible)
        XCTAssertFalse(bounds.contains(300))
        XCTAssertLessThanOrEqual(bounds.maximumPounds, 207)
        XCTAssertEqual(bounds.suggestedPounds, 189, accuracy: 0.5)
    }

    func testBulkRangeIsNotHardCappedAtBMIThirty() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.heightInches = 67
        profile.currentWeightPounds = 180

        let bounds = NutritionCalculator.targetWeightBounds(for: profile)

        XCTAssertTrue(bounds.isFeasible)
        XCTAssertEqual(bounds.maximumPounds, 207, accuracy: 0.5)
        XCTAssertGreaterThan(bounds.maximumPounds, 30 * 67 * 67 / 703)
    }

    func testElevatedBMIBulkRemainsAvailableButRequiresReview() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.heightInches = 67
        profile.currentWeightPounds = 200

        let bounds = NutritionCalculator.targetWeightBounds(for: profile)

        XCTAssertTrue(bounds.isFeasible)
        XCTAssertTrue(bounds.requiresBodyCompositionReview)
        XCTAssertEqual(bounds.maximumPounds, 230, accuracy: 0.5)
    }

    func testBulkIsUnavailableAtExtremeWeightToHeightScreeningLevel() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.heightInches = 70
        profile.currentWeightPounds = 300

        let bounds = NutritionCalculator.targetWeightBounds(for: profile)

        XCTAssertFalse(bounds.isFeasible)
    }

    func testAdultTargetScreeningBoundsDoNotChangeByAgeOrSex() {
        var first = ProfileSnapshot.preview
        first.goal = .cut
        first.heightInches = 66
        first.currentWeightPounds = 200
        first.age = 22
        first.sex = .female
        var second = first
        second.age = 68
        second.sex = .male

        let firstBounds = NutritionCalculator.targetWeightBounds(for: first)
        let secondBounds = NutritionCalculator.targetWeightBounds(for: second)

        XCTAssertEqual(firstBounds, secondBounds)
    }

    func testTrainingDayCaloriesAreHigherWhileWeeklyAverageStaysCentral() {
        var profile = ProfileSnapshot.preview
        profile.goal = .bulk
        profile.currentWeightPounds = 180
        profile.targetWeightPounds = 192
        profile.preferredTrainingWeekdays = [2, 4, 6]

        let plan = NutritionCalculator.plan(for: profile)

        XCTAssertGreaterThan(plan.trainingDayMacros.calories, plan.weeklyAverageMacros.calories)
        XCTAssertLessThan(plan.restDayMacros.calories, plan.weeklyAverageMacros.calories)
        XCTAssertEqual(plan.targetMacros, plan.weeklyAverageMacros)
    }

    func testGoalProgressWorksForCutAndBulk() {
        XCTAssertEqual(
            NutritionCalculator.goalProgress(startingWeight: 200, currentWeight: 190, targetWeight: 180),
            0.5,
            accuracy: 0.001
        )
        XCTAssertEqual(
            NutritionCalculator.goalProgress(startingWeight: 180, currentWeight: 186, targetWeight: 192),
            0.5,
            accuracy: 0.001
        )
    }

    func testGoalProgressClampsBeforeStartAndAfterGoal() {
        XCTAssertEqual(
            NutritionCalculator.goalProgress(startingWeight: 200, currentWeight: 205, targetWeight: 180),
            0
        )
        XCTAssertEqual(
            NutritionCalculator.goalProgress(startingWeight: 180, currentWeight: 195, targetWeight: 192),
            1
        )
    }

    func testSharedPlanningPolicyOwnsSafetyAndAdjustmentCaps() {
        let policy = PlanningPolicy.current

        XCTAssertEqual(policy.maximumStrengthDays(for: .beginner), 3)
        XCTAssertEqual(policy.maximumStrengthDays(for: .intermediate), 4)
        XCTAssertEqual(policy.maximumStrengthDays(for: .advanced), 5)
        XCTAssertEqual(policy.maximumWeeklyCalorieAdjustment, 100)
        XCTAssertEqual(policy.maximumStepIncreaseFromBaseline, 2_000)
        XCTAssertGreaterThan(policy.calorieFloor(for: .male), policy.calorieFloor(for: .female))
    }
}
