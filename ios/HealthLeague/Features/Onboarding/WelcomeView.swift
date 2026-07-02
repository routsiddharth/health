import SwiftUI

/// First-run welcome — CSS `.wl` over `.aura-bg`. The orb settles in,
/// then the copy and actions rise softly beneath it.
struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showOrb = false
    @State private var showCopy = false
    @State private var showActions = false

    var body: some View {
        ZStack {
            AuraBackdrop()

            VStack(spacing: 0) {
                Spacer(minLength: 52)

                Orb(size: 152)
                    .scaleEffect(showOrb ? 1 : 0.82)
                    .opacity(showOrb ? 1 : 0)

                Text("Your health,\nfinally in one place.")
                    .font(.serif(33))
                    .foregroundStyle(Aura.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(1)
                    .padding(.top, 32)
                    .padding(.bottom, 12)
                    .rise(shown: showCopy)

                Text("Passively synced. Beautifully scored.\nBetter with a rival.")
                    .font(.hanken(.medium, 14, relativeTo: .subheadline))
                    .foregroundStyle(Aura.inkWarm)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .rise(shown: showCopy)

                Spacer()

                VStack(spacing: 8) {
                    if let error = store.authError {
                        Text(error)
                            .font(.hanken(.semiBold, 12.5, relativeTo: .caption))
                            .foregroundStyle(Aura.terra)
                            .multilineTextAlignment(.center)
                            .padding(.bottom, 4)
                            .transition(.opacity)
                    }
                    AuraButton(title: store.isSigningIn ? "Signing in…" : "Get started") {
                        Task { await store.signIn() }
                    }
                    AuraButton(title: "I already have an account", kind: .ghost) {
                        Task { await store.signIn() }
                    }
                }
                .disabled(store.isSigningIn)
                .rise(shown: showActions)
            }
            .padding(.horizontal, 30)
            .padding(.bottom, 28)
        }
        .onAppear(perform: enter)
    }

    private func enter() {
        guard !showOrb else { return }
        if reduceMotion {
            showOrb = true; showCopy = true; showActions = true
            return
        }
        withAnimation(.spring(response: 0.8, dampingFraction: 0.75)) {
            showOrb = true
        }
        withAnimation(.spring(response: 0.65, dampingFraction: 0.85).delay(0.25)) {
            showCopy = true
        }
        withAnimation(.spring(response: 0.65, dampingFraction: 0.85).delay(0.45)) {
            showActions = true
        }
    }
}

/// Warm onboarding backdrop — CSS `.aura-bg` radial washes.
struct AuraBackdrop: View {
    var body: some View {
        ZStack {
            Color(hex: 0xEFE6D6)
            RadialGradient(
                colors: [Color(hex: 0xF6DDC6), .clear],
                center: UnitPoint(x: 0.88, y: -0.08),
                startRadius: 0, endRadius: 420
            )
            RadialGradient(
                colors: [Color(hex: 0xE8DCC6), .clear],
                center: UnitPoint(x: -0.05, y: 1.08),
                startRadius: 0, endRadius: 420
            )
        }
        .ignoresSafeArea()
    }
}

/// Fade-up entrance used across onboarding.
private struct Rise: ViewModifier {
    var shown: Bool

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
    }
}

extension View {
    func rise(shown: Bool) -> some View {
        modifier(Rise(shown: shown))
    }
}
