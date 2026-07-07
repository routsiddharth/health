import Foundation
import SwiftUI

/// The live `APIClient`. Composes real backend data where endpoints exist and
/// delegates everything else to the mock — this file is the single place that
/// says what's live vs mock.
///
/// Live (B0–B5): Today (profile/connections/timeline/scores/duel line),
/// sleep detail, duel, duel chat, circle standings, profile, trophies, recap,
/// invite codes. Still mock BY DESIGN: only invite contact suggestions (no
/// device-contacts access).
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
        let activeChallenge = try await challenges.first
        snapshot.duelLine = Mapping.duelLine(challenge: activeChallenge, myID: profile.id)
        snapshot.activeChallengeID = activeChallenge?.id.uuidString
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

    func chatThread(challengeID: String) async throws -> ChatThread {
        guard let id = UUID(uuidString: challengeID) else { throw APIError.decoding("bad challenge id") }
        async let challenge = backend.getChallenge(id: id)
        async let messages = backend.getDuelMessages(challengeID: id)
        async let me = backend.getMe()
        let myID = try await me.id
        return try await Mapping.chatThread(challenge: challenge, messages: messages, myID: myID)
    }

    func chatMessages(challengeID: String) async throws -> [ChatMessage] {
        guard let id = UUID(uuidString: challengeID) else { throw APIError.decoding("bad challenge id") }
        async let messages = backend.getDuelMessages(challengeID: id)
        async let me = backend.getMe()
        let myID = try await me.id
        return try await messages.map { Mapping.chatMessage(from: $0, myID: myID) }
    }

    func sendChatMessage(challengeID: String, body: String) async throws -> ChatMessage {
        guard let id = UUID(uuidString: challengeID) else { throw APIError.decoding("bad challenge id") }
        async let sent = backend.sendDuelMessage(challengeID: id, body: body)
        async let me = backend.getMe()
        let myID = try await me.id
        return try await Mapping.chatMessage(from: sent, myID: myID)
    }

    func circleStandings() async throws -> CircleStandings {
        guard let league = try await backend.listLeagues().first else {
            return CircleStandings(clubLine: "No circle yet", dayLabels: [], thisWeek: [], allTime: [])
        }
        return Mapping.circleStandings(try await backend.getStandings(leagueID: league.id))
    }

    func profile() async throws -> UserProfile {
        async let user = backend.getMe()
        async let stats = backend.getMeStats()
        async let leagues = backend.listLeagues()
        let today = Mapping.localDateString()
        let monthAgo = Mapping.localDateString(
            Calendar.current.date(byAdding: .day, value: -29, to: .now) ?? .now
        )
        async let scores = backend.getScores(from: monthAgo, to: today)

        let league = try await leagues.first
        var myRank: Int?
        if let league {
            let standings = try? await backend.getStandings(leagueID: league.id)
            myRank = standings?.thisWeek.first { $0.isMe }?.rank
        }
        let trend = try await scores.days.compactMap { $0.aura?.score }.map(Double.init)
        return try await Mapping.profile(user: user, stats: stats, league: league, myRank: myRank, trend: trend)
    }

    func updateOrbHue(_ hue: Int) async throws {
        try await backend.patchMe(UserPatchDTO(orbHue: hue))
    }

    // Only the two score-eligible sources are surfaced here — the app never
    // presents WHOOP/Oura/Google Fit as scoring inputs (data-source-and-
    // scoring-plan.md §2, §9).
    private static let scoreEligibleSources: [(source: String, emoji: String, name: String, subtitle: String, tint: Color)] = [
        ("apple_health", "❤️", "Apple Health", "Sleep, activity, heart, recovery", Aura.SourceTint.appleHealth),
        ("screen_time", "📱", "Screen Time", "Daily digital load", Aura.SourceTint.screenTime),
    ]

    func connections() async throws -> [DataSource] {
        let rows = try await backend.listConnections()
        let statusBySource = Dictionary(uniqueKeysWithValues: rows.map { ($0.source, $0.status) })
        return Self.scoreEligibleSources.map { entry in
            DataSource(
                emoji: entry.emoji, name: entry.name, subtitle: entry.subtitle, tint: entry.tint,
                status: .toggleable(statusBySource[entry.source] == "connected")
            )
        }
    }

    func setSourceConnected(_ source: String, connected: Bool) async throws {
        if connected {
            try await backend.connectSource(source)
        } else {
            try await backend.disconnectSource(source)
        }
    }

    func deleteAccount() async throws {
        try await backend.deleteMe()
    }

    func trophyCase() async throws -> TrophyCase {
        async let trophies = backend.getMeTrophies()
        async let stats = backend.getMeStats()
        return try await Mapping.trophyCase(trophies, streak: stats.streak)
    }

    func weeklyRecap(weeksAgo: Int) async throws -> WeeklyRecap {
        async let recap = backend.getMyRecap(weeksAgo: weeksAgo)
        async let me = backend.getMe()
        let myProfile = try await me
        return try await Mapping.myWeeklyRecap(recap, orbHue: myProfile.orbHue ?? 214)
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

    // MARK: Arena / People (Stage 1)

    func arenaOverview() async throws -> ArenaOverview {
        async let challenges = backend.listChallenges(status: "active")
        async let friends = backend.listFriends()
        async let leagues = backend.listLeagues()
        async let me = backend.getMe()
        return try await Mapping.arenaOverview(
            challenges: challenges, friends: friends, leagues: leagues, myID: me.id
        )
    }

    func duelDetail(challengeID: String) async throws -> DuelDetailVM {
        guard let id = UUID(uuidString: challengeID) else { throw APIError.decoding("bad challenge id") }
        async let challenge = backend.getChallenge(id: id)
        async let me = backend.getMe()
        let myProfile = try await me
        return try await Mapping.duelDetail(challenge: challenge, myID: myProfile.id, myHue: myProfile.orbHue ?? 214)
    }

    func circleDetail(leagueID: String) async throws -> CircleStandings {
        guard let id = UUID(uuidString: leagueID) else { throw APIError.decoding("bad league id") }
        return Mapping.circleStandings(try await backend.getStandings(leagueID: id))
    }

    func people() async throws -> PeopleList {
        async let friends = backend.listFriends()
        async let rivals = backend.suggestedRivals()
        async let challenges = backend.listChallenges(status: "active")
        async let me = backend.getMe()
        let myID = try await me.id
        let activeOpponents = Set(try await challenges.compactMap { challenge -> String? in
            let sides = Mapping.sides(of: challenge, myID: myID)
            return sides.opponent.id?.uuidString
        })
        let invite = try? await backend.createInvite(type: "league")
        return try await Mapping.peopleList(
            friends: friends, rivals: rivals, activeOpponentIDs: activeOpponents,
            inviteLink: invite?.url ?? "healthleague.app/i/\(invite?.code ?? "")"
        )
    }

    func searchUsers(_ query: String) async throws -> [PersonRef] {
        try await backend.searchUsers(query: query).map { Mapping.person(from: $0) }
    }

    func sendFriendRequest(userID: String) async throws {
        guard let id = UUID(uuidString: userID) else { throw APIError.decoding("bad user id") }
        try await backend.createFriend(userID: id)
    }

    func acceptFriend(id: String) async throws {
        guard let uuid = UUID(uuidString: id) else { throw APIError.decoding("bad friend id") }
        try await backend.acceptFriend(id: uuid)
    }

    func declineFriend(id: String) async throws {
        guard let uuid = UUID(uuidString: id) else { throw APIError.decoding("bad friend id") }
        try await backend.declineFriend(id: uuid)
    }

    func challenge(userID: String) async throws -> String {
        guard let id = UUID(uuidString: userID) else { throw APIError.decoding("bad user id") }
        return try await backend.createChallenge(opponentID: id).id.uuidString
    }

    func createCircle(name: String) async throws -> String {
        try await backend.createLeague(name: name).id.uuidString
    }

    // MARK: Pulse (Stage 2)

    func pulseFeed(cursor: String?) async throws -> PulseFeedVM {
        async let feed = backend.listPulse(cursor: cursor)
        async let me = backend.getMe()
        return try await Mapping.pulseFeed(feed, myID: me.id)
    }

    func postDetail(id: String) async throws -> PostDetailVM {
        guard let uuid = UUID(uuidString: id) else { throw APIError.decoding("bad post id") }
        async let post = backend.getPulsePost(id: uuid)
        async let me = backend.getMe()
        return try await Mapping.postDetail(post, myID: me.id)
    }

    func createPost(
        kind: String, body: String?, visibility: String, leagueID: String?,
        category: String?, challengeID: String?, trophyKind: String?
    ) async throws -> PulsePostVM {
        async let created = backend.createPost(CreatePostRequestDTO(
            kind: kind, body: body, visibility: visibility, leagueId: leagueID, mediaUrl: nil,
            category: category, challengeId: challengeID, trophyKind: trophyKind
        ))
        async let me = backend.getMe()
        return try await Mapping.pulsePost(from: created, myID: me.id)
    }

    func react(postID: String, kind: String) async throws -> PulsePostVM {
        guard let id = UUID(uuidString: postID) else { throw APIError.decoding("bad post id") }
        async let updated = backend.react(postID: id, kind: kind)
        async let me = backend.getMe()
        return try await Mapping.pulsePost(from: updated, myID: me.id)
    }

    func unreact(postID: String, kind: String) async throws -> PulsePostVM {
        guard let id = UUID(uuidString: postID) else { throw APIError.decoding("bad post id") }
        async let updated = backend.unreact(postID: id, kind: kind)
        async let me = backend.getMe()
        return try await Mapping.pulsePost(from: updated, myID: me.id)
    }

    func reportPost(postID: String, reason: String) async throws {
        guard let id = UUID(uuidString: postID) else { throw APIError.decoding("bad post id") }
        try await backend.reportPost(postID: id, reason: reason)
    }
}
