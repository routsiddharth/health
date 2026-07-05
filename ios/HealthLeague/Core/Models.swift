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

struct DuelState {
    var opponentName: String
    var opponentInitial: String
    var opponentPalette: AvatarPalette
    var kickerLine: String         // "Day 3 of 7 · pride only"
    var myScore: Int
    var opponentScore: Int
    var categories: [DuelCategory]
    var unreadLine: String         // "Jordan sent a message"
    /// False when live and no active challenge exists — DuelView shows the
    /// invite-a-rival empty state instead. Mock data is always true.
    var hasOpponent: Bool = true
}

struct DuelCategory: Identifiable {
    let id = UUID()
    var name: String
    var mine: Int
    var theirs: Int
    var winning: Bool
}

struct ChatMessage: Identifiable, Equatable {
    enum Sender { case me, them, system }

    let id = UUID()
    var sender: Sender
    var text: String
}

struct ChatThread {
    var highlightEmoji: String
    var highlightTitle: String
    var highlightSub: String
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
    var palette: AvatarPalette
    /// Rank change since the last recompute — `nil` when unknown (e.g. mock
    /// data / a first-ever standings row). Drives `MovementBadge`.
    var delta: Int? = nil
}

struct CircleStandings {
    var clubLine: String           // "Recovery Club · week 14"
    var thisWeek: [CircleMember]
    var allTime: [CircleMember]
}

// MARK: - Profile / trophies / recap

struct UserProfile {
    var name: String
    var initial: String
    var orbHue: Double = 214
    var clubLine: String           // "Recovery Club · Rank #1"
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

struct WeeklyRecap {
    var kicker: String             // "Week 14 · privacy-safe"
    var headline: String           // "You out-rested the whole circle."
    var stats: [StatStrip.Item]
}

// MARK: - Invite

struct InviteContact: Identifiable {
    let id = UUID()
    var initial: String
    var name: String
    var subtitle: String
    var palette: AvatarPalette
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
    var kickerLine: String   // "Day 3 of 7 · pride only"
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

// MARK: - Duel detail (arena-pulse-plan.md §4.3)

struct DuelDetailVM {
    var challengeID: String
    var me: PersonRef
    var opponent: PersonRef
    var kickerLine: String
    var myScore: Int
    var opponentScore: Int
    /// Cumulative gap per scored day, oldest first — feeds `Sparkline`.
    var series: [Double]
    var categories: [DuelCategory]
    var canChat: Bool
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
