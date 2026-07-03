import SwiftUI

/// App-wide observable store: session phase, tab selection, and cached
/// contract data. Feature views read via `@Environment(AppStore.self)`.
/// Dependencies are wired by `AppEnvironment` (mocks by default, live when
/// backend config exists).
@Observable @MainActor
final class AppStore {
    // MARK: Dependencies

    let api: APIClient
    let mealAnalyzer: MealAnalyzer
    let health: HealthProvider
    let auth: AuthService
    let realtime: RealtimeClient

    // MARK: Session / routing

    enum Phase {
        case welcome, connect, main
    }

    var phase: Phase = .welcome
    var tab: AppTab = .today
    /// Set from `-screen` launch argument; consumed by `MainShell` on appear.
    var initialRoute: Route?

    /// Onboarding progress that must survive relaunch (session lives in the
    /// Keychain; this flag decides welcome → connect → main on cold start).
    private static let completedConnectKey = "hl.hasCompletedConnect"
    private var didApplyScreenArgument = false
    private var didBootstrap = false

    // MARK: Auth / connect flow state

    var isSigningIn = false
    var authError: String?

    enum HealthConnectState: Equatable {
        case idle, connecting, connected
        case failed(String)
    }

    var healthState: HealthConnectState = .idle

    // MARK: Cached data (offline-first: show cache instantly, refresh behind)

    enum DataDomain: Hashable {
        case today, duel, standings, profile
    }

    private(set) var today: TodaySnapshot?
    private(set) var duel: DuelState?
    private(set) var standings: CircleStandings?
    private(set) var profile: UserProfile?
    /// Domains whose last load failed — drives the RetryCard in tab roots.
    private(set) var loadFailures: Set<DataDomain> = []

    init(
        api: APIClient = MockAPIClient(),
        mealAnalyzer: MealAnalyzer = StubMealAnalyzer(),
        health: HealthProvider = MockHealthProvider(),
        auth: AuthService = MockAuthService(),
        realtime: RealtimeClient = MockRealtimeClient()
    ) {
        self.api = api
        self.mealAnalyzer = mealAnalyzer
        self.health = health
        self.auth = auth
        self.realtime = realtime
        #if DEBUG
        applyLaunchArguments()
        #endif
    }

    #if DEBUG
    /// Screenshot/UI-test hook: `-screen sleep` etc. jumps straight to a screen.
    private func applyLaunchArguments(_ args: [String] = ProcessInfo.processInfo.arguments) {
        // `-tab duel` picks the initial tab WITHOUT forcing mock mode —
        // for live-data visual checks (`-screen` forces mocks and a tab).
        if let tabFlag = args.firstIndex(of: "-tab"), args.indices.contains(tabFlag + 1),
           let picked = AppTab(rawValue: args[tabFlag + 1]) {
            tab = picked
        }
        guard let flag = args.firstIndex(of: "-screen"), args.indices.contains(flag + 1) else { return }
        didApplyScreenArgument = true
        switch args[flag + 1] {
        case "welcome": phase = .welcome
        case "connect": phase = .connect
        case "today": phase = .main; tab = .today
        case "duel": phase = .main; tab = .duel
        case "circle": phase = .main; tab = .circle
        case "you": phase = .main; tab = .you
        case "sleep": phase = .main; tab = .today; initialRoute = .sleep
        case "meal": phase = .main; tab = .today; initialRoute = .meal
        case "chat": phase = .main; tab = .duel; initialRoute = .chat
        case "invite": phase = .main; tab = .circle; initialRoute = .invite
        case "recap": phase = .main; tab = .circle; initialRoute = .recap
        case "trophies": phase = .main; tab = .you; initialRoute = .trophies
        default: break
        }
    }
    #endif

    // MARK: Bootstrap (cold-start routing from persisted session)

    func bootstrap() async {
        guard !didBootstrap, !didApplyScreenArgument else { return }
        didBootstrap = true
        guard phase == .welcome else { return }

        if await auth.isSignedIn {
            if UserDefaults.standard.bool(forKey: Self.completedConnectKey) {
                phase = .main
                healthState = .connected
                syncHealthInBackground()
            } else {
                phase = .connect
            }
            return
        }

        #if DEBUG
        // `-auto-signin` — drive the whole onboarding without taps, for
        // live-data screenshots as a specific user:
        //   simctl launch booted com.healthleague.app \
        //     -reset-state -auto-signin -dev-email dev@healthleague.local -tab circle
        // (Assumes HealthKit permission was already granted on this
        // simulator; a fresh simulator would stop at the HK sheet.)
        if ProcessInfo.processInfo.arguments.contains("-auto-signin") {
            await signIn()
            if phase == .connect {
                await connectAppleHealth()
            }
        }
        #endif
    }

    /// Foreground hook — incremental HealthKit sync, then refresh Today.
    func appBecameActive() {
        guard phase == .main, healthState == .connected else { return }
        syncHealthInBackground()
    }

    private func syncHealthInBackground() {
        Task {
            try? await health.sync()
            await loadToday(force: true)
        }
    }

    // MARK: Loaders

    func loadToday(force: Bool = false) async {
        guard force || today == nil else { return }
        loadFailures.remove(.today)
        do {
            today = try await api.todaySnapshot()
        } catch {
            await noteLoadFailure(error, domain: .today, isEmpty: today == nil)
        }
    }

    func loadDuel(force: Bool = false) async {
        guard force || duel == nil else { return }
        loadFailures.remove(.duel)
        do {
            duel = try await api.duelState()
        } catch {
            await noteLoadFailure(error, domain: .duel, isEmpty: duel == nil)
        }
    }

    func loadStandings(force: Bool = false) async {
        guard force || standings == nil else { return }
        loadFailures.remove(.standings)
        do {
            standings = try await api.circleStandings()
        } catch {
            await noteLoadFailure(error, domain: .standings, isEmpty: standings == nil)
        }
    }

    func loadProfile(force: Bool = false) async {
        guard force || profile == nil else { return }
        loadFailures.remove(.profile)
        do {
            profile = try await api.profile()
        } catch {
            await noteLoadFailure(error, domain: .profile, isEmpty: profile == nil)
        }
    }

    /// A dead session (refresh token revoked/expired, account deleted)
    /// bounces to Welcome instead of stranding the user on retry cards.
    private func noteLoadFailure(_ error: Error, domain: DataDomain, isEmpty: Bool) async {
        if case APIError.notSignedIn = error {
            await signOut()
            return
        }
        if isEmpty { loadFailures.insert(domain) }
    }

    // MARK: Flows

    /// Welcome CTA → sign in (dev login / SIWA / mock per environment).
    func signIn() async {
        guard !isSigningIn else { return }
        isSigningIn = true
        authError = nil
        defer { isSigningIn = false }
        do {
            try await auth.signIn()
            completeWelcome()
        } catch {
            authError = (error as? APIError)?.errorDescription
                ?? error.localizedDescription
        }
    }

    /// Connect CTA → HealthKit permissions → server connection → first sync.
    func connectAppleHealth() async {
        guard healthState != .connecting else { return }
        healthState = .connecting
        do {
            let granted = try await health.requestInitialPermissions()
            guard granted else {
                healthState = .failed("Health data isn't available on this device.")
                return
            }
            healthState = .connected
            completeConnect()
            syncHealthInBackground()
        } catch {
            let message = (error as? APIError)?.errorDescription
                ?? error.localizedDescription
            healthState = .failed(message)
        }
    }

    func signOut() async {
        await auth.signOut()
        today = nil
        duel = nil
        standings = nil
        profile = nil
        loadFailures = []
        healthState = .idle
        authError = nil
        UserDefaults.standard.removeObject(forKey: Self.completedConnectKey)
        clearHealthLocalState()
        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
            phase = .welcome
        }
    }

    /// Drop per-user local sync state (connection id, HK anchors) so a
    /// different account starts with a clean re-sync.
    private func clearHealthLocalState() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "hl.health.connected")
        defaults.removeObject(forKey: "hl.health.connectionID")
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("hk.anchor.") {
            defaults.removeObject(forKey: key)
        }
    }

    func completeWelcome() {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
            phase = .connect
        }
    }

    func completeConnect() {
        UserDefaults.standard.set(true, forKey: Self.completedConnectKey)
        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
            phase = .main
        }
    }
}
