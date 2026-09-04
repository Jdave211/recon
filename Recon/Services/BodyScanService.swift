import Foundation

struct BodyScanSession: Codable, Equatable, Sendable {
    var id: String
    var status: AnatomyScanStatus
}

struct BodyScanMeasurementValue: Codable, Equatable, Sendable {
    var name: String
    var value: Double
    var unit: String
}

struct BodyScanResult: Codable, Equatable, Sendable {
    var sessionID: String
    var providerScanID: String
    var provider: AnatomyScanProvider
    var status: AnatomyScanStatus
    var measurements: [BodyScanMeasurementValue]
    var geometryData: Data?
    var topologySignature: String?
    var failureMessage: String?
}

struct AnatomyMeasurementAdjustment: Codable, Equatable, Sendable {
    var name: String
    var percentage: Double
}

struct BodyScanInput: Codable, Equatable, Sendable {
    var age: Int
    var sex: BiologicalSex
    var heightInches: Double
    var weightPounds: Double
    var frontImageData: Data?
    var sideImageData: Data?
}

protocol BodyScanService: Sendable {
    func createSession(input: BodyScanInput) async throws -> BodyScanSession
    func fetchResult(sessionID: String) async throws -> BodyScanResult
    func createGoalAvatar(
        providerScanID: String,
        targetWeightPounds: Double,
        adjustments: [AnatomyMeasurementAdjustment]
    ) async throws -> BodyScanResult
    func deleteScan(providerScanID: String) async throws
}

enum BodyScanServiceError: LocalizedError, Equatable {
    case unavailable
    case invalidResponse
    case processing
    case provider(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Body scanning is unavailable right now. You can still build a manual anatomy goal."
        case .invalidResponse: "The scan returned incomplete data. Try again with clearer photos."
        case .processing: "Your anatomy model is still processing."
        case .provider(let message): message
        }
    }
}

enum BodyScanServiceFactory {
    static func makeDefault() -> any BodyScanService {
        if let rawURL = Bundle.main.object(forInfoDictionaryKey: "ReconBodyScanBaseURL") as? String,
           let url = URL(string: rawURL),
           !rawURL.isEmpty {
            return RemoteBodyScanService(baseURL: url)
        }
        return DeterministicBodyScanService()
    }
}

actor DeterministicBodyScanService: BodyScanService {
    private var results: [String: BodyScanResult] = [:]

    func createSession(input: BodyScanInput) async throws -> BodyScanSession {
        let sessionID = "mock-\(UUID().uuidString.lowercased())"
        let measurements = AnatomyMorphEngine.profileEstimatedMeasurements(
            heightInches: input.heightInches,
            weightPounds: input.weightPounds,
            sex: input.sex
        )
        results[sessionID] = BodyScanResult(
            sessionID: sessionID,
            providerScanID: sessionID,
            provider: .deterministicMock,
            status: .ready,
            measurements: measurements,
            geometryData: nil,
            topologySignature: "recon-anatomy-v1",
            failureMessage: nil
        )
        return BodyScanSession(id: sessionID, status: .ready)
    }

    func fetchResult(sessionID: String) async throws -> BodyScanResult {
        guard let result = results[sessionID] else { throw BodyScanServiceError.invalidResponse }
        return result
    }

    func createGoalAvatar(
        providerScanID: String,
        targetWeightPounds: Double,
        adjustments: [AnatomyMeasurementAdjustment]
    ) async throws -> BodyScanResult {
        guard let source = results.values.first(where: { $0.providerScanID == providerScanID }) else {
            throw BodyScanServiceError.invalidResponse
        }
        let adjustmentMap = Dictionary(uniqueKeysWithValues: adjustments.map { ($0.name, $0.percentage) })
        let adjusted = source.measurements.map { measurement in
            let percent = adjustmentMap[measurement.name] ?? 0
            return BodyScanMeasurementValue(
                name: measurement.name,
                value: measurement.value * (1 + percent / 100),
                unit: measurement.unit
            )
        }
        let sessionID = "mock-goal-\(UUID().uuidString.lowercased())"
        let result = BodyScanResult(
            sessionID: sessionID,
            providerScanID: sessionID,
            provider: .deterministicMock,
            status: .ready,
            measurements: adjusted,
            geometryData: nil,
            topologySignature: "recon-anatomy-v1",
            failureMessage: nil
        )
        results[sessionID] = result
        return result
    }

    func deleteScan(providerScanID: String) async throws {
        results = results.filter { $0.value.providerScanID != providerScanID }
    }
}

struct RemoteBodyScanService: BodyScanService {
    var baseURL: URL
    var session: URLSession = .shared

    func createSession(input: BodyScanInput) async throws -> BodyScanSession {
        try await request(path: "body-scans", method: "POST", body: input)
    }

    func fetchResult(sessionID: String) async throws -> BodyScanResult {
        try await request(path: "body-scans/\(sessionID)", method: "GET", body: Optional<String>.none)
    }

    func createGoalAvatar(
        providerScanID: String,
        targetWeightPounds: Double,
        adjustments: [AnatomyMeasurementAdjustment]
    ) async throws -> BodyScanResult {
        struct RequestBody: Encodable {
            var targetWeightPounds: Double
            var adjustments: [AnatomyMeasurementAdjustment]
        }
        return try await request(
            path: "body-scans/\(providerScanID)/goal",
            method: "POST",
            body: RequestBody(targetWeightPounds: targetWeightPounds, adjustments: adjustments)
        )
    }

    func deleteScan(providerScanID: String) async throws {
        let _: EmptyResponse = try await request(
            path: "body-scans/\(providerScanID)",
            method: "DELETE",
            body: Optional<String>.none
        )
    }

    private func request<Response: Decodable, Body: Encodable>(
        path: String,
        method: String,
        body: Body?
    ) async throws -> Response {
        let url = baseURL.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw BodyScanServiceError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(ProviderError.self, from: data).error)
                ?? "The anatomy scan service could not complete this request."
            throw BodyScanServiceError.provider(message)
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}

private struct ProviderError: Decodable {
    var error: String
}

private struct EmptyResponse: Codable {}
