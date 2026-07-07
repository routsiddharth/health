import SwiftUI

/// Real connection state for the two score-eligible sources (arena-pulse-
/// plan.md data-source-and-scoring-plan.md §9) — toggling here actually
/// calls POST/DELETE /connections/:source, not a decorative switch.
struct ConnectedSourcesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var sources: [DataSource] = []
    @State private var isLoading = true
    @State private var togglingName: String?

    var body: some View {
        AuraScreen {
            PushHeader("Connected sources", subtitle: "Score-eligible only", onBack: { dismiss() })

            if isLoading {
                Color.clear.frame(height: 200)
            } else {
                ForEach(sources) { source in
                    SourceRow(emoji: source.emoji, tint: source.tint, name: source.name, subtitle: source.subtitle) {
                        accessory(for: source)
                    }
                }

                Text("Only scores are shared — never raw app names, domains, or health samples.")
                    .font(.rounded(.semibold, 11, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
                    .padding(.top, 6)
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private func accessory(for source: DataSource) -> some View {
        if togglingName == source.name {
            ProgressView().controlSize(.small)
        } else if case .toggleable(let isOn) = source.status {
            AuraToggle(isOn: Binding(
                get: { isOn },
                set: { newValue in Task { await toggle(source, to: newValue) } }
            ))
        }
    }

    private func load() async {
        isLoading = true
        sources = (try? await store.api.connections()) ?? []
        isLoading = false
    }

    private func toggle(_ source: DataSource, to isOn: Bool) async {
        togglingName = source.name
        defer { togglingName = nil }
        let backendSource = source.name == "Apple Health" ? "apple_health" : "screen_time"
        do {
            try await store.api.setSourceConnected(backendSource, connected: isOn)
            await load()
        } catch {
            // Row just reverts to its last-known state on the next load.
        }
    }
}
