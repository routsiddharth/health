import SwiftUI

/// The Aura orb — the app's signature identity primitive, grown from the
/// canonical `aura-orb.js` spec (root of the repo): ONE stored `hue` per
/// user drives every personal orb via tonal aurora gradients (light bloom →
/// mid highlight → body → deep base, all at that single hue).
///
/// With `animate: true` the orb is a living organism, layered from three
/// incommensurate rhythms so it never visibly loops:
///  - a ~4.6s **breath** — scale, halo bloom, and shadow all inhale/exhale
///    together (inhale slower than exhale, like a real breath);
///  - slow **aurora weather** — the internal gradient centers orbit on
///    independent 11–29s periods, so the color mass inside drifts;
///  - the original 16s **drift** — a gentle whole-body sway.
/// On first appearance an **arrival bloom** flares the halo and settles
/// into the breath (timed to match the score count-up). All of it honors
/// Reduce Motion by holding perfectly still.
struct Orb: View {
    enum Shape { case orb, fill }

    /// Semantic sizes — the same concept renders at the same size everywhere.
    enum Size {
        /// Inline presence — comment rows, chat headers, compact chrome.
        static let inline: CGFloat = 32
        /// List-row / feed-author avatar.
        static let row: CGFloat = 40
        /// Screen-header presence (Today greeting).
        static let header: CGFloat = 44
        /// Duel-card score orbs.
        static let duel: CGFloat = 68
        /// Face-off / detail-hero orbs.
        static let faceOff: CGFloat = 100
        /// The Today hero.
        static let hero: CGFloat = 176
    }

    /// Pre-hue-parity convenience: `.live`/`.dim` map to a default hue so
    /// existing call sites (Today hero, Duel face-off) keep compiling
    /// unchanged. New call sites — Arena, People, Pulse, share cards —
    /// should pass a real per-user `hue` instead.
    enum Style { case live, dim }

    /// 0–360. When `nil`, falls back to `style` (see above).
    var hue: Double?
    var size: CGFloat = 44
    var value: Int? = nil
    var initials: String? = nil
    /// Caption under a `value` (e.g. "Today's aura") — an app-level
    /// addition layered on the primitive, not part of the aura-orb.js spec.
    var label: String? = nil
    var style: Style = .live
    var shape: Shape = .orb
    /// The living organism — hero orbs only.
    var animate: Bool = false
    /// Squish-on-touch with a haptic — opt in for hero orbs that aren't
    /// already inside a Button.
    var interactive: Bool = false
    /// Animate the value counting up on first appearance.
    var countUp: Bool = false
    /// Breath period in seconds — slightly faster reads as urgency (a duel's
    /// trailing side), slower as calm. Default is a resting breath.
    var breathPeriod: Double = 4.6
    /// Whether the orb casts its living halo — the soft glow spilling past the
    /// rim. Only meaningful for alive orbs (the halo exists only while
    /// animating). Defaults to `true` so every existing living orb keeps its
    /// glow; set `false` to mark a subdued state — e.g. the trailing side of a
    /// duel, whose orb goes dark while the leader's glows.
    var glowing: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appearedAt: Date?
    @State private var isPressed = false

    private var resolvedHue: Double { hue ?? (style == .live ? 18 : 252) }
    private var isDimmed: Bool { hue == nil && style == .dim }
    private var isAlive: Bool { animate && !reduceMotion }

    var body: some View {
        ZStack {
            if isAlive {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let arrival = arrivalBoost(at: context.date)
                    let breath = breathCurve(at: t)

                    sphere(time: t, breath: breath)
                        .background {
                            // Background so the halo's larger footprint
                            // never inflates the orb's own layout.
                            if glowing {
                                halo(breath: breath, arrival: arrival)
                            }
                        }
                        .scaleEffect(driftScale(at: t) * (1 + 0.028 * breath))
                        .offset(driftOffset(at: t))
                }
            } else {
                sphere(time: nil, breath: 0)
            }

            if value != nil || initials != nil {
                VStack(spacing: 4) {
                    if let value {
                        CountUpText(
                            target: value,
                            font: .serif(size * 0.34, weight: .semiBold),
                            animated: countUp && !reduceMotion
                        )
                    } else if let initials {
                        Text(String(initials.prefix(2)).uppercased())
                            .font(.rounded(.heavy, size * 0.36, relativeTo: .headline))
                    }
                    if let label, value != nil {
                        Text(label.uppercased())
                            .font(.rounded(.heavy, 10, relativeTo: .caption2))
                            .kerning(1.9)
                            .opacity(0.92)
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: Color(hex: 0x322337, alpha: 0.55), radius: 5, y: 1)
            }
        }
        .frame(width: fixedSize, height: fixedSize)
        .frame(maxWidth: expandsToFill ? .infinity : nil, maxHeight: expandsToFill ? .infinity : nil)
        .scaleEffect(isPressed ? 0.94 : 1)
        .animation(isPressed ? .auraSnappy : .auraBouncy, value: isPressed)
        .gesture(interactive ? pressGesture : nil)
        .onAppear { if appearedAt == nil { appearedAt = Date() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var expandsToFill: Bool { shape == .fill }
    private var fixedSize: CGFloat? { shape == .fill ? nil : size }

    // MARK: Touch

    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                if !isPressed {
                    isPressed = true
                    Haptics.soft()
                }
            }
            .onEnded { _ in
                isPressed = false
                Haptics.light()
            }
    }

    // MARK: Sphere

    @ViewBuilder
    private func sphere(time: TimeInterval?, breath: Double) -> some View {
        let shapeView: AnyShape = shape == .fill
            ? AnyShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            : AnyShape(Circle())

        shapeView
            .fill(bodyGradient)
            .overlay(bloom(time: time))
            .overlay(specular(time: time))
            .clipShape(shapeView)
            .saturation(isDimmed ? 0.55 : 1)
            .opacity(isDimmed ? 0.9 : 1)
            .shadow(
                color: tone(hueOffset: 0, saturation: 0.5, lightness: 0.45)
                    .opacity((isDimmed ? 0.22 : 0.42) - 0.07 * breath),
                radius: size * 0.17 * (1 + 0.22 * breath), y: size * 0.11
            )
    }

    /// Soft light spilling past the rim — only alive orbs cast it. Blooms
    /// with each inhale, flares briefly on arrival.
    private func halo(breath: Double, arrival: Double) -> some View {
        RadialGradient(
            stops: [
                .init(color: tone(hueOffset: -2, saturation: 0.7, lightness: 0.62)
                    .opacity(0.16 + 0.13 * breath + 0.28 * arrival), location: 0.55),
                .init(color: .clear, location: 1),
            ],
            center: .center, startRadius: size * 0.30, endRadius: size * (0.66 + 0.05 * breath + 0.10 * arrival)
        )
        .frame(width: size * 1.6, height: size * 1.6)
    }

    /// Body → deep base — CSS `radial-gradient(circle at 42% 34%, body, deep 96%)`.
    private var bodyGradient: RadialGradient {
        RadialGradient(
            colors: [tone(hueOffset: 0, saturation: 0.66, lightness: 0.56), deepColor],
            center: UnitPoint(x: 0.42, y: 0.34),
            startRadius: 0, endRadius: max(size, 200) * 0.62
        )
    }

    private var deepColor: Color { tone(hueOffset: 6, saturation: 0.64, lightness: 0.34) }

    /// The layered "aurora" bloom — light top-left, a soft mid highlight,
    /// and a deep pool at the base. When `time` flows, the three centers
    /// orbit on incommensurate periods: internal weather, never a loop.
    private func bloom(time: TimeInterval?) -> some View {
        let t = time ?? 0
        let c1 = UnitPoint(
            x: 0.34 + 0.05 * sin(t * .tau / 19),
            y: 0.26 + 0.04 * cos(t * .tau / 23)
        )
        let c2 = UnitPoint(
            x: 0.62 + 0.06 * cos(t * .tau / 17),
            y: 0.42 + 0.05 * sin(t * .tau / 13)
        )
        let c3 = UnitPoint(
            x: 0.50 + 0.05 * sin(t * .tau / 29),
            y: 1.10
        )
        return ZStack {
            RadialGradient(
                stops: [
                    .init(color: tone(hueOffset: -4, saturation: 0.62, lightness: 0.86), location: 0),
                    .init(color: .clear, location: 0.62),
                ],
                center: c1, startRadius: 0, endRadius: max(size, 200) * 0.5
            )
            RadialGradient(
                stops: [
                    .init(color: tone(hueOffset: 3, saturation: 0.70, lightness: 0.72).opacity(0.9), location: 0),
                    .init(color: .clear, location: 0.6),
                ],
                center: c2, startRadius: 0, endRadius: max(size, 200) * 0.55
            )
            RadialGradient(
                stops: [
                    .init(color: deepColor.opacity(0.75), location: 0),
                    .init(color: .clear, location: 0.7),
                ],
                center: c3, startRadius: 0, endRadius: max(size, 200) * 0.85
            )
        }
    }

    /// Small bright specular so it reads as a lit sphere — drifts subtly
    /// with the weather.
    private func specular(time: TimeInterval?) -> some View {
        let t = time ?? 0
        let center = UnitPoint(
            x: 0.32 + 0.02 * sin(t * .tau / 11),
            y: 0.22 + 0.015 * cos(t * .tau / 7)
        )
        return RadialGradient(
            stops: [
                .init(color: .white.opacity(0.55), location: 0),
                .init(color: .clear, location: 0.72),
            ],
            center: center, startRadius: 0, endRadius: size * 0.34
        )
    }

    // MARK: Rhythms

    /// Asymmetric breath — inhale over ~45% of the cycle, exhale over the
    /// rest. Returns 0 (exhaled) … 1 (full inhale).
    private func breathCurve(at t: TimeInterval) -> Double {
        let phase = (t / breathPeriod).truncatingRemainder(dividingBy: 1)
        let shaped = phase < 0.45
            ? phase / 0.45 * 0.5
            : 0.5 + (phase - 0.45) / 0.55 * 0.5
        return 0.5 - 0.5 * cos(.tau * shaped)
    }

    /// Entrance flare: 1 → 0 over the first ~1.4s, matching the count-up.
    private func arrivalBoost(at date: Date) -> Double {
        guard let appearedAt else { return 0 }
        let progress = date.timeIntervalSince(appearedAt) / 1.4
        guard progress < 1 else { return 0 }
        return pow(1 - progress, 2)
    }

    // MARK: Drift (aura-orb.js `@keyframes drift`, 16s ease-in-out alternate)

    private func driftScale(at t: TimeInterval) -> CGFloat {
        let phase = (t.truncatingRemainder(dividingBy: 16)) / 16 // 0...1
        let eased = 0.5 - 0.5 * cos(.pi * 2 * phase) // 0...1 smooth loop
        return 1.02 + 0.03 * CGFloat(eased)
    }

    private func driftOffset(at t: TimeInterval) -> CGSize {
        let phase = (t.truncatingRemainder(dividingBy: 16)) / 16
        let eased = 0.5 - 0.5 * cos(.pi * 2 * phase)
        let dx = size * (-0.02 + 0.035 * CGFloat(eased))
        let dy = size * (0.015 - 0.03 * CGFloat(eased))
        return CGSize(width: dx, height: dy)
    }

    // MARK: Hue → color

    /// HSL (matching the CSS formula exactly) → SwiftUI Color. SwiftUI's
    /// `Color(hue:saturation:brightness:)` is HSB, not HSL, so this converts.
    private func tone(hueOffset: Double, saturation: Double, lightness: Double) -> Color {
        let h = (resolvedHue + hueOffset).truncatingRemainder(dividingBy: 360) / 360
        let (r, g, b) = hslToRGB(h: h < 0 ? h + 1 : h, s: saturation, l: lightness)
        return Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }

    private func hslToRGB(h: Double, s: Double, l: Double) -> (Double, Double, Double) {
        guard s > 0 else { return (l, l, l) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func hue(_ t: Double) -> Double {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        return (hue(h + 1 / 3), hue(h), hue(h - 1 / 3))
    }

    private var accessibilityText: String {
        if let value {
            return "\(label ?? "score"), \(value)"
        }
        if let initials {
            return "\(initials) orb"
        }
        return "Orb"
    }
}

private extension Double {
    static let tau = 2 * Double.pi
}

// MARK: - Count-up score

/// Number that counts up with a cubic ease-out (`1-(1-p)³`) over 1.2s, then
/// locks to the target.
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
            Task { @MainActor in
                if !finished {
                    finished = true
                    Haptics.rigid()
                }
            }
            return target
        }
        let eased = 1 - pow(1 - p, 3)
        return Int((Double(target) * eased).rounded())
    }
}

#Preview("Orb — alive") {
    ZStack {
        Aura.bg.ignoresSafeArea()
        VStack(spacing: 32) {
            Orb(hue: 214, size: Orb.Size.hero, value: 847, label: "Today's aura", animate: true, interactive: true, countUp: true)
            HStack(spacing: 28) {
                Orb(hue: 214, size: 88, value: 847, animate: true)
                Orb(hue: 40, size: 88, value: 812)
                Orb(hue: 300, size: 60, initials: "MK")
            }
            HStack(spacing: 28) {
                Orb(size: 88, value: 847) // legacy .live default
                Orb(size: 88, style: .dim) // legacy .dim default
            }
            Orb(hue: 18, size: 120, shape: .fill)
                .frame(width: 220, height: 120)
        }
    }
}
