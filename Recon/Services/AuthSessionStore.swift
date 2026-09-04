import AuthenticationServices
import CryptoKit
import Foundation
import Supabase

@MainActor
final class AuthSessionStore: ObservableObject {
    enum State: Equatable {
        case loading
        case signedOut
        case authenticated(userID: UUID, email: String?)
        case localDevelopment
        case configurationMissing
    }

    @Published private(set) var state: State = .loading
    @Published private(set) var lastError: String?

    let client: SupabaseClient?
    private var authObservationTask: Task<Void, Never>?
    private var currentAppleNonce: String?

    init(configuration: ReconConfiguration? = .current) {
        client = configuration?.makeClient()
    }

    deinit {
        authObservationTask?.cancel()
    }

    func start() {
        guard authObservationTask == nil else { return }
        guard let client else {
            state = ReconBuildConfiguration.allowsLocalAccountBypass ? .localDevelopment : .configurationMissing
            return
        }

        authObservationTask = Task { [weak self] in
            for await (_, session) in client.auth.authStateChanges {
                guard let self else { return }
                if let session {
                    state = .authenticated(userID: session.user.id, email: session.user.email)
                } else {
                    state = .signedOut
                }
            }
        }
    }

    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        currentAppleNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(nonce)
    }

    func completeAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        lastError = nil
        do {
            let authorization = try result.get()
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  let nonce = currentAppleNonce,
                  let client else {
                throw AuthSessionError.invalidAppleResponse
            }

            let session = try await client.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
            )
            state = .authenticated(userID: session.user.id, email: session.user.email)
            currentAppleNonce = nil
        } catch let error as ASAuthorizationError where error.code == .canceled {
            currentAppleNonce = nil
        } catch {
            currentAppleNonce = nil
            lastError = error.localizedDescription
            state = .signedOut
        }
    }

    func startTemporaryOnboardingSession() async {
        guard let client else {
            lastError = "Recon could not connect to plan building."
            return
        }
        if let session = client.auth.currentSession {
            state = .authenticated(userID: session.user.id, email: session.user.email)
            return
        }

        do {
            let session = try await client.auth.signInAnonymously()
            state = .authenticated(userID: session.user.id, email: nil)
        } catch {
            lastError = "Recon could not start plan building. Check your connection and try again."
        }
    }

    func signOut() async throws {
        guard let client else {
            state = ReconBuildConfiguration.allowsLocalAccountBypass ? .localDevelopment : .signedOut
            return
        }
        try await client.auth.signOut()
        state = .signedOut
    }

    func clearError() {
        lastError = nil
    }

    private static func sha256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func randomNonce(length: Int = 32) -> String {
        precondition(length > 0)
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        var remaining = length
        while remaining > 0 {
            var bytes = [UInt8](repeating: 0, count: 16)
            let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            guard status == errSecSuccess else { return UUID().uuidString }
            for byte in bytes where remaining > 0 {
                if byte < characters.count {
                    result.append(characters[Int(byte)])
                    remaining -= 1
                }
            }
        }
        return result
    }
}

private enum AuthSessionError: LocalizedError {
    case invalidAppleResponse

    var errorDescription: String? {
        "Recon could not verify the Apple sign-in response. Please try again."
    }
}
