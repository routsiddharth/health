import Foundation

/// Composition root — the one place that decides mock vs live and wires the
/// dependency graph. Selection rules:
///   `-screen <x>`  → all mocks (screenshots must stay deterministic)
///   `-mock`        → all mocks
///   no config      → all mocks (Release without SUPABASE_URL)
///   otherwise      → live spine; DEBUG auth = dev login (`-siwa` opts into
///                    real Sign in with Apple), Release auth = SIWA.
@MainActor
enum AppEnvironment {
    static func makeStore() -> AppStore {
        let args = ProcessInfo.processInfo.arguments
        // Check -screen BEFORE any live-config logic: screenshot runs must
        // never touch the network.
        if args.contains("-screen") || args.contains("-mock") {
            return AppStore()
        }
        #if DEBUG
        // Fresh-install state for UI tests / manual resets.
        if args.contains("-reset-state") {
            resetLocalState()
        }
        #endif
        guard let config = APIConfig.resolve() else {
            return AppStore()
        }

        let sessions = SessionStore(config: config)
        let transport = SupabaseTransport(config: config, sessions: sessions)
        let backend = SupabaseBackend(transport: transport)

        let auth: any AuthService
        #if DEBUG
        auth = args.contains("-siwa")
            ? AppleAuthService(backend: backend, sessions: sessions)
            : DevAuthService(config: config, sessions: sessions)
        #else
        auth = AppleAuthService(backend: backend, sessions: sessions)
        #endif

        return AppStore(
            api: LiveAPIClient(backend: backend),
            health: LiveHealthProvider(backend: backend),
            auth: auth,
            realtime: PollingRealtimeClient(backend: backend)
        )
    }

    #if DEBUG
    /// Wipe session + per-user sync state (Keychain, onboarding flag,
    /// HK anchors) so the app behaves like a fresh install.
    private static func resetLocalState() {
        KeychainStore().delete(key: "session")
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "hl.hasCompletedConnect")
        defaults.removeObject(forKey: "hl.health.connected")
        defaults.removeObject(forKey: "hl.health.connectionID")
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("hk.anchor.") {
            defaults.removeObject(forKey: key)
        }
    }
    #endif
}
