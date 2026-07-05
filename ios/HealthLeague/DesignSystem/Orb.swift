import SwiftUI

/// The Aura orb — the app's signature identity primitive, ported from the
/// canonical `aura-orb.js` spec (root of the repo): ONE stored `hue` per
/// user drives every personal orb via tonal aurora gradients (light bloom →
/// mid highlight → body → deep base, all at that single hue). `initials` or
/// `value` render inside; `shape: .fill` fills the parent box instead of a
/// fixed circle (profile headers, share-card fills); `animate` is a slow
/// drift, hero-only — honors Reduce Motion by holding still.
struct Orb: View {
    enum Shape { case orb, fill }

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
    /// Slow living drift — hero orbs only (aura-orb.js `[animate]`).
    var animate: Bool = false
    /// Animate the value counting up on first appearance.
    var countUp: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var resolvedHue: Double { hue ?? (style == .live ? 18 : 252) }
    private var isDimmed: Bool { hue == nil && style == .dim }

    var body: some View {
        ZStack {
            if reduceMotion || !animate {
                sphere
            } else {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    sphere
                        .scaleEffect(driftScale(at: t))
                        .offset(driftOffset(at: t))
                }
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
                            .font(.hanken(.extraBold, size * 0.36, relativeTo: .headline))
                    }
                    if let label, value != nil {
                        Text(label.uppercased())
                            .font(.hanken(.extraBold, 9.5, relativeTo: .caption2))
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var expandsToFill: Bool { shape == .fill }
    private var fixedSize: CGFloat? { shape == .fill ? nil : size }

    // MARK: Sphere

    @ViewBuilder
    private var sphere: some View {
        let shapeView: AnyShape = shape == .fill
            ? AnyShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            : AnyShape(Circle())

        shapeView
            .fill(bodyGradient)
            .overlay(bloom)
            .overlay(specular)
            .clipShape(shapeView)
            .saturation(isDimmed ? 0.55 : 1)
            .opacity(isDimmed ? 0.9 : 1)
            .shadow(
                color: tone(hueOffset: 0, saturation: 0.5, lightness: 0.45).opacity(isDimmed ? 0.22 : 0.42),
                radius: size * 0.17, y: size * 0.11
            )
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
    /// and a deep pool at the base — CSS `.field`'s stacked radial-gradients.
    private var bloom: some View {
        ZStack {
            RadialGradient(
                stops: [
                    .init(color: tone(hueOffset: -4, saturation: 0.62, lightness: 0.86), location: 0),
                    .init(color: .clear, location: 0.62),
                ],
                center: UnitPoint(x: 0.34, y: 0.26), startRadius: 0, endRadius: max(size, 200) * 0.5
            )
            RadialGradient(
                stops: [
                    .init(color: tone(hueOffset: 3, saturation: 0.70, lightness: 0.72).opacity(0.9), location: 0),
                    .init(color: .clear, location: 0.6),
                ],
                center: UnitPoint(x: 0.62, y: 0.42), startRadius: 0, endRadius: max(size, 200) * 0.55
            )
            RadialGradient(
                stops: [
                    .init(color: deepColor.opacity(0.75), location: 0),
                    .init(color: .clear, location: 0.7),
                ],
                center: UnitPoint(x: 0.5, y: 1.1), startRadius: 0, endRadius: max(size, 200) * 0.85
            )
        }
    }

    /// Small bright specular so it reads as a lit sphere — CSS `.field::after`.
    private var specular: some View {
        RadialGradient(
            stops: [
                .init(color: .white.opacity(0.55), location: 0),
                .init(color: .clear, location: 0.72),
            ],
            center: UnitPoint(x: 0.32, y: 0.22), startRadius: 0, endRadius: size * 0.34
        )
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

    // MARK: Drift animation (aura-orb.js `@keyframes drift`, 16s ease-in-out alternate)

    private func driftScale(at t: TimeInterval) -> CGFloat {
        let phase = (t.truncatingRemainder(dividingBy: 16)) / 16 // 0...1
        let eased = 0.5 - 0.5 * cos(.pi * 2 * phase) // 0...1 smooth loop
        return 1.06 + 0.04 * CGFloat(eased)
    }

    private func driftOffset(at t: TimeInterval) -> CGSize {
        let phase = (t.truncatingRemainder(dividingBy: 16)) / 16
        let eased = 0.5 - 0.5 * cos(.pi * 2 * phase)
        let dx = size * (-0.02 + 0.035 * CGFloat(eased))
        let dy = size * (0.015 - 0.03 * CGFloat(eased))
        return CGSize(width: dx, height: dy)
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
            Task { @MainActor in finished = true }
            return target
        }
        let eased = 1 - pow(1 - p, 3)
        return Int((Double(target) * eased).rounded())
    }
}

#Preview("Orb — hue parity") {
    ZStack {
        Aura.bg.ignoresSafeArea()
        VStack(spacing: 32) {
            Orb(hue: 214, size: 160, value: 847, label: "Today's aura", animate: true, countUp: true)
            HStack(spacing: 28) {
                Orb(hue: 214, size: 88, value: 847)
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
