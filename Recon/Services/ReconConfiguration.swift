import Foundation
import Supabase

struct ReconConfiguration: Sendable {
    let supabaseURL: URL
    let supabasePublishableKey: String

    static var current: ReconConfiguration? {
        let bundledURL = "https://rtkfgbopsqtbpiewzuip.supabase.co"
        let bundledKey = "sb_publishable_Lg2kU6dTQ3hjRY5XCbOBXQ_L1etWSeL"
        let configuredURL = Bundle.main.object(forInfoDictionaryKey: "ReconSupabaseURL") as? String
        let configuredKey = Bundle.main.object(forInfoDictionaryKey: "ReconSupabasePublishableKey") as? String
        let rawURL = configuredURL.flatMap { $0.isEmpty ? nil : $0 } ?? bundledURL
        let key = configuredKey.flatMap { $0.isEmpty ? nil : $0 } ?? bundledKey

        guard
            let url = URL(string: rawURL),
            !rawURL.isEmpty,
            !key.isEmpty
        else { return nil }

        return ReconConfiguration(supabaseURL: url, supabasePublishableKey: key)
    }

    func makeClient() -> SupabaseClient {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return SupabaseClient(
            supabaseURL: supabaseURL,
            supabaseKey: supabasePublishableKey,
            options: .init(db: .init(encoder: encoder, decoder: decoder))
        )
    }
}

enum ReconBuildConfiguration {
    static var allowsLocalAccountBypass: Bool {
#if DEBUG
        ReconConfiguration.current == nil
#else
        false
#endif
    }
}
