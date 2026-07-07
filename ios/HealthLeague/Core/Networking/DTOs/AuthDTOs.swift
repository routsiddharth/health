import Foundation

// DTOs mirror backend/contracts/openapi.yaml 1:1 (snake_case on the wire,
// camelCase here via HLJSON's key strategy). Locked by DTOFixtureTests
// decoding backend/contracts/fixtures/*.json.

/// `POST /auth/apple` request body.
struct AppleSignInRequestDTO: Encodable, Sendable {
    var identityToken: String
    var nonce: String?
    var givenName: String?
    var familyName: String?
}

/// `POST /auth/apple` 200 response.
struct SessionResponseDTO: Decodable, Sendable {
    var session: SessionDTO
    var user: UserDTO
}

struct SessionDTO: Decodable, Sendable {
    var accessToken: String
    var refreshToken: String
    /// Unix SECONDS (not ms, not ISO).
    var expiresAt: Int
    var tokenType: String
}

/// Full `public.users` row — `/auth/apple`, `GET /me`, `PATCH /me`.
struct UserDTO: Decodable, Sendable {
    var id: UUID
    var appleSub: String?
    var displayName: String?
    var avatarUrl: String?
    var handle: String
    var timezone: String
    var settings: JSONValue?
    /// Identity color (0–360) — not health data. Drives `Orb` everywhere.
    var orbHue: Double?
    var createdAt: String
    var updatedAt: String
}

/// `PATCH /me` body — only these five keys are accepted by the handler.
struct UserPatchDTO: Encodable, Sendable {
    var displayName: String?
    var avatarUrl: String?
    var handle: String?
    var timezone: String?
    var orbHue: Int?
}

/// GoTrue token/signup responses (`/auth/v1/token`, `/auth/v1/signup`).
/// Shape differs from the app's `/auth/apple` envelope.
struct GoTrueSessionDTO: Decodable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresIn: Int
    /// Unix seconds; present on current GoTrue but treated as optional.
    var expiresAt: Int?
    var tokenType: String
    var user: GoTrueUserDTO?
}

struct GoTrueUserDTO: Decodable, Sendable {
    var id: UUID
}
