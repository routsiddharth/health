import SwiftUI

// MARK: - Layout scale

extension Aura {
    /// Horizontal screen padding — CSS `.scr { padding: 6px 22px 22px }`
    static let screenPadding: CGFloat = 22
    /// Extra bottom inset so content clears the floating tab bar.
    static let tabBarClearance: CGFloat = 104

    /// Spacing grid. Every padding / stack spacing in the app snaps here:
    /// hairline 2 · xs 4 · s 8 · m 12 · l 16 · xl 20 · xxl 24 · huge 32.
    /// Rules of thumb — cards pad `l`; rows pad H14/V12 (`rowH`/`m`);
    /// peer lists stack at `listGap`; a section label sits `xxl` under the
    /// previous block and `s` above its content.
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let huge: CGFloat = 32
        /// Horizontal inset inside list rows (visual optical match to `l`).
        static let rowH: CGFloat = 14
        /// Gap between rows in a list.
        static let listGap: CGFloat = 10
        /// Gap between cards in a feed.
        static let feedGap: CGFloat = 14
    }

    enum Radius {
        static let card: CGFloat = 18
        static let button: CGFloat = 16
        static let row: CGFloat = 16
        static let chip: CGFloat = 20
        static let hero: CGFloat = 26   // recap card
        static let media: CGFloat = 20  // meal photo
    }
}

// MARK: - Shadows (approximations of the CSS box-shadows on warm paper)

extension View {
    /// Standard card lift — CSS `0 10px 24px -22px rgba(43,38,34,.6)`
    func auraCardShadow() -> some View {
        shadow(color: Aura.ink.opacity(0.10), radius: 8, x: 0, y: 5)
    }

    /// Floating chrome (tab bar) — CSS `0 18px 44px -14px rgba(43,38,34,.45)`
    func auraFloatShadow() -> some View {
        shadow(color: Aura.ink.opacity(0.22), radius: 18, x: 0, y: 12)
    }

    /// Terracotta CTA glow — CSS `0 12px 26px -10px rgba(206,109,69,.55)`
    func auraCTAShadow() -> some View {
        shadow(color: Aura.terra.opacity(0.38), radius: 10, x: 0, y: 7)
    }
}

// MARK: - Card container

/// Warm card surface with hairline border — CSS `.src`, `.arow`, `.setrow`, …
struct AuraCard: ViewModifier {
    var radius: CGFloat = Aura.Radius.card
    var fill: Color = Aura.card

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(Aura.line, lineWidth: 1)
                    )
            )
            .auraCardShadow()
    }
}

extension View {
    func auraCard(radius: CGFloat = Aura.Radius.card, fill: Color = Aura.card) -> some View {
        modifier(AuraCard(radius: radius, fill: fill))
    }
}

// MARK: - Press interaction

/// Gentle scale-on-press with a soft spring — the app-wide tap feel.
/// CSS: `.tap:active { transform: scale(.975) }`, tuned for fluid touch.
struct TapScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.auraSnappy, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TapScaleStyle {
    static var tapScale: TapScaleStyle { TapScaleStyle() }
}

// MARK: - Haptics

@MainActor
enum Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func soft() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    /// Score tick — used sparingly during count-up landings.
    static func rigid() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.7)
    }
    /// Selection tick — chart scrubbing, pickers.
    static func tick() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
