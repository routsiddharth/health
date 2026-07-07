import SwiftUI

/// The "battlefront" — face-off orbs, both players' week overlaid on one
/// chart (scrub it and the scores above follow), five-dimension butterfly
/// bars (arena-pulse-plan.md §4.3). Pushed from an Arena·Duels hero or a
/// Pulse duel post; always has an existing challenge.
struct DuelDetailView: View {
    var challengeID: String
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var detail: DuelDetailVM?
    @State private var loadFailed = false
    @State private var scrubbed: DuelSeriesPoint?

    var body: some View {
        AuraScreen {
            PushHeader("Weekly Duel", onBack: { dismiss() }) {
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

            if let detail {
                VStack(spacing: 3) {
                    KickerText(text: scrubbed?.dayName.uppercased() ?? detail.kickerLine)
                    Text(headline(detail))
                        .font(.serif(24))
                        .foregroundStyle(Aura.ink)
                        .contentTransition(.opacity)
                        .animation(.auraSnappy, value: headline(detail))
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)

                faceOff(detail)

                SectionLabel(text: "The week · side by side")
                    .padding(.top, 8)
                    .padding(.bottom, 8)

                if detail.series.count > 1 {
                    AuraChart(
                        series: [
                            ChartSeries(
                                id: "you",
                                values: detail.series.map(\.mine),
                                color: Aura.lineTone(hue: detail.me.hue)
                            ),
                            ChartSeries(
                                id: detail.opponent.name,
                                values: detail.series.map(\.theirs),
                                color: Aura.lineTone(hue: detail.opponent.hue),
                                emphasis: 0.55
                            ),
                        ],
                        tickLabels: detail.series.map(\.dayLabel),
                        contestedRibbon: true,
                        onScrub: { index in
                            scrubbed = index.flatMap {
                                detail.series.indices.contains($0) ? detail.series[$0] : nil
                            }
                        }
                    )
                    .frame(height: 150)
                    .padding(.bottom, 20)
                } else {
                    Text("Day one — the race draws itself in from tomorrow.")
                        .font(.rounded(.semibold, 13, relativeTo: .footnote))
                        .foregroundStyle(Aura.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                }

                SectionLabel(text: "By dimension")
                    .padding(.bottom, 10)
                VStack(spacing: 14) {
                    ForEach(Array(detail.categories.enumerated()), id: \.element.id) { index, category in
                        ComparisonBar(
                            label: category.name,
                            mine: category.mine,
                            theirs: category.theirs,
                            mineColor: Aura.lineTone(hue: detail.me.hue),
                            theirsColor: Aura.lineTone(hue: detail.opponent.hue),
                            appearDelay: 0.25 + 0.07 * Double(index)
                        )
                    }
                }
            } else if loadFailed {
                RetryCard { Task { await load(force: true) } }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .task { await load() }
    }

    /// Serif status line — tracks the scrubbed day, otherwise the live gap.
    private func headline(_ detail: DuelDetailVM) -> String {
        let gap: Int
        if let scrubbed {
            gap = Int(scrubbed.mine - scrubbed.theirs)
        } else {
            gap = detail.myScore - detail.opponentScore
        }
        if gap > 0 { return scrubbed != nil ? "You led by \(gap)" : "You're ahead by \(gap)" }
        if gap < 0 { return "\(detail.opponent.name) \(scrubbed != nil ? "led" : "leads") by \(-gap)" }
        return "Dead even"
    }

    private func faceOff(_ detail: DuelDetailVM) -> some View {
        HStack {
            side(
                person: detail.me,
                score: scrubbed.map { Int($0.mine) } ?? detail.myScore,
                trailing: detail.myScore < detail.opponentScore
            )
            Spacer()
            Text("VS")
                .font(.rounded(.heavy, 15, relativeTo: .body))
                .foregroundStyle(Aura.terra)
            Spacer()
            side(
                person: detail.opponent,
                score: scrubbed.map { Int($0.theirs) } ?? detail.opponentScore,
                trailing: detail.opponentScore < detail.myScore
            )
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 16)
    }

    private func side(person: PersonRef, score: Int, trailing: Bool) -> some View {
        VStack(spacing: 10) {
            Orb(
                hue: person.hue, size: Orb.Size.faceOff, value: score,
                animate: true, countUp: true,
                // The side that's behind breathes a touch quicker.
                breathPeriod: trailing ? 3.8 : 4.8,
                // Only the current leader's orb glows; the trailing side goes dark.
                glowing: !trailing
            )
            Text(person.name)
                .font(.rounded(.heavy, 13, relativeTo: .footnote))
                .foregroundStyle(Aura.ink)
        }
    }

    private func load(force: Bool = false) async {
        guard force || detail == nil else { return }
        loadFailed = false
        do {
            detail = try await store.api.duelDetail(challengeID: challengeID)
        } catch {
            loadFailed = true
        }
    }
}
