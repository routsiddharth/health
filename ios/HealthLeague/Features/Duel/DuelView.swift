import SwiftUI

/// 1v1 head-to-head — two orbs, category scoreboard, chat entry, nudge.
struct DuelView: View {
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @State private var liveScores: (mine: Int, theirs: Int)?

    var body: some View {
        AuraScreen(clearsTabBar: true) {
            if let duel = store.duel, !duel.hasOpponent {
                emptyState
            } else if let duel = store.duel {
                VStack(spacing: 3) {
                    KickerText(text: duel.kickerLine)
                    Text("You vs \(duel.opponentName)")
                        .font(.serif(28))
                        .foregroundStyle(Aura.ink)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
                .padding(.bottom, 6)

                faceOff(duel)
                categories(duel)

                CTABanner(
                    emoji: "💬",
                    title: "Chat & highlights",
                    subtitle: duel.unreadLine
                ) {
                    push(.chat)
                }
                .padding(.top, 16)

                NudgeBar(placeholder: "Send \(duel.opponentName) a nudge…") {
                    // playful confirmation only in V1
                }
                .padding(.top, 16)
            } else if store.loadFailures.contains(.duel) {
                RetryCard {
                    Task { await store.loadDuel(force: true) }
                }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .task { await store.loadDuel() }
        .task { await listenForScores() }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: store.duel == nil)
    }

    // MARK: Empty state (live, no active challenge)

    private var emptyState: some View {
        VStack(spacing: 10) {
            Orb(size: 120, style: .dim)
                .padding(.top, 60)
            Text("No duel running")
                .font(.serif(26))
                .foregroundStyle(Aura.ink)
                .padding(.top, 10)
            Text("Challenge a friend to a 7-day matchup —\nscores stay private, bragging rights don't.")
                .font(.hanken(.medium, 13.5, relativeTo: .footnote))
                .foregroundStyle(Aura.inkWarm)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            AuraButton(title: "+ Invite a rival") {
                push(.invite)
            }
            .padding(.top, 14)
            .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Orb face-off

    private func faceOff(_ duel: DuelState) -> some View {
        HStack {
            side(name: "You", score: liveScores?.mine ?? duel.myScore, style: .live)
            Spacer()
            VStack(spacing: 4) {
                Text("VS")
                    .font(.hanken(.extraBold, 16, relativeTo: .body))
                    .foregroundStyle(Aura.terra)
                Text("+\((liveScores?.mine ?? duel.myScore) - (liveScores?.theirs ?? duel.opponentScore))")
                    .font(.hanken(.extraBold, 10, relativeTo: .caption2))
                    .kerning(0.6)
                    .foregroundStyle(Aura.muted)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            Spacer()
            side(name: duel.opponentName, score: liveScores?.theirs ?? duel.opponentScore, style: .dim)
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .padding(.bottom, 20)
    }

    private func side(name: String, score: Int, style: Orb.Style) -> some View {
        VStack(spacing: 10) {
            Orb(size: 104, value: score, style: style, countUp: style == .live)
            Text(name)
                .font(.hanken(.extraBold, 13, relativeTo: .footnote))
                .foregroundStyle(Aura.ink)
        }
    }

    // MARK: Category scoreboard

    private func categories(_ duel: DuelState) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(duel.categories.enumerated()), id: \.element.id) { index, category in
                HStack(spacing: 10) {
                    Text(category.name)
                        .font(.hanken(.bold, 14, relativeTo: .body))
                        .foregroundStyle(Aura.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text("\(category.mine)")
                        .font(.hanken(.extraBold, 14, relativeTo: .body))
                        .foregroundStyle(category.winning ? Aura.sage : Aura.muted)
                        .frame(width: 34)
                        .monospacedDigit()

                    Text(category.winning ? "YOU WIN" : "BEHIND")
                        .font(.hanken(.extraBold, 9, relativeTo: .caption2))
                        .kerning(0.5)
                        .foregroundStyle(category.winning ? Aura.winGreen : Aura.muted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(
                                category.winning
                                    ? Aura.sage.opacity(0.18)
                                    : Aura.ink.opacity(0.05)
                            )
                        )

                    Text("\(category.theirs)")
                        .font(.hanken(.extraBold, 14, relativeTo: .body))
                        .foregroundStyle(category.winning ? Aura.muted : Aura.sage)
                        .frame(width: 34)
                        .monospacedDigit()
                }
                .padding(.vertical, 13)
                .padding(.horizontal, 2)
                .overlay(alignment: .bottom) {
                    if index < duel.categories.count - 1 {
                        Rectangle().fill(Aura.line).frame(height: 1)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "\(category.name): you \(category.mine), \(store.duel?.opponentName ?? "them") \(category.theirs)." +
                    (category.winning ? " You're winning." : " You're behind.")
                )
            }
        }
    }

    // MARK: Live updates (mock realtime emits scripted momentum)

    private func listenForScores() async {
        for await scores in store.realtime.duelScores() {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                liveScores = scores
            }
        }
    }
}
