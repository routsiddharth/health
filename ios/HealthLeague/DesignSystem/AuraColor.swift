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
    /// Mauve accent — `--mauve`
    static let mauve = Color(hex: 0x6E5A6B)

    // MARK: Metric category colors
    static let sleep = Color(hex: 0x8B93D6)
    static let move = Color(hex: 0xE08862)
    static let recovery = Color(hex: 0x7FA98A)
    static let diet = Color(hex: 0xE5B45C)
    static let screen = Color(hex: 0xC58BA8)

    // MARK: Secondary ink shades (body copy on warm paper)
    static let inkSoft = Color(hex: 0x5F564B)   // .c-sub
    static let inkWarm = Color(hex: 0x6A6055)   // welcome body
    static let inkChip = Color(hex: 0x7A6F62)   // src-chip text
    static let winGreen = Color(hex: 0x5F8A6D)  // "You win" chip text

    // MARK: Component tints
    static let toggleOff = Color(hex: 0xDED3C2)
    static let goldDeep = Color(hex: 0xD89A3E)      // streak banner gradient end
    static let goldInk = Color(hex: 0x4A3410)       // streak banner text
    static let recapMauve = Color(hex: 0xA58EC5)    // recap gradient end
    static let shareTerra = Color(hex: 0xB3532F)    // recap share-button text

    // MARK: Gradients
    /// The signature orb fill — `radial-gradient(circle at 34% 27%, ...)`
    static let orbStops: [Gradient.Stop] = [
        .init(color: Color(hex: 0xF9E8D5), location: 0.00),
        .init(color: Color(hex: 0xE8AE83), location: 0.40),
        .init(color: Color(hex: 0xD190A2), location: 0.68),
        .init(color: Color(hex: 0x9A8FC9), location: 1.00),
    ]
    /// Dimmed (opponent / idle) orb fill
    static let orbDimStops: [Gradient.Stop] = [
        .init(color: Color(hex: 0xEFE4D6), location: 0.00),
        .init(color: Color(hex: 0xCDBFD0), location: 0.55),
        .init(color: Color(hex: 0xB3AAC9), location: 1.00),
    ]
    /// Orb halo shadow color (periwinkle)
    static let orbGlow = Color(hex: 0x9A8FC9)

    /// Primary CTA gradient — `linear-gradient(120deg, #CE6D45, #c25f3c)`
    static let ctaGradient = LinearGradient(
        colors: [terra, terraDeep],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// Weekly recap card — `linear-gradient(165deg, #CE6D45, #a58ec5)`
    static let recapGradient = LinearGradient(
        colors: [terra, recapMauve],
        startPoint: .top, endPoint: .bottom
    )
    /// Streak banner — `linear-gradient(120deg, #E5B45C, #d89a3e)`
    static let streakGradient = LinearGradient(
        colors: [diet, goldDeep],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// Profile avatar — `linear-gradient(135deg, #e9cba8, #d6a074)`
    static let faceGradient = LinearGradient(
        colors: [Color(hex: 0xE9CBA8), Color(hex: 0xD6A074)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let faceInk = Color(hex: 0x5A3D28)

    /// Avatar gradient palette used across circle standings & chat.
    static func avatarGradient(_ palette: AvatarPalette) -> LinearGradient {
        LinearGradient(
            colors: palette.colors,
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }
}

/// Named avatar gradients from the prototype's circle standings.
enum AvatarPalette {
    case terra, periwinkle, sage, rose, gold, lavender

    var colors: [Color] {
        switch self {
        case .terra: [Color(hex: 0xCE6D45), Color(hex: 0xE0906B)]
        case .periwinkle: [Color(hex: 0x6E7BC0), Color(hex: 0x8B93D6)]
        case .sage: [Color(hex: 0x7FA98A), Color(hex: 0x9CC0A8)]
        case .rose: [Color(hex: 0xC58BA8), Color(hex: 0xDCA8C1)]
        case .gold: [Color(hex: 0xE5B45C), Color(hex: 0xEFC984)]
        case .lavender: [Color(hex: 0x8B93D6), Color(hex: 0xA7AEE0)]
        }
    }
}
