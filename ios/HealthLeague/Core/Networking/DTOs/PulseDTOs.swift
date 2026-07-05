import Foundation

// Stage 2 contract — the Pulse feed (arena-pulse-plan.md §6.1, §9).

/// A post as it appears in the feed / detail — `GET /pulse`, `POST /pulse`,
/// `POST/DELETE .../reactions`.
struct PulsePostDTO: Decodable, Sendable {
    var id: UUID
    var author: UserPublicDTO
    var kind: String
    var body: String?
    /// Server-assembled, redacted numbers only (§7) — shape depends on kind.
    var snapshot: JSONValue?
    var mediaUrl: String?
    var visibility: String
    var leagueId: UUID?
    var createdAt: String
    var reactions: [String: Int]
    var myReactions: [String]
}

struct PulseFeedDTO: Decodable, Sendable {
    var items: [PulsePostDTO]
    var nextCursor: String?
}

/// `GET /pulse/{id}` — the post plus its reactor list.
struct PulsePostDetailDTO: Decodable, Sendable {
    var id: UUID
    var author: UserPublicDTO
    var kind: String
    var body: String?
    var snapshot: JSONValue?
    var mediaUrl: String?
    var visibility: String
    var leagueId: UUID?
    var createdAt: String
    var reactions: [String: Int]
    var myReactions: [String]
    var reactedBy: [PulseReactorDTO]
}

struct PulseReactorDTO: Decodable, Sendable {
    var user: UserPublicDTO
    var kind: String
    var createdAt: String
}

/// `POST /pulse` request body — server fills numbers for metric kinds.
struct CreatePostRequestDTO: Encodable, Sendable {
    var kind: String
    var body: String?
    var visibility: String?
    var leagueId: String?
    var mediaUrl: String?
    var category: String?
    var challengeId: String?
    var trophyKind: String?
}
