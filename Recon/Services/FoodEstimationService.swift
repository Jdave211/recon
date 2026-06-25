import Foundation

protocol FoodEstimationService: Sendable {
    func estimateFromPhoto(_ imageData: Data) async throws -> FoodEstimate
    func lookupBarcode(_ barcode: String) async throws -> FoodEstimate
    func parseTextEntry(_ text: String) async throws -> FoodEstimate
}

enum FoodEstimationError: Error, LocalizedError {
    case emptyInput

    var errorDescription: String? {
        switch self {
        case .emptyInput: "Add a food description, barcode, or photo first."
        }
    }
}

struct MockFoodEstimationService: FoodEstimationService {
    func estimateFromPhoto(_ imageData: Data) async throws -> FoodEstimate {
        guard !imageData.isEmpty else { throw FoodEstimationError.emptyInput }

        return FoodEstimate(
            name: "Photo estimate",
            calories: 520,
            proteinGrams: 35,
            carbsGrams: 48,
            fatGrams: 20,
            source: .photo,
            confidenceNote: "Mock estimate. Confirm or edit before saving."
        )
    }

    func lookupBarcode(_ barcode: String) async throws -> FoodEstimate {
        guard !barcode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw FoodEstimationError.emptyInput }

        return FoodEstimate(
            name: "Barcode item \(barcode.suffix(4))",
            calories: 240,
            proteinGrams: 12,
            carbsGrams: 30,
            fatGrams: 8,
            source: .barcode,
            confidenceNote: "Barcode lookup is mocked until Supabase is connected."
        )
    }

    func parseTextEntry(_ text: String) async throws -> FoodEstimate {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw FoodEstimationError.emptyInput }

        let lowercased = cleaned.lowercased()
        let estimate: FoodEstimate

        if lowercased.contains("shake") || lowercased.contains("protein") {
            estimate = FoodEstimate(name: cleaned, calories: 320, proteinGrams: 42, carbsGrams: 18, fatGrams: 8, source: .text, confidenceNote: "Parsed with the local mock estimator.")
        } else if lowercased.contains("rice") || lowercased.contains("bowl") {
            estimate = FoodEstimate(name: cleaned, calories: 650, proteinGrams: 38, carbsGrams: 78, fatGrams: 18, source: .text, confidenceNote: "Parsed with the local mock estimator.")
        } else {
            estimate = FoodEstimate(name: cleaned, calories: 450, proteinGrams: 25, carbsGrams: 45, fatGrams: 16, source: .text, confidenceNote: "Parsed with the local mock estimator.")
        }

        return estimate
    }
}
