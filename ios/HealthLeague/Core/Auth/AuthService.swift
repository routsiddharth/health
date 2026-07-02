import Foundation

/// Sign in with Apple boundary. Live impl performs ASAuthorization and
/// stores the session token in Keychain; V1 mock succeeds immediately.
protocol AuthService: Sendable {
    var isSignedIn: Bool { get async }
    func signInWithApple() async throws
    func signOut() async
}

struct MockAuthService: AuthService {
    var isSignedIn: Bool { false }

    func signInWithApple() async throws {
        try await Task.sleep(for: .milliseconds(300))
    }

    func signOut() async {}
}
