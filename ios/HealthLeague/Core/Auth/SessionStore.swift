import Foundation

/// Owns the session lifecycle: Keychain persistence + proactive, single-flight
/// refresh. Refresh-token rotation is ON server-side, so the rotated tokens
/// are persisted before anyone can use them, and concurrent callers share one
/// in-flight refresh (a second concurrent refresh would burn the token).
actor SessionStore {
    private let keychain: KeychainStore
    private let gotrue: GoTrueClient
    private var cached: Session?
    private var loadedFromKeychain = false
    private var refreshTask: Task<Session, Error>?

    private static let keychainKey = "session"

    init(config: APIConfig, keychain: KeychainStore = KeychainStore()) {
        self.keychain = keychain
        self.gotrue = GoTrueClient(config: config)
    }

    // MARK: State

    var current: Session? {
        if !loadedFromKeychain {
            loadedFromKeychain = true
            if let data = keychain.load(key: Self.keychainKey) {
                cached = try? JSONDecoder().decode(Session.self, from: data)
            }
        }
        return cached
    }

    func store(_ session: Session) {
        cached = session
        loadedFromKeychain = true
        if let data = try? JSONEncoder().encode(session) {
            keychain.save(data, key: Self.keychainKey)
        }
    }

    func clear() {
        cached = nil
        loadedFromKeychain = true
        refreshTask?.cancel()
        refreshTask = nil
        keychain.delete(key: Self.keychainKey)
    }

    // MARK: Access token

    /// A token safe to send right now — refreshed first if near expiry.
    func validAccessToken() async throws -> String {
        guard let session = current else { throw APIError.notSignedIn }
        guard session.needsRefresh else { return session.accessToken }
        return try await refresh().accessToken
    }

    /// Force-refresh (used by the transport's 401-retry). Single-flight.
    @discardableResult
    func refresh() async throws -> Session {
        if let inFlight = refreshTask {
            return try await inFlight.value
        }
        guard let session = current else { throw APIError.notSignedIn }

        let task = Task { [gotrue] in
            let dto = try await gotrue.refresh(refreshToken: session.refreshToken)
            return Session(dto: dto)
        }
        refreshTask = task
        defer { refreshTask = nil }

        do {
            var refreshed = try await task.value
            // GoTrue token responses may omit the user object; keep ours.
            refreshed.userID = refreshed.userID ?? session.userID
            store(refreshed)
            return refreshed
        } catch let error as APIError where error.isUnauthorized || isBadRefreshToken(error) {
            // Refresh token invalid/rotated away — the session is dead.
            clear()
            throw APIError.notSignedIn
        }
    }

    private func isBadRefreshToken(_ error: APIError) -> Bool {
        if case .server(let status, let code, _) = error {
            return status == 400 && code.contains("refresh_token")
        }
        return false
    }
}
