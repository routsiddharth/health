import SwiftUI

/// Aura motion — one spring language for the whole app. Identical moments
/// get identical physics; pick by *what is moving*, not by taste-per-file:
///
/// - `auraSnappy`   — direct manipulation feedback: presses, toggles,
///                    segment glides, small selections.
/// - `auraStandard` — the default state change: tab switches, row updates,
///                    layout shifts the user caused.
/// - `auraGentle`   — content arrival: screens filling in, heroes, cards.
/// - `auraBouncy`   — playful emphasis: trophies, reactions, celebrations.
extension Animation {
    static let auraSnappy = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let auraStandard = Animation.spring(response: 0.42, dampingFraction: 0.85)
    static let auraGentle = Animation.spring(response: 0.55, dampingFraction: 0.85)
    static let auraBouncy = Animation.spring(response: 0.45, dampingFraction: 0.68)
}

// MARK: - Entrance cascade

/// Screen-load choreography: content rises in ~50ms apart, top to bottom.
/// Give each block its position in the cascade; Reduce Motion shows
/// everything immediately.
struct CascadeIn: ViewModifier {
    var index: Int

    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.auraGentle.delay(0.05 * Double(min(index, 8)))) {
                        shown = true
                    }
                }
            }
    }
}

extension View {
    /// Position `index` in the screen's entrance cascade (0 = first in).
    func cascadeIn(_ index: Int) -> some View {
        modifier(CascadeIn(index: index))
    }
}

// MARK: - Zoom transition (iOS 18), no-op on 17

extension View {
    /// Mark a card as the visual origin of a push — on iOS 18 the
    /// destination zooms out of it (`zoomDestination` with the same id).
    @ViewBuilder
    func zoomSource(id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// Pair of `zoomSource` — apply to the pushed screen.
    @ViewBuilder
    func zoomDestination(id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}
