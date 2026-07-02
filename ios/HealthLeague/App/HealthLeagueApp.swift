import SwiftUI

@main
struct HealthLeagueApp: App {
    @State private var store = AppEnvironment.makeStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(Aura.terra)
                .task { await store.bootstrap() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { store.appBecameActive() }
                }
        }
    }
}
