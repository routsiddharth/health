#if DEBUG
import Foundation

/// DEBUG-only email/password login against the local GoTrue — no Apple
/// account, team, or entitlement needed (mirrors what the backend's
/// smoke test does). First run signs the user up (confirmations are off
/// locally, so signup returns a session and fires the same
/// `handle_new_user` provisioning as Apple sign-in).
///
/// Credentials default to a fixed dev identity; override with
/// `-dev-email you@x.test -dev-password secret` launch arguments.
struct DevAuthService: AuthService {
    let gotrue: GoTrueClient
    let sessions: SessionStore
    var email: String
    var password: String

    init(config: APIConfig, sessions: SessionStore) {
        self.gotrue = GoTrueClient(config: config)
        self.sessions = sessions
        let args = ProcessInfo.processInfo.arguments
        self.email = Self.argument("-dev-email", in: args) ?? "dev@healthleague.local"
        self.password = Self.argument("-dev-password", in: args) ?? "devpass123!"
    }

    var isSignedIn: Bool {
        get async { await sessions.current != nil }
    }

    func signIn() async throws {
        let dto: GoTrueSessionDTO
        do {
            dto = try await gotrue.passwordGrant(email: email, password: password)
        } catch let error as APIError where error.isUnauthorized || isBadCredentials(error) {
            // No such user yet — create it.
            dto = try await gotrue.signUp(
                email: email, password: password,
                givenName: "Dev", familyName: "User"
            )
        }
        await sessions.store(Session(dto: dto))
    }

    func signOut() async {
        await sessions.clear()
    }

    private func isBadCredentials(_ error: APIError) -> Bool {
        if case .server(let status, let code, _) = error {
            return status == 400 && code.contains("credentials")
        }
        return false
    }

    private static func argument(_ flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
}
#endif
