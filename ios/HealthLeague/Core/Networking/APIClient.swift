import Foundation

/// The app's data boundary. V1 runs entirely against `MockAPIClient`;
/// the live Supabase-backed client swaps in later touching only DI wiring.
protocol APIClient: Sendable {
    func todaySnapshot() async throws -> TodaySnapshot
    func sleepDetail() async throws -> SleepDetail
    func duelState() async throws -> DuelState
    func chatThread() async throws -> ChatThread
    func circleStandings() async throws -> CircleStandings
    func profile() async throws -> UserProfile
    func trophyCase() async throws -> TrophyCase
    func weeklyRecap() async throws -> WeeklyRecap
    func inviteInfo() async throws -> InviteInfo
}

/// Contract-shaped seed data, mirrored 1:1 from the Aura prototype.
struct MockAPIClient: APIClient {
    /// Simulated fetch latency, enough to exercise loading states without
    /// slowing iteration.
    var latency: Duration = .milliseconds(120)

    func todaySnapshot() async throws -> TodaySnapshot {
        try await Task.sleep(for: latency)
        return TodaySnapshot(
            greeting: "Good morning, Maya.",
            dateLine: "Wednesday · Jul 2",
            sourcesLine: "Apple Health · WHOOP · synced 9:12",
            aura: 847,
            deltaFromYesterday: 32,
            duelLine: "you lead Jordan by 35",
            metrics: [
                .init(kind: .sleep, value: 92),
                .init(kind: .move, value: 78),
                .init(kind: .recovery, value: 84),
                .init(kind: .diet, value: 71),
                .init(kind: .screen, value: 63),
            ],
            timeline: [
                .init(time: "6:48 AM", emoji: "🌙", title: "Woke rested",
                      detail: "Deep sleep up 12 min · tap for detail", value: "7h 42m",
                      destination: .sleep),
                .init(time: "8:15 AM", emoji: "🚶", title: "Morning walk",
                      detail: "Zone 2 · 34 min", value: "3.1 mi"),
                .init(time: "1:10 PM", emoji: "🥗", title: "Lunch photo",
                      detail: "Tap to snap a plate", value: "+ log",
                      destination: .meal),
            ]
        )
    }

    func sleepDetail() async throws -> SleepDetail {
        try await Task.sleep(for: latency)
        return SleepDetail(
            score: 92,
            durationLine: "Sleep score · 7h 42m",
            lastSevenNights: [0.58, 0.71, 0.52, 0.80, 0.66, 0.74, 0.96],
            deepSleep: "1h 34m",
            rem: "2h 05m",
            restingHR: "52 bpm",
            comparison: "🌙 You beat Jordan on Sleep by +12 today"
        )
    }

    func duelState() async throws -> DuelState {
        try await Task.sleep(for: latency)
        return DuelState(
            opponentName: "Jordan",
            opponentInitial: "J",
            opponentPalette: .periwinkle,
            kickerLine: "Day 3 of 7 · pride only",
            myScore: 847,
            opponentScore: 812,
            categories: [
                .init(name: "Sleep", mine: 92, theirs: 80, winning: true),
                .init(name: "Activity", mine: 78, theirs: 88, winning: false),
                .init(name: "Recovery", mine: 84, theirs: 72, winning: true),
                .init(name: "Diet", mine: 71, theirs: 64, winning: true),
                .init(name: "Screen time", mine: 63, theirs: 79, winning: false),
            ],
            unreadLine: "Jordan sent a message"
        )
    }

    func chatThread() async throws -> ChatThread {
        try await Task.sleep(for: latency)
        return ChatThread(
            highlightEmoji: "🌙",
            highlightTitle: "You won Sleep · +12",
            highlightSub: "Auto-highlight · 7:02 AM",
            messages: [
                .init(sender: .them, text: "no way you beat me on sleep again 😤"),
                .init(sender: .me, text: "8 hours. every night. stay mad"),
                .init(sender: .them, text: "recovery rematch this weekend?"),
                .init(sender: .system, text: "Comeback alert — Jordan closed the gap to 35"),
            ]
        )
    }

    func circleStandings() async throws -> CircleStandings {
        try await Task.sleep(for: latency)
        return CircleStandings(
            clubLine: "Recovery Club · week 14",
            thisWeek: [
                .init(rank: 1, initial: "M", name: "You", subtitle: "12-day streak · best sleep",
                      score: "5,942", isMe: true, palette: .terra),
                .init(rank: 2, initial: "J", name: "Jordan", subtitle: "On a comeback",
                      score: "5,610", palette: .periwinkle),
                .init(rank: 3, initial: "K", name: "Mika", subtitle: "Longest move streak",
                      score: "5,488", palette: .sage),
                .init(rank: 4, initial: "S", name: "Sara", subtitle: "Rest day",
                      score: "5,201", palette: .rose),
                .init(rank: 5, initial: "T", name: "Theo", subtitle: "New this week",
                      score: "4,930", palette: .gold),
            ],
            allTime: [
                .init(rank: 1, initial: "J", name: "Jordan", subtitle: "3 seasons · 21 duels",
                      score: "84,210", palette: .periwinkle),
                .init(rank: 2, initial: "M", name: "You", subtitle: "23 duels won · 14 trophies",
                      score: "82,940", isMe: true, palette: .terra),
                .init(rank: 3, initial: "K", name: "Mika", subtitle: "Move machine",
                      score: "79,110", palette: .sage),
                .init(rank: 4, initial: "S", name: "Sara", subtitle: "Most improved",
                      score: "71,300", palette: .rose),
                .init(rank: 5, initial: "T", name: "Theo", subtitle: "Rookie season",
                      score: "38,020", palette: .gold),
            ]
        )
    }

    func profile() async throws -> UserProfile {
        try await Task.sleep(for: latency)
        return UserProfile(
            name: "Maya Chen",
            initial: "M",
            clubLine: "Recovery Club · Rank #1",
            streak: 12,
            duelsWon: 23,
            trophies: 14,
            trophyProgress: "14 of 30",
            sourcesActive: "3 active"
        )
    }

    func trophyCase() async throws -> TrophyCase {
        try await Task.sleep(for: latency)
        return TrophyCase(
            streakLine: "12-day streak · your longest yet",
            unlockedLine: "14 of 30 unlocked",
            trophies: [
                .init(emoji: "🏆", name: "Duel Winner", isNew: true),
                .init(emoji: "🌙", name: "Sleep King"),
                .init(emoji: "⚡", name: "Comeback", isNew: true),
                .init(emoji: "🥗", name: "Clean Week"),
                .init(emoji: "🥇", name: "Champion", isLocked: true),
                .init(emoji: "💎", name: "Perfect Week", isLocked: true),
                .init(emoji: "📵", name: "Log Off"),
                .init(emoji: "🐉", name: "100 Days", isLocked: true),
                .init(emoji: "👑", name: "Season MVP", isLocked: true),
            ]
        )
    }

    func weeklyRecap() async throws -> WeeklyRecap {
        try await Task.sleep(for: latency)
        return WeeklyRecap(
            kicker: "Week 14 · privacy-safe",
            headline: "You out-rested\nthe whole circle.",
            stats: [
                .init(value: "5,942", label: "Weekly aura"),
                .init(value: "#1", label: "Circle rank"),
                .init(value: "7h 41m", label: "Avg sleep"),
                .init(value: "12", label: "Day streak"),
            ]
        )
    }

    func inviteInfo() async throws -> InviteInfo {
        try await Task.sleep(for: latency)
        return InviteInfo(
            link: "aura.app/m/maya-4f2",
            contacts: [
                .init(initial: "A", name: "Alex Rivera", subtitle: "Also uses Apple Health",
                      palette: .lavender),
                .init(initial: "P", name: "Priya N.", subtitle: "In 2 mutual circles",
                      palette: .gold),
            ]
        )
    }
}
