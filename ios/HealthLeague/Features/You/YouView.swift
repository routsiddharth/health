import SwiftUI

/// Profile — editorial header, 30-day aura trend, grouped Highlights +
/// Settings (arena-pulse-plan.md §4.5).
struct YouView: View {
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store

    var body: some View {
        AuraScreen(clearsTabBar: true) {
            if let profile = store.profile {
                VStack(spacing: 0) {
                    Orb(hue: profile.orbHue, size: 72, initials: profile.initial)
                    Text(profile.name)
                        .font(.hanken(.extraBold, 20, relativeTo: .title3))
                        .foregroundStyle(Aura.ink)
                        .padding(.top, 10)
                    Text(profile.clubLine)
                        .font(.hanken(.bold, 12.5, relativeTo: .footnote))
                        .foregroundStyle(Aura.terra)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .padding(.bottom, 12)

                StatStrip(items: [
                    .init(value: "\(profile.streak)", label: "Streak"),
                    .init(value: "\(profile.duelsWon)", label: "Duels won"),
                    .init(value: "\(profile.trophies)", label: "Trophies"),
                ])
                .padding(.bottom, 12)

                if profile.trend.count > 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            SectionLabel(text: "30-day aura trend")
                            Spacer()
                            Text(profile.trendLine)
                                .font(.hanken(.extraBold, 12, relativeTo: .footnote))
                                .foregroundStyle(profile.trendLine.hasPrefix("↗") ? Aura.sage : Aura.muted)
                        }
                        Sparkline(points: profile.trend, stroke: Aura.terra, fill: true)
                            .frame(height: 56)
                    }
                    .padding(14)
                    .auraCard()
                    .padding(.bottom, 12)
                }

                VStack(spacing: 7) {
                    SettingRow(
                        systemImage: "trophy", title: "Trophy case",
                        value: profile.trophyProgress, chevron: true
                    ) {
                        push(.trophies)
                    }
                    SettingRow(
                        systemImage: "sparkles", title: "Weekly recap",
                        value: "Ready", chevron: true
                    ) {
                        push(.recap)
                    }
                    SettingRow(
                        systemImage: "person.2", title: "People", chevron: true
                    ) {
                        push(.people(segment: .friends))
                    }
                }
                .padding(.bottom, 12)

                VStack(spacing: 7) {
                    SettingRow(
                        systemImage: "arrow.triangle.2.circlepath",
                        title: "Connected sources", value: profile.sourcesActive
                    )
                    SettingRow(systemImage: "bell", title: "Notifications", value: "On")
                    SettingRow(systemImage: "shield", title: "Privacy & sharing", value: "Friends")
                    SettingRow(systemImage: "questionmark.circle", title: "Help & support")
                    #if DEBUG
                    SettingRow(
                        systemImage: "rectangle.portrait.and.arrow.right",
                        title: "Sign out"
                    ) {
                        Task { await store.signOut() }
                    }
                    #endif
                }
            } else if store.loadFailures.contains(.profile) {
                RetryCard {
                    Task { await store.loadProfile(force: true) }
                }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .task { await store.loadProfile() }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: store.profile == nil)
    }
}
