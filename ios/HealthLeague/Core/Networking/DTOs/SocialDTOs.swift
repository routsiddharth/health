import Foundation

// B4 social contract — invites, friends, challenges.

/// The only projection of another user the API ever returns (§9).
struct UserPublicDTO: Decodable, Sendable {
    var id: UUID?
    var displayName: String?
    var handle: String?
    var avatarUrl: String?
    var orbHue: Double?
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
    /// Cumulative per-day totals for the gap sparkline (Stage 1).
    var series: [ChallengeSeriesPointDTO]?
    /// Per-day, per-category points for both sides — the permanent rivalry's
    /// full head-to-head history (oldest first). `a`/`b` map category → points.
    var daily: [ChallengeDailyPointDTO]?
}

struct ChallengeDailyPointDTO: Decodable, Sendable {
    var localDate: String
    var a: [String: Int]
    var b: [String: Int]
}

struct ChallengeSeriesPointDTO: Decodable, Sendable {
    var localDate: String
    var aCumulative: Int
    var bCumulative: Int
    var gap: Int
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

// MARK: - People (Stage 1: friends, requests, suggestions)

/// `GET /friends` row.
struct FriendRowDTO: Decodable, Sendable {
    var id: UUID
    var status: String
    /// Which side of a pending edge the caller is on.
    var direction: String?
    var since: String
    var friend: UserPublicDTO?
}

/// `GET /rivals/suggested` row.
struct SuggestedRivalDTO: Decodable, Sendable {
    var user: UserPublicDTO
    var reason: String
}

// MARK: - Duel chat

/// One message in a duel's chat thread — `GET/POST /challenges/{id}/messages`.
struct DuelMessageDTO: Decodable, Sendable {
    var id: UUID
    var challengeId: UUID
    var senderId: UUID
    var body: String
    var createdAt: String
}

/// `GET /challenges/{id}/messages` envelope.
struct DuelMessagesResponseDTO: Decodable, Sendable {
    var messages: [DuelMessageDTO]
}
