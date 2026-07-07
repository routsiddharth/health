import SwiftUI

/// Full circle standings — the week's race drawn as one chart (every member
/// a line in their own hue, you emphasized), then this week / all-time
/// rows, your row lit in terracotta (arena-pulse-plan.md §4.2). Pushed from
/// an Arena·Circles card.
struct CircleDetailView: View {
    var leagueID: String
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var standings: CircleStandings?
    @State private var loadFailed = false
    @State private var segment = 0

    var body: some View {
        AuraScreen {
            PushHeader(standings?.clubLine ?? "Circle", onBack: { dismiss() })

            if let standings {
                AuraSegmented(options: ["This week", "All-time"], selection: $segment)
                    .padding(.bottom, 16)

                if segment == 0 {
                    raceCard(standings)
                }

                rows(segment == 0 ? standings.thisWeek : standings.allTime)

                Button {
                    push(.invite)
                } label: {
                    HStack {
                        Text("Invite a rival")
                            .font(.rounded(.bold, 13, relativeTo: .subheadline))
                            .foregroundStyle(Aura.terra)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Aura.terra)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.tapScale)
                .padding(.top, 6)
            } else if loadFailed {
                RetryCard { Task { await load(force: true) } }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .task { await load() }
    }

    /// The week as a race — every member's cumulative line overlaid, each
    /// in their identity hue; yours carries the full weight.
    @ViewBuilder
    private func raceCard(_ standings: CircleStandings) -> some View {
        let racers = standings.thisWeek.filter { $0.series.count > 1 }
        if racers.count > 1 {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "The race · this week")
                AuraChart(
                    series: racers.map { member in
                        ChartSeries(
                            id: "\(member.rank)-\(member.name)",
                            values: member.series,
                            color: Aura.lineTone(hue: member.hue),
                            lineWidth: member.isMe ? 2.6 : 2,
                            emphasis: member.isMe ? 1 : 0.45
                        )
                    },
                    tickLabels: standings.dayLabels
                )
                .frame(height: 132)
            }
            .padding(16)
            .auraCard()
            .padding(.bottom, 14)
        }
    }

    private func rows(_ members: [CircleMember]) -> some View {
        VStack(spacing: 10) {
            ForEach(members) { member in
                HStack(spacing: 4) {
                    StandingRow(member: member)
                    if let delta = member.delta {
                        MovementBadge(delta: delta == 0 ? nil : delta)
                            .padding(.leading, -6)
                    }
                }
            }
        }
        .id(segment)
        .animation(.auraStandard, value: segment)
    }

    private func load(force: Bool = false) async {
        guard force || standings == nil else { return }
        loadFailed = false
        do {
            standings = try await store.api.circleDetail(leagueID: leagueID)
        } catch {
            loadFailed = true
        }
    }
}
