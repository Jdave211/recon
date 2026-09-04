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
        } catch {
            let text = String(describing: error).lowercased()
            if text.contains("network") || text.contains("offline") || text.contains("not connected") {
                throw PlanGenerationFailure.offline
            }
            if text.contains("401") || text.contains("unauthorized") {
                throw PlanGenerationFailure.authenticationRequired
            }
            if text.contains("catalog_unavailable") || text.contains("503") {
                throw PlanGenerationFailure.catalogUnavailable
            }
            if text.contains("429") || text.contains("timeout") || text.contains("provider") {
                throw PlanGenerationFailure.providerBusy
            }
            throw PlanGenerationFailure.unknown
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
        let sessions = try split.sessions.map { session in
            let exercises = try session.slots.map { slot in
                let candidates = ExerciseCatalogService.planCandidates(
                    for: slot,
                    blueprint: request.blueprint,
                    excluding: selectedIDs,
                    limit: 8
                )
                guard let selected = candidates.first else {
                    throw PlanGenerationFailure.invalidResult("no candidate for \(slot.id)")
                }
                selectedIDs.insert(selected.id)
                return AIExerciseSelection(
                    slotID: slot.id,
                    catalogExerciseID: selected.id,
                    substitutionIDs: Array(candidates.dropFirst().prefix(3).map(\.id)),
                    selectionReason: "Matches the required movement, available equipment, and session workload."
                )
            }
            return AISessionSelection(sessionID: session.id, title: session.title, exercises: exercises)
        }

        return AIPlanSelection(
            selectedSplitID: split.id,
            sessions: sessions,
            rationale: "Built around balanced strength work, your selected focus areas, and the time available each week.",
            sourceIDs: ["acsm_resistance_progression", "rt_weight_loss_meta_2025"],
            model: "recon-debug-plan-provider",
            providerRequestID: nil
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
