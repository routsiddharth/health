import SwiftUI

/// App-wide observable store: session phase, tab selection, and cached
/// contract data. Feature views read via `@Environment(AppStore.self)`.
@Observable @MainActor
final class AppStore {
    // MARK: Dependencies (mock in V1; swap Live impls here later)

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

    // MARK: Cached data (offline-first: show cache instantly, refresh behind)

    private(set) var today: TodaySnapshot?
    private(set) var duel: DuelState?
    private(set) var standings: CircleStandings?
    private(set) var profile: UserProfile?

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
        guard let flag = args.firstIndex(of: "-screen"), args.indices.contains(flag + 1) else { return }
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

    // MARK: Loaders

    func loadToday() async {
        guard today == nil else { return }
        today = try? await api.todaySnapshot()
    }

    func loadDuel() async {
        guard duel == nil else { return }
        duel = try? await api.duelState()
    }

    func loadStandings() async {
        guard standings == nil else { return }
        standings = try? await api.circleStandings()
    }

    func loadProfile() async {
        guard profile == nil else { return }
        profile = try? await api.profile()
    }

    // MARK: Flows

    func completeWelcome() {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
            phase = .connect
        }
    }

    func completeConnect() {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
            phase = .main
        }
    }
}
