import Foundation

// B5 contract — leagues, standings, recap, profile stats, trophies.

/// `GET /leagues` item.
struct LeagueDTO: Decodable, Sendable {
    var id: UUID
    var name: String
    var type: String
    var memberCount: Int?
    /// Stage 1 additions (arena-pulse-plan.md §6.2) — `nil` on older cached
    /// shapes, not just absent-by-design.
    var memberAvatars: [UserPublicDTO]?
    var me: LeagueMeDTO?
}

struct LeagueMeDTO: Decodable, Sendable {
    var rank: Int
    var delta: Int
    var points: Int
    var leadOrGap: Int
}

/// `GET /leagues/{id}/standings` response.
struct StandingsResponseDTO: Decodable, Sendable {
    var league: StandingsLeagueDTO
    var season: StandingsSeasonDTO
    /// Scored days this season, oldest first — x-axis for row `series`.
    var seriesDays: [String]?
    var thisWeek: [StandingRowDTO]
    var allTime: [StandingRowDTO]
}

struct StandingsLeagueDTO: Decodable, Sendable {
    var id: UUID
    var name: String
}

struct StandingsSeasonDTO: Decodable, Sendable {
    var id: UUID
    var startsAt: String
    var endsAt: String
    var weekNumber: Int
}

struct StandingRowDTO: Decodable, Sendable {
    var rank: Int
    var user: UserPublicDTO
    var points: Int
    var wins: Int?
    var losses: Int?
    var streak: Int?
    var isMe: Bool
    /// Cumulative aura per scored day — this_week rows only.
    var series: [Int]?
}

/// `GET /seasons/{id}/recap` response.
struct RecapDTO: Decodable, Sendable {
    var seasonId: UUID
    var leagueName: String?
    var weekNumber: Int
    var me: RecapMeDTO
}

struct RecapMeDTO: Decodable, Sendable {
    var auraTotal: Int
    var rank: Int?
    var streakDays: Int
    var avgSleepSeconds: Int?
}

/// `GET /me/recap` response — the personal weekly recap, never gated
/// behind circle membership (arena-pulse-plan.md §12 fix).
struct MyRecapDTO: Decodable, Sendable {
    var weeksAgo: Int
    var weekNumber: Int
    var startsAt: String
    var endsAt: String
    var hasEarlier: Bool
    var me: MyRecapStatsDTO
}

struct MyRecapStatsDTO: Decodable, Sendable {
    var auraTotal: Int
    var rank: Int?
    var leagueName: String?
    var streakDays: Int
    var avgSleepSeconds: Int?
    var duelsWon: Int
    var bestDay: Int
    var activeDays: Int
}

/// `GET /me/stats` response.
struct MeStatsDTO: Decodable, Sendable {
    var streak: Int
    var duelsWon: Int
    var trophiesCount: Int
    var trophyCatalogSize: Int
    var sourcesActive: Int
}

/// `GET /me/trophies` response.
struct TrophiesResponseDTO: Decodable, Sendable {
    var catalog: [String]
    var earned: [EarnedTrophyDTO]
}

struct EarnedTrophyDTO: Decodable, Sendable {
    var kind: String
    var awardedAt: String
}
