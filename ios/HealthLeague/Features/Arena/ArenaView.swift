import SwiftUI

/// Competition tab root — Duels/Circles segmented, with "Challenge a
/// friend" kept first-class (arena-pulse-plan.md §4.1).
struct ArenaView: View {
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @State private var segment = 0

    var body: some View {
        AuraScreen(clearsTabBar: true) {
            VStack(alignment: .leading, spacing: 3) {
                KickerText(text: "Recovery season · week 14")
                Text("Arena")
                    .font(.serif(30))
                    .foregroundStyle(Aura.ink)
            }
            .padding(.top, 8)
            .padding(.bottom, 14)

            AuraSegmented(options: ["Duels", "Circles"], selection: $segment)
                .padding(.bottom, 16)

            if let arena = store.arena {
                if segment == 0 {
                    duelsSegment(arena)
                } else {
                    circlesSegment(arena)
                }
            } else if store.loadFailures.contains(.arena) {
                RetryCard {
                    Task { await store.loadArena(force: true) }
                }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .task { await store.loadArena() }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: store.arena == nil)
        .onAppear { segment = store.initialArenaSegment }
    }

    // MARK: Duels

    @ViewBuilder
    private func duelsSegment(_ arena: ArenaOverview) -> some View {
        ChallengeHero {
            push(.people(segment: .find))
        }
        .padding(.bottom, 16)

        ForEach(arena.activeDuels) { duel in
            Button {
                push(.duelDetail(challengeID: duel.id))
            } label: {
                activeDuelHero(duel)
            }
            .buttonStyle(.tapScale)
            .padding(.bottom, 14)
        }

        if !arena.suggestedRivals.isEmpty {
            SectionLabel(text: "Suggested rivals")
                .padding(.bottom, 10)
            VStack(spacing: 9) {
                ForEach(arena.suggestedRivals) { rival in
                    rivalRow(rival)
                }
            }
        } else if arena.activeDuels.isEmpty {
            EmptyState(
                headline: "No suggestions yet",
                subtitle: "Invite from contacts or share your link — rivals will show up here once you have friends.",
                ctaTitle: "Invite from contacts",
                onCTA: { push(.invite) },
                ghostTitle: "Share invite link",
                onGhost: { push(.invite) }
            )
        }

        Text("Duels are pride-only — best of 7 days across 5 dimensions.")
            .font(.hanken(.semiBold, 10.5, relativeTo: .caption2))
            .foregroundStyle(Aura.muted)
            .padding(.top, 16)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private func activeDuelHero(_ duel: DuelSummary) -> some View {
        HStack {
            VStack(spacing: 8) {
                Orb(hue: 214, size: 68, value: duel.myScore)
                Text("You").font(.hanken(.extraBold, 12, relativeTo: .footnote)).foregroundStyle(Aura.ink)
            }
            Spacer()
            VStack(spacing: 3) {
                Text(duel.myScore >= duel.opponentScore ? "You +\(duel.myScore - duel.opponentScore)" : "\(duel.opponent.name) +\(duel.opponentScore - duel.myScore)")
                    .font(.hanken(.extraBold, 13, relativeTo: .footnote))
                    .foregroundStyle(Aura.terra)
                Text(duel.kickerLine)
                    .font(.hanken(.semiBold, 10, relativeTo: .caption2))
                    .foregroundStyle(Aura.muted)
                Text("Open duel →")
                    .font(.hanken(.bold, 11, relativeTo: .caption))
                    .foregroundStyle(Aura.terra)
            }
            Spacer()
            VStack(spacing: 8) {
                Orb(hue: duel.opponent.hue, size: 68, value: duel.opponentScore, style: .dim)
                Text(duel.opponent.name).font(.hanken(.extraBold, 12, relativeTo: .footnote)).foregroundStyle(Aura.ink)
            }
        }
        .padding(16)
        .auraCard()
    }

    private func rivalRow(_ rival: RivalSuggestion) -> some View {
        HStack(spacing: 12) {
            Orb(hue: rival.person.hue, size: 40, initials: String(rival.person.name.prefix(1)))
            VStack(alignment: .leading, spacing: 1) {
                Text(rival.person.name)
                    .font(.hanken(.extraBold, 14.5, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Text(rival.reason)
                    .font(.hanken(.semiBold, 11.5, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }
            Spacer()
            Button {
                Task {
                    _ = try? await store.api.challenge(userID: rival.id)
                }
            } label: {
                Text("Duel")
                    .font(.hanken(.extraBold, 12, relativeTo: .footnote))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Aura.terra))
            }
            .buttonStyle(.tapScale)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .auraCard(radius: Aura.Radius.row)
    }

    // MARK: Circles

    @ViewBuilder
    private func circlesSegment(_ arena: ArenaOverview) -> some View {
        if arena.circles.isEmpty {
            EmptyState(
                headline: "No circles yet.",
                subtitle: "Circles are your weekly leaderboard — friends, family, or your gym.",
                ctaTitle: "Start a circle",
                onCTA: {}
            )
        } else {
            VStack(spacing: 10) {
                ForEach(arena.circles) { circle in
                    Button {
                        push(.circleDetail(leagueID: circle.id))
                    } label: {
                        circleCard(circle)
                    }
                    .buttonStyle(.tapScale)
                }
            }

            Button {
                // Create/join sheet is a follow-up affordance.
            } label: {
                HStack {
                    Text("Start or join a circle")
                        .font(.hanken(.bold, 13.5, relativeTo: .subheadline))
                        .foregroundStyle(Aura.muted)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Aura.muted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .auraCard(radius: Aura.Radius.row)
            }
            .buttonStyle(.tapScale)
            .padding(.top, 6)
        }
    }

    private func circleCard(_ circle: CircleSummary) -> some View {
        HStack(spacing: 12) {
            Text(circle.rank.map { "#\($0)" } ?? "—")
                .font(.serif(20))
                .foregroundStyle(circle.rank == 1 ? Aura.terra : Aura.ink)
                .frame(width: 34, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(circle.name)
                        .font(.hanken(.extraBold, 15, relativeTo: .body))
                        .foregroundStyle(Aura.ink)
                    MovementBadge(delta: circle.delta == 0 ? nil : circle.delta)
                }
                Text(circleSubtitle(circle))
                    .font(.hanken(.semiBold, 11.5, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
                AvatarStack(people: circle.memberHues.enumerated().map {
                    PersonRef(id: "\(circle.id)-\($0.offset)", name: "", handle: nil, hue: $0.element)
                }, size: 20)
                .padding(.top, 2)
            }

            Spacer()

            if let score = circle.totalScore {
                Text(score.formatted())
                    .font(.hanken(.extraBold, 16, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                    .monospacedDigit()
            }
        }
        .padding(14)
        .auraCard()
    }

    private func circleSubtitle(_ circle: CircleSummary) -> String {
        let members = "\(circle.memberCount) members"
        guard let gap = circle.leadOrGap else { return members }
        if circle.rank == 1 { return "\(members) · you lead by \(gap)" }
        return "\(members) · \(abs(gap)) behind 1st"
    }
}
