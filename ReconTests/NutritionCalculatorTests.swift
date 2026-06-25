import XCTest
@testable import Recon

final class NutritionCalculatorTests: XCTestCase {
    func testCutTargetCreatesDeficitAndFullMacros() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 200

        let target = NutritionCalculator.target(for: profile)

        XCTAssertLessThan(target.macros.calories, target.maintenanceCalories)
        XCTAssertGreaterThanOrEqual(target.macros.proteinGrams, 200)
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
        profile.targetWeightPounds = 190
        profile.desiredTimelineWeeks = nil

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

        let timeline = NutritionCalculator.goalTimeline(for: profile)

        XCTAssertEqual(timeline.safetyStatus, .unsafe)
        XCTAssertGreaterThan(timeline.effectiveWeeks, 2)
        XCTAssertLessThanOrEqual(timeline.weeklyWeightChangePercent, 0.0125 + 0.001)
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
}
