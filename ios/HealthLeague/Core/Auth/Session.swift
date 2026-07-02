import Foundation

/// A Supabase session as held on-device. Persisted to the Keychain as JSON.
struct Session: Codable, Sendable {
    var accessToken: String
    var refreshToken: String
    /// Absolute expiry (server sends unix seconds).
    var expiresAt: Date
    var userID: UUID?

    /// Considered expiring when within this window — refresh proactively so
    /// requests never race the hard expiry.
    var needsRefresh: Bool {
        Date.now.addingTimeInterval(60) >= expiresAt
    }

    init(accessToken: String, refreshToken: String, expiresAt: Date, userID: UUID?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.userID = userID
    }

    /// From the app backend's `/auth/apple` response.
    init(dto: SessionDTO, userID: UUID?) {
        self.init(
            accessToken: dto.accessToken,
            refreshToken: dto.refreshToken,
            expiresAt: Date(timeIntervalSince1970: TimeInterval(dto.expiresAt)),
            userID: userID
        )
    }

    /// From a GoTrue token/signup response.
    init(dto: GoTrueSessionDTO) {
        let expiry = dto.expiresAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            ?? Date.now.addingTimeInterval(TimeInterval(dto.expiresIn))
        self.init(
            accessToken: dto.accessToken,
            refreshToken: dto.refreshToken,
            expiresAt: expiry,
            userID: dto.user?.id
        )
    }
}
