import Foundation

/// Sign-in boundary. Live impls: `AppleAuthService` (ASAuthorization →
/// POST /auth/apple, session in Keychain) and DEBUG-only `DevAuthService`
/// (email/password against local GoTrue). The mock succeeds immediately.
protocol AuthService: Sendable {
    var isSignedIn: Bool { get async }
    func signIn() async throws
    func signOut() async
}

struct MockAuthService: AuthService {
    var isSignedIn: Bool { false }

    func signIn() async throws {
        try await Task.sleep(for: .milliseconds(300))
    }

    func signOut() async {}
}
