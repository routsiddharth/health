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
                    emoji: "❤️", tint: Aura.SourceTint.appleHealth,
                    name: "Apple Health", subtitle: "Sleep, activity, heart"
                ) {
                    appleHealthChip
                }
                .rise(shown: shownRows > 0)

                SourceRow(
                    emoji: "⌚", tint: Aura.SourceTint.whoop,
                    name: "WHOOP", subtitle: "Recovery & strain"
                ) {
                    AuraToggle(isOn: $whoopOn)
                }
                .rise(shown: shownRows > 1)

                SourceRow(
                    emoji: "📱", tint: Aura.SourceTint.screenTime,
                    name: "Screen Time", subtitle: "Daily digital load"
                ) {
                    AuraToggle(isOn: $screenTimeOn)
                }
                .rise(shown: shownRows > 2)

                SourceRow(
                    emoji: "💍", tint: Aura.SourceTint.oura,
                    name: "Oura Ring", subtitle: "Sleep & readiness"
                ) {
                    Text("Soon")
                        .font(.rounded(.heavy, 10, relativeTo: .caption2))
                        .foregroundStyle(Aura.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Aura.ink.opacity(0.06)))
                }
                .rise(shown: shownRows > 3)

                SourceRow(
                    emoji: "🏃", tint: Aura.SourceTint.googleFit,
                    name: "Google Fit", subtitle: "Steps & workouts"
                ) {
                    AuraToggle(isOn: $googleFitOn)
                }
                .rise(shown: shownRows > 4)
            }

            if case .failed(let message) = store.healthState {
                Text(message)
                    .font(.rounded(.semibold, 12, relativeTo: .caption))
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
                .font(.rounded(.heavy, 11, relativeTo: .caption))
                .foregroundStyle(Aura.terra)
        case .idle, .connected:
            HStack(spacing: 4) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                Text("Synced")
            }
            .font(.rounded(.heavy, 11, relativeTo: .caption))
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
            withAnimation(.auraGentle.delay(0.06 * Double(i))) {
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
                    .font(.rounded(.heavy, 15, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Text(subtitle)
                    .font(.rounded(.semibold, 11, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }
            Spacer()
            accessory
        }
        .padding(16)
        .auraCard()
        .padding(.bottom, 10)
    }
}
