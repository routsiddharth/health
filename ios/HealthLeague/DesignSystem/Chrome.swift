import SwiftUI

// MARK: - Tabs

enum AppTab: String, CaseIterable, Identifiable {
    case today, arena, pulse, you

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .today: "house"
        case .arena: "target"
        case .pulse: "sparkles"
        case .you: "person"
        }
    }

    var title: String {
        switch self {
        case .today: "Today"
        case .arena: "Arena"
        case .pulse: "Pulse"
        case .you: "You"
        }
    }
}

/// The floating pill tab bar — CSS `.nav`. Frosted warm glass, with the
/// active ink square gliding between tabs.
struct FloatingTabBar: View {
    @Binding var selection: AppTab
    @Namespace private var glide

    var body: some View {
        HStack(spacing: 5) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    guard selection != tab else { return }
                    Haptics.light()
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                        selection = tab
                    }
                } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(selection == tab ? Aura.bg : Aura.muted)
                        .frame(width: 56, height: 50)
                        .background {
                            if selection == tab {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Aura.ink)
                                    .matchedGeometryEffect(id: "active", in: glide)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selection == tab ? [.isSelected] : [])
            }
        }
        .padding(8)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Aura.card.opacity(0.72))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(.white.opacity(0.7), lineWidth: 1)
                )
        }
        .auraFloatShadow()
    }
}

// MARK: - Push header

/// Detail-screen header — CSS `.phead`: soft square back button, bold title,
/// muted subtitle.
struct PushHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    var onBack: () -> Void
    @ViewBuilder var trailing: Trailing

    init(
        _ title: String,
        subtitle: String? = nil,
        onBack: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.soft()
                onBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Aura.ink)
                    .frame(width: 38, height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Aura.card)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Aura.line, lineWidth: 1)
                            )
                    )
            }
            .buttonStyle(.tapScale)
            .accessibilityLabel("Back")

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.hanken(.extraBold, 17, relativeTo: .headline))
                    .foregroundStyle(Aura.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.hanken(.semiBold, 11.5, relativeTo: .caption))
                        .foregroundStyle(Aura.muted)
                }
            }

            Spacer()
            trailing
        }
        .padding(.top, 4)
        .padding(.bottom, 16)
    }
}

// MARK: - Source chip

/// The synced-sources pill under the greeting — CSS `.src-chip`.
struct SourceChip: View {
    var text: String

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(Aura.sage)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.hanken(.bold, 11.5, relativeTo: .caption))
                .foregroundStyle(Aura.inkChip)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(.white.opacity(0.6))
                .overlay(Capsule().strokeBorder(Aura.line, lineWidth: 1))
        )
    }
}
