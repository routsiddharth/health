import SwiftUI

/// Duel chat — auto-highlight card, trash talk, nudges.
struct ChatView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var thread: ChatThread?
    @State private var sentNudges: [ChatMessage] = []

    var body: some View {
        AuraScreen {
            PushHeader("Jordan", subtitle: "● dueling · day 3/7") {
                dismiss()
            } trailing: {
                InitialAvatar(initial: "J", palette: .periwinkle, size: 36)
                    .overlay(Circle().strokeBorder(Aura.card, lineWidth: 2))
            }

            if let thread {
                highlight(thread)

                VStack(spacing: 9) {
                    ForEach(thread.messages + sentNudges) { message in
                        bubble(for: message)
                            .transition(.scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .opacity))
                    }
                }

                NudgeBar(placeholder: "Send a nudge…") {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                        sentNudges.append(.init(sender: .me, text: "👊 nudge sent"))
                    }
                }
                .padding(.top, 12)
            }
        }
        .task {
            thread = try? await store.api.chatThread()
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: thread == nil)
    }

    /// Auto-highlight card — CSS `.hl`.
    private func highlight(_ thread: ChatThread) -> some View {
        HStack(spacing: 12) {
            Text(thread.highlightEmoji)
                .font(.system(size: 24))
            VStack(alignment: .leading, spacing: 1) {
                Text(thread.highlightTitle)
                    .font(.hanken(.extraBold, 13.5, relativeTo: .subheadline))
                    .foregroundStyle(Aura.ink)
                Text(thread.highlightSub)
                    .font(.hanken(.semiBold, 11.5, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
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
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func bubble(for message: ChatMessage) -> some View {
        switch message.sender {
        case .me: Bubble(kind: .me, text: message.text)
        case .them: Bubble(kind: .them, text: message.text)
        case .system: Bubble(kind: .system, text: message.text)
        }
    }
}
