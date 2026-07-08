import Foundation

/// Pure DTO → view-model mapping. View models stay non-Codable and
/// view-formatted; every formatting decision for live data lives here.
enum Mapping {

    // MARK: Today

    static func todaySnapshot(
        user: UserDTO,
        connections: [SourceConnectionDTO],
        timeline: TimelineDTO,
        scores: ScoresTodayDTO,
        fallback: TodaySnapshot,
        now: Date = .now
    ) -> TodaySnapshot {
        var snapshot = fallback // duelLine stays mock until B4
        snapshot.greeting = greeting(for: user, now: now)
        snapshot.dateLine = "\(now.formatted(.dateTime.weekday(.wide))) · \(now.formatted(.dateTime.month(.abbreviated).day()))"
        snapshot.sourcesLine = sourcesLine(connections: connections)
        snapshot.timeline = timelineEntries(from: timeline.events)
        // Live scores — a day with no data is an honest zero, not mock glory.
        snapshot.aura = scores.aura?.score ?? 0
        snapshot.deltaFromYesterday = scores.aura?.deltaFromYesterday ?? 0
        snapshot.metrics = metricScores(from: scores.aura?.breakdown ?? [:])
        return snapshot
    }

    /// Server category keys → the app's `MetricKind` ring order.
    static let categoryByKind: [MetricKind: String] = [
        .sleep: "sleep", .move: "activity", .recovery: "recovery",
        .diet: "diet", .screen: "screen",
    ]

    static func metricScores(from breakdown: [String: Int]) -> [MetricScore] {
        MetricKind.allCases.map { kind in
            MetricScore(kind: kind, value: breakdown[categoryByKind[kind] ?? ""] ?? 0)
        }
    }

    static func greeting(for user: UserDTO, now: Date = .now) -> String {
        let hour = Calendar.current.component(.hour, from: now)
        let daypart = switch hour {
        case 5..<12: "morning"
        case 12..<17: "afternoon"
        default: "evening"
        }
        let firstName = user.displayName?
            .split(separator: " ").first.map(String.init)
        if let firstName, !firstName.isEmpty {
            return "Good \(daypart), \(firstName)."
        }
        return "Good \(daypart)."
    }

    static func sourcesLine(connections: [SourceConnectionDTO], now: Date = .now) -> String {
        let connected = connections.filter { $0.status == "connected" }
        guard !connected.isEmpty else { return "No sources connected yet" }

        let names = connected.compactMap { sourceDisplayName($0.source) }
        let lastSync = connected
            .compactMap { $0.lastSyncedAt.flatMap(ISODate.parse) }
            .max()
        let syncPart = lastSync.map { "synced \($0.formatted(date: .omitted, time: .shortened))" }
            ?? "syncing…"
        return (names + [syncPart]).joined(separator: " · ")
    }

    static func sourceDisplayName(_ source: String) -> String? {
        switch source {
        case "apple_health": "Apple Health"
        case "whoop": "WHOOP"
        case "screen_time": "Screen Time"
        case "manual": nil // not a headline source
        default: source.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    // MARK: Timeline

    /// Raw `health_events` are sample-granular (steps arrive as dozens of
    /// rows a day), so the Today timeline coalesces: one aggregate entry per
    /// quantity kind, individual entries for workouts and meals.
    ///
    /// Expects a window that reaches back to yesterday: sleep spans midnight,
    /// so last night's early stages are bucketed under yesterday's
    /// `local_date` — they count as "today's sleep" when the event ends today.
    static func timelineEntries(from allEvents: [HealthEventDTO], now: Date = .now) -> [TimelineEntry] {
        let todayLocal = localDateString(now)
        let calendar = Calendar.current
        let events = allEvents.filter { event in
            if event.type == "sleep" {
                if let end = ISODate.parse(event.endAt ?? event.startAt) {
                    return calendar.isDate(end, inSameDayAs: now)
                }
            }
            return event.localDate == todayLocal
        }

        var dated: [(Date, TimelineEntry)] = []

        // -- Sleep: one block for the day (sum of asleep-stage durations).
        let sleepEvents = events.filter { $0.type == "sleep" }
        if !sleepEvents.isEmpty {
            let asleep = sleepEvents.filter { ($0.metadata?["stage"]?.stringValue ?? "asleep").hasPrefix("asleep") }
            let counted = asleep.isEmpty ? sleepEvents : asleep
            let seconds = counted.compactMap(\.value).reduce(0, +)
            let start = sleepEvents.compactMap { ISODate.parse($0.startAt) }.min() ?? .now
            dated.append((start, TimelineEntry(
                time: timeLabel(start),
                emoji: "🌙",
                title: "Slept",
                detail: "Apple Health · tap for detail",
                value: durationLabel(seconds: seconds),
                destination: .sleep
            )))
        }

        // -- Quantity aggregates: one entry per kind, summed over the day.
        let aggregates: [(identifier: String, emoji: String, title: String, format: (Double) -> String)] = [
            ("HKQuantityTypeIdentifierStepCount", "🚶", "Steps", { "\(Int($0).formatted())" }),
            ("HKQuantityTypeIdentifierDistanceWalkingRunning", "🗺️", "Distance", { String(format: "%.1f km", $0 / 1000) }),
            ("HKQuantityTypeIdentifierActiveEnergyBurned", "⚡", "Active energy", { "\(Int($0).formatted()) kcal" }),
            ("HKQuantityTypeIdentifierAppleExerciseTime", "⏱️", "Exercise", { "\(Int($0)) min" }),
        ]
        for aggregate in aggregates {
            let matching = events.filter { typeIdentifier(of: $0) == aggregate.identifier }
            guard !matching.isEmpty else { continue }
            let total = matching.compactMap(\.value).reduce(0, +)
            let latest = matching.compactMap { ISODate.parse($0.endAt ?? $0.startAt) }.max() ?? .now
            dated.append((latest, TimelineEntry(
                time: timeLabel(latest),
                emoji: aggregate.emoji,
                title: aggregate.title,
                detail: "Apple Health",
                value: aggregate.format(total)
            )))
        }

        // -- Point measurements: latest value wins.
        let points: [(identifier: String, emoji: String, title: String, format: (Double) -> String)] = [
            ("HKQuantityTypeIdentifierRestingHeartRate", "❤️", "Resting heart rate", { "\(Int($0)) bpm" }),
            ("HKQuantityTypeIdentifierHeartRateVariabilitySDNN", "💗", "HRV", { "\(Int($0)) ms" }),
            ("HKQuantityTypeIdentifierVO2Max", "🫁", "VO₂ max", { String(format: "%.1f", $0) }),
            ("HKQuantityTypeIdentifierBodyMass", "⚖️", "Weight", { String(format: "%.1f kg", $0) }),
        ]
        for point in points {
            let matching = events
                .filter { typeIdentifier(of: $0) == point.identifier }
                .compactMap { event in ISODate.parse(event.startAt).map { ($0, event) } }
                .max { $0.0 < $1.0 }
            guard let (date, event) = matching, let value = event.value else { continue }
            dated.append((date, TimelineEntry(
                time: timeLabel(date),
                emoji: point.emoji,
                title: point.title,
                detail: "Apple Health",
                value: point.format(value)
            )))
        }

        // -- Workouts: individual entries.
        for event in events where typeIdentifier(of: event) == "HKWorkoutTypeIdentifier" {
            guard let start = ISODate.parse(event.startAt) else { continue }
            let activity = event.metadata?["activity"]?.stringValue?.capitalized ?? "Workout"
            dated.append((start, TimelineEntry(
                time: timeLabel(start),
                emoji: "🏃",
                title: activity,
                detail: "Apple Health · workout",
                value: durationLabel(seconds: event.value ?? 0)
            )))
        }

        // -- Meals: individual entries.
        for event in events where event.type == "meal" {
            guard let start = ISODate.parse(event.startAt) else { continue }
            let kcal = event.value.map { "\(Int($0)) kcal" } ?? "logged"
            dated.append((start, TimelineEntry(
                time: timeLabel(start),
                emoji: "🥗",
                title: event.isManual ? "Meal logged" : "Nutrition",
                detail: event.isManual ? "Manual entry" : "Apple Health",
                value: kcal,
                destination: .meal
            )))
        }

        var entries = dated.sorted { $0.0 < $1.0 }.map(\.1)

        // Keep the meal-logging CTA from the prototype when nothing's logged.
        if !events.contains(where: { $0.type == "meal" }) {
            entries.append(TimelineEntry(
                time: "Now",
                emoji: "🥗",
                title: "Log a meal",
                detail: "Tap to snap a plate",
                value: "+ log",
                destination: .meal
            ))
        }
        return entries
    }

    // MARK: Duel (B4)

    /// One side of a challenge, viewed from `myID`.
    struct DuelSides {
        var me: UserPublicDTO
        var opponent: UserPublicDTO
        var myTotal: Int
        var theirTotal: Int
        var myToday: [String: Int]
        var theirToday: [String: Int]
    }

    static func sides(of challenge: ChallengeDTO, myID: UUID) -> DuelSides {
        let iAmA = challenge.a.id == myID
        return DuelSides(
            me: iAmA ? challenge.a : challenge.b,
            opponent: iAmA ? challenge.b : challenge.a,
            myTotal: iAmA ? challenge.totals.a : challenge.totals.b,
            theirTotal: iAmA ? challenge.totals.b : challenge.totals.a,
            myToday: Dictionary(uniqueKeysWithValues: challenge.today.map { ($0.category, iAmA ? $0.a : $0.b) }),
            theirToday: Dictionary(uniqueKeysWithValues: challenge.today.map { ($0.category, iAmA ? $0.b : $0.a) })
        )
    }

    static let categoryDisplayNames: [String: String] = [
        "sleep": "Sleep", "activity": "Activity", "recovery": "Recovery",
        "diet": "Diet", "screen": "Screen time",
    ]

    /// Orb-line under Today's aura: "you lead Jordan by 35" — today's aura gap.
    static func duelLine(challenge: ChallengeDTO?, myID: UUID) -> String? {
        guard let challenge else { return nil }
        let sides = sides(of: challenge, myID: myID)
        let name = firstName(of: sides.opponent)
        let gap = auraFromCategories(sides.myToday) - auraFromCategories(sides.theirToday)
        if gap > 0 { return "you lead \(name) by \(gap)" }
        if gap < 0 { return "\(name) leads by \(-gap)" }
        return "tied with \(name)"
    }

    /// Sleep-detail comparison bubble vs the active opponent.
    static func sleepComparison(challenge: ChallengeDTO?, myID: UUID) -> String {
        guard let challenge, challenge.categories.contains("sleep") else {
            return "🌙 Start a duel to compare nights"
        }
        let sides = sides(of: challenge, myID: myID)
        let name = firstName(of: sides.opponent)
        let gap = (sides.myToday["sleep"] ?? 0) - (sides.theirToday["sleep"] ?? 0)
        if gap > 0 { return "🌙 You beat \(name) on Sleep by +\(gap) today" }
        if gap < 0 { return "🌙 \(name) beat you on Sleep by \(-gap) today" }
        return "🌙 Sleep is tied with \(name) today"
    }

    static func firstName(of user: UserPublicDTO) -> String {
        user.displayName?.split(separator: " ").first.map(String.init)
            ?? user.handle ?? "Rival"
    }

    /// Deterministic fallback hue when a profile predates `orb_hue` rollout
    /// (mock data, or a cached DTO from before the column existed) — real
    /// data always carries a real stored hue.
    static func fallbackHue(for id: UUID?) -> Double {
        guard let id else { return 220 }
        return Double(abs(id.uuidString.hashValue) % 360)
    }

    /// `UserPublicDTO` → the shared identity shape every new social screen
    /// renders through (arena-pulse-plan.md §3).
    static func person(from user: UserPublicDTO, meName: String = "You") -> PersonRef {
        let isSelf = user.displayName == nil && user.handle == nil && user.id == nil
        let name = isSelf ? meName : (user.displayName ?? user.handle ?? "Someone")
        return PersonRef(
            id: user.id?.uuidString ?? UUID().uuidString,
            name: name,
            handle: user.handle,
            hue: user.orbHue ?? fallbackHue(for: user.id)
        )
    }

    // MARK: Sleep detail

    /// Composes the drill-down from a 7-day score range + the raw timeline
    /// window (for stages + resting HR). `comparison` stays mock until B4.
    static func sleepDetail(
        range: ScoresRangeDTO,
        timeline: TimelineDTO,
        fallback: SleepDetail,
        now: Date = .now
    ) -> SleepDetail {
        var detail = fallback
        let calendar = Calendar.current

        // Seven slots ending today, score/100 per night (0 = no data).
        let byDate = Dictionary(
            uniqueKeysWithValues: range.days.map { day in
                (day.localDate, day.categories.first { $0.category == "sleep" })
            }
        )
        let slots = (0..<7).reversed().map { back -> Double in
            let date = calendar.date(byAdding: .day, value: -back, to: now) ?? now
            let score = byDate[localDateString(date)]??.score ?? 0
            return Double(score) / 100
        }
        detail.lastSevenNights = slots

        let todaySleep = byDate[localDateString(now)] ?? nil
        detail.score = todaySleep?.score ?? 0
        detail.durationLine = "Sleep score · " + (todaySleep.map { durationLabel(seconds: $0.rawValue) } ?? "—")

        // Stage splits from last night's raw events (those ending today).
        let nightEvents = timeline.events.filter { event in
            event.type == "sleep" && ISODate.parse(event.endAt ?? event.startAt)
                .map { calendar.isDate($0, inSameDayAs: now) } == true
        }
        func stageTotal(_ stage: String) -> String {
            let seconds = nightEvents
                .filter { $0.metadata?["stage"]?.stringValue == stage }
                .compactMap(\.value).reduce(0, +)
            return seconds > 0 ? durationLabel(seconds: seconds) : "—"
        }
        detail.deepSleep = stageTotal("asleepDeep")
        detail.rem = stageTotal("asleepREM")

        // Latest resting HR in the window.
        let restingHR = timeline.events
            .filter { typeIdentifier(of: $0) == "HKQuantityTypeIdentifierRestingHeartRate" }
            .compactMap { event in event.value.flatMap { v in ISODate.parse(event.startAt).map { ($0, v) } } }
            .max { $0.0 < $1.0 }
        detail.restingHR = restingHR.map { "\(Int($0.1)) bpm" } ?? "—"

        return detail
    }

    // MARK: Circle / profile / trophies / recap (B5)

    static func circleStandings(_ standings: StandingsResponseDTO) -> CircleStandings {
        CircleStandings(
            clubLine: "\(standings.league.name) · week \(standings.season.weekNumber)",
            dayLabels: (standings.seriesDays ?? []).map { weekday(fromLocalDate: $0).short },
            thisWeek: standings.thisWeek.map(member(from:)),
            allTime: standings.allTime.map(member(from:))
        )
    }

    private static func member(from row: StandingRowDTO) -> CircleMember {
        let name = row.isMe ? "You" : firstName(of: row.user)
        var subtitle = [
            (row.wins ?? 0) > 0 ? "\(row.wins!) duel\(row.wins! == 1 ? "" : "s") won" : nil,
            (row.streak ?? 0) > 1 ? "\(row.streak!)-day streak" : nil,
        ].compactMap(\.self).joined(separator: " · ")
        if subtitle.isEmpty { subtitle = row.isMe ? "Keep logging" : "In the running" }
        return CircleMember(
            rank: row.rank,
            initial: String((row.user.displayName ?? row.user.handle ?? "?").prefix(1)).uppercased(),
            name: name,
            subtitle: subtitle,
            score: row.points.formatted(),
            isMe: row.isMe,
            hue: row.user.orbHue ?? fallbackHue(for: row.user.id),
            series: (row.series ?? []).map(Double.init)
        )
    }

    static func profile(
        user: UserDTO,
        stats: MeStatsDTO,
        league: LeagueDTO?,
        myRank: Int?,
        trend: [Double] = []
    ) -> UserProfile {
        let name = user.displayName ?? user.handle
        var clubLine: String?
        if let league {
            clubLine = league.name
            if let myRank { clubLine! += " · Rank #\(myRank)" }
        }
        return UserProfile(
            name: name,
            initial: String(name.prefix(1)).uppercased(),
            orbHue: user.orbHue ?? fallbackHue(for: user.id),
            clubLine: clubLine,
            streak: stats.streak,
            duelsWon: stats.duelsWon,
            trophies: stats.trophiesCount,
            trophyProgress: "\(stats.trophiesCount) of \(stats.trophyCatalogSize)",
            sourcesActive: "\(stats.sourcesActive) active",
            trend: trend,
            trendLine: trendLine(trend)
        )
    }

    static func trendLine(_ trend: [Double]) -> String {
        guard let first = trend.first, let last = trend.last, first > 0 else { return "" }
        let pct = Int(((last - first) / first * 100).rounded())
        let arrow = pct > 0 ? "↗" : (pct < 0 ? "↘" : "→")
        return "\(arrow) \(pct >= 0 ? "+" : "")\(pct)%"
    }

    /// Display metadata for the server's trophy kinds.
    static let trophyDisplay: [String: (emoji: String, name: String)] = [
        "duel_winner": ("🏆", "Duel Winner"),
        "sleep_king": ("🌙", "Sleep King"),
        "clean_week": ("🥗", "Clean Week"),
        "week_streak": ("🔥", "Week Streak"),
        "comeback": ("⚡", "Comeback"),
    ]

    static func trophyCase(
        _ response: TrophiesResponseDTO,
        streak: Int,
        now: Date = .now
    ) -> TrophyCase {
        let earnedByKind = Dictionary(uniqueKeysWithValues: response.earned.map { ($0.kind, $0) })
        let trophies = response.catalog.map { kind -> Trophy in
            let display = trophyDisplay[kind] ?? ("🎖️", kind.replacingOccurrences(of: "_", with: " ").capitalized)
            if let earned = earnedByKind[kind] {
                let isNew = ISODate.parse(earned.awardedAt)
                    .map { now.timeIntervalSince($0) < 48 * 3600 } ?? false
                return Trophy(emoji: display.0, name: display.1, isNew: isNew)
            }
            return Trophy(emoji: display.0, name: display.1, isLocked: true)
        }
        return TrophyCase(
            streakLine: streak > 1 ? "\(streak)-day streak · keep it rolling" : "Log today to start a streak",
            unlockedLine: "\(response.earned.count) of \(response.catalog.count) unlocked",
            trophies: trophies
        )
    }

    /// The personal weekly recap — headline is earned from the caller's OWN
    /// numbers (streak, aura), never phrased around circle standing; a rank
    /// is folded in as a bonus line only when present (arena-pulse-plan.md §12).
    static func myWeeklyRecap(_ recap: MyRecapDTO, orbHue: Double) -> WeeklyRecap {
        let headline: String
        if recap.me.streakDays >= 7 {
            headline = "\(recap.me.streakDays) days strong.\nThat's a real streak."
        } else if let rank = recap.me.rank, rank == 1 {
            headline = "Leading your circle\nthis week."
        } else if recap.me.auraTotal > 0 {
            headline = "Building momentum."
        } else {
            headline = "A quiet week.\nNext one's a fresh start."
        }
        return WeeklyRecap(
            weeksAgo: recap.weeksAgo,
            weekRangeLabel: weekRangeLabel(startsAt: recap.startsAt, endsAt: recap.endsAt),
            hasEarlier: recap.hasEarlier,
            headline: headline,
            auraTotal: recap.me.auraTotal,
            streakDays: recap.me.streakDays,
            avgSleepLabel: recap.me.avgSleepSeconds.map { durationLabel(seconds: Double($0)) } ?? "—",
            duelsWon: recap.me.duelsWon,
            bestDay: recap.me.bestDay,
            activeDays: recap.me.activeDays,
            rank: recap.me.rank,
            leagueName: recap.me.leagueName,
            orbHue: orbHue
        )
    }

    /// "JUL 2 – JUL 8" from two ISO instants.
    /// Fixed "MMM d" order regardless of device locale (a locale that
    /// day-first-formats, e.g. en_GB, would otherwise flip this to "29 JUN").
    private static let weekRangeDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    static func weekRangeLabel(startsAt: String, endsAt: String) -> String {
        guard let start = ISODate.parse(startsAt), let end = ISODate.parse(endsAt) else { return "" }
        let format = { weekRangeDayFormatter.string(from: $0).uppercased() }
        return "\(format(start)) – \(format(end))"
    }

    // MARK: Arena (Stage 1)

    static func arenaOverview(
        challenges: [ChallengeDTO],
        friends: [FriendRowDTO],
        leagues: [LeagueDTO],
        myID: UUID
    ) -> ArenaOverview {
        let activeChallenges = challenges.filter { $0.status == "active" }
        let duels = activeChallenges
            .map { challenge -> DuelSummary in
                let sides = sides(of: challenge, myID: myID)
                return DuelSummary(
                    id: challenge.id.uuidString,
                    opponent: person(from: sides.opponent),
                    myScore: auraFromCategories(sides.myToday),
                    opponentScore: auraFromCategories(sides.theirToday),
                    kickerLine: duelKicker(challenge)
                )
            }
        // Suggested rivals are simply the caller's friends they're not already
        // dueling (§4.1) — a one-tap "duel a friend" list, not the broader
        // discovery graph the People screen uses.
        let activeOpponentIDs = Set(activeChallenges.compactMap { sides(of: $0, myID: myID).opponent.id?.uuidString })
        let suggestions = friends.compactMap { row -> RivalSuggestion? in
            guard row.status == "accepted", let friend = row.friend else { return nil }
            let ref = person(from: friend)
            guard !activeOpponentIDs.contains(ref.id) else { return nil }
            return RivalSuggestion(id: ref.id, person: ref, reason: "Friend · not dueling yet")
        }
        let circles = leagues.map { league -> CircleSummary in
            CircleSummary(
                id: league.id.uuidString,
                name: league.name,
                rank: league.me?.rank,
                delta: league.me?.delta ?? 0,
                memberCount: league.memberCount ?? league.memberAvatars?.count ?? 0,
                memberHues: (league.memberAvatars ?? []).map { $0.orbHue ?? fallbackHue(for: $0.id) },
                leadOrGap: league.me?.leadOrGap,
                totalScore: league.me?.points
            )
        }
        return ArenaOverview(activeDuels: duels, suggestedRivals: suggestions, circles: circles)
    }

    static func duelKicker(_ challenge: ChallengeDTO, now: Date = .now) -> String {
        // Permanent 1v1s have no day count — they just run.
        if challenge.type == "rivalry" { return "Rivalry" }
        guard let start = ISODate.parse(challenge.startsAt), let end = ISODate.parse(challenge.endsAt) else {
            return "\(challenge.type.capitalized) duel"
        }
        let total = max(1, Int(ceil(end.timeIntervalSince(start) / 86400)))
        let day = min(total, max(1, Int(now.timeIntervalSince(start) / 86400) + 1))
        return "Day \(day) of \(total)"
    }

    // MARK: Duel detail (permanent rivalry)

    /// Aura weights — mirror the backend composite (`recompute_scores`):
    /// `round(10 · Σ(score·weight) / Σweight)` over the categories present.
    static let auraWeights: [String: Double] = [
        "sleep": 0.25, "activity": 0.25, "recovery": 0.20, "diet": 0.15, "screen": 0.15,
    ]

    /// A day's aura from its per-category points (0–100). Lets us derive an
    /// opponent's daily aura from the matchup POINTS we're allowed to see —
    /// never from their private `aura_scores` row (§9).
    static func auraFromCategories(_ categories: [String: Int]) -> Int {
        var weighted = 0.0, total = 0.0
        for (category, weight) in auraWeights {
            if let score = categories[category] {
                weighted += Double(score) * weight
                total += weight
            }
        }
        guard total > 0 else { return 0 }
        return Int((10 * weighted / total).rounded())
    }

    private static func dimensionMap(_ categories: [String: Int]) -> [MetricKind: Int] {
        var result: [MetricKind: Int] = [:]
        for (category, points) in categories where MetricKind(category: category) != nil {
            result[MetricKind(category: category)!] = points
        }
        return result
    }

    static let localDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    static func parseLocalDate(_ localDate: String) -> Date? {
        localDateFormatter.date(from: localDate)
    }

    static func duelDetail(challenge: ChallengeDTO, myID: UUID, myHue: Double) -> DuelDetailVM {
        let iAmA = challenge.a.id == myID
        let history = (challenge.daily ?? []).compactMap { point -> DuelDayPoint? in
            guard let date = parseLocalDate(point.localDate) else { return nil }
            let mineCats = iAmA ? point.a : point.b
            let theirsCats = iAmA ? point.b : point.a
            return DuelDayPoint(
                date: date,
                mineAura: auraFromCategories(mineCats),
                theirsAura: auraFromCategories(theirsCats),
                mineByDimension: dimensionMap(mineCats),
                theirsByDimension: dimensionMap(theirsCats)
            )
        }
        let sides = sides(of: challenge, myID: myID)
        var opponent = person(from: sides.opponent)
        opponent.name = firstName(of: sides.opponent)   // face-off voice: first names
        return DuelDetailVM(
            challengeID: challenge.id.uuidString,
            me: PersonRef(id: myID.uuidString, name: "You", handle: nil, hue: myHue),
            opponent: opponent,
            canChat: challenge.status == "active",
            history: history
        )
    }

    /// "2026-07-02" → ("W", "Wednesday"); falls back to a blank tick.
    static func weekday(fromLocalDate localDate: String) -> (short: String, full: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        guard let date = formatter.date(from: localDate) else { return ("·", "") }
        formatter.dateFormat = "EEEEE"
        let short = formatter.string(from: date)
        formatter.dateFormat = "EEEE"
        return (short, formatter.string(from: date))
    }

    // MARK: People (Stage 1)

    static func peopleList(
        friends: [FriendRowDTO],
        rivals: [SuggestedRivalDTO],
        activeOpponentIDs: Set<String>,
        inviteLink: String
    ) -> PeopleList {
        var friendRows: [FriendRow] = []
        var incoming: [FriendRequestRow] = []
        var outgoing: [FriendRequestRow] = []

        for row in friends {
            guard let friend = row.friend else { continue }
            let ref = person(from: friend)
            switch row.status {
            case "accepted":
                friendRows.append(FriendRow(
                    id: row.id.uuidString, person: ref,
                    subtitle: row.since.prefix(10).description,
                    isDueling: activeOpponentIDs.contains(ref.id)
                ))
            case "pending":
                if row.direction == "incoming" {
                    incoming.append(FriendRequestRow(id: row.id.uuidString, person: ref))
                } else {
                    outgoing.append(FriendRequestRow(id: row.id.uuidString, person: ref))
                }
            default: break
            }
        }

        let suggestions = rivals.map {
            RivalSuggestion(id: $0.user.id?.uuidString ?? UUID().uuidString, person: person(from: $0.user), reason: $0.reason)
        }

        return PeopleList(
            friends: friendRows, incomingRequests: incoming, outgoingRequests: outgoing,
            suggestions: suggestions, inviteLink: inviteLink
        )
    }

    // MARK: Duel chat

    private static let categoryEmoji: [String: String] = [
        "sleep": "🌙", "activity": "🚶", "recovery": "💚", "diet": "🥗", "screen": "📵",
    ]

    static func chatMessage(from dto: DuelMessageDTO, myID: UUID) -> ChatMessage {
        ChatMessage(
            id: dto.id.uuidString,
            sender: dto.senderId == myID ? .me : .them,
            text: dto.body,
            sentAt: ISODate.parse(dto.createdAt)
        )
    }

    /// Chat chrome subtitle: "dueling · day 3 of 7" while live, else the state.
    static func chatDayLine(_ challenge: ChallengeDTO) -> String {
        switch challenge.status {
        case "active": return "dueling · \(duelKicker(challenge).lowercased())"
        case "completed": return "duel ended"
        default: return duelKicker(challenge).lowercased()
        }
    }

    /// Auto-highlight card: the category the caller leads by the most today
    /// (mirrors the prototype's "You won Sleep · +12"). `nil` when nothing leads.
    static func chatHighlight(sides: DuelSides) -> ChatHighlight? {
        let best = sides.myToday
            .map { (category: $0.key, gap: $0.value - (sides.theirToday[$0.key] ?? 0)) }
            .filter { $0.gap > 0 }
            .max { $0.gap < $1.gap }
        guard let best else { return nil }
        let name = categoryDisplayNames[best.category] ?? best.category.capitalized
        return ChatHighlight(
            emoji: categoryEmoji[best.category] ?? "✨",
            title: "You won \(name) · +\(best.gap)",
            sub: "Auto-highlight"
        )
    }

    static func chatThread(challenge: ChallengeDTO, messages: [DuelMessageDTO], myID: UUID) -> ChatThread {
        let sides = sides(of: challenge, myID: myID)
        return ChatThread(
            opponent: person(from: sides.opponent),
            dayLine: chatDayLine(challenge),
            highlight: chatHighlight(sides: sides),
            messages: messages.map { chatMessage(from: $0, myID: myID) }
        )
    }

    // MARK: Pulse (Stage 2)

    static func relativeTime(_ iso: String, now: Date = .now) -> String {
        guard let date = ISODate.parse(iso) else { return "" }
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h" }
        return "\(Int(seconds / 86400))d"
    }

    static func pulsePost(from dto: PulsePostDTO, myID: UUID) -> PulsePostVM {
        let snapshot = dto.snapshot
        var metricLabel: String?
        var metricValue: Int?
        var duelMini: DuelMiniVM?
        var trophyEmoji: String?
        var trophyName: String?

        switch dto.kind {
        case "aura":
            metricLabel = "aura"
            metricValue = snapshot?["score"]?.intValue
        case "category":
            let category = snapshot?["category"]?.stringValue ?? ""
            metricLabel = categoryDisplayNames[category]?.lowercased() ?? category
            metricValue = snapshot?["score"]?.intValue
        case "streak":
            metricLabel = "day streak"
            metricValue = snapshot?["streak"]?.intValue
        case "duel":
            let opponentName = snapshot?["opponent"]?["display_name"]?.stringValue
                ?? snapshot?["opponent"]?["handle"]?.stringValue ?? "Rival"
            duelMini = DuelMiniVM(
                challengeID: "",
                myScore: snapshot?["score"]?.intValue ?? 0,
                opponentName: opponentName,
                opponentScore: snapshot?["opponent_score"]?.intValue ?? 0,
                gap: snapshot?["gap"]?.intValue ?? 0
            )
        case "trophy":
            let kind = snapshot?["kind"]?.stringValue ?? ""
            let display = trophyDisplay[kind]
            trophyEmoji = display?.0 ?? "🏆"
            trophyName = display?.1 ?? kind.replacingOccurrences(of: "_", with: " ").capitalized
        default: break
        }

        return PulsePostVM(
            id: dto.id.uuidString,
            author: person(from: dto.author),
            relativeTime: relativeTime(dto.createdAt),
            kind: dto.kind,
            body: dto.body,
            metricLabel: metricLabel,
            metricValue: metricValue,
            sparkline: nil,
            duelMini: duelMini,
            trophyEmoji: trophyEmoji,
            trophyName: trophyName,
            reactions: dto.reactions,
            myReactions: dto.myReactions,
            isMine: dto.author.id == myID
        )
    }

    static func pulseFeed(_ dto: PulseFeedDTO, myID: UUID) -> PulseFeedVM {
        PulseFeedVM(posts: dto.items.map { pulsePost(from: $0, myID: myID) }, nextCursor: dto.nextCursor)
    }

    static func postDetail(_ dto: PulsePostDetailDTO, myID: UUID) -> PostDetailVM {
        let post = pulsePost(from: PulsePostDTO(
            id: dto.id, author: dto.author, kind: dto.kind, body: dto.body,
            snapshot: dto.snapshot, mediaUrl: dto.mediaUrl, visibility: dto.visibility,
            leagueId: dto.leagueId, createdAt: dto.createdAt, reactions: dto.reactions,
            myReactions: dto.myReactions
        ), myID: myID)
        return PostDetailVM(
            post: post,
            reactedBy: dto.reactedBy.map { (person: person(from: $0.user), kind: $0.kind) }
        )
    }

    // MARK: Helpers

    static func typeIdentifier(of event: HealthEventDTO) -> String? {
        event.metadata?["type_identifier"]?.stringValue
    }

    static func timeLabel(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func durationLabel(seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        let (hours, mins) = minutes.quotientAndRemainder(dividingBy: 60)
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }

    /// `yyyy-MM-dd` in the user's current calendar/timezone — the backend's
    /// `local_date` bucketing convention.
    static func localDateString(_ date: Date = .now) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
    }
}
