import Foundation

// B4 social contract — invites, friends, challenges.

/// The only projection of another user the API ever returns (§9).
struct UserPublicDTO: Decodable, Sendable {
    var id: UUID?
    var displayName: String?
    var handle: String?
    var avatarUrl: String?
}

/// Enriched challenge — GET /challenges, GET /challenges/{id}.
struct ChallengeDTO: Decodable, Sendable {
    var id: UUID
    var type: String
    var status: String
    var startsAt: String
    var endsAt: String
    var categories: [String]
    var winnerId: UUID?
    var a: UserPublicDTO
    var b: UserPublicDTO
    var totals: ChallengeTotalsDTO
    /// Latest scored day's per-category points for both sides.
    var today: [CategoryDuelDTO]
}

struct ChallengeTotalsDTO: Decodable, Sendable {
    var a: Int
    var b: Int
}

struct CategoryDuelDTO: Decodable, Sendable {
    var category: String
    var a: Int
    var b: Int
}

/// `POST /invites` response (row + shareable url).
struct InviteDTO: Decodable, Sendable {
    var id: UUID
    var code: String
    var inviterId: UUID
    var type: String
    var expiresAt: String
    var redeemedAt: String?
    var createdAt: String
    var url: String?
}

/// `GET /invites/{code}` unauth preview.
struct InvitePreviewDTO: Decodable, Sendable {
    var code: String
    var type: String
    var inviter: UserPublicDTO
    var expiresAt: String
    var redeemed: Bool
}
