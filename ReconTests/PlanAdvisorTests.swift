import XCTest
@testable import Recon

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
