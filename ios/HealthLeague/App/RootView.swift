import SwiftUI

/// Which segment `PeopleView` opens on — friend-request pushes land on
/// `.requests`, the Arena "Challenge a friend" hero lands on `.find`.
enum PeopleSegment: String, Hashable, CaseIterable {
    case friends, requests, find
}

/// Pushed detail screens reachable from tab roots.
enum Route: Hashable {
    case sleep, meal, chat, invite, recap, trophies
    case duelDetail(challengeID: String)
    case circleDetail(leagueID: String)
    case people(segment: PeopleSegment = .friends)
    case pulsePost(postID: String)
}

/// Root router: onboarding phases → main tab shell.
struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ZStack {
            Aura.bg.ignoresSafeArea()

            switch store.phase {
            case .welcome:
                WelcomeView()
                    .transition(.asymmetric(
                        insertion: .opacity,
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            case .connect:
                ConnectView()
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            case .main:
                MainShell()
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.light)
    }
}

/// The four-tab shell with the floating pill bar. One navigation stack;
/// switching tabs returns to that tab's root (prototype behavior).
struct MainShell: View {
    @Environment(AppStore.self) private var store
    @State private var path: [Route] = []
    @State private var showCompose = false

    var body: some View {
        @Bindable var store = store

        NavigationStack(path: $path) {
            rootScreen
                .navigationDestination(for: Route.self) { route in
                    destination(for: route)
                        .navigationBarBackButtonHidden()
                        .toolbar(.hidden, for: .navigationBar)
                }
                .toolbar(.hidden, for: .navigationBar)
        }
        .overlay(alignment: .bottom) {
            if path.isEmpty {
                FloatingTabBar(selection: $store.tab)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: path.isEmpty)
        .onChange(of: store.tab) {
            path.removeAll()
        }
        .onAppear {
            if let route = store.initialRoute {
                path = [route]
                store.initialRoute = nil
            }
            if store.presentComposeOnAppear {
                showCompose = true
                store.presentComposeOnAppear = false
            }
        }
        .sheet(isPresented: $showCompose) {
            ComposeView()
        }
    }

    @ViewBuilder
    private var rootScreen: some View {
        ZStack {
            Aura.bg.ignoresSafeArea()

            Group {
                switch store.tab {
                case .today:
                    TodayView(push: push)
                case .arena:
                    ArenaView(push: push)
                case .pulse:
                    PulseView(push: push, presentCompose: { showCompose = true })
                case .you:
                    YouView(push: push)
                }
            }
            .id(store.tab)
            .transition(.opacity.combined(with: .offset(y: 10)))
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.9), value: store.tab)
    }

    private func push(_ route: Route) {
        path.append(route)
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        ZStack {
            Aura.bg.ignoresSafeArea()

            switch route {
            case .sleep: SleepDetailView()
            case .meal: MealLogView()
            case .chat: ChatView()
            case .invite: InviteView()
            case .recap: RecapView()
            case .trophies: TrophyCaseView()
            case .duelDetail(let challengeID): DuelDetailView(challengeID: challengeID, push: push)
            case .circleDetail(let leagueID): CircleDetailView(leagueID: leagueID, push: push)
            case .people(let segment): PeopleView(initialSegment: segment, push: push)
            case .pulsePost(let postID): PostDetailView(postID: postID, push: push)
            }
        }
    }
}

/// Keep the interactive swipe-back gesture alive while the system
/// navigation bar is hidden (we draw our own `PushHeader`).
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        viewControllers.count > 1
    }
}
