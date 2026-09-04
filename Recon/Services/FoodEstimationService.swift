import Foundation
import Supabase

protocol FoodEstimationService: Sendable {
    func estimateFromPhoto(_ imageData: Data) async throws -> FoodEstimate
    func lookupBarcode(_ barcode: String) async throws -> FoodEstimate
    func parseTextEntry(_ text: String) async throws -> FoodEstimate
}

protocol FoodDataService: FoodEstimationService {
    func searchFoods(_ query: String) async throws -> [FoodEstimate]
}

enum FoodEstimationError: Error, LocalizedError {
    case emptyInput
    case unavailable
    case productNotFound
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .emptyInput: "Add a food description, barcode, or photo first."
        case .unavailable: "Food lookup is unavailable right now. You can still enter macros manually."
        case .productNotFound: "No matching product was found. Check the barcode or enter it manually."
        case .invalidResponse: "The food provider returned an incomplete result. Try another search."
        }
    }
}

struct LiveFoodDataService: FoodDataService {
    let client: SupabaseClient
    var urlSession: URLSession = .shared

    func searchFoods(_ query: String) async throws -> [FoodEstimate] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw FoodEstimationError.emptyInput }
        let response: SearchResponse = try await client.functions.invoke(
            "food-search",
            options: .init(body: SearchRequest(query: cleaned, pageSize: 20))
        )
        return response.foods.map {
            FoodEstimate(
                name: $0.name,
                calories: $0.calories,
                proteinGrams: $0.proteinGrams,
                carbsGrams: $0.carbsGrams,
                fatGrams: $0.fatGrams,
                source: .manual,
                confidenceNote: "Nutrition from \($0.source). Confirm the serving before saving.",
                servingDescription: $0.servingDescription,
                providerID: $0.id,
                providerName: $0.source
            )
        }
    }

    func estimateFromPhoto(_ imageData: Data) async throws -> FoodEstimate {
        guard !imageData.isEmpty else { throw FoodEstimationError.emptyInput }
        let response: EstimateResponse = try await client.functions.invoke(
            "food-estimate",
            options: .init(body: EstimateRequest(
                mode: "photo",
                text: nil,
                imageBase64: imageData.base64EncodedString(),
                mediaType: "image/jpeg"
            ))
        )
        return response.estimate(source: .photo)
    }

    func parseTextEntry(_ text: String) async throws -> FoodEstimate {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw FoodEstimationError.emptyInput }
        let response: EstimateResponse = try await client.functions.invoke(
            "food-estimate",
            options: .init(body: EstimateRequest(mode: "text", text: cleaned, imageBase64: nil, mediaType: nil))
        )
        return response.estimate(source: .text)
    }

    func lookupBarcode(_ barcode: String) async throws -> FoodEstimate {
        let cleaned = barcode.filter(\.isNumber)
        guard !cleaned.isEmpty else { throw FoodEstimationError.emptyInput }
        var components = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(cleaned).json")
        components?.queryItems = [URLQueryItem(name: "fields", value: "code,product_name,brands,serving_size,nutriments")]
        guard let url = components?.url else { throw FoodEstimationError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue("Recon iOS beta - food barcode lookup", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw FoodEstimationError.unavailable
        }
        let decoded = try JSONDecoder().decode(OpenFoodFactsResponse.self, from: data)
        guard decoded.status == 1, let product = decoded.product else { throw FoodEstimationError.productNotFound }
        let nutrients = product.nutriments
        let serving = product.servingSize?.trimmingCharacters(in: .whitespacesAndNewlines)
        let scale = nutrients.servingScale(for: serving)
        return FoodEstimate(
            name: product.productName ?? "Barcode item",
            calories: Int((nutrients.caloriesPer100g * scale).rounded()),
            proteinGrams: nutrients.proteinPer100g * scale,
            carbsGrams: nutrients.carbsPer100g * scale,
            fatGrams: nutrients.fatPer100g * scale,
            source: .barcode,
            confidenceNote: "Nutrition from Open Food Facts. Confirm the label and serving before saving.",
            servingDescription: serving ?? "100 g",
            providerID: product.code ?? cleaned,
            providerName: "Open Food Facts"
        )
    }

    private struct SearchRequest: Encodable { let query: String; let pageSize: Int }
    private struct EstimateRequest: Encodable { let mode: String; let text: String?; let imageBase64: String?; let mediaType: String? }
    private struct SearchResponse: Decodable { let foods: [SearchFood] }
    private struct SearchFood: Decodable {
        let id: String
        let name: String
        let brand: String?
        let servingDescription: String
        let calories: Int
        let proteinGrams: Double
        let carbsGrams: Double
        let fatGrams: Double
        let source: String
    }
    private struct EstimateResponse: Decodable {
        let name: String
        let servingDescription: String
        let calories: Int
        let proteinGrams: Double
        let carbsGrams: Double
        let fatGrams: Double
        let confidenceNote: String

        func estimate(source: FoodEntrySource) -> FoodEstimate {
            FoodEstimate(
                name: name,
                calories: calories,
                proteinGrams: proteinGrams,
                carbsGrams: carbsGrams,
                fatGrams: fatGrams,
                source: source,
                confidenceNote: confidenceNote,
                servingDescription: servingDescription,
                providerName: "Recon estimate"
            )
        }
    }
    private struct OpenFoodFactsResponse: Decodable { let status: Int; let product: Product? }
    private struct Product: Decodable {
        let code: String?
        let productName: String?
        let servingSize: String?
        let nutriments: Nutriments
        enum CodingKeys: String, CodingKey {
            case code, nutriments
            case productName = "product_name"
            case servingSize = "serving_size"
        }
    }
    private struct Nutriments: Decodable {
        let caloriesPer100g: Double
        let proteinPer100g: Double
        let carbsPer100g: Double
        let fatPer100g: Double
        enum CodingKeys: String, CodingKey {
            case caloriesPer100g = "energy-kcal_100g"
            case proteinPer100g = "proteins_100g"
            case carbsPer100g = "carbohydrates_100g"
            case fatPer100g = "fat_100g"
        }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            caloriesPer100g = try container.decodeLossyDouble(forKey: .caloriesPer100g)
            proteinPer100g = try container.decodeLossyDouble(forKey: .proteinPer100g)
            carbsPer100g = try container.decodeLossyDouble(forKey: .carbsPer100g)
            fatPer100g = try container.decodeLossyDouble(forKey: .fatPer100g)
        }
        func servingScale(for serving: String?) -> Double {
            guard let serving, let grams = serving.split(separator: " ").first.flatMap({ Double($0) }) else { return 1 }
            return max(grams, 1) / 100
        }
    }
}

private extension KeyedDecodingContainer {
    func decodeLossyDouble(forKey key: Key) throws -> Double {
        if let value = try? decode(Double.self, forKey: key) { return value }
        if let value = try? decode(String.self, forKey: key), let number = Double(value) { return number }
        return 0
    }
}

enum FoodDataServiceFactory {
    static func make(client: SupabaseClient?) -> any FoodDataService {
        if let client { return LiveFoodDataService(client: client) }
        return MockFoodEstimationService()
    }
}

struct MockFoodEstimationService: FoodDataService {
    func searchFoods(_ query: String) async throws -> [FoodEstimate] {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw FoodEstimationError.emptyInput }
        return [try await parseTextEntry(cleaned)]
    }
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
