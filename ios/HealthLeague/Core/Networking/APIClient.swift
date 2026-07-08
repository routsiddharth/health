import Foundation
import SwiftUI

/// The app's data boundary. V1 runs entirely against `MockAPIClient`;
/// the live Supabase-backed client swaps in later touching only DI wiring.
protocol APIClient: Sendable {
    func todaySnapshot() async throws -> TodaySnapshot
    func sleepDetail() async throws -> SleepDetail
    /// One-time load: opponent + day line + auto-highlight + initial messages.
    func chatThread(challengeID: String) async throws -> ChatThread
    /// Light poll: just the thread's messages, oldest first.
    func chatMessages(challengeID: String) async throws -> [ChatMessage]
    /// Send a message; returns the persisted message.
    func sendChatMessage(challengeID: String, body: String) async throws -> ChatMessage
    func circleStandings() async throws -> CircleStandings
    func profile() async throws -> UserProfile
    func updateOrbHue(_ hue: Int) async throws
    func connections() async throws -> [DataSource]
    func setSourceConnected(_ source: String, connected: Bool) async throws
    func deleteAccount() async throws
    func trophyCase() async throws -> TrophyCase
    /// Personal recap — `weeksAgo` 0 is the current in-progress week.
    func weeklyRecap(weeksAgo: Int) async throws -> WeeklyRecap
    func inviteInfo() async throws -> InviteInfo

    // MARK: Arena / People (Stage 1)

    func arenaOverview() async throws -> ArenaOverview
    func duelDetail(challengeID: String) async throws -> DuelDetailVM
    func circleDetail(leagueID: String) async throws -> CircleStandings
    func people() async throws -> PeopleList
    func searchUsers(_ query: String) async throws -> [PersonRef]
    func sendFriendRequest(userID: String) async throws
    func acceptFriend(id: String) async throws
    func declineFriend(id: String) async throws
    func challenge(userID: String) async throws -> String   // returns new challenge id
    func createCircle(name: String) async throws -> String  // returns new league id

    // MARK: Pulse (Stage 2)

    func pulseFeed(cursor: String?) async throws -> PulseFeedVM
    func postDetail(id: String) async throws -> PostDetailVM
    func createPost(
        kind: String, body: String?, visibility: String, leagueID: String?,
        category: String?, challengeID: String?, trophyKind: String?
    ) async throws -> PulsePostVM
    func react(postID: String, kind: String) async throws -> PulsePostVM
    func unreact(postID: String, kind: String) async throws -> PulsePostVM
    func reportPost(postID: String, reason: String) async throws
}

/// Contract-shaped seed data, mirrored 1:1 from the Aura prototype.
struct MockAPIClient: APIClient {
    /// Simulated fetch latency, enough to exercise loading states without
    /// slowing iteration.
    var latency: Duration = .milliseconds(120)
    /// `-screen <x> -empty` — any screenshot renders its zero-state variant
    /// (arena-pulse-plan.md §2) without a special build.
    var isEmpty: Bool = false

    func todaySnapshot() async throws -> TodaySnapshot {
        try await Task.sleep(for: latency)
        return TodaySnapshot(
            greeting: "Good morning, Maya.",
            dateLine: "Wednesday · Jul 2",
            sourcesLine: "Apple Health · WHOOP · synced 9:12",
            aura: 847,
            deltaFromYesterday: 32,
            duelLine: isEmpty ? nil : "you lead Jordan by 35",
            activeChallengeID: isEmpty ? nil : "duel-1",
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

    func chatThread(challengeID: String) async throws -> ChatThread {
        try await Task.sleep(for: latency)
        return ChatThread(
            opponent: Self.jordan,
            dayLine: "dueling · day 3 of 7",
            highlight: ChatHighlight(emoji: "🌙", title: "You won Sleep · +12", sub: "Auto-highlight"),
            messages: [
                ChatMessage(id: "m1", sender: .them, text: "no way you beat me on sleep again 😤"),
                ChatMessage(id: "m2", sender: .me, text: "8 hours. every night. stay mad"),
                ChatMessage(id: "m3", sender: .them, text: "recovery rematch this weekend?"),
                ChatMessage(id: "m4", sender: .system, text: "Comeback alert — Jordan closed the gap to 35"),
            ]
        )
    }

    func chatMessages(challengeID: String) async throws -> [ChatMessage] {
        try await chatThread(challengeID: challengeID).messages
    }

    func sendChatMessage(challengeID: String, body: String) async throws -> ChatMessage {
        try await Task.sleep(for: latency)
        return ChatMessage(id: "local-\(UUID().uuidString)", sender: .me, text: body, sentAt: Date())
    }

    func circleStandings() async throws -> CircleStandings {
        try await Task.sleep(for: latency)
        return CircleStandings(
            clubLine: "Recovery Club · week 14",
            dayLabels: ["M", "T", "W"],
            thisWeek: [
                .init(rank: 1, initial: "M", name: "You", subtitle: "12-day streak · best sleep",
                      score: "5,942", isMe: true, hue: 214, series: [812, 1660, 2497]),
                .init(rank: 2, initial: "J", name: "Jordan", subtitle: "On a comeback",
                      score: "5,610", hue: 40, series: [790, 1571, 2380]),
                .init(rank: 3, initial: "K", name: "Mika", subtitle: "Longest move streak",
                      score: "5,488", hue: 150, series: [845, 1502, 2361]),
                .init(rank: 4, initial: "S", name: "Sara", subtitle: "Rest day",
                      score: "5,201", hue: 320, series: [610, 1355, 2118]),
                .init(rank: 5, initial: "T", name: "Theo", subtitle: "New this week",
                      score: "4,930", hue: 210, series: [702, 1287, 2004]),
            ],
            allTime: [
                .init(rank: 1, initial: "J", name: "Jordan", subtitle: "3 seasons · 21 duels",
                      score: "84,210", hue: 40),
                .init(rank: 2, initial: "M", name: "You", subtitle: "23 duels won · 14 trophies",
                      score: "82,940", isMe: true, hue: 214),
                .init(rank: 3, initial: "K", name: "Mika", subtitle: "Move machine",
                      score: "79,110", hue: 150),
                .init(rank: 4, initial: "S", name: "Sara", subtitle: "Most improved",
                      score: "71,300", hue: 320),
                .init(rank: 5, initial: "T", name: "Theo", subtitle: "Rookie season",
                      score: "38,020", hue: 210),
            ]
        )
    }

    func profile() async throws -> UserProfile {
        try await Task.sleep(for: latency)
        return UserProfile(
            name: "Maya Chen",
            initial: "M",
            orbHue: 214,
            clubLine: "Recovery Club · Rank #1",
            streak: 12,
            duelsWon: 23,
            trophies: 14,
            trophyProgress: "14 of 30",
            sourcesActive: "3 active",
            trend: [720, 740, 705, 760, 780, 812, 800, 830, 847],
            trendLine: "↗ +14%"
        )
    }

    func updateOrbHue(_ hue: Int) async throws {
        try await Task.sleep(for: latency)
    }

    func connections() async throws -> [DataSource] {
        try await Task.sleep(for: latency)
        return [
            DataSource(emoji: "❤️", name: "Apple Health", subtitle: "Sleep, activity, heart, recovery", tint: Aura.SourceTint.appleHealth, status: .toggleable(true)),
            DataSource(emoji: "📱", name: "Screen Time", subtitle: "Daily digital load", tint: Aura.SourceTint.screenTime, status: .toggleable(!isEmpty)),
        ]
    }

    func setSourceConnected(_ source: String, connected: Bool) async throws {
        try await Task.sleep(for: latency)
    }

    func deleteAccount() async throws {
        try await Task.sleep(for: latency)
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

    func weeklyRecap(weeksAgo: Int) async throws -> WeeklyRecap {
        try await Task.sleep(for: latency)
        return WeeklyRecap(
            weeksAgo: weeksAgo,
            weekRangeLabel: weeksAgo == 0 ? "JUN 29 – JUL 5" : "JUN 22 – JUN 28",
            hasEarlier: weeksAgo < 3,
            headline: weeksAgo == 0 ? "12 days strong.\nThat's a real streak." : "A week in the books.",
            auraTotal: weeksAgo == 0 ? 5942 : 5410,
            streakDays: weeksAgo == 0 ? 12 : 5,
            avgSleepLabel: "7h 41m",
            duelsWon: weeksAgo == 0 ? 4 : 2,
            bestDay: weeksAgo == 0 ? 921 : 868,
            activeDays: weeksAgo == 0 ? 7 : 6,
            rank: (weeksAgo == 0 && !isEmpty) ? 1 : nil,
            leagueName: (weeksAgo == 0 && !isEmpty) ? "Recovery Club" : nil,
            orbHue: 214
        )
    }

    func inviteInfo() async throws -> InviteInfo {
        try await Task.sleep(for: latency)
        return InviteInfo(
            link: "aura.app/m/maya-4f2",
            contacts: [
                .init(initial: "A", name: "Alex Rivera", subtitle: "Also uses Apple Health",
                      hue: 255),
                .init(initial: "P", name: "Priya N.", subtitle: "In 2 mutual circles",
                      hue: 45),
            ]
        )
    }

    // MARK: Arena / People (Stage 1)

    private static let jordan = PersonRef(id: "jordan", name: "Jordan", handle: "jordan", hue: 40)
    private static let mika = PersonRef(id: "mika", name: "Mika", handle: "mika", hue: 150)
    private static let sara = PersonRef(id: "sara", name: "Sara", handle: "sara", hue: 320)
    private static let theo = PersonRef(id: "theo", name: "Theo", handle: "theo", hue: 210)

    func arenaOverview() async throws -> ArenaOverview {
        try await Task.sleep(for: latency)
        if isEmpty {
            return ArenaOverview(activeDuels: [], suggestedRivals: [], circles: [])
        }
        return ArenaOverview(
            activeDuels: [
                DuelSummary(id: "duel-1", opponent: Self.jordan, myScore: 847, opponentScore: 812, kickerLine: "Rivalry"),
            ],
            // Friends you're not currently dueling — Jordan is already a
            // duel, so only Mika (the other accepted friend) surfaces here.
            suggestedRivals: [
                RivalSuggestion(id: "mika", person: Self.mika, reason: "Friend · not dueling yet"),
            ],
            circles: [
                CircleSummary(id: "circle-1", name: "Recovery Club", rank: 1, delta: 2, memberCount: 5,
                              memberHues: [214, 40, 150, 320, 210], leadOrGap: 332, totalScore: 5942),
            ]
        )
    }

    func duelDetail(challengeID: String) async throws -> DuelDetailVM {
        try await Task.sleep(for: latency)

        let weights: [MetricKind: Double] = [.sleep: 0.25, .move: 0.25, .recovery: 0.20, .diet: 0.15, .screen: 0.15]
        func aura(_ scores: [MetricKind: Int]) -> Int {
            var weighted = 0.0, total = 0.0
            for (kind, weight) in weights where scores[kind] != nil {
                weighted += Double(scores[kind]!) * weight
                total += weight
            }
            return total > 0 ? Int((10 * weighted / total).rounded()) : 0
        }

        // Six months of deterministic, contested daily history — enough to
        // populate every range (W/M/3M/6M) with lead changes.
        let dayCount = 180
        let startOfToday = Calendar.current.startOfDay(for: Date())
        var history: [DuelDayPoint] = []
        for back in stride(from: dayCount - 1, through: 0, by: -1) {
            guard let date = Calendar.current.date(byAdding: .day, value: -back, to: startOfToday) else { continue }
            let t = Double(dayCount - 1 - back)   // 0 (oldest) … 179 (today)
            var mine: [MetricKind: Int] = [:]
            var theirs: [MetricKind: Int] = [:]
            for (index, kind) in MetricKind.allCases.enumerated() {
                let phase = Double(index) * 1.27
                let m = 74 + 15 * sin(t / 9 + phase) + 6 * sin(t / 2.3 + phase * 1.7)
                let o = 72 + 16 * sin(t / 11 + phase + 1.2) + 6 * cos(t / 3.1 + phase)
                mine[kind] = Int(max(20, min(99, m.rounded())))
                theirs[kind] = Int(max(20, min(99, o.rounded())))
            }
            history.append(DuelDayPoint(
                date: date, mineAura: aura(mine), theirsAura: aura(theirs),
                mineByDimension: mine, theirsByDimension: theirs
            ))
        }
        // Pin today's head-to-head so it lines up with the Arena card / Today.
        if let last = history.indices.last {
            let mine: [MetricKind: Int] = [.sleep: 92, .move: 76, .recovery: 90, .diet: 85, .screen: 79]
            let theirs: [MetricKind: Int] = [.sleep: 80, .move: 90, .recovery: 72, .diet: 78, .screen: 84]
            history[last] = DuelDayPoint(
                date: history[last].date,
                mineAura: aura(mine), theirsAura: aura(theirs),
                mineByDimension: mine, theirsByDimension: theirs
            )
        }

        return DuelDetailVM(
            challengeID: challengeID,
            me: PersonRef(id: "me", name: "You", handle: nil, hue: 214),
            opponent: Self.jordan,
            canChat: true,
            history: history
        )
    }

    func circleDetail(leagueID: String) async throws -> CircleStandings {
        try await circleStandings()
    }

    func people() async throws -> PeopleList {
        try await Task.sleep(for: latency)
        if isEmpty {
            return PeopleList(friends: [], incomingRequests: [], outgoingRequests: [], suggestions: [], inviteLink: "aura.app/m/maya-4f2")
        }
        return PeopleList(
            friends: [
                FriendRow(id: "f1", person: Self.jordan, subtitle: "Recovery Club · 12-day streak", isDueling: true),
                FriendRow(id: "f2", person: Self.mika, subtitle: "Recovery Club · longest move streak", isDueling: false),
            ],
            incomingRequests: [FriendRequestRow(id: "r1", person: Self.sara)],
            outgoingRequests: [FriendRequestRow(id: "r2", person: Self.theo)],
            suggestions: [RivalSuggestion(id: "theo", person: Self.theo, reason: "New this week")],
            inviteLink: "aura.app/m/maya-4f2"
        )
    }

    func searchUsers(_ query: String) async throws -> [PersonRef] {
        try await Task.sleep(for: latency)
        guard !query.isEmpty else { return [] }
        return [Self.jordan, Self.mika, Self.sara, Self.theo].filter {
            $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    func sendFriendRequest(userID: String) async throws {
        try await Task.sleep(for: latency)
    }

    func acceptFriend(id: String) async throws {
        try await Task.sleep(for: latency)
    }

    func declineFriend(id: String) async throws {
        try await Task.sleep(for: latency)
    }

    func challenge(userID: String) async throws -> String {
        try await Task.sleep(for: latency)
        return "duel-new"
    }

    func createCircle(name: String) async throws -> String {
        try await Task.sleep(for: latency)
        return "circle-new"
    }

    // MARK: Pulse (Stage 2)

    func pulseFeed(cursor: String?) async throws -> PulseFeedVM {
        try await Task.sleep(for: latency)
        if isEmpty {
            return PulseFeedVM(posts: [], nextCursor: nil)
        }
        return PulseFeedVM(
            posts: [
                PulsePostVM(
                    id: "post-1", author: PersonRef(id: "me", name: "Maya", handle: "maya", hue: 214),
                    relativeTime: "2h", kind: "aura", body: nil,
                    metricLabel: "aura", metricValue: 847, sparkline: [40, 55, 50, 70, 84],
                    duelMini: nil, trophyEmoji: nil, trophyName: nil,
                    reactions: ["fire": 3, "clap": 1], myReactions: [], isMine: true
                ),
                PulsePostVM(
                    id: "post-2", author: Self.jordan,
                    relativeTime: "5h", kind: "duel",
                    body: "closing the gap 👀",
                    metricLabel: nil, metricValue: nil, sparkline: nil,
                    duelMini: DuelMiniVM(challengeID: "duel-1", myScore: 812, opponentName: "You", opponentScore: 847, gap: -35),
                    trophyEmoji: nil, trophyName: nil,
                    reactions: ["muscle": 2], myReactions: ["muscle"], isMine: false
                ),
                PulsePostVM(
                    id: "post-3", author: Self.mika,
                    relativeTime: "1d", kind: "trophy", body: nil,
                    metricLabel: nil, metricValue: nil, sparkline: nil, duelMini: nil,
                    trophyEmoji: "🔥", trophyName: "Week Streak",
                    reactions: ["fire": 5, "clap": 2], myReactions: ["fire"], isMine: false
                ),
            ],
            nextCursor: nil
        )
    }

    func postDetail(id: String) async throws -> PostDetailVM {
        try await Task.sleep(for: latency)
        let feed = try await pulseFeed(cursor: nil)
        let post = feed.posts.first { $0.id == id } ?? feed.posts[0]
        return PostDetailVM(
            post: post,
            reactedBy: [(person: Self.jordan, kind: "fire"), (person: Self.mika, kind: "clap")]
        )
    }

    func createPost(
        kind: String, body: String?, visibility: String, leagueID: String?,
        category: String?, challengeID: String?, trophyKind: String?
    ) async throws -> PulsePostVM {
        try await Task.sleep(for: latency)
        return PulsePostVM(
            id: UUID().uuidString, author: PersonRef(id: "me", name: "Maya", handle: "maya", hue: 214),
            relativeTime: "now", kind: kind, body: body,
            metricLabel: kind == "aura" ? "aura" : nil, metricValue: kind == "aura" ? 847 : nil,
            sparkline: nil, duelMini: nil, trophyEmoji: nil, trophyName: nil,
            reactions: [:], myReactions: [], isMine: true
        )
    }

    func react(postID: String, kind: String) async throws -> PulsePostVM {
        try await Task.sleep(for: latency)
        return try await postDetail(id: postID).post
    }

    func unreact(postID: String, kind: String) async throws -> PulsePostVM {
        try await Task.sleep(for: latency)
        return try await postDetail(id: postID).post
    }

    func reportPost(postID: String, reason: String) async throws {
        try await Task.sleep(for: latency)
    }
}
