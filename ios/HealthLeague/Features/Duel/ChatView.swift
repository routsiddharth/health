import SwiftUI

/// Duel chat — the auto-highlight card plus a real, bottom-anchored message
/// thread backed by `duel_messages`. Messages send through the API and the
/// thread polls for the opponent's replies; optimistic sends echo instantly
/// and reconcile against the server copy.
struct ChatView: View {
    var challengeID: String

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// One-time context (opponent, day line, highlight).
    @State private var thread: ChatThread?
    /// Authoritative, server-backed messages (seeded on load, grown by polling).
    @State private var serverMessages: [ChatMessage] = []
    /// Optimistic sends not yet confirmed by the server.
    @State private var outbox: [ChatMessage] = []
    @State private var draft = ""
    @State private var loadFailed = false
    @FocusState private var inputFocused: Bool

    private static let bottomID = "chat-bottom"

    /// Server messages plus any optimistic sends the server hasn't echoed yet.
    private var displayed: [ChatMessage] {
        let confirmed = Set(serverMessages.filter { $0.sender == .me }.map(\.text))
        return serverMessages + outbox.filter { !confirmed.contains($0.text) }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            if let thread {
                messageList(thread)
            } else if loadFailed {
                Spacer()
                RetryCard(message: "Couldn't load this chat.") { Task { await loadThread() } }
                    .padding(.horizontal, Aura.screenPadding)
                Spacer()
            } else {
                Spacer()
                ProgressView().tint(Aura.terra)
                Spacer()
            }
        }
        .background(Aura.bg.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            if thread != nil { composer }
        }
        .task { await loadThread() }
        .task(id: challengeID) { await pollLoop() }
    }

    // MARK: Header

    private var header: some View {
        PushHeader(
            thread?.opponent.name ?? "Duel chat",
            subtitle: thread.map { "● \($0.dayLine)" },
            onBack: { dismiss() }
        ) {
            if let opponent = thread?.opponent {
                Orb(hue: opponent.hue, size: Orb.Size.inline, initials: String(opponent.name.prefix(1)))
                    .overlay(Circle().strokeBorder(Aura.card, lineWidth: 2))
            }
        }
        .padding(.horizontal, Aura.screenPadding)
    }

    // MARK: Message list (bottom-anchored)

    private func messageList(_ thread: ChatThread) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let highlight = thread.highlight {
                        highlightCard(highlight)
                            .padding(.bottom, 4)
                    }
                    ForEach(displayed) { message in
                        bubble(for: message)
                            .id(message.id)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    Color.clear.frame(height: 1).id(Self.bottomID)
                }
                .padding(.horizontal, Aura.screenPadding)
                .padding(.top, 8)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: displayed.count) { _, _ in scrollToBottom(proxy) }
            .onChange(of: inputFocused) { _, focused in if focused { scrollToBottom(proxy) } }
            .onAppear { scrollToBottom(proxy, animated: false) }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        if animated {
            withAnimation(.auraSnappy) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
        } else {
            proxy.scrollTo(Self.bottomID, anchor: .bottom)
        }
    }

    /// Auto-highlight card — CSS `.hl`.
    private func highlightCard(_ highlight: ChatHighlight) -> some View {
        HStack(spacing: 12) {
            Text(highlight.emoji)
                .font(.system(size: 24))
            VStack(alignment: .leading, spacing: 1) {
                Text(highlight.title)
                    .font(.rounded(.heavy, 13, relativeTo: .subheadline))
                    .foregroundStyle(Aura.ink)
                Text(highlight.sub)
                    .font(.rounded(.semibold, 11, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Aura.card, Color(hex: 0xF2E7D6)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Aura.line, lineWidth: 1)
                )
        )
        .auraCardShadow()
    }

    @ViewBuilder
    private func bubble(for message: ChatMessage) -> some View {
        switch message.sender {
        case .me: Bubble(kind: .me, text: message.text)
        case .them: Bubble(kind: .them, text: message.text)
        case .system: Bubble(kind: .system, text: message.text)
        }
    }

    // MARK: Composer

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 9) {
            TextField(
                "Message \(thread?.opponent.name ?? "")…",
                text: $draft, axis: .vertical
            )
            .font(.rounded(.semibold, 14, relativeTo: .body))
            .foregroundStyle(Aura.ink)
            .tint(Aura.terra)
            .lineLimit(1 ... 5)
            .focused($inputFocused)
            .padding(.vertical, 9)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Aura.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Aura.line, lineWidth: 1)
                    )
            )

            Button {
                send()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(canSend ? Aura.terra : Aura.terra.opacity(0.35)))
            }
            .buttonStyle(.tapScale)
            .disabled(!canSend)
        }
        .padding(.horizontal, Aura.screenPadding)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Aura.bg)
    }

    // MARK: Actions

    private func loadThread() async {
        loadFailed = false
        do {
            let loaded = try await store.api.chatThread(challengeID: challengeID)
            thread = loaded
            merge(loaded.messages)
        } catch {
            loadFailed = true
        }
    }

    /// Poll for the opponent's replies while the screen is open.
    private func pollLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(6))
            if Task.isCancelled { return }
            if let latest = try? await store.api.chatMessages(challengeID: challengeID) {
                withAnimation(.auraSnappy) { merge(latest) }
            }
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Haptics.light()
        draft = ""

        let optimistic = ChatMessage(id: "local-\(UUID().uuidString)", sender: .me, text: text, sentAt: Date())
        withAnimation(.auraSnappy) { outbox.append(optimistic) }

        Task {
            do {
                let saved = try await store.api.sendChatMessage(challengeID: challengeID, body: text)
                withAnimation(.auraSnappy) {
                    merge([saved])
                    outbox.removeAll { $0.id == optimistic.id }
                }
            } catch {
                // Keep the optimistic bubble so the text isn't lost — the user
                // can see it didn't confirm and retype if needed.
            }
        }
    }

    /// Append-only merge keyed by id — polling never reorders or drops what's
    /// already on screen; new (newest) messages append in arrival order.
    private func merge(_ incoming: [ChatMessage]) {
        let existing = Set(serverMessages.map(\.id))
        let fresh = incoming.filter { !existing.contains($0.id) }
        guard !fresh.isEmpty else { return }
        serverMessages.append(contentsOf: fresh)
    }
}
