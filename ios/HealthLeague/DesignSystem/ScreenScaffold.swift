import SwiftUI

/// Standard screen scaffold — CSS `.scr`: warm bg, 22pt gutters, hidden
/// indicators, and clearance for the floating tab bar on root screens.
struct AuraScreen<Content: View>: View {
    var clearsTabBar: Bool = false
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.horizontal, Aura.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, clearsTabBar ? Aura.tabBarClearance : Aura.screenPadding)
        }
        .background(Aura.bg)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Chat / callout bubble — CSS `.bub` (`them`, `me`, `sys`).
struct Bubble: View {
    enum Kind { case them, me, system }

    var kind: Kind
    var text: String

    var body: some View {
        switch kind {
        case .them:
            base
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18, bottomLeadingRadius: 5,
                        bottomTrailingRadius: 18, topTrailingRadius: 18,
                        style: .continuous
                    )
                    .fill(Aura.card)
                    .overlay(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18, bottomLeadingRadius: 5,
                            bottomTrailingRadius: 18, topTrailingRadius: 18,
                            style: .continuous
                        )
                        .strokeBorder(Aura.line, lineWidth: 1)
                    )
                )
                .frame(maxWidth: .infinity, alignment: .leading)
        case .me:
            base
                .foregroundStyle(.white)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18, bottomLeadingRadius: 18,
                        bottomTrailingRadius: 5, topTrailingRadius: 18,
                        style: .continuous
                    )
                    .fill(Aura.terra)
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .system:
            Text(text)
                .font(.hanken(.extraBold, 11.5, relativeTo: .caption))
                .kerning(0.2)
                .foregroundStyle(Aura.winGreen)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .padding(.horizontal, 14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Aura.sage.opacity(0.16))
                )
        }
    }

    private var base: some View {
        Text(text)
            .font(.hanken(.semiBold, 13.5, relativeTo: .subheadline))
            .foregroundStyle(kind == .me ? .white : Aura.ink)
            .lineSpacing(3)
            .padding(.vertical, 11)
            .padding(.horizontal, 14)
            .frame(maxWidth: 300, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Nudge composer bar — CSS `.nudge`.
struct NudgeBar: View {
    var placeholder: String
    var onSend: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Text(placeholder)
                .font(.hanken(.semiBold, 13, relativeTo: .footnote))
                .foregroundStyle(Aura.muted)
            Spacer()
            Button {
                Haptics.light()
                onSend()
            } label: {
                Text("Send")
                    .font(.hanken(.extraBold, 13, relativeTo: .footnote))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Aura.terra)
                    )
            }
            .buttonStyle(.tapScale)
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
        .auraCard(radius: 18)
    }
}
