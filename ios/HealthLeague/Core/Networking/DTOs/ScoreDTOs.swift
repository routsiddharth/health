import Foundation

// B3 scoring contract — GET /scores/today, GET /scores?from&to.

/// `GET /scores/today` response.
struct ScoresTodayDTO: Decodable, Sendable {
    var localDate: String
    /// Null when the day has no scoreable events yet.
    var aura: AuraTodayDTO?
    var categories: [CategoryScoreDTO]
}

struct AuraTodayDTO: Decodable, Sendable {
    /// 0–1000.
    var score: Int
    /// Null when yesterday has no aura.
    var deltaFromYesterday: Int?
    /// category → 0–100 score.
    var breakdown: [String: Int]
}

struct CategoryScoreDTO: Decodable, Sendable {
    /// sleep | activity | recovery | diet | screen.
    var category: String
    var rawValue: Double
    var baseline: Double?
    var score: Int
    var isCapped: Bool
}

/// `GET /scores` response.
struct ScoresRangeDTO: Decodable, Sendable {
    var from: String
    var to: String
    var days: [ScoreDayDTO]
}

struct ScoreDayDTO: Decodable, Sendable {
    var localDate: String
    var aura: AuraDayDTO?
    var categories: [CategoryScoreDTO]
}

struct AuraDayDTO: Decodable, Sendable {
    var score: Int
    var breakdown: [String: Int]
}
