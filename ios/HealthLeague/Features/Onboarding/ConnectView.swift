import SwiftUI

/// Connect-your-data step — CSS `.src` rows with warm icon tiles.
/// Apple Health is already synced; wearables toggle; Oura is teased.
struct ConnectView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var whoopOn = true
    @State private var screenTimeOn = true
    @State private var googleFitOn = false
    @State private var shownRows = 0

    private let rowCount = 5

    var body: some View {
        AuraScreen {
            VStack(alignment: .leading, spacing: 5) {
                KickerText(text: "Step 2 of 3", color: Aura.terra)
                Text("Connect your data")
                    .font(.serif(28))
                    .foregroundStyle(Aura.ink)
            }
            .padding(.top, 6)
            .padding(.bottom, 18)

            Group {
                SourceRow(
                    emoji: "❤️", tint: Color(hex: 0xFFE0E4),
                    name: "Apple Health", subtitle: "Sleep, activity, heart"
                ) {
                    appleHealthChip
                }
                .rise(shown: shownRows > 0)

                SourceRow(
                    emoji: "⌚", tint: Color(hex: 0xE6EFE9),
                    name: "WHOOP", subtitle: "Recovery & strain"
                ) {
                    AuraToggle(isOn: $whoopOn)
                }
                .rise(shown: shownRows > 1)

                SourceRow(
                    emoji: "📱", tint: Color(hex: 0xE7E8F6),
                    name: "Screen Time", subtitle: "Daily digital load"
                ) {
                    AuraToggle(isOn: $screenTimeOn)
                }
                .rise(shown: shownRows > 2)

                SourceRow(
                    emoji: "💍", tint: Color(hex: 0xF3ECDD),
                    name: "Oura Ring", subtitle: "Sleep & readiness"
                ) {
                    Text("Soon")
                        .font(.hanken(.extraBold, 10.5, relativeTo: .caption2))
                        .foregroundStyle(Aura.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Aura.ink.opacity(0.06)))
                }
                .rise(shown: shownRows > 3)

                SourceRow(
                    emoji: "🏃", tint: Color(hex: 0xEAE7E0),
                    name: "Google Fit", subtitle: "Steps & workouts"
                ) {
                    AuraToggle(isOn: $googleFitOn)
                }
                .rise(shown: shownRows > 4)
            }

            if case .failed(let message) = store.healthState {
                Text(message)
                    .font(.hanken(.semiBold, 12.5, relativeTo: .caption))
                    .foregroundStyle(Aura.terra)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .transition(.opacity)
            }

            AuraButton(title: store.healthState == .connecting ? "Connecting…" : "Continue") {
                Task { await store.connectAppleHealth() }
            }
            .disabled(store.healthState == .connecting)
            .padding(.top, 8)
            .rise(shown: shownRows > 4)
        }
        .onAppear(perform: enter)
    }

    /// Reflects the live connect flow; idle shows the prototype's "Synced"
    /// promise so `-screen connect` screenshots stay identical.
    @ViewBuilder
    private var appleHealthChip: some View {
        switch store.healthState {
        case .connecting:
            ProgressView()
                .controlSize(.small)
                .tint(Aura.sage)
        case .failed:
            Text("Retry")
                .font(.hanken(.extraBold, 11.5, relativeTo: .caption))
                .foregroundStyle(Aura.terra)
        case .idle, .connected:
            HStack(spacing: 4) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                Text("Synced")
            }
            .font(.hanken(.extraBold, 11.5, relativeTo: .caption))
            .foregroundStyle(Aura.sage)
        }
    }

    private func enter() {
        guard shownRows == 0 else { return }
        if reduceMotion {
            shownRows = rowCount
            return
        }
        for i in 1...rowCount {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(0.06 * Double(i))) {
                shownRows = i
            }
        }
    }
}

/// Data-source card row — CSS `.src`.
struct SourceRow<Accessory: View>: View {
    var emoji: String
    var tint: Color
    var name: String
    var subtitle: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 13) {
            Text(emoji)
                .font(.system(size: 21))
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(tint)
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.hanken(.extraBold, 14.5, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Text(subtitle)
                    .font(.hanken(.semiBold, 11.5, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }
            Spacer()
            accessory
        }
        .padding(14)
        .auraCard()
        .padding(.bottom, 11)
    }
}
