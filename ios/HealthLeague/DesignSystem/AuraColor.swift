import SwiftUI

/// Aura design-system color tokens, ported 1:1 from the chosen direction
/// (`Aura/Aura Prototype.html` — warm paper, orb signature).
extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

enum Aura {
    // MARK: Base palette
    /// Warm-paper app background — `--bg`
    static let bg = Color(hex: 0xF1EADD)
    /// Card / surface — `--card`
    static let card = Color(hex: 0xFBF7EF)
    /// Primary text — `--ink`
    static let ink = Color(hex: 0x2B2622)
    /// Muted text — `--mut`
    static let muted = Color(hex: 0x9A9083)
    /// Hairline borders — `--line` (ink @ 9%)
    static let line = Color(hex: 0x2B2622, alpha: 0.09)
    /// Primary accent — `--terra`
    static let terra = Color(hex: 0xCE6D45)
    /// Pressed / deep accent — `--terra2`
    static let terraDeep = Color(hex: 0xC25F3C)
    /// Positive / calm — `--sage`
    static let sage = Color(hex: 0x7FA98A)

    // MARK: Metric category colors
    static let sleep = Color(hex: 0x8B93D6)
    static let move = Color(hex: 0xE08862)
    static let recovery = Color(hex: 0x7FA98A)
    static let diet = Color(hex: 0xE5B45C)
    static let screen = Color(hex: 0xC58BA8)

    // MARK: Secondary ink shades (body copy on warm paper)
    static let inkWarm = Color(hex: 0x6A6055)   // welcome body
    static let inkChip = Color(hex: 0x7A6F62)   // src-chip text
    static let winGreen = Color(hex: 0x5F8A6D)  // "You win" chip text

    /// Destructive actions — a deeper, warmer red than system red so
    /// delete/error states still sit on the warm-paper palette.
    static let danger = Color(hex: 0xB0453A)

    // MARK: Data-source tile tints (single source of truth — used by
    // onboarding Connect, Connected Sources, and both API clients)
    enum SourceTint {
        static let appleHealth = Color(hex: 0xFFE0E4)
        static let whoop = Color(hex: 0xE6EFE9)
        static let screenTime = Color(hex: 0xE7E8F6)
        static let oura = Color(hex: 0xF3ECDD)
        static let googleFit = Color(hex: 0xEAE7E0)
    }

    // MARK: Component tints
    static let toggleOff = Color(hex: 0xDED3C2)
    static let goldDeep = Color(hex: 0xD89A3E)      // streak banner gradient end
    static let goldInk = Color(hex: 0x4A3410)       // streak banner text
    static let shareTerra = Color(hex: 0xB3532F)    // recap share-button text

    // MARK: Gradients
    /// Streak banner — `linear-gradient(120deg, #E5B45C, #d89a3e)`
    static let streakGradient = LinearGradient(
        colors: [diet, goldDeep],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// A full-bleed, hue-derived wallpaper gradient — the same tonal-aurora
    /// family as `Orb` (one hue, varied only through lightness/saturation),
    /// but tuned dark enough end-to-end to hold white text anywhere on the
    /// screen (the recap card and any other hero surface that wants "the
    /// orb's color as the whole background").
    static func auroraGradient(hue: Double) -> LinearGradient {
        LinearGradient(
            colors: [
                hslColor(hue: hue - 6, saturation: 0.55, lightness: 0.56),
                hslColor(hue: hue, saturation: 0.58, lightness: 0.40),
                hslColor(hue: hue + 8, saturation: 0.60, lightness: 0.22),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }

    /// A user's identity hue as a chart-line color — deeper and less
    /// saturated than the orb body so a 2.4pt stroke holds up on warm paper.
    static func lineTone(hue: Double) -> Color {
        hslColor(hue: hue, saturation: 0.52, lightness: 0.44)
    }

    /// HSL (matching the CSS/aura-orb.js formula) → SwiftUI Color.
    /// `Color(hue:saturation:brightness:)` is HSB, not HSL, hence this.
    static func hslColor(hue: Double, saturation: Double, lightness: Double) -> Color {
        let h = hue.truncatingRemainder(dividingBy: 360) / 360
        let hNorm = h < 0 ? h + 1 : h
        guard saturation > 0 else { return Color(.sRGB, white: lightness, opacity: 1) }
        let q = lightness < 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation
        let p = 2 * lightness - q
        func channel(_ t: Double) -> Double {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        return Color(
            .sRGB,
            red: channel(hNorm + 1 / 3), green: channel(hNorm), blue: channel(hNorm - 1 / 3),
            opacity: 1
        )
    }
}

