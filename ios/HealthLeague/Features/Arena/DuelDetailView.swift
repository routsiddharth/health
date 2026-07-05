import SwiftUI

/// The "battlefront" — lead number, week-long gap sparkline, five-dimension
/// comparison (arena-pulse-plan.md §4.3). Pushed from an Arena·Duels hero
/// or a Pulse duel post; always has an existing challenge.
struct DuelDetailView: View {
    var challengeID: String
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var detail: DuelDetailVM?
    @State private var loadFailed = false

    var body: some View {
        AuraScreen {
            PushHeader("Weekly Duel", onBack: { dismiss() }) {
                if let detail, detail.canChat {
                    Button {
                        push(.chat)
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
                    KickerText(text: detail.kickerLine)
                    Text("You're ahead by \(detail.myScore - detail.opponentScore)")
                        .font(.serif(24))
                        .foregroundStyle(Aura.ink)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 10)

                faceOff(detail)

                SectionLabel(text: "The gap · all week")
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                Sparkline(points: detail.series, stroke: Aura.terra, fill: true)
                    .frame(height: 70)
                    .padding(.bottom, 20)

                SectionLabel(text: "By dimension")
                    .padding(.bottom, 10)
                VStack(spacing: 14) {
                    ForEach(detail.categories) { category in
                        ComparisonBar(label: category.name, mine: category.mine, theirs: category.theirs)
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

    private func faceOff(_ detail: DuelDetailVM) -> some View {
        HStack {
            side(person: detail.me, score: detail.myScore)
            Spacer()
            Text("VS")
                .font(.hanken(.extraBold, 16, relativeTo: .body))
                .foregroundStyle(Aura.terra)
            Spacer()
            side(person: detail.opponent, score: detail.opponentScore)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 16)
    }

    private func side(person: PersonRef, score: Int) -> some View {
        VStack(spacing: 10) {
            Orb(hue: person.hue, size: 100, value: score, countUp: true)
            Text(person.name)
                .font(.hanken(.extraBold, 13, relativeTo: .footnote))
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
