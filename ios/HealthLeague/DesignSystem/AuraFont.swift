import SwiftUI

/// Aura typography — Hanken Grotesk (UI) + Cormorant Garamond Italic (serif accents).
/// Both are bundled as static instances; PostScript names below match the TTFs.
extension Font {
    /// Hanken Grotesk at a given weight, scaling with Dynamic Type.
    static func hanken(_ weight: HankenWeight, _ size: CGFloat, relativeTo style: TextStyle = .body) -> Font {
        .custom(weight.postScriptName, size: size, relativeTo: style)
    }

    /// Cormorant Garamond Italic — the serif voice used for greetings & headlines.
    static func serif(_ size: CGFloat, weight: SerifWeight = .semiBold, relativeTo style: TextStyle = .title) -> Font {
        .custom(weight.postScriptName, size: size, relativeTo: style)
    }
}

enum HankenWeight {
    case regular, medium, semiBold, bold, extraBold

    var postScriptName: String {
        switch self {
        case .regular: "HankenGrotesk-Regular"
        case .medium: "HankenGrotesk-Medium"
        case .semiBold: "HankenGrotesk-SemiBold"
        case .bold: "HankenGrotesk-Bold"
        case .extraBold: "HankenGrotesk-ExtraBold"
        }
    }
}

enum SerifWeight {
    case medium, semiBold, bold

    var postScriptName: String {
        switch self {
        case .medium: "CormorantGaramond-MediumItalic"
        case .semiBold: "CormorantGaramond-SemiBoldItalic"
        case .bold: "CormorantGaramond-BoldItalic"
        }
    }
}

// MARK: - Semantic text styles

/// The recurring "kicker" label — tiny, wide-tracked, uppercase.
/// CSS: `.k` / `.seclbl` / `.lhd .k`
struct KickerText: View {
    let text: String
    var color: Color = Aura.muted
    var size: CGFloat = 11

    var body: some View {
        Text(text.uppercased())
            .font(.hanken(.bold, size, relativeTo: .caption))
            .kerning(size * 0.13)
            .foregroundStyle(color)
    }
}

/// Section label above lists — CSS `.seclbl`
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.hanken(.extraBold, 12, relativeTo: .caption))
            .kerning(1.6)
            .foregroundStyle(Aura.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
