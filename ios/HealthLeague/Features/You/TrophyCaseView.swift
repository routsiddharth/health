import SwiftUI

/// Trophy case — streak banner and the 3-across trophy grid; earned
/// pieces pop in with a gentle stagger.
struct TrophyCaseView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var trophyCase: TrophyCase?
    @State private var shown = false

    private let columns = [
        GridItem(.flexible(), spacing: 11),
        GridItem(.flexible(), spacing: 11),
        GridItem(.flexible(), spacing: 11),
    ]

    var body: some View {
        AuraScreen {
            PushHeader("Trophy case", subtitle: trophyCase?.unlockedLine) { dismiss() }

            if let trophyCase {
                HStack(spacing: 10) {
                    Text("🔥")
                    Text(trophyCase.streakLine)
                        .font(.hanken(.extraBold, 14, relativeTo: .subheadline))
                }
                .foregroundStyle(Aura.goldInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: Aura.Radius.card, style: .continuous)
                        .fill(Aura.streakGradient)
                )
                .padding(.bottom, 16)

                LazyVGrid(columns: columns, spacing: 11) {
                    ForEach(Array(trophyCase.trophies.enumerated()), id: \.element.id) { index, trophy in
                        TrophyTile(trophy: trophy)
                            .opacity(shown ? 1 : 0)
                            .scaleEffect(shown ? 1 : 0.85)
                            .animation(
                                reduceMotion
                                    ? nil
                                    : .spring(response: 0.45, dampingFraction: 0.75)
                                        .delay(0.04 * Double(index)),
                                value: shown
                            )
                    }
                }
            }
        }
        .task {
            trophyCase = try? await store.api.trophyCase()
            if reduceMotion {
                shown = true
            } else {
                withAnimation { shown = true }
            }
        }
    }
}

/// One trophy — CSS `.tro` (locked at 42% opacity, NEW badge in terra).
struct TrophyTile: View {
    var trophy: Trophy

    var body: some View {
        VStack(spacing: 8) {
            Text(trophy.emoji)
                .font(.system(size: 31))
            Text(trophy.name)
                .font(.hanken(.extraBold, 11, relativeTo: .caption))
                .foregroundStyle(Aura.ink)
                .multilineTextAlignment(.center)
                .lineSpacing(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 6)
        .auraCard()
        .overlay(alignment: .topTrailing) {
            if trophy.isNew {
                Text("NEW")
                    .font(.hanken(.extraBold, 8, relativeTo: .caption2))
                    .kerning(0.3)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Aura.terra))
                    .padding(8)
            }
        }
        .opacity(trophy.isLocked ? 0.42 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(trophy.name)\(trophy.isNew ? ", new" : "")\(trophy.isLocked ? ", locked" : "")"
        )
    }
}
