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
        return SupabaseClient(
            supabaseURL: supabaseURL,
            supabaseKey: supabasePublishableKey,
            options: .init(db: .init(encoder: ReconDatabaseCoding.encoder(), decoder: ReconDatabaseCoding.decoder()))
        )
    }
}

enum ReconDatabaseCoding {
    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ value: String) { stringValue = value }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { return nil }
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        encoder.keyEncodingStrategy = .custom { path in
            let name = (path.last?.stringValue ?? "").replacingOccurrences(of: "IDs", with: "Ids")
            let separated = name.replacingOccurrences(of: "([A-Z]+)([A-Z][a-z])", with: "$1_$2", options: .regularExpression)
                .replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1_$2", options: .regularExpression)
            return Key(separated.lowercased())
        }
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        // iOS 18's Foundation .iso8601 strategy rejects PostgreSQL fractional
        // timestamps that newer simulator runtimes accept. Support both explicitly.
        decoder.dateDecodingStrategy = .custom { value in
            let container = try value.singleValueContainer()
            let raw = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: raw) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: raw) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected an ISO 8601 database timestamp")
        }
        decoder.keyDecodingStrategy = .custom { path in
            let parts = (path.last?.stringValue ?? "").split(separator: "_")
            let suffix = parts.dropFirst().map { part -> String in
                if part == "id" { return "ID" }
                if part == "ids" { return "IDs" }
                return part.prefix(1).uppercased() + part.dropFirst()
            }.joined()
            return Key(String(parts.first ?? "") + suffix)
        }
        return decoder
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
