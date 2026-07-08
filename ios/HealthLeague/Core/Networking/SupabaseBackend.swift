import Foundation

/// Typed endpoints for the Edge Functions API — one method per operation in
/// `backend/contracts/openapi.yaml`. Pure contract layer: DTOs in, DTOs out;
/// mapping to view models happens in `Mapping.swift`.
struct SupabaseBackend: Sendable {
    let transport: SupabaseTransport

    // MARK: Auth

    func authApple(
        identityToken: String, nonce: String?, givenName: String?, familyName: String?
    ) async throws -> SessionResponseDTO {
        try await transport.send(
            method: "POST", path: "auth/apple",
            body: AppleSignInRequestDTO(
                identityToken: identityToken, nonce: nonce,
                givenName: givenName, familyName: familyName
            ),
            authenticated: false
        )
    }

    // MARK: Me

    func getMe() async throws -> UserDTO {
        try await transport.get("me")
    }

    func patchMe(_ patch: UserPatchDTO) async throws -> UserDTO {
        try await transport.send(method: "PATCH", path: "me", body: patch)
    }

    func deleteMe() async throws {
        try await transport.sendExpectingNoContent(method: "DELETE", path: "me")
    }

    // MARK: Connections

    func listConnections() async throws -> [SourceConnectionDTO] {
        try await transport.get("connections")
    }

    @discardableResult
    func connectSource(_ source: String) async throws -> SourceConnectionDTO {
        try await transport.send(
            method: "POST", path: "connections/\(source)",
            body: Optional<Int>.none
        )
    }

    @discardableResult
    func disconnectSource(_ source: String) async throws -> SourceConnectionDTO {
        try await transport.send(
            method: "DELETE", path: "connections/\(source)",
            body: Optional<Int>.none
        )
    }

    // MARK: Ingestion & timeline

    func ingestEvents(_ events: [AppleHealthEventDTO]) async throws -> IngestResultDTO {
        try await transport.send(
            method: "POST", path: "ingest/events",
            body: IngestRequestDTO(events: events)
        )
    }

    func getTimeline(from: String? = nil, to: String? = nil) async throws -> TimelineDTO {
        var query: [URLQueryItem] = []
        if let from { query.append(URLQueryItem(name: "from", value: from)) }
        if let to { query.append(URLQueryItem(name: "to", value: to)) }
        return try await transport.get("timeline", query: query)
    }

    // MARK: Scores (B3)

    func getScoresToday() async throws -> ScoresTodayDTO {
        try await transport.get("scores/today")
    }

    func getScores(from: String? = nil, to: String? = nil) async throws -> ScoresRangeDTO {
        var query: [URLQueryItem] = []
        if let from { query.append(URLQueryItem(name: "from", value: from)) }
        if let to { query.append(URLQueryItem(name: "to", value: to)) }
        return try await transport.get("scores", query: query)
    }

    // MARK: Social (B4)

    func listChallenges(status: String? = nil) async throws -> [ChallengeDTO] {
        var query: [URLQueryItem] = []
        if let status { query.append(URLQueryItem(name: "status", value: status)) }
        return try await transport.get("challenges", query: query)
    }

    func getChallenge(id: UUID) async throws -> ChallengeDTO {
        try await transport.get("challenges/\(id.uuidString.lowercased())")
    }

    func createInvite(type: String = "duel") async throws -> InviteDTO {
        try await transport.send(
            method: "POST", path: "invites",
            body: ["type": type]
        )
    }

    // MARK: Leagues & profile stats (B5)

    func listLeagues() async throws -> [LeagueDTO] {
        try await transport.get("leagues")
    }

    func getStandings(leagueID: UUID) async throws -> StandingsResponseDTO {
        try await transport.get("leagues/\(leagueID.uuidString.lowercased())/standings")
    }

    func getRecap(seasonID: UUID) async throws -> RecapDTO {
        try await transport.get("seasons/\(seasonID.uuidString.lowercased())/recap")
    }

    func getMyRecap(weeksAgo: Int) async throws -> MyRecapDTO {
        try await transport.get("me/recap", query: [URLQueryItem(name: "weeks_ago", value: "\(weeksAgo)")])
    }

    @discardableResult
    func createLeague(name: String) async throws -> LeagueDTO {
        try await transport.send(method: "POST", path: "leagues", body: ["name": name])
    }

    func getMeStats() async throws -> MeStatsDTO {
        try await transport.get("me/stats")
    }

    func getMeTrophies() async throws -> TrophiesResponseDTO {
        try await transport.get("me/trophies")
    }

    // MARK: Friends & rivals (Stage 1 — arena-pulse-plan.md §6.1)

    func listFriends() async throws -> [FriendRowDTO] {
        try await transport.get("friends")
    }

    @discardableResult
    func createFriend(userID: UUID) async throws -> FriendRowDTO {
        try await transport.send(method: "POST", path: "friends", body: ["user_id": userID.uuidString])
    }

    @discardableResult
    func acceptFriend(id: UUID) async throws -> FriendRowDTO {
        try await transport.send(method: "POST", path: "friends/\(id.uuidString.lowercased())/accept", body: Optional<Int>.none)
    }

    func declineFriend(id: UUID) async throws {
        try await transport.sendExpectingNoContent(method: "POST", path: "friends/\(id.uuidString.lowercased())/decline")
    }

    func searchUsers(query: String) async throws -> [UserPublicDTO] {
        try await transport.get("users/search", query: [URLQueryItem(name: "q", value: query)])
    }

    func suggestedRivals() async throws -> [SuggestedRivalDTO] {
        try await transport.get("rivals/suggested")
    }

    @discardableResult
    func createChallenge(opponentID: UUID, type: String = "rivalry") async throws -> ChallengeDTO {
        try await transport.send(
            method: "POST", path: "challenges",
            body: ["opponent_id": opponentID.uuidString, "type": type]
        )
    }

    // MARK: Duel chat

    func getDuelMessages(challengeID: UUID) async throws -> [DuelMessageDTO] {
        let response: DuelMessagesResponseDTO = try await transport.get(
            "challenges/\(challengeID.uuidString.lowercased())/messages"
        )
        return response.messages
    }

    @discardableResult
    func sendDuelMessage(challengeID: UUID, body: String) async throws -> DuelMessageDTO {
        try await transport.send(
            method: "POST",
            path: "challenges/\(challengeID.uuidString.lowercased())/messages",
            body: ["body": body]
        )
    }

    // MARK: Pulse (Stage 2 — arena-pulse-plan.md §6.1)

    func listPulse(cursor: String? = nil, limit: Int = 20) async throws -> PulseFeedDTO {
        var query = [URLQueryItem(name: "limit", value: "\(limit)")]
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        return try await transport.get("pulse", query: query)
    }

    func getPulsePost(id: UUID) async throws -> PulsePostDetailDTO {
        try await transport.get("pulse/\(id.uuidString.lowercased())")
    }

    @discardableResult
    func createPost(_ request: CreatePostRequestDTO) async throws -> PulsePostDTO {
        try await transport.send(method: "POST", path: "pulse", body: request)
    }

    func deletePost(id: UUID) async throws {
        try await transport.sendExpectingNoContent(method: "DELETE", path: "pulse/\(id.uuidString.lowercased())")
    }

    @discardableResult
    func react(postID: UUID, kind: String) async throws -> PulsePostDTO {
        try await transport.send(
            method: "POST", path: "pulse/\(postID.uuidString.lowercased())/reactions", body: ["kind": kind]
        )
    }

    @discardableResult
    func unreact(postID: UUID, kind: String) async throws -> PulsePostDTO {
        try await transport.send(
            method: "DELETE", path: "pulse/\(postID.uuidString.lowercased())/reactions/\(kind)",
            body: Optional<Int>.none
        )
    }

    func reportPost(postID: UUID, reason: String) async throws {
        try await transport.sendExpectingNoContent(
            method: "POST", path: "pulse/\(postID.uuidString.lowercased())/report"
        )
    }

    // MARK: Sync cursors

    func listCursors() async throws -> [SyncCursorDTO] {
        try await transport.get("sync/cursors")
    }

    @discardableResult
    func putCursor(connectionID: UUID, dataType: String, cursor: String?) async throws -> SyncCursorDTO {
        try await transport.send(
            method: "PUT",
            path: "sync/cursors/\(connectionID.uuidString.lowercased())/\(dataType)",
            body: CursorPutDTO(cursor: cursor)
        )
    }
}
