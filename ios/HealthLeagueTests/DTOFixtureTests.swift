import XCTest
@testable import HealthLeague

/// The contract lock: every fixture generated from
/// `backend/contracts/openapi.yaml` must decode into its Swift DTO. If the
/// backend contract changes shape, these fail before any simulator run does.
/// (Fixtures ship in the test bundle as a folder reference — regenerate with
/// `cd backend && npm run fixtures` whenever openapi.yaml changes.)
final class DTOFixtureTests: XCTestCase {

    // MARK: Fixture loading

    private func fixtureBody(_ name: String, status: String) throws -> Data {
        let bundle = Bundle(for: DTOFixtureTests.self)
        guard let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "fixtures")
            ?? bundle.url(forResource: name, withExtension: "json")
        else {
            throw XCTSkip("Fixture \(name).json not bundled")
        }
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        guard let responses = root?["responses"] as? [String: Any],
              let body = responses[status]
        else {
            throw XCTSkip("\(name).json has no \(status) example")
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    private func decodeFixture<T: Decodable>(_ type: T.Type, _ name: String, status: String = "200") throws -> T {
        let data = try fixtureBody(name, status: status)
        return try HLJSON.makeDecoder().decode(T.self, from: data)
    }

    // MARK: Success bodies

    func testAuthAppleSession() throws {
        let response = try decodeFixture(SessionResponseDTO.self, "authApple")
        XCTAssertFalse(response.session.accessToken.isEmpty)
        XCTAssertGreaterThan(response.session.expiresAt, 1_000_000_000, "expires_at must be unix seconds")
        XCTAssertFalse(response.user.handle.isEmpty)
    }

    func testGetMe() throws {
        let user = try decodeFixture(UserDTO.self, "getMe")
        XCTAssertEqual(user.displayName, "Sidd Rout")
        XCTAssertNotNil(ISODate.parse(user.createdAt), "must parse fractional-second timestamps")
    }

    func testListConnections() throws {
        let connections = try decodeFixture([SourceConnectionDTO].self, "listConnections")
        XCTAssertEqual(connections.first?.source, "apple_health")
        XCTAssertEqual(connections.first?.status, "connected")
    }

    func testIngestEvents() throws {
        let result = try decodeFixture(IngestResultDTO.self, "ingestEvents")
        XCTAssertEqual(result.succeeded + result.failed, result.results.count)
        XCTAssertNotNil(result.results.first?.event)
        XCTAssertNotNil(result.results.last?.error)
    }

    func testGetTimeline() throws {
        let timeline = try decodeFixture(TimelineDTO.self, "getTimeline")
        XCTAssertFalse(timeline.events.isEmpty)
        let event = try XCTUnwrap(timeline.events.first)
        XCTAssertEqual(event.type, "activity")
        XCTAssertEqual(event.value, 1200)
        XCTAssertNotNil(ISODate.parse(event.startAt))
    }

    func testGetScoresToday() throws {
        let today = try decodeFixture(ScoresTodayDTO.self, "getScoresToday")
        let aura = try XCTUnwrap(today.aura)
        XCTAssertTrue((0...1000).contains(aura.score))
        XCTAssertNotNil(aura.deltaFromYesterday)
        XCTAssertEqual(aura.breakdown["sleep"], today.categories.first { $0.category == "sleep" }?.score)
        XCTAssertFalse(today.categories.isEmpty)
    }

    func testGetScoresRange() throws {
        let range = try decodeFixture(ScoresRangeDTO.self, "getScores")
        XCTAssertFalse(range.days.isEmpty)
        let day = try XCTUnwrap(range.days.first)
        XCTAssertNotNil(day.aura)
        XCTAssertEqual(day.categories.first?.category, "sleep")
        XCTAssertNotNil(day.categories.first?.baseline)
    }

    func testMetricScoresMapAllRings() throws {
        let today = try decodeFixture(ScoresTodayDTO.self, "getScoresToday")
        let metrics = Mapping.metricScores(from: today.aura?.breakdown ?? [:])
        XCTAssertEqual(metrics.count, MetricKind.allCases.count)
        XCTAssertEqual(metrics.first { $0.kind == .sleep }?.value, 62)
        XCTAssertEqual(metrics.first { $0.kind == .move }?.value, 54, "activity maps to the move ring")
        XCTAssertEqual(metrics.first { $0.kind == .diet }?.value, 0, "absent category renders an honest zero")
    }

    func testListChallenges() throws {
        let challenges = try decodeFixture([ChallengeDTO].self, "listChallenges")
        let challenge = try XCTUnwrap(challenges.first)
        XCTAssertEqual(challenge.status, "active")
        XCTAssertEqual(challenge.today.count, 5)
        XCTAssertEqual(challenge.totals.a, 412)
        XCTAssertEqual(challenge.b.displayName, "Jordan Reyes")
        XCTAssertEqual(challenge.a.orbHue, 214)
    }

    func testDuelSeries() throws {
        let challenges = try decodeFixture([ChallengeDTO].self, "listChallenges")
        let challenge = try XCTUnwrap(challenges.first)
        let series = try XCTUnwrap(challenge.series)
        XCTAssertEqual(series.count, 2)
        XCTAssertEqual(series.last?.gap, series.last!.aCumulative - series.last!.bCumulative)

        // The permanent-rivalry detail carries daily aura history (derived from
        // the per-category matchup points), not the cumulative gap series.
        let myID = try XCTUnwrap(challenge.a.id)
        let detail = Mapping.duelDetail(challenge: challenge, myID: myID, myHue: 214)
        XCTAssertEqual(detail.history.count, 2)
        let last = try XCTUnwrap(detail.history.last)
        XCTAssertEqual(last.mineAura, 794)
        XCTAssertEqual(last.theirsAura, 777)
        XCTAssertGreaterThan(last.mineAura, last.theirsAura, "Sidd leads on the latest day")
    }

    func testGetLeaguesEnriched() throws {
        let leagues = try decodeFixture([LeagueDTO].self, "listLeagues")
        let league = try XCTUnwrap(leagues.first)
        XCTAssertEqual(league.me?.rank, 1)
        XCTAssertEqual(league.me?.leadOrGap, 15)
        XCTAssertEqual(league.memberAvatars?.first?.orbHue, 214)
    }

    func testSuggestedRivals() throws {
        let rivals = try decodeFixture([SuggestedRivalDTO].self, "suggestedRivals")
        let rival = try XCTUnwrap(rivals.first)
        XCTAssertEqual(rival.user.displayName, "Jordan Reyes")
        XCTAssertEqual(rival.reason, "2 mutual circles")
    }

    func testSearchUsers() throws {
        let users = try decodeFixture([UserPublicDTO].self, "searchUsers")
        XCTAssertEqual(users.first?.handle, "jordan")
        XCTAssertEqual(users.first?.orbHue, 40)
    }

    func testCreateInvite() throws {
        let invite = try decodeFixture(InviteDTO.self, "createInvite", status: "201")
        XCTAssertEqual(invite.code, "h7k2m9pq")
        XCTAssertEqual(invite.url, "healthleague.app/i/h7k2m9pq")
    }

    func testGetInvitePreview() throws {
        let preview = try decodeFixture(InvitePreviewDTO.self, "getInvite")
        XCTAssertFalse(preview.redeemed)
        XCTAssertEqual(preview.inviter.displayName, "Sidd Rout")
        XCTAssertNil(preview.inviter.id, "preview must stay redacted — no inviter id")
    }

    func testDuelMappingSides() throws {
        let challenges = try decodeFixture([ChallengeDTO].self, "listChallenges")
        let challenge = try XCTUnwrap(challenges.first)
        let myID = try XCTUnwrap(challenge.a.id)

        let duel = Mapping.duelDetail(challenge: challenge, myID: myID, myHue: 214)
        XCTAssertEqual(duel.opponent.name, "Jordan")
        XCTAssertEqual(duel.history.count, 2)

        // Latest day's aura is the weighted composite of that day's category
        // points, and the dimensions map through (activity → the move kind).
        let today = try XCTUnwrap(duel.history.last)
        XCTAssertEqual(today.mineAura, 794)
        XCTAssertEqual(today.theirsAura, 777)
        XCTAssertEqual(today.mineByDimension[.sleep], 92)
        XCTAssertEqual(today.theirsByDimension[.move], 88)

        let first = try XCTUnwrap(duel.history.first)
        XCTAssertEqual(first.mineAura, 752)
        XCTAssertEqual(first.theirsAura, 749)

        // Viewed from the other side, mine/theirs flip.
        let theirID = try XCTUnwrap(challenge.b.id)
        let flipped = Mapping.duelDetail(challenge: challenge, myID: theirID, myHue: 40)
        XCTAssertEqual(flipped.history.last?.mineAura, 777)
        XCTAssertEqual(flipped.history.last?.theirsAura, 794)

        // Today's aura gap (794 vs 777) drives the Today duel line.
        XCTAssertEqual(Mapping.duelLine(challenge: challenge, myID: myID), "you lead Jordan by 17")
        XCTAssertEqual(Mapping.duelLine(challenge: challenge, myID: theirID), "Sidd leads by 17")
    }

    func testGetStandings() throws {
        let standings = try decodeFixture(StandingsResponseDTO.self, "getStandings")
        XCTAssertEqual(standings.league.name, "Recovery Club")
        XCTAssertEqual(standings.season.weekNumber, 27)
        XCTAssertEqual(standings.thisWeek.count, 2)
        XCTAssertEqual(standings.thisWeek.filter(\.isMe).count, 1)

        let circle = Mapping.circleStandings(standings)
        XCTAssertEqual(circle.clubLine, "Recovery Club · week 27")
        XCTAssertEqual(circle.thisWeek.first?.name, "You")
        XCTAssertEqual(circle.thisWeek.first?.score, "5,942", "points format as grouped display strings")
        XCTAssertEqual(circle.allTime.first?.name, "Jordan")

        // Race-chart series: per-row cumulative aura aligned to series_days.
        XCTAssertEqual(circle.dayLabels.count, 3)
        XCTAssertEqual(circle.thisWeek.first?.series, [812, 1660, 2497])
    }

    func testGetSeasonRecap() throws {
        // Circle season-end recap — a distinct feature from the personal
        // weekly recap below; still contract-locked even though the app UI
        // no longer surfaces it directly.
        let recap = try decodeFixture(RecapDTO.self, "getSeasonRecap")
        XCTAssertEqual(recap.weekNumber, 27)
        XCTAssertEqual(recap.me.rank, 1)
        XCTAssertEqual(recap.me.auraTotal, 5942)
    }

    func testGetMyRecap() throws {
        let recap = try decodeFixture(MyRecapDTO.self, "getMyRecap")
        XCTAssertEqual(recap.weeksAgo, 0)
        XCTAssertTrue(recap.hasEarlier)
        XCTAssertEqual(recap.me.rank, 1)
        XCTAssertEqual(recap.me.leagueName, "Recovery Club")

        XCTAssertEqual(recap.me.duelsWon, 4)

        let weekly = Mapping.myWeeklyRecap(recap, orbHue: 214)
        XCTAssertEqual(weekly.auraTotal, 5942)
        XCTAssertEqual(weekly.avgSleepLabel, "7h 41m", "avg sleep formats as duration")
        XCTAssertEqual(weekly.duelsWon, 4)
        XCTAssertEqual(weekly.bestDay, 921)
        XCTAssertEqual(weekly.activeDays, 7)
        XCTAssertFalse(weekly.headline.isEmpty)
        XCTAssertEqual(weekly.weekRangeLabel, "JUN 29 – JUL 5")
    }

    func testGetMeStats() throws {
        let stats = try decodeFixture(MeStatsDTO.self, "getMeStats")
        XCTAssertEqual(stats.streak, 12)
        XCTAssertEqual(stats.trophyCatalogSize, 5)
    }

    func testGetMeTrophies() throws {
        let response = try decodeFixture(TrophiesResponseDTO.self, "getMeTrophies")
        let trophyCase = Mapping.trophyCase(response, streak: 12, now: Date(timeIntervalSince1970: 1_782_000_000))
        XCTAssertEqual(trophyCase.unlockedLine, "2 of 5 unlocked")
        XCTAssertEqual(trophyCase.trophies.count, 5, "full catalog renders; unearned are locked")
        XCTAssertEqual(trophyCase.trophies.filter(\.isLocked).count, 3)
    }

    // MARK: Error envelope

    func testErrorEnvelope() throws {
        let data = try fixtureBody("getMe", status: "401")
        let error = SupabaseTransport.decodeError(data, status: 401)
        guard case .server(let status, let code, _) = error else {
            return XCTFail("Expected .server, got \(error)")
        }
        XCTAssertEqual(status, 401)
        XCTAssertEqual(code, "unauthorized")
    }

    func testHandleTaken409() throws {
        let data = try fixtureBody("updateMe", status: "409")
        let error = SupabaseTransport.decodeError(data, status: 409)
        guard case .server(_, let code, _) = error else {
            return XCTFail("Expected .server, got \(error)")
        }
        XCTAssertEqual(code, "handle_taken")
    }

    // MARK: Request encoding

    func testIngestRequestEncodesSnakeCase() throws {
        let event = AppleHealthEventDTO(
            typeIdentifier: "HKQuantityTypeIdentifierStepCount",
            uuid: "abc-123",
            startDate: "2026-07-03T08:00:00Z",
            endDate: nil,
            value: 512,
            unit: "count",
            timezone: "America/New_York",
            metadata: nil
        )
        let data = try HLJSON.makeEncoder().encode(IngestRequestDTO(events: [event]))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let first = try XCTUnwrap((json["events"] as? [[String: Any]])?.first)
        XCTAssertEqual(first["type_identifier"] as? String, "HKQuantityTypeIdentifierStepCount")
        XCTAssertEqual(first["start_date"] as? String, "2026-07-03T08:00:00Z")
        XCTAssertEqual(first["source"] as? String, "apple_health")
    }

    func testAppleSignInRequestEncodesSnakeCase() throws {
        let body = AppleSignInRequestDTO(
            identityToken: "tok", nonce: "n", givenName: "Dev", familyName: "User"
        )
        let data = try HLJSON.makeEncoder().encode(body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["identity_token"] as? String, "tok")
        XCTAssertEqual(json["given_name"] as? String, "Dev")
    }

    // MARK: Pulse (Stage 2)

    func testGetPulseFeed() throws {
        let feed = try decodeFixture(PulseFeedDTO.self, "listPulse")
        let post = try XCTUnwrap(feed.items.first)
        XCTAssertEqual(post.kind, "aura")
        XCTAssertEqual(post.snapshot?["score"]?.intValue, 847)
        XCTAssertEqual(post.reactions["fire"], 2)
        XCTAssertNil(feed.nextCursor)

        let myID = try XCTUnwrap(post.author.id)
        let vm = Mapping.pulseFeed(feed, myID: myID)
        XCTAssertEqual(vm.posts.first?.metricValue, 847)
        XCTAssertTrue(vm.posts.first?.isMine == true)
    }

    func testCreatePost() throws {
        let post = try decodeFixture(PulsePostDTO.self, "createPost", status: "201")
        XCTAssertEqual(post.kind, "text")
        XCTAssertEqual(post.body, "Feeling great today")
        XCTAssertEqual(post.visibility, "friends")
    }

    // MARK: Mapping sanity

    func testTimelineMappingCoalescesSteps() throws {
        let timeline = try decodeFixture(TimelineDTO.self, "getTimeline")
        let entries = Mapping.timelineEntries(from: timeline.events)
        // The fixture's activity row has no HK type_identifier metadata, so no
        // aggregate matches — but the meal CTA must always be present.
        XCTAssertTrue(entries.contains { $0.value == "+ log" })
    }
}
