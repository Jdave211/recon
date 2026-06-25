import XCTest
@testable import Recon

final class WorkoutPlannerTests: XCTestCase {
    func testCutWithGymAddsCardioGuidance() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.equipment = [.fullGym, .cardio]
        profile.preferredTrainingWeekdays = [DateHelpers.weekday(for: Date())]

        let prescription = WorkoutPlanner.prescription(profile: profile)

        XCTAssertTrue(prescription.items.contains { $0.category == "Cardio" })
        XCTAssertTrue(prescription.items.contains { $0.category == "Strength" })
    }

    func testRestDayPrescribesRecoveryAndActivity() {
        var profile = ProfileSnapshot.preview
        let weekday = DateHelpers.weekday(for: Date())
        profile.preferredTrainingWeekdays = Set([1, 2, 3, 4, 5, 6, 7].filter { $0 != weekday })

        let prescription = WorkoutPlanner.prescription(profile: profile)

        XCTAssertEqual(prescription.title, "Recovery and Activity")
        XCTAssertTrue(prescription.items.contains { $0.id == "steps" })
    }

    func testBodyweightProfileAvoidsGymSpecificMainLifts() {
        var profile = ProfileSnapshot.preview
        profile.equipment = [.bodyweight]
        profile.preferredTrainingWeekdays = [DateHelpers.weekday(for: Date())]

        let prescription = WorkoutPlanner.prescription(profile: profile)

        XCTAssertEqual(prescription.title, "Bodyweight Base")
        XCTAssertFalse(prescription.items.contains { $0.title == "Bench press" })
    }

    func testAggressiveCutIncreasesActivityPrescription() {
        var profile = ProfileSnapshot.preview
        profile.goal = .cut
        profile.currentWeightPounds = 220
        profile.targetWeightPounds = 190
        profile.desiredTimelineWeeks = 8
        profile.preferredTrainingWeekdays = []

        let weekday = DateHelpers.weekday(for: Date())
        profile.preferredTrainingWeekdays = Set([1, 2, 3, 4, 5, 6, 7].filter { $0 != weekday })

        let prescription = WorkoutPlanner.prescription(profile: profile)

        XCTAssertTrue(prescription.focus.contains("Week"))
        XCTAssertTrue(prescription.items.contains { $0.detail.contains("10,000-12,000") || $0.detail.contains("30-40") })
    }
}
