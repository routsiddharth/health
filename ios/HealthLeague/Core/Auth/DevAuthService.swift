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
        let dto = try await withTransientRetry(attemptSignInOnce)
        await sessions.store(Session(dto: dto))
    }

    func signOut() async {
        await sessions.clear()
    }

    private func attemptSignInOnce() async throws -> GoTrueSessionDTO {
        do {
            return try await gotrue.passwordGrant(email: email, password: password)
        } catch let error as APIError where error.isUnauthorized || isBadCredentials(error) {
            // No such user yet — create it.
            return try await gotrue.signUp(
                email: email, password: password,
                givenName: "Dev", familyName: "User"
            )
        }
    }

    private func isBadCredentials(_ error: APIError) -> Bool {
        if case .server(let status, let code, _) = error {
            return status == 400 && code.contains("credentials")
        }
        return false
    }

    /// Local GoTrue/edge-runtime can transiently fail under load (right after
    /// `supabase start`, or several signups back to back in UI tests) even
    /// though the operation would succeed moments later. Retries the whole
    /// attempt — not just one leg of it — since either the password grant or
    /// the signup can be the one that hits the hiccup.
    private func withTransientRetry(
        _ attempt: () async throws -> GoTrueSessionDTO
    ) async throws -> GoTrueSessionDTO {
        let delaysNanoseconds: [UInt64] = [300_000_000, 700_000_000, 1_200_000_000, 2_000_000_000]
        for delay in delaysNanoseconds {
            do {
                return try await attempt()
            } catch {
                guard isTransient(error) else { throw error }
                try? await Task.sleep(nanoseconds: delay)
            }
        }
        return try await attempt()
    }

    private func isTransient(_ error: Error) -> Bool {
        switch error as? APIError {
        case .server(let status, _, _):
            return status == 408 || status == 425 || status == 429 || (500...599).contains(status)
        case .invalidResponse:
            return true
        default:
            return false
        }
    }

    private static func argument(_ flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
}
#endif
