import Foundation

/// The live `APIClient`. Composes real backend data where endpoints exist and
/// delegates everything else to the mock — this file is the single place that
/// says what's live vs mock at each backend milestone.
///
/// Live today (B0+B1): greeting (/me), sources line (/connections), timeline
/// (/timeline). Mock until their backends land: aura/metrics (B3 scores),
/// duel/invite (B4), circle/trophies/recap (B5), chat (kept mock by design).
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
        let mock = try await fallback.todaySnapshot()
        return try await Mapping.todaySnapshot(
            user: user,
            connections: connections,
            timeline: timeline,
            fallback: mock
        )
    }

    func sleepDetail() async throws -> SleepDetail {
        try await fallback.sleepDetail() // live in Stage 2 (B3 scores)
    }

    func duelState() async throws -> DuelState {
        try await fallback.duelState() // live in Stage 3 (B4 challenges)
    }

    func chatThread() async throws -> ChatThread {
        try await fallback.chatThread() // stays mock (no chat backend planned)
    }

    func circleStandings() async throws -> CircleStandings {
        try await fallback.circleStandings() // live in Stage 4 (B5 leagues)
    }

    func profile() async throws -> UserProfile {
        try await fallback.profile() // live in Stage 4 (/me/stats)
    }

    func trophyCase() async throws -> TrophyCase {
        try await fallback.trophyCase() // live in Stage 4 (B5 trophies)
    }

    func weeklyRecap() async throws -> WeeklyRecap {
        try await fallback.weeklyRecap() // live in Stage 4 (B5 recap)
    }

    func inviteInfo() async throws -> InviteInfo {
        try await fallback.inviteInfo() // live in Stage 3 (B4 invites)
    }
}
