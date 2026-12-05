import Foundation
import Supabase

protocol AIPlanService {
    func generatePlan(for request: PlanGenerationRequest) async throws -> AIPlanSelection
}

enum PlanGenerationRetryPolicy {
    static let delaysInSeconds = [0, 2, 5, 10]

    static func usesFallbackModel(onAttempt attempt: Int) -> Bool {
        attempt == delaysInSeconds.indices.last
    }

    static func shouldRetry(_ failure: PlanGenerationFailure) -> Bool {
        switch failure {
        case .providerBusy: true
        default: false
        }
    }
}

extension AIPlanService {
    func generatePlanWithRetry(for request: PlanGenerationRequest) async throws -> AIPlanSelection {
        for attempt in PlanGenerationRetryPolicy.delaysInSeconds.indices {
            try Task.checkCancellation()
            let delay = PlanGenerationRetryPolicy.delaysInSeconds[attempt]
            if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
            var attemptRequest = request
            attemptRequest.useFallbackModel = PlanGenerationRetryPolicy.usesFallbackModel(onAttempt: attempt)
            do {
                return try await generatePlan(for: attemptRequest)
            } catch let failure as PlanGenerationFailure {
                guard PlanGenerationRetryPolicy.shouldRetry(failure),
                      attempt < PlanGenerationRetryPolicy.delaysInSeconds.count - 1 else { throw failure }
            }
        }
        throw PlanGenerationFailure.providerBusy
    }
}

enum AIPlanServiceFactory {
    static func make(client: SupabaseClient?) -> any AIPlanService {
        if let client {
            return SupabaseAIPlanService(client: client)
        }
        return UnavailableAIPlanService()
    }
}

struct SupabaseAIPlanService: AIPlanService {
    let client: SupabaseClient

    func generatePlan(for request: PlanGenerationRequest) async throws -> AIPlanSelection {
        do {
            let response: PlanBuildResponse = try await client.functions.invoke(
                "plan-build",
                options: .init(body: PlanBuildRequest(
                    requestID: request.requestID,
                    profileID: request.profileID,
                    requestHash: request.requestHash,
                    blueprint: request.blueprint,
                    useFallbackModel: request.useFallbackModel
                ))
            )
            return response.selection
        } catch let error as FunctionsError {
            switch error {
            case .httpError(let code, let data):
                throw Self.failure(status: code, data: data)
            case .relayError:
                throw PlanGenerationFailure.providerBusy
            }
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw error.code == .timedOut ? PlanGenerationFailure.providerBusy : .offline
        } catch is DecodingError {
            throw PlanGenerationFailure.invalidResult("invalid response")
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw PlanGenerationFailure.unknown
        }
    }

    static func failure(status: Int, data: Data) -> PlanGenerationFailure {
        struct ErrorResponse: Decodable { var error: String }
        let category = try? JSONDecoder().decode(ErrorResponse.self, from: data).error
        switch category {
        case "unauthorized": return .authenticationRequired
        case "catalog_unavailable": return .catalogUnavailable
        case "provider_not_configured", "fallback_not_configured", "provider_rejected": return .configurationMissing
        case "invalid_output", "invalid_blueprint", "invalid_request": return .invalidResult(category ?? "invalid response")
        case "rate_limited", "provider_unavailable", "provider_timeout", "job_store_unavailable": return .providerBusy
        default:
            if status == 401 || status == 403 { return .authenticationRequired }
            if status == 429 || status >= 500 { return .providerBusy }
            return .unknown
        }
    }
}

/// A deterministic provider for unit tests and SwiftUI previews only.
/// The app factory never returns it, so a missing backend cannot bypass plan generation.
#if DEBUG
struct PreviewAIPlanService: AIPlanService {
    func generatePlan(for request: PlanGenerationRequest) async throws -> AIPlanSelection {
        try await Task.sleep(for: .milliseconds(650))
        guard let split = request.blueprint.splitOptions.first else {
            throw PlanGenerationFailure.invalidResult("no approved split")
        }

        var selectedIDs = Set<String>()
        var sessions = try split.sessions.map { session in
            var sessionExerciseIDs = Set<String>()
            let exercises = try session.slots.map { slot in
                let candidates = ExerciseCatalogService.planCandidates(
                    for: slot,
                    blueprint: request.blueprint,
                    excluding: request.blueprint.allowsExerciseReuseAcrossSessions == true ? sessionExerciseIDs : selectedIDs,
                    limit: 8
                )
                guard let selected = candidates.first else {
                    throw PlanGenerationFailure.invalidResult("no candidate for \(slot.id)")
                }
                selectedIDs.insert(selected.id)
                sessionExerciseIDs.insert(selected.id)
                return AIExerciseSelection(
                    slotID: slot.id,
                    catalogExerciseID: selected.id,
                    substitutionIDs: [],
                    selectionReason: "Matches the required movement, available equipment, and session workload."
                )
            }
            return AISessionSelection(sessionID: session.id, title: session.title, exercises: exercises)
        }

        sessions = zip(sessions, split.sessions).map { selectedSession, sessionBlueprint in
            var selectedSession = selectedSession
            selectedSession.exercises = zip(selectedSession.exercises, sessionBlueprint.slots).map { selection, slot in
                var selection = selection
                selection.substitutionIDs = ExerciseCatalogService.planCandidates(
                    for: slot,
                    blueprint: request.blueprint,
                    excluding: selectedIDs,
                    limit: 3
                ).map(\.id)
                return selection
            }
            return selectedSession
        }

        return AIPlanSelection(
            selectedSplitID: split.id,
            sessions: sessions,
            rationale: "Built around balanced strength work, your selected focus areas, and the time available each week.",
            sourceIDs: ["acsm_resistance_progression", "rt_weight_loss_meta_2025"],
            model: "recon-debug-plan-provider",
            providerRequestID: nil,
            loadEstimates: request.blueprint.loadContext.map { context in
                let ids = Set(sessions.flatMap(\.exercises).flatMap { [$0.catalogExerciseID] + $0.substitutionIDs })
                return ExerciseCatalogService.loadCatalog().filter { ids.contains($0.id) }.map {
                    AIExerciseLoadEstimate(catalogExerciseID: $0.id, loadPounds: StartingLoadPolicy.limit(for: $0, context: context),
                        progression: context.forecastVersion == nil ? nil : LoadProgressionForecast(gainPercentPerExposure: 2, maximumGainPercent: 30, adaptationExposures: 2))
                }
            }
        )
    }
}
#endif

struct UnavailableAIPlanService: AIPlanService {
    func generatePlan(for request: PlanGenerationRequest) async throws -> AIPlanSelection {
        throw PlanGenerationFailure.configurationMissing
    }
}

private struct PlanBuildRequest: Encodable {
    let requestID: UUID
    let profileID: UUID
    let requestHash: String
    let blueprint: PlanBlueprint
    let useFallbackModel: Bool
}

private struct PlanBuildResponse: Decodable {
    let selection: AIPlanSelection
}
