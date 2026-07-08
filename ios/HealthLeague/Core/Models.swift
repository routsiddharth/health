import SwiftUI

// MARK: - Metrics

enum MetricKind: String, Codable, CaseIterable, Identifiable {
    case sleep, move, recovery, diet, screen

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sleep: "Sleep"
        case .move: "Move"
        case .recovery: "Recov"
        case .diet: "Diet"
        case .screen: "Screen"
        }
    }

    var color: Color {
        switch self {
        case .sleep: Aura.sleep
        case .move: Aura.move
        case .recovery: Aura.recovery
        case .diet: Aura.diet
        case .screen: Aura.screen
        }
    }
}

struct MetricScore: Identifiable, Hashable {
    var kind: MetricKind
    var value: Int
    var id: MetricKind { kind }
}

extension MetricKind {
    /// The backend scoring-category string for this dimension.
    var category: String {
        switch self {
        case .sleep: "sleep"
        case .move: "activity"
        case .recovery: "recovery"
        case .diet: "diet"
        case .screen: "screen"
        }
    }

    /// Duel-dimension display name ("Activity", not the terse "Move").
    var duelName: String {
        switch self {
        case .sleep: "Sleep"
        case .move: "Activity"
        case .recovery: "Recovery"
        case .diet: "Diet"
        case .screen: "Screen"
        }
    }

    init?(category: String) {
        switch category {
        case "sleep": self = .sleep
        case "activity": self = .move
        case "recovery": self = .recovery
        case "diet": self = .diet
        case "screen": self = .screen
        default: return nil
        }
    }
}

// MARK: - Today

struct TodaySnapshot {
    var greeting: String
    var dateLine: String
    var sourcesLine: String
    var aura: Int
    var deltaFromYesterday: Int
    var duelLine: String?          // "you lead Jordan by 35"
    /// Set alongside `duelLine` — lets Today's jump-to-duel button push
    /// straight to the battlefront instead of just switching tabs.
    var activeChallengeID: String?
    var metrics: [MetricScore]
    var timeline: [TimelineEntry]
}

struct TimelineEntry: Identifiable {
    enum Destination { case sleep, meal, none }

    let id = UUID()
    var time: String
    var emoji: String
    var title: String
    var detail: String
    var value: String
    var destination: Destination = .none
}

struct SleepDetail {
    var score: Int
    var durationLine: String       // "Sleep score · 7h 42m"
    var lastSevenNights: [Double]  // 0–1 bar heights
    var deepSleep: String
    var rem: String
    var restingHR: String
    var comparison: String         // "You beat Jordan on Sleep by +12 today"
}

// MARK: - Duel

struct DuelCategory: Identifiable {
    let id = UUID()
    var name: String
    var mine: Int
    var theirs: Int
    var winning: Bool
}

struct ChatMessage: Identifiable, Equatable {
    enum Sender { case me, them, system }

    /// Server message UUID (as a string) for real messages; a `local-…` id for
    /// optimistic sends. Stable so polling can merge without duplicating.
    var id: String
    var sender: Sender
    var text: String
    /// When the server recorded it — `nil` for optimistic/system entries, which
    /// sort to the end/start respectively.
    var sentAt: Date? = nil
}

/// The auto-highlight card at the top of a duel thread ("You won Sleep · +12").
struct ChatHighlight: Equatable {
    var emoji: String
    var title: String
    var sub: String
}

struct ChatThread {
    var opponent: PersonRef
    var dayLine: String            // "dueling · day 3 of 7"
    var highlight: ChatHighlight?
    var messages: [ChatMessage]
}

// MARK: - Circle

struct CircleMember: Identifiable {
    let id = UUID()
    var rank: Int
    var initial: String
    var name: String
    var subtitle: String
    var score: String
    var isMe: Bool = false
    /// Identity hue for the member's orb.
    var hue: Double
    /// Cumulative aura per scored day this week — the race chart line.
    var series: [Double] = []
    /// Rank change since the last recompute — `nil` when unknown (e.g. mock
    /// data / a first-ever standings row). Drives `MovementBadge`.
    var delta: Int? = nil
}

struct CircleStandings {
    var clubLine: String           // "Recovery Club · week 14"
    /// Weekday tick labels for the race chart ("M","T",…), oldest first.
    var dayLabels: [String]
    var thisWeek: [CircleMember]
    var allTime: [CircleMember]
}

// MARK: - Profile / trophies / recap

struct UserProfile {
    var name: String
    var initial: String
    var orbHue: Double = 214
    /// "Recovery Club · Rank #1" — `nil` when not in a circle. Circles are
    /// optional, not load-bearing, so absence stays silent rather than
    /// announcing itself (no "No circle yet").
    var clubLine: String?
    var streak: Int
    var duelsWon: Int
    var trophies: Int
    var trophyProgress: String     // "14 of 30"
    var sourcesActive: String      // "3 active"
    /// 30-day aura trend, oldest first — feeds the You `Sparkline`.
    var trend: [Double] = []
    var trendLine: String = ""     // "↗ +14%"
}

struct Trophy: Identifiable {
    let id = UUID()
    var emoji: String
    var name: String
    var isNew: Bool = false
    var isLocked: Bool = false
}

struct TrophyCase {
    var streakLine: String         // "12-day streak · your longest yet"
    var unlockedLine: String       // "14 of 30 unlocked"
    var trophies: [Trophy]
}

/// The personal weekly recap (arena-pulse-plan.md §12 fix) — always
/// viewable, never gated behind circle membership. `rank`/`leagueName` are
/// bonus data that only ever appear for the current week.
struct WeeklyRecap {
    var weeksAgo: Int
    var weekRangeLabel: String     // "JUL 2 – JUL 8"
    var hasEarlier: Bool
    var headline: String           // "Building momentum."
    var auraTotal: Int
    var streakDays: Int
    var avgSleepLabel: String      // "7h 41m" or "—"
    /// Universal stats — everyone with any data has these, so they always
    /// render (never circle-gated, unlike `rank`).
    var duelsWon: Int
    var bestDay: Int               // highest single-day aura this week
    var activeDays: Int            // days scored this week (0–7)
    var rank: Int?
    var leagueName: String?
    var orbHue: Double
}

// MARK: - Invite

struct InviteContact: Identifiable {
    let id = UUID()
    var initial: String
    var name: String
    var subtitle: String
    /// Identity hue for the contact's orb (derived — contacts aren't users yet).
    var hue: Double
}

struct InviteInfo {
    var link: String
    var contacts: [InviteContact]
}

// MARK: - Meal

struct MealAnalysis {
    var items: [String]
    var kcal: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    var detectionLine: String      // "✨ Detected in 0.4s"
    var isStubbed: Bool
}

// MARK: - Data sources (Connect screen)

struct DataSource: Identifiable {
    enum Status { case synced, toggleable(Bool), comingSoon }

    let id = UUID()
    var emoji: String
    var name: String
    var subtitle: String
    var tint: Color
    var status: Status
}

// MARK: - A person, identity-orb driven (Arena rivals, People rows, Pulse
// authors/reactors) — the shared shape for anywhere aura-orb.js-style
// identity appears (arena-pulse-plan.md §3).

struct PersonRef: Identifiable, Hashable {
    var id: String
    var name: String
    var handle: String?
    var hue: Double
}

// MARK: - Arena (arena-pulse-plan.md §4.1)

struct ArenaOverview {
    var activeDuels: [DuelSummary]
    var suggestedRivals: [RivalSuggestion]
    var circles: [CircleSummary]
}

struct DuelSummary: Identifiable {
    var id: String   // challenge id
    var opponent: PersonRef
    var myScore: Int
    var opponentScore: Int
    var kickerLine: String   // "Day 3 of 7"
}

struct RivalSuggestion: Identifiable {
    var id: String   // user id
    var person: PersonRef
    var reason: String
}

struct CircleSummary: Identifiable {
    var id: String   // league id
    var name: String
    var rank: Int?
    var delta: Int
    var memberCount: Int
    var memberHues: [Double]
    var leadOrGap: Int?
    var totalScore: Int?
}

// MARK: - Duel detail (permanent rivalry — arena-pulse-plan.md §4.3)

struct DuelDetailVM {
    var challengeID: String
    var me: PersonRef
    var opponent: PersonRef
    var canChat: Bool
    /// Daily head-to-head history, oldest → newest. Aura is a daily score, so
    /// each point is one day; the detail view slices this by range (W/M/3M/6M),
    /// scrubs within it, and steps day by day.
    var history: [DuelDayPoint]
}

struct DuelDayPoint: Identifiable, Equatable {
    var date: Date
    var mineAura: Int
    var theirsAura: Int
    var mineByDimension: [MetricKind: Int]     // 0–100 per dimension
    var theirsByDimension: [MetricKind: Int]
    var id: Date { date }
}

/// Apple-style range selector for the rivalry graph — how far back the
/// side-by-side history reaches.
enum DuelRange: Int, CaseIterable, Identifiable {
    case week, month, threeMonths, sixMonths
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .week: "W"
        case .month: "M"
        case .threeMonths: "3M"
        case .sixMonths: "6M"
        }
    }
    var days: Int {
        switch self {
        case .week: 7
        case .month: 30
        case .threeMonths: 90
        case .sixMonths: 180
        }
    }
}

// MARK: - Circle detail (arena-pulse-plan.md §4.2) — reuses CircleStandings/
// CircleMember; movement delta is the only addition.

// MARK: - People (arena-pulse-plan.md §4.8)

struct PeopleList {
    var friends: [FriendRow]
    var incomingRequests: [FriendRequestRow]
    var outgoingRequests: [FriendRequestRow]
    var suggestions: [RivalSuggestion]
    var inviteLink: String
}

struct FriendRow: Identifiable {
    var id: String
    var person: PersonRef
    var subtitle: String
    var isDueling: Bool
}

struct FriendRequestRow: Identifiable {
    var id: String   // friend edge id
    var person: PersonRef
}

// MARK: - Pulse (arena-pulse-plan.md §4.4, §4.8)

struct PulseFeedVM {
    var posts: [PulsePostVM]
    var nextCursor: String?
}

struct DuelMiniVM {
    var challengeID: String
    var myScore: Int
    var opponentName: String
    var opponentScore: Int
    var gap: Int
}

struct PulsePostVM: Identifiable {
    var id: String
    var author: PersonRef
    var relativeTime: String
    var kind: String   // aura, category, duel, trophy, streak, text
    var body: String?
    /// "aura" or a category name — drives the metric block's accent color.
    var metricLabel: String?
    var metricValue: Int?
    var sparkline: [Double]?
    var duelMini: DuelMiniVM?
    var trophyEmoji: String?
    var trophyName: String?
    var reactions: [String: Int]
    var myReactions: [String]
    var isMine: Bool
}

struct PostDetailVM {
    var post: PulsePostVM
    var reactedBy: [(person: PersonRef, kind: String)]
}

// MARK: - Compose (arena-pulse-plan.md §4.8)

struct MomentOption: Identifiable {
    var id: String   // "aura" | "category:<name>" | "streak" | "duel:<id>"
    var icon: String
    var title: String
    var valueLine: String
    var kind: String
    var category: String?
    var challengeID: String?
}
