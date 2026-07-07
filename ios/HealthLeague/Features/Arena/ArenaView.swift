import SwiftUI

/// Competition tab root — Duels/Circles segmented, with "Challenge a
/// friend" kept first-class (arena-pulse-plan.md §4.1).
struct ArenaView: View {
    var push: (Route) -> Void
    var zoomNS: Namespace.ID

    @Environment(AppStore.self) private var store
    @State private var segment = 0
    @State private var challengingID: String?
    @State private var showCreateCircle = false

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
        .task { await store.loadProfile() }
        .animation(.auraGentle, value: store.arena == nil)
        .onAppear { segment = store.initialArenaSegment }
        .sheet(isPresented: $showCreateCircle) {
            CreateCircleView { newLeagueID in
                Task { await store.loadArena(force: true) }
                push(.circleDetail(leagueID: newLeagueID))
            }
        }
    }

    // MARK: Duels

    @ViewBuilder
    private func duelsSegment(_ arena: ArenaOverview) -> some View {
        ChallengeHero {
            push(.people(segment: .find))
        }
        .padding(.bottom, 16)
        .cascadeIn(0)

        ForEach(arena.activeDuels) { duel in
            Button {
                push(.duelDetail(challengeID: duel.id))
            } label: {
                activeDuelHero(duel)
                    .zoomSource(id: "duel-\(duel.id)", in: zoomNS)
            }
            .buttonStyle(.tapScale)
            .padding(.bottom, 14)
            .cascadeIn(1)
        }

        if !arena.suggestedRivals.isEmpty {
            SectionLabel(text: "Suggested rivals")
                .padding(.bottom, 10)
                .cascadeIn(2)
            VStack(spacing: 10) {
                ForEach(Array(arena.suggestedRivals.enumerated()), id: \.element.id) { index, rival in
                    rivalRow(rival)
                        .cascadeIn(3 + index)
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
            .font(.rounded(.semibold, 10, relativeTo: .caption2))
            .foregroundStyle(Aura.muted)
            .padding(.top, 16)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private func activeDuelHero(_ duel: DuelSummary) -> some View {
        HStack {
            VStack(spacing: 8) {
                Orb(hue: store.profile?.orbHue ?? 214, size: Orb.Size.duel, value: duel.myScore)
                Text("You").font(.rounded(.heavy, 12, relativeTo: .footnote)).foregroundStyle(Aura.ink)
            }
            Spacer()
            VStack(spacing: 3) {
                Text(duel.myScore >= duel.opponentScore ? "You +\(duel.myScore - duel.opponentScore)" : "\(duel.opponent.name) +\(duel.opponentScore - duel.myScore)")
                    .font(.rounded(.heavy, 13, relativeTo: .footnote))
                    .foregroundStyle(Aura.terra)
                Text(duel.kickerLine)
                    .font(.rounded(.semibold, 10, relativeTo: .caption2))
                    .foregroundStyle(Aura.muted)
                Text("Open duel →")
                    .font(.rounded(.bold, 11, relativeTo: .caption))
                    .foregroundStyle(Aura.terra)
            }
            Spacer()
            VStack(spacing: 8) {
                Orb(hue: duel.opponent.hue, size: Orb.Size.duel, value: duel.opponentScore, style: .dim)
                Text(duel.opponent.name).font(.rounded(.heavy, 12, relativeTo: .footnote)).foregroundStyle(Aura.ink)
            }
        }
        .padding(16)
        .auraCard()
    }

    private func rivalRow(_ rival: RivalSuggestion) -> some View {
        HStack(spacing: 12) {
            Orb(hue: rival.person.hue, size: Orb.Size.row, initials: String(rival.person.name.prefix(1)))
            VStack(alignment: .leading, spacing: 1) {
                Text(rival.person.name)
                    .font(.rounded(.heavy, 15, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Text(rival.reason)
                    .font(.rounded(.semibold, 11, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }
            Spacer()
            Button {
                Task { await sendChallenge(to: rival) }
            } label: {
                Group {
                    if challengingID == rival.id {
                        ProgressView().tint(.white)
                    } else {
                        Text("Duel")
                            .font(.rounded(.heavy, 12, relativeTo: .footnote))
                    }
                }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Aura.terra))
            }
            .buttonStyle(.tapScale)
            .disabled(challengingID != nil)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .auraCard(radius: Aura.Radius.row)
    }

    private func sendChallenge(to rival: RivalSuggestion) async {
        challengingID = rival.id
        defer { challengingID = nil }
        do {
            let challengeID = try await store.api.challenge(userID: rival.id)
            await store.loadArena(force: true)
            push(.duelDetail(challengeID: challengeID))
        } catch {
            // Arena stays put; the button just re-enables so they can retry.
        }
    }

    // MARK: Circles

    @ViewBuilder
    private func circlesSegment(_ arena: ArenaOverview) -> some View {
        if arena.circles.isEmpty {
            EmptyState(
                headline: "No circles yet.",
                subtitle: "Circles are your weekly leaderboard — friends, family, or your gym.",
                ctaTitle: "Start a circle",
                onCTA: { showCreateCircle = true }
            )
        } else {
            VStack(spacing: 10) {
                ForEach(arena.circles) { circle in
                    Button {
                        push(.circleDetail(leagueID: circle.id))
                    } label: {
                        circleCard(circle)
                            .zoomSource(id: "circle-\(circle.id)", in: zoomNS)
                    }
                    .buttonStyle(.tapScale)
                }
            }

            Button {
                showCreateCircle = true
            } label: {
                HStack {
                    Text("Start or join a circle")
                        .font(.rounded(.bold, 13, relativeTo: .subheadline))
                        .foregroundStyle(Aura.muted)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Aura.muted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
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
                        .font(.rounded(.heavy, 15, relativeTo: .body))
                        .foregroundStyle(Aura.ink)
                    MovementBadge(delta: circle.delta == 0 ? nil : circle.delta)
                }
                Text(circleSubtitle(circle))
                    .font(.rounded(.semibold, 11, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
                AvatarStack(people: circle.memberHues.enumerated().map {
                    PersonRef(id: "\(circle.id)-\($0.offset)", name: "", handle: nil, hue: $0.element)
                }, size: 20)
                .padding(.top, 2)
            }

            Spacer()

            if let score = circle.totalScore {
                Text(score.formatted())
                    .font(.rounded(.heavy, 15, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                    .monospacedDigit()
            }
        }
        .padding(16)
        .auraCard()
    }

    private func circleSubtitle(_ circle: CircleSummary) -> String {
        let members = "\(circle.memberCount) members"
        guard let gap = circle.leadOrGap else { return members }
        if circle.rank == 1 { return "\(members) · you lead by \(gap)" }
        return "\(members) · \(abs(gap)) behind 1st"
    }
}
