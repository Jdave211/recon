import XCTest
@testable import Recon

final class FoodEstimationServiceTests: XCTestCase {
    func testTextEstimatorReturnsEditableMacroEstimate() async throws {
        let service = MockFoodEstimationService()

        let estimate = try await service.parseTextEntry("protein shake")

        XCTAssertEqual(estimate.source, .text)
        XCTAssertGreaterThan(estimate.proteinGrams, 30)
        XCTAssertFalse(estimate.confidenceNote.isEmpty)
    }

    func testBarcodeEstimatorRejectsEmptyInput() async {
        let service = MockFoodEstimationService()

        do {
            _ = try await service.lookupBarcode("")
            XCTFail("Expected empty barcode to throw")
        } catch {
            XCTAssertTrue(error is FoodEstimationError)
        }
    }
}
