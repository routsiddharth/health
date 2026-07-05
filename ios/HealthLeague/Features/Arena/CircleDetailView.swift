import SwiftUI

/// Full circle standings — this week / all-time, your row lit in
/// terracotta (arena-pulse-plan.md §4.2). Pushed from an Arena·Circles card.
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

                rows(segment == 0 ? standings.thisWeek : standings.allTime)

                Button {
                    push(.invite)
                } label: {
                    HStack {
                        Text("Invite a rival")
                            .font(.hanken(.bold, 13.5, relativeTo: .subheadline))
                            .foregroundStyle(Aura.terra)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Aura.terra)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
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

    private func rows(_ members: [CircleMember]) -> some View {
        VStack(spacing: 9) {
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
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: segment)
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
