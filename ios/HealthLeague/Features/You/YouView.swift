import SwiftUI

/// Profile — editorial header, 30-day aura trend, grouped sections (Apple
/// Settings-style, not a flat stack of rows) with every row wired to a real
/// destination or action.
struct YouView: View {
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var showOrbPicker = false
    @AppStorage("hl.notificationsEnabled") private var notificationsEnabled = true

    var body: some View {
        AuraScreen(clearsTabBar: true) {
            if let profile = store.profile {
                header(profile)

                StatStrip(items: [
                    .init(value: "\(profile.streak)", label: "Streak"),
                    .init(value: "\(profile.duelsWon)", label: "Duels won"),
                    .init(value: "\(profile.trophies)", label: "Trophies"),
                ])
                .padding(.bottom, 16)

                if profile.trend.count > 1 {
                    trendCard(profile)
                        .padding(.bottom, 20)
                }

                section("Highlights") {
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
                    SettingRow(systemImage: "person.2", title: "People", chevron: true) {
                        push(.people(segment: .friends))
                    }
                }

                section("Appearance") {
                    Button {
                        Haptics.soft()
                        showOrbPicker = true
                    } label: {
                        HStack(spacing: 13) {
                            Orb(hue: profile.orbHue, size: Orb.Size.inline, initials: profile.initial)
                            Text("Orb color")
                                .font(.rounded(.bold, 15, relativeTo: .body))
                                .foregroundStyle(Aura.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Aura.muted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .auraCard(radius: Aura.Radius.row)
                    }
                    .buttonStyle(.tapScale)
                }

                section("Data & Privacy") {
                    SettingRow(
                        systemImage: "arrow.triangle.2.circlepath",
                        title: "Connected sources", value: profile.sourcesActive, chevron: true
                    ) {
                        push(.connectedSources)
                    }
                    SettingToggleRow(systemImage: "bell", title: "Notifications", isOn: $notificationsEnabled)
                    SettingRow(systemImage: "shield", title: "Privacy & sharing", chevron: true) {
                        push(.privacy)
                    }
                }

                section("Support") {
                    SettingRow(systemImage: "questionmark.circle", title: "Help & support") {
                        openURL(URL(string: "mailto:support@healthleague.app")!)
                    }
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
        .animation(.auraGentle, value: store.profile == nil)
        .sheet(isPresented: $showOrbPicker) {
            OrbColorPickerView(initialHue: store.profile?.orbHue ?? 214)
        }
    }

    // MARK: Header

    private func header(_ profile: UserProfile) -> some View {
        VStack(spacing: 0) {
            Button {
                Haptics.soft()
                showOrbPicker = true
            } label: {
                Orb(hue: profile.orbHue, size: 72, initials: profile.initial, animate: true)
            }
            .buttonStyle(.tapScale)

            Text(profile.name)
                .font(.rounded(.heavy, 22, relativeTo: .title3))
                .foregroundStyle(Aura.ink)
                .padding(.top, 10)

            // Circles are optional, not load-bearing — silent when absent,
            // never "No circle yet."
            if let clubLine = profile.clubLine {
                Text(clubLine)
                    .font(.rounded(.bold, 12, relativeTo: .footnote))
                    .foregroundStyle(Aura.terra)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    // MARK: Trend

    private func trendCard(_ profile: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(text: "30-day aura trend")
                Spacer()
                Text(profile.trendLine)
                    .font(.rounded(.heavy, 12, relativeTo: .footnote))
                    .foregroundStyle(profile.trendLine.hasPrefix("↗") ? Aura.sage : Aura.muted)
            }
            Sparkline(points: profile.trend, stroke: Aura.terra, fill: true, drawOn: true)
                .frame(height: 56)
        }
        .padding(16)
        .auraCard()
    }

    // MARK: Section

    @ViewBuilder
    private func section(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title)
            VStack(spacing: 8) {
                rows()
            }
        }
        .padding(.bottom, 16)
    }
}
