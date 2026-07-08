import SwiftUI

/// The "battlefront" — a permanent 1v1 rivalry. Aura is a daily score, so the
/// two players' days are overlaid on one chart whose window you change like
/// Apple Health (W · M · 3M · 6M). Scrub the chart or step day-by-day and the
/// face-off orbs, headline, and per-dimension rows all track the chosen day.
struct DuelDetailView: View {
    var challengeID: String
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var detail: DuelDetailVM?
    @State private var loadFailed = false
    @State private var range: DuelRange = .month
    /// Index into `rangedHistory`; `nil` = latest day (no scrub).
    @State private var cursorIndex: Int?

    var body: some View {
        AuraScreen {
            PushHeader("Rivalry", onBack: { dismiss() }) {
                if let detail, detail.canChat {
                    Button {
                        push(.chat(challengeID: challengeID))
                    } label: {
                        Image(systemName: "message.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Aura.terra)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Aura.terra.opacity(0.12)))
                    }
                }
            }

            if let detail, let point = cursorPoint {
                VStack(spacing: 3) {
                    KickerText(text: kicker(point))
                    Text(headline(detail, point))
                        .font(.serif(24))
                        .foregroundStyle(Aura.ink)
                        .contentTransition(.opacity)
                        .animation(.auraSnappy, value: headline(detail, point))
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)

                faceOff(detail, point)

                rangeSelector
                    .padding(.bottom, 6)

                recordLine
                    .padding(.bottom, 12)

                if rangedHistory.count > 1 {
                    AuraChart(
                        series: [
                            ChartSeries(
                                id: "you",
                                values: rangedHistory.map { Double($0.mineAura) },
                                color: Aura.lineTone(hue: detail.me.hue)
                            ),
                            ChartSeries(
                                id: detail.opponent.name,
                                values: rangedHistory.map { Double($0.theirsAura) },
                                color: Aura.lineTone(hue: detail.opponent.hue),
                                emphasis: 0.55
                            ),
                        ],
                        tickLabels: chartTicks,
                        contestedRibbon: true,
                        onScrub: { index in cursorIndex = index }
                    )
                    .frame(height: 150)
                    .padding(.bottom, 6)

                    dayStepper
                        .padding(.bottom, 22)
                } else {
                    Text("Not enough history yet — the race draws itself in day by day.")
                        .font(.rounded(.semibold, 13, relativeTo: .footnote))
                        .foregroundStyle(Aura.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                }

                SectionLabel(text: "By dimension")
                    .padding(.bottom, 10)
                VStack(spacing: 10) {
                    ForEach(MetricKind.allCases) { kind in
                        dimensionRow(detail, kind, point)
                    }
                }
            } else if loadFailed {
                RetryCard { Task { await load(force: true) } }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .task { await load() }
        .onChange(of: range) { _, _ in cursorIndex = nil }
    }

    // MARK: Derived

    /// The selected window of daily history (oldest → newest).
    private var rangedHistory: [DuelDayPoint] {
        guard let history = detail?.history, !history.isEmpty else { return [] }
        return Array(history.suffix(range.days))
    }

    private var cursorPoint: DuelDayPoint? {
        let history = rangedHistory
        guard !history.isEmpty else { return nil }
        if let index = cursorIndex, history.indices.contains(index) { return history[index] }
        return history.last
    }

    private var isLatest: Bool {
        cursorIndex == nil || cursorIndex == rangedHistory.count - 1
    }

    private var daysWon: Int {
        rangedHistory.filter { $0.mineAura > $0.theirsAura }.count
    }

    // MARK: Header text

    private func kicker(_ point: DuelDayPoint) -> String {
        isLatest ? "TODAY" : Self.dayFormatter.string(from: point.date).uppercased()
    }

    private func headline(_ detail: DuelDetailVM, _ point: DuelDayPoint) -> String {
        let gap = point.mineAura - point.theirsAura
        let past = !isLatest
        if gap > 0 { return past ? "You led by \(gap)" : "You're ahead by \(gap)" }
        if gap < 0 { return "\(detail.opponent.name) \(past ? "led" : "leads") by \(-gap)" }
        return "Dead even"
    }

    // MARK: Face-off

    private func faceOff(_ detail: DuelDetailVM, _ point: DuelDayPoint) -> some View {
        HStack {
            side(person: detail.me, aura: point.mineAura, trailing: point.mineAura < point.theirsAura)
            Spacer()
            Text("VS")
                .font(.rounded(.heavy, 15, relativeTo: .body))
                .foregroundStyle(Aura.terra)
            Spacer()
            side(person: detail.opponent, aura: point.theirsAura, trailing: point.theirsAura < point.mineAura)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 16)
    }

    private func side(person: PersonRef, aura: Int, trailing: Bool) -> some View {
        VStack(spacing: 10) {
            Orb(
                hue: person.hue, size: Orb.Size.faceOff, value: aura,
                animate: true,
                breathPeriod: trailing ? 3.8 : 4.8,
                // Only the day's leader glows; the trailing side goes dark.
                glowing: !trailing
            )
            Text(person.name)
                .font(.rounded(.heavy, 13, relativeTo: .footnote))
                .foregroundStyle(Aura.ink)
        }
    }

    // MARK: Range + record

    private var rangeSelector: some View {
        AuraSegmented(
            options: DuelRange.allCases.map(\.label),
            selection: Binding(
                get: { range.rawValue },
                set: { if let picked = DuelRange(rawValue: $0) { range = picked } }
            )
        )
    }

    private var recordLine: some View {
        let total = rangedHistory.count
        let label = total > 0 ? "You've won \(daysWon) of \(total) days" : "No scored days in range"
        return Text(label)
            .font(.rounded(.bold, 12, relativeTo: .footnote))
            .foregroundStyle(daysWon * 2 >= total ? Aura.sage : Aura.muted)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    // MARK: Chart ticks + day stepper

    private var chartTicks: [String] {
        let history = rangedHistory
        guard history.count > 1 else { return [] }
        if range == .week {
            return history.map { Self.weekdayLetterFormatter.string(from: $0.date) }
        }
        let markerCount = 4
        return (0 ..< markerCount).map { i in
            let index = Int((Double(i) * Double(history.count - 1) / Double(markerCount - 1)).rounded())
            return Self.monthDayFormatter.string(from: history[index].date)
        }
    }

    private var dayStepper: some View {
        let history = rangedHistory
        let current = cursorIndex ?? (history.count - 1)
        return HStack {
            stepButton(system: "chevron.left", enabled: current > 0) { step(-1) }
            Spacer()
            Text(cursorPoint.map { Self.fullDayFormatter.string(from: $0.date) } ?? " ")
                .font(.rounded(.heavy, 13, relativeTo: .subheadline))
                .foregroundStyle(Aura.ink)
                .contentTransition(.opacity)
            Spacer()
            stepButton(system: "chevron.right", enabled: current < history.count - 1) { step(1) }
        }
        .padding(.horizontal, 4)
    }

    private func stepButton(system: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard enabled else { return }
            Haptics.light()
            action()
        } label: {
            Image(systemName: system)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Aura.ink)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Aura.card).overlay(Circle().strokeBorder(Aura.line, lineWidth: 1)))
        }
        .buttonStyle(.tapScale)
        .opacity(enabled ? 1 : 0.3)
        .disabled(!enabled)
    }

    private func step(_ delta: Int) {
        let history = rangedHistory
        guard !history.isEmpty else { return }
        let current = cursorIndex ?? (history.count - 1)
        withAnimation(.auraSnappy) {
            cursorIndex = min(max(current + delta, 0), history.count - 1)
        }
    }

    // MARK: By dimension (history)

    private func dimensionRow(_ detail: DuelDetailVM, _ kind: MetricKind, _ point: DuelDayPoint) -> some View {
        let mine = point.mineByDimension[kind] ?? 0
        let theirs = point.theirsByDimension[kind] ?? 0
        let mineColor = Aura.lineTone(hue: detail.me.hue)
        let theirsColor = Aura.lineTone(hue: detail.opponent.hue)
        return VStack(spacing: 8) {
            HStack {
                Text("\(mine)")
                    .font(.rounded(.heavy, 13, relativeTo: .footnote))
                    .foregroundStyle(mine >= theirs ? mineColor : Aura.muted)
                    .monospacedDigit()
                Spacer()
                Text(kind.duelName)
                    .font(.rounded(.bold, 12, relativeTo: .footnote))
                    .foregroundStyle(Aura.ink)
                Spacer()
                Text("\(theirs)")
                    .font(.rounded(.heavy, 13, relativeTo: .footnote))
                    .foregroundStyle(theirs > mine ? theirsColor : Aura.muted)
                    .monospacedDigit()
            }
            if rangedHistory.count > 1 {
                AuraChart(
                    series: [
                        ChartSeries(
                            id: "m", values: rangedHistory.map { Double($0.mineByDimension[kind] ?? 0) },
                            color: mineColor, lineWidth: 1.8, emphasis: 0.9
                        ),
                        ChartSeries(
                            id: "t", values: rangedHistory.map { Double($0.theirsByDimension[kind] ?? 0) },
                            color: theirsColor, lineWidth: 1.8, emphasis: 0.45
                        ),
                    ]
                )
                .frame(height: 30)
            }
        }
        .padding(14)
        .auraCard(radius: Aura.Radius.row)
    }

    // MARK: Load

    private func load(force: Bool = false) async {
        guard force || detail == nil else { return }
        loadFailed = false
        do {
            detail = try await store.api.duelDetail(challengeID: challengeID)
        } catch {
            loadFailed = true
        }
    }

    // MARK: Formatters

    private static let dayFormatter: DateFormatter = formatter("EEE · MMM d")        // "Tue · Jul 8"
    private static let fullDayFormatter: DateFormatter = formatter("EEE, MMM d")      // "Tue, Jul 8"
    private static let monthDayFormatter: DateFormatter = formatter("MMM d")          // "Jul 8"
    private static let weekdayLetterFormatter: DateFormatter = formatter("EEEEE")     // "T"

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}
