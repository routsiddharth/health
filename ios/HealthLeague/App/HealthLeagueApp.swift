import SwiftUI

@main
struct HealthLeagueApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(Aura.terra)
        }
    }
}
