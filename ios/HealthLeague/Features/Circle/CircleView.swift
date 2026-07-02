import SwiftUI

/// League standings — this week vs all-time, your row lit in terracotta.
struct CircleView: View {
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @State private var segment = 0

    var body: some View {
        AuraScreen(clearsTabBar: true) {
            if let standings = store.standings {
                VStack(alignment: .leading, spacing: 3) {
                    KickerText(text: standings.clubLine, color: Aura.terra)
                    Text("Your circle")
                        .font(.serif(30))
                        .foregroundStyle(Aura.ink)
                }
                .padding(.top, 8)
                .padding(.bottom, 14)

                AuraSegmented(options: ["This week", "All-time"], selection: $segment)
                    .padding(.bottom, 16)

                rows(segment == 0 ? standings.thisWeek : standings.allTime)

                CTABanner(
                    emoji: "✨",
                    title: "Your week, wrapped",
                    subtitle: "Privacy-safe recap card ready"
                ) {
                    push(.recap)
                }
                .padding(.top, 14)

                AuraButton(title: "+ Invite a rival", kind: .ghost) {
                    push(.invite)
                }
                .padding(.top, 6)
            } else if store.loadFailures.contains(.standings) {
                RetryCard {
                    Task { await store.loadStandings(force: true) }
                }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .task { await store.loadStandings() }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: store.standings == nil)
    }

    private func rows(_ members: [CircleMember]) -> some View {
        VStack(spacing: 9) {
            ForEach(members) { member in
                StandingRow(member: member)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
        }
        .id(segment)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: segment)
    }
}

/// One leaderboard row — CSS `.arow` (`.me` variant tinted terracotta).
struct StandingRow: View {
    var member: CircleMember

    var body: some View {
        HStack(spacing: 12) {
            Text("\(member.rank)")
                .font(.hanken(.extraBold, 14, relativeTo: .footnote))
                .foregroundStyle(member.isMe ? Aura.terra : Aura.muted)
                .frame(width: 16)
                .monospacedDigit()

            InitialAvatar(initial: member.initial, palette: member.palette)

            VStack(alignment: .leading, spacing: 1) {
                Text(member.name)
                    .font(.hanken(.extraBold, 14.5, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Text(member.subtitle)
                    .font(.hanken(.semiBold, 11.5, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }

            Spacer()

            Text(member.score)
                .font(.hanken(.extraBold, 17, relativeTo: .body))
                .foregroundStyle(member.isMe ? Aura.terra : Aura.ink)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: Aura.Radius.card, style: .continuous)
                .fill(rowFill)
                .overlay(
                    RoundedRectangle(cornerRadius: Aura.Radius.card, style: .continuous)
                        .strokeBorder(
                            member.isMe ? Aura.terra.opacity(0.32) : Aura.line,
                            lineWidth: 1
                        )
                )
        )
        .auraCardShadow()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rank \(member.rank), \(member.name), \(member.score) points. \(member.subtitle)")
    }

    private var rowFill: AnyShapeStyle {
        if member.isMe {
            AnyShapeStyle(
                LinearGradient(
                    stops: [
                        .init(color: Aura.terra.opacity(0.13), location: 0),
                        .init(color: Aura.card, location: 0.85),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
        } else {
            AnyShapeStyle(Aura.card)
        }
    }
}
