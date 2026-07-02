import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// Real Sign in with Apple: on-device ASAuthorization → identity token →
/// `POST /auth/apple` (GoTrue verifies against Apple's JWKS) → session into
/// the Keychain.
///
/// End-to-end verification needs a signing team + the bundle id in the
/// backend's `APPLE_CLIENT_IDS`; until then `DevAuthService` is the DEBUG
/// default (see `AppEnvironment`).
struct AppleAuthService: AuthService {
    let backend: SupabaseBackend
    let sessions: SessionStore

    var isSignedIn: Bool {
        get async { await sessions.current != nil }
    }

    func signIn() async throws {
        // Standard nonce dance: the request carries SHA256(nonce); the raw
        // nonce goes to the server, which hashes and compares against the
        // token's nonce claim (config has skip_nonce_check = false).
        let rawNonce = Self.randomNonce()
        let credential = try await AppleSignInCoordinator.requestCredential(
            hashedNonce: Self.sha256(rawNonce)
        )

        guard
            let tokenData = credential.identityToken,
            let identityToken = String(data: tokenData, encoding: .utf8)
        else {
            throw APIError.server(
                status: 401, code: "apple_sign_in_failed",
                message: "Apple returned no identity token."
            )
        }

        // Apple sends the name only on the FIRST authorization — forward it
        // so `handle_new_user()` can seed display_name.
        let response = try await backend.authApple(
            identityToken: identityToken,
            nonce: rawNonce,
            givenName: credential.fullName?.givenName,
            familyName: credential.fullName?.familyName
        )
        await sessions.store(Session(dto: response.session, userID: response.user.id))
    }

    func signOut() async {
        await sessions.clear()
    }

    // MARK: Nonce helpers

    private static func randomNonce(length: Int = 32) -> String {
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return Data(bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

/// Bridges ASAuthorizationController's delegate API to async/await. Must be
/// MainActor (presents UI) and retained for the duration of the flow.
@MainActor
private final class AppleSignInCoordinator: NSObject {
    private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    /// Keeps the coordinator alive while the sheet is up.
    private static var active: AppleSignInCoordinator?

    static func requestCredential(hashedNonce: String) async throws -> ASAuthorizationAppleIDCredential {
        let coordinator = AppleSignInCoordinator()
        active = coordinator
        defer { active = nil }
        return try await coordinator.run(hashedNonce: hashedNonce)
    }

    private func run(hashedNonce: String) async throws -> ASAuthorizationAppleIDCredential {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation

            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = [.fullName, .email]
            request.nonce = hashedNonce

            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }
}

extension AppleSignInCoordinator: ASAuthorizationControllerDelegate {
    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        if let credential = authorization.credential as? ASAuthorizationAppleIDCredential {
            continuation?.resume(returning: credential)
        } else {
            continuation?.resume(throwing: APIError.server(
                status: 401, code: "apple_sign_in_failed",
                message: "Unexpected Apple credential type."
            ))
        }
        continuation = nil
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}

extension AppleSignInCoordinator: ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first ?? ASPresentationAnchor()
    }
}
