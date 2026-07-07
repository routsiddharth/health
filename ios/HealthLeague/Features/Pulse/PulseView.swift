import SwiftUI

/// The social feed — friends'/circle moments with one-tap kudos
/// (arena-pulse-plan.md §4.4). The #1 growth/return surface: composer
/// stays even when the feed is empty.
struct PulseView: View {
    var push: (Route) -> Void
    var presentCompose: () -> Void

    @Environment(AppStore.self) private var store

    var body: some View {
        AuraScreen(clearsTabBar: true) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    KickerText(text: "Today · your people")
                    Text("Pulse")
                        .font(.serif(30))
                        .foregroundStyle(Aura.ink)
                }
                Spacer()
                friendsButton
            }
            .padding(.top, 8)
            .padding(.bottom, 14)

            PostComposer(
                name: store.profile?.name.split(separator: " ").first.map(String.init) ?? "you",
                hue: store.profile?.orbHue ?? 214,
                onTap: presentCompose
            )
            .padding(.bottom, 16)

            if let pulse = store.pulse {
                if pulse.posts.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 14) {
                        ForEach(Array(pulse.posts.enumerated()), id: \.element.id) { index, post in
                            Button {
                                push(.pulsePost(postID: post.id))
                            } label: {
                                PostCard(post: post) { kind in
                                    Task { await toggleReaction(post: post, kind: kind) }
                                }
                            }
                            .buttonStyle(.plain)
                            .cascadeIn(1 + index)
                        }
                    }

                    if pulse.nextCursor != nil {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                            .onAppear { Task { await store.loadMorePulse() } }
                    }
                }
            } else if store.loadFailures.contains(.pulse) {
                RetryCard { Task { await store.loadPulse(force: true) } }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .refreshable { await store.loadPulse(force: true) }
        .task { await store.loadPulse() }
        .task { await store.loadProfile() }
        .task { await store.loadPeople() }
    }

    /// Friends entry point — a circular icon top-right, badged when there are
    /// incoming requests waiting.
    private var friendsButton: some View {
        Button {
            Haptics.soft()
            push(.people(segment: .friends))
        } label: {
            Image(systemName: "person.2.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Aura.terra)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Aura.terra.opacity(0.12)))
                .overlay(Circle().strokeBorder(Aura.terra.opacity(0.18), lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if let count = store.people?.incomingRequests.count, count > 0 {
                        Text("\(count)")
                            .font(.rounded(.heavy, 10, relativeTo: .caption2))
                            .foregroundStyle(.white)
                            .frame(minWidth: 16, minHeight: 16)
                            .padding(.horizontal, 2)
                            .background(Circle().fill(Aura.terra))
                            .overlay(Circle().strokeBorder(Aura.bg, lineWidth: 1.5))
                            .offset(x: 4, y: -3)
                    }
                }
        }
        .buttonStyle(.tapScale)
        .accessibilityLabel("Friends")
    }

    private var emptyState: some View {
        EmptyState(
            headline: "Your circle's quiet.",
            subtitle: "Add a rival or two — their wins, streaks, and duels land here.",
            ctaTitle: "Find people →",
            onCTA: { push(.people(segment: .find)) },
            ghostTitle: "Share your invite link",
            onGhost: { push(.invite) }
        )
    }

    private func toggleReaction(post: PulsePostVM, kind: String) async {
        do {
            var updated: PulsePostVM
            if post.myReactions.contains(kind) {
                updated = try await store.api.unreact(postID: post.id, kind: kind)
            } else {
                updated = try await store.api.react(postID: post.id, kind: kind)
            }
            guard var pulse = store.pulse, let index = pulse.posts.firstIndex(where: { $0.id == post.id }) else { return }
            pulse.posts[index] = updated
        } catch {
            // Optimistic UI keeps the prior state visible on failure.
        }
    }
}

/// A post as it appears in the feed — header, body, an optional metric/
/// sparkline/duelmini/trophychip, and the reaction bar.
struct PostCard: View {
    var post: PulsePostVM
    var onReact: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Orb(hue: post.author.hue, size: Orb.Size.row, initials: String(post.author.name.prefix(1)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(post.author.name)
                        .font(.rounded(.heavy, 13, relativeTo: .subheadline))
                        .foregroundStyle(Aura.ink)
                    Text(post.relativeTime)
                        .font(.rounded(.semibold, 11, relativeTo: .caption))
                        .foregroundStyle(Aura.muted)
                }
                Spacer()
            }

            if let body = post.body {
                Text(body)
                    .font(.rounded(.medium, 13, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                    .lineSpacing(2)
            }

            if let label = post.metricLabel, let value = post.metricValue {
                let accent = Self.metricColor(for: label)
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text("\(value)")
                        .font(.serif(30))
                        .foregroundStyle(accent)
                    Text(label.uppercased())
                        .font(.rounded(.heavy, 10, relativeTo: .caption2))
                        .kerning(0.6)
                        .foregroundStyle(Aura.muted)
                }
                if let sparkline = post.sparkline {
                    Sparkline(points: sparkline, stroke: accent, fill: true, drawOn: true)
                        .frame(height: 36)
                }
            }

            if let duel = post.duelMini {
                // The snapshot is always built from the AUTHOR's perspective
                // (§7 — server-assembled at share time), so the "mine" side
                // is labeled with the author's name, not a hardcoded "You".
                HStack {
                    Text("\(post.isMine ? "You" : post.author.name) \(duel.myScore)").font(.rounded(.heavy, 13, relativeTo: .footnote))
                    Text("·").foregroundStyle(Aura.muted)
                    Text("\(duel.opponentName) \(duel.opponentScore)").font(.rounded(.heavy, 13, relativeTo: .footnote))
                    Spacer()
                    Text(duel.gap >= 0 ? "+\(duel.gap)" : "\(duel.gap)")
                        .font(.rounded(.heavy, 12, relativeTo: .caption))
                        .foregroundStyle(duel.gap >= 0 ? Aura.sage : Aura.terra)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Aura.ink.opacity(0.04)))
            }

            if let emoji = post.trophyEmoji, let name = post.trophyName {
                HStack(spacing: 8) {
                    Text(emoji).font(.system(size: 20))
                    Text(name)
                        .font(.rounded(.heavy, 13, relativeTo: .subheadline))
                        .foregroundStyle(Aura.ink)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Aura.diet.opacity(0.14)))
            }

            ReactionBar(reactions: post.reactions, mine: post.myReactions, onToggle: onReact)
        }
        .padding(16)
        .auraCard()
    }
}


private extension PostCard {
    /// Shared-metric posts carry their category's color; aura stays terra.
    static func metricColor(for label: String) -> Color {
        switch label.lowercased() {
        case "sleep": Aura.sleep
        case "move", "activity": Aura.move
        case "recovery", "recov": Aura.recovery
        case "diet": Aura.diet
        case "screen", "screen time": Aura.screen
        default: Aura.terra
        }
    }
}
