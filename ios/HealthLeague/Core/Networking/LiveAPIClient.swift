import Foundation

/// The live `APIClient`. Composes real backend data where endpoints exist and
/// delegates everything else to the mock — this file is the single place that
/// says what's live vs mock.
///
/// Live (B0–B5): Today (profile/connections/timeline/scores/duel line),
/// sleep detail, duel, circle standings, profile, trophies, recap, invite
/// codes. Still mock BY DESIGN: chat (no messaging backend planned in §5)
/// and invite contact suggestions (no device-contacts access).
struct LiveAPIClient: APIClient {
    let backend: SupabaseBackend
    /// Contract-shaped seed data for the not-yet-live slices. Zero latency —
    /// the real requests set the pace.
    private let fallback = MockAPIClient(latency: .zero)

    func todaySnapshot() async throws -> TodaySnapshot {
        let today = Mapping.localDateString()
        // Window reaches back a day so last night's sleep (bucketed under
        // yesterday's local_date) can count toward today — see Mapping.
        let yesterday = Mapping.localDateString(
            Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now
        )
        async let user = backend.getMe()
        async let connections = backend.listConnections()
        async let timeline = backend.getTimeline(from: yesterday, to: today)
        async let scores = backend.getScoresToday()
        async let challenges = backend.listChallenges(status: "active")
        let mock = try await fallback.todaySnapshot()

        // Keep the server's "today" honest: scores bucket by profile
        // timezone, so sync it whenever the device disagrees (fresh signups
        // default to UTC; travellers drift).
        let profile = try await user
        if profile.timezone != TimeZone.current.identifier {
            let backend = self.backend
            Task {
                _ = try? await backend.patchMe(UserPatchDTO(timezone: TimeZone.current.identifier))
            }
        }

        var snapshot = try await Mapping.todaySnapshot(
            user: profile,
            connections: connections,
            timeline: timeline,
            scores: scores,
            fallback: mock
        )
        snapshot.duelLine = Mapping.duelLine(
            challenge: try await challenges.first, myID: profile.id
        )
        return snapshot
    }

    func sleepDetail() async throws -> SleepDetail {
        let today = Mapping.localDateString()
        let weekAgo = Mapping.localDateString(
            Calendar.current.date(byAdding: .day, value: -6, to: .now) ?? .now
        )
        let yesterday = Mapping.localDateString(
            Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now
        )
        async let range = backend.getScores(from: weekAgo, to: today)
        async let timeline = backend.getTimeline(from: yesterday, to: today)
        async let challenges = backend.listChallenges(status: "active")
        async let me = backend.getMe()
        let mock = try await fallback.sleepDetail()
        var detail = try await Mapping.sleepDetail(range: range, timeline: timeline, fallback: mock)
        detail.comparison = try await Mapping.sleepComparison(
            challenge: challenges.first, myID: me.id
        )
        return detail
    }

    func duelState() async throws -> DuelState {
        async let challenges = backend.listChallenges(status: "active")
        async let me = backend.getMe()
        return try await Mapping.duelState(challenge: challenges.first, myID: me.id)
    }

    func chatThread() async throws -> ChatThread {
        try await fallback.chatThread() // stays mock (no chat backend planned)
    }

    func circleStandings() async throws -> CircleStandings {
        guard let league = try await backend.listLeagues().first else {
            return CircleStandings(clubLine: "No circle yet", thisWeek: [], allTime: [])
        }
        return Mapping.circleStandings(try await backend.getStandings(leagueID: league.id))
    }

    func profile() async throws -> UserProfile {
        async let user = backend.getMe()
        async let stats = backend.getMeStats()
        async let leagues = backend.listLeagues()

        let league = try await leagues.first
        var myRank: Int?
        if let league {
            let standings = try? await backend.getStandings(leagueID: league.id)
            myRank = standings?.thisWeek.first { $0.isMe }?.rank
        }
        return try await Mapping.profile(user: user, stats: stats, league: league, myRank: myRank)
    }

    func trophyCase() async throws -> TrophyCase {
        async let trophies = backend.getMeTrophies()
        async let stats = backend.getMeStats()
        return try await Mapping.trophyCase(trophies, streak: stats.streak)
    }

    func weeklyRecap() async throws -> WeeklyRecap {
        guard let league = try await backend.listLeagues().first else {
            // No circle: recap is a league feature — reuse the empty shape.
            return WeeklyRecap(
                kicker: "No circle yet",
                headline: "Join a circle to get\nweekly recaps.",
                stats: []
            )
        }
        let standings = try await backend.getStandings(leagueID: league.id)
        let recap = try await backend.getRecap(seasonID: standings.season.id)
        return Mapping.weeklyRecap(recap)
    }

    func inviteInfo() async throws -> InviteInfo {
        // Mints a fresh 7-day code per visit (cheap; codes expire). Contact
        // suggestions stay mock — device-contacts access is out of scope.
        let invite = try await backend.createInvite()
        let mock = try await fallback.inviteInfo()
        return InviteInfo(
            link: invite.url ?? "healthleague.app/i/\(invite.code)",
            contacts: mock.contacts
        )
    }
}
