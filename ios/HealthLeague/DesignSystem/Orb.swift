import SwiftUI

/// The Aura orb — the app's signature element. A softly-lit sphere
/// (periwinkle → peach → mauve) that breathes on a 6.5s cycle while a
/// faint light band sweeps across it every 9s.
///
/// Ported from the prototype's `.orb` CSS; honors Reduce Motion by
/// rendering a still sphere.
struct Orb: View {
    enum Style {
        /// Full-color living orb.
        case live
        /// Desaturated, becalmed variant (opponent side, empty states).
        case dim
    }

    var size: CGFloat
    var value: Int?
    var label: String?
    var style: Style = .live
    /// Animate the score counting up on first appearance.
    var countUp: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if reduceMotion {
                sphere
            } else {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    sphere
                        // CSS `breath`: scale 1 → 1.022 over 6.5s, ease-in-out
                        .scaleEffect(breathScale(at: t))
                }
            }

            if let value {
                VStack(spacing: 4) {
                    CountUpText(
                        target: value,
                        font: .hanken(.extraBold, size * 0.29, relativeTo: .largeTitle),
                        animated: countUp && !reduceMotion
                    )
                    if let label {
                        Text(label.uppercased())
                            .font(.hanken(.extraBold, 9.5, relativeTo: .caption2))
                            .kerning(1.9)
                            .opacity(0.92)
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: Color(hex: 0x503750, alpha: 0.4), radius: 7, y: 2)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    // MARK: Sphere layers

    private var sphere: some View {
        Circle()
            .fill(
                sphereGradient
                    // CSS inset highlights: lit from above, shaded below
                    .shadow(.inner(color: .white.opacity(0.55), radius: 19, y: 8))
                    .shadow(.inner(color: Color(hex: 0x5A3C46, alpha: 0.22), radius: 24, y: -11))
            )
            .overlay { if style == .live { sheen } }
            .clipShape(Circle())
            .saturation(style == .dim ? 0.55 : 1)
            .shadow(color: haloColor, radius: haloRadius, y: haloOffset)
    }

    private var sphereGradient: RadialGradient {
        RadialGradient(
            stops: style == .live ? Aura.orbStops : Aura.orbDimStops,
            center: UnitPoint(x: 0.34, y: 0.27),
            startRadius: 0,
            // farthest-corner from (0.34, 0.27), matching CSS `circle at 34% 27%`
            endRadius: size * 0.99
        )
    }

    /// The rotating light band — CSS `.orb::after` conic-gradient at 170% scale.
    private var sheen: some View {
        Group {
            if reduceMotion {
                sheenGradient.opacity(0.5)
            } else {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let angle = (t.truncatingRemainder(dividingBy: 9) / 9) * 360
                    sheenGradient
                        .rotationEffect(.degrees(angle))
                }
            }
        }
    }

    private var sheenGradient: some View {
        AngularGradient(
            stops: [
                .init(color: .white.opacity(0), location: 0.00),
                .init(color: .white.opacity(0.30), location: 0.18),
                .init(color: .white.opacity(0), location: 0.42),
                .init(color: .white.opacity(0), location: 1.00),
            ],
            center: .center
        )
        .scaleEffect(1.7)
        // fade the band out toward the middle so the angular gradient's
        // center convergence never shows — the light reads at the rim
        .mask(
            RadialGradient(
                stops: [
                    .init(color: .clear, location: 0.00),
                    .init(color: .clear, location: 0.30),
                    .init(color: .white, location: 0.75),
                ],
                center: .center,
                startRadius: 0,
                endRadius: size * 0.55
            )
        )
        .blendMode(.screen)
    }

    // MARK: Motion & shadow parameters

    private func breathScale(at t: TimeInterval) -> CGFloat {
        // cosine ⇒ ease-in-out between 1 and 1.022, period 6.5s
        1.011 - 0.011 * cos(.pi * 2 * t / 6.5)
    }

    private var haloColor: Color {
        style == .live
            ? Aura.orbGlow.opacity(0.45)
            : Color(hex: 0x786E96, alpha: 0.30)
    }
    private var haloRadius: CGFloat { style == .live ? size * 0.17 : size * 0.10 }
    private var haloOffset: CGFloat { style == .live ? size * 0.11 : size * 0.06 }

    private var accessibilityText: String {
        if let value {
            let name = label ?? "aura score"
            return "\(name), \(value)"
        }
        return "Aura orb"
    }
}

// MARK: - Count-up score

/// Number that counts up with the prototype's cubic ease-out (`1-(1-p)³`)
/// over 1.2s, then locks to the target.
struct CountUpText: View {
    var target: Int
    var font: Font
    var animated: Bool
    var duration: TimeInterval = 1.2

    @State private var startedAt: Date?
    @State private var finished = false

    var body: some View {
        Group {
            if !animated || finished {
                number(target)
            } else {
                TimelineView(.animation) { context in
                    number(currentValue(at: context.date))
                }
                .onAppear { startedAt = Date() }
            }
        }
    }

    private func number(_ n: Int) -> some View {
        Text("\(n)")
            .font(font)
            .kerning(-0.5)
            .monospacedDigit()
            .lineLimit(1)
    }

    private func currentValue(at date: Date) -> Int {
        guard let startedAt else { return 0 }
        let p = min(1, date.timeIntervalSince(startedAt) / duration)
        if p >= 1 {
            Task { @MainActor in finished = true }
            return target
        }
        let eased = 1 - pow(1 - p, 3)
        return Int((Double(target) * eased).rounded())
    }
}

#Preview("Orb") {
    ZStack {
        Aura.bg.ignoresSafeArea()
        VStack(spacing: 40) {
            Orb(size: 176, value: 847, label: "Today's aura", countUp: true)
            HStack(spacing: 40) {
                Orb(size: 104, value: 847)
                Orb(size: 104, value: 812, style: .dim)
            }
        }
    }
}
