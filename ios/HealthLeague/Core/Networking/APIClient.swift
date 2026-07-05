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
                DuelSummary(id: "duel-1", opponent: Self.jordan, myScore: 847, opponentScore: 812, kickerLine: "Day 3 of 7 · pride only"),
            ],
            suggestedRivals: [
                RivalSuggestion(id: "mika", person: Self.mika, reason: "Also on Apple Health"),
                RivalSuggestion(id: "sara", person: Self.sara, reason: "2 mutual circles"),
                RivalSuggestion(id: "theo", person: Self.theo, reason: "Beat you last season"),
            ],
            circles: [
                CircleSummary(id: "circle-1", name: "Recovery Club", rank: 1, delta: 2, memberCount: 5,
                              memberHues: [214, 40, 150, 320, 210], leadOrGap: 332, totalScore: 5942),
            ]
        )
    }

    func duelDetail(challengeID: String) async throws -> DuelDetailVM {
        try await Task.sleep(for: latency)
        return DuelDetailVM(
            challengeID: challengeID,
            me: PersonRef(id: "me", name: "You", handle: nil, hue: 214),
            opponent: Self.jordan,
            kickerLine: "Day 3 of 7 · pride only",
            myScore: 847, opponentScore: 812,
            series: [12, 28, 20, 35],
            categories: [
                .init(name: "Sleep", mine: 92, theirs: 80, winning: true),
                .init(name: "Activity", mine: 78, theirs: 88, winning: false),
                .init(name: "Recovery", mine: 84, theirs: 72, winning: true),
                .init(name: "Diet", mine: 71, theirs: 64, winning: true),
                .init(name: "Screen time", mine: 63, theirs: 79, winning: false),
            ],
            canChat: true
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
