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

    static func duelState(challenge: ChallengeDTO?, myID: UUID, now: Date = .now) -> DuelState {
        guard let challenge else {
            return DuelState(
                opponentName: "—", opponentInitial: "?", opponentPalette: .periwinkle,
                kickerLine: "No duel running", myScore: 0, opponentScore: 0,
                categories: [], unreadLine: "", hasOpponent: false
            )
        }
        let sides = sides(of: challenge, myID: myID)
        let opponentName = firstName(of: sides.opponent)

        // "Day N of M" from the challenge window.
        var kicker = challenge.type.capitalized + " duel"
        if let start = ISODate.parse(challenge.startsAt), let end = ISODate.parse(challenge.endsAt) {
            let total = max(1, Int(ceil(end.timeIntervalSince(start) / 86400)))
            let day = min(total, max(1, Int(now.timeIntervalSince(start) / 86400) + 1))
            kicker = "Day \(day) of \(total) · \(challenge.type) duel"
        }

        let categories = challenge.categories.map { category in
            let mine = sides.myToday[category] ?? 0
            let theirs = sides.theirToday[category] ?? 0
            return DuelCategory(
                name: categoryDisplayNames[category] ?? category.capitalized,
                mine: mine, theirs: theirs, winning: mine >= theirs
            )
        }

        return DuelState(
            opponentName: opponentName,
            opponentInitial: String(opponentName.prefix(1)).uppercased(),
            opponentPalette: palette(for: sides.opponent.id),
            kickerLine: kicker,
            myScore: sides.myTotal,
            opponentScore: sides.theirTotal,
            categories: categories,
            unreadLine: "Trash talk & auto-highlights"
        )
    }

    /// Orb-line under Today's aura: "you lead Jordan by 35".
    static func duelLine(challenge: ChallengeDTO?, myID: UUID) -> String? {
        guard let challenge else { return nil }
        let sides = sides(of: challenge, myID: myID)
        let name = firstName(of: sides.opponent)
        let gap = sides.myTotal - sides.theirTotal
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

    /// Deterministic avatar palette from the user's id.
    static func palette(for id: UUID?) -> AvatarPalette {
        let palettes: [AvatarPalette] = [.periwinkle, .sage, .rose, .gold, .lavender]
        guard let id else { return .periwinkle }
        return palettes[abs(id.uuidString.hashValue) % palettes.count]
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
