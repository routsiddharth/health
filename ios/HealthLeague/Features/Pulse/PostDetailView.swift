import SwiftUI

/// Single-post detail — full card, reaction counts, "reacted by" list, and
/// a contextual CTA (arena-pulse-plan.md §4.8). The deep-link target for
/// reaction pushes.
struct PostDetailView: View {
    var postID: String
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var detail: PostDetailVM?
    @State private var loadFailed = false
    @State private var reported = false

    var body: some View {
        AuraScreen {
            PushHeader(detail?.post.author.name ?? "Post", onBack: { dismiss() }) {
                if let post = detail?.post, !post.isMine {
                    Menu {
                        ForEach(["spam", "abuse", "privacy", "other"], id: \.self) { reason in
                            Button(reason.capitalized) {
                                Task {
                                    try? await store.api.reportPost(postID: post.id, reason: reason)
                                    reported = true
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "flag")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Aura.muted)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Aura.ink.opacity(0.05)))
                    }
                    .disabled(reported)
                }
            }
            if reported {
                Text("Reported — thanks for flagging this.")
                    .font(.rounded(.semibold, 12, relativeTo: .footnote))
                    .foregroundStyle(Aura.muted)
                    .padding(.bottom, 8)
            }

            if let detail {
                PostCard(post: detail.post) { kind in
                    Task { await toggleReaction(kind: kind) }
                }

                if let duel = detail.post.duelMini, !duel.challengeID.isEmpty {
                    Button {
                        push(.duelDetail(challengeID: duel.challengeID))
                    } label: {
                        HStack {
                            Text("View duel →")
                                .font(.rounded(.heavy, 13, relativeTo: .subheadline))
                                .foregroundStyle(Aura.terra)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .auraCard(radius: Aura.Radius.row)
                    }
                    .buttonStyle(.tapScale)
                    .padding(.top, 14)
                }

                if !detail.reactedBy.isEmpty {
                    SectionLabel(text: "Reacted by")
                        .padding(.top, 20)
                        .padding(.bottom, 10)
                    VStack(spacing: 8) {
                        ForEach(Array(detail.reactedBy.enumerated()), id: \.offset) { _, entry in
                            HStack(spacing: 10) {
                                Orb(hue: entry.person.hue, size: Orb.Size.inline, initials: String(entry.person.name.prefix(1)))
                                Text(entry.person.name)
                                    .font(.rounded(.bold, 13, relativeTo: .footnote))
                                    .foregroundStyle(Aura.ink)
                                Spacer()
                                Text(emoji(for: entry.kind))
                            }
                        }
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

    private func emoji(for kind: String) -> String {
        ReactionBar.kinds.first { $0.key == kind }?.emoji ?? "❤️"
    }

    private func toggleReaction(kind: String) async {
        guard let post = detail?.post else { return }
        do {
            let updated = post.myReactions.contains(kind)
                ? try await store.api.unreact(postID: post.id, kind: kind)
                : try await store.api.react(postID: post.id, kind: kind)
            detail?.post = updated
        } catch {
            // Keep the prior optimistic state on failure.
        }
    }

    private func load(force: Bool = false) async {
        guard force || detail == nil else { return }
        loadFailed = false
        do {
            detail = try await store.api.postDetail(id: postID)
        } catch {
            loadFailed = true
        }
    }
}
