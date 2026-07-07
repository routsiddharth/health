import SwiftUI
import UIKit

/// Aura typography — SF Pro Rounded (the UI voice) + Cormorant Garamond
/// Italic (the serif voice, reserved for hero numerals, greetings, and
/// screen titles).
///
/// The rounded scale is deliberately small — sizes snap to
/// 10 / 11 / 12 / 13 / 15 / 17 / 20 / 22. Weights carry the hierarchy:
/// `.heavy` for names, scores, and active states; `.bold` for titles and
/// labels; `.semibold` for supporting copy; `.medium` for body paragraphs.
extension Font {
    /// SF Pro Rounded at an Aura scale size, tracking Dynamic Type.
    static func rounded(_ weight: Font.Weight, _ size: CGFloat, relativeTo style: TextStyle = .body) -> Font {
        let scaled = UIFontMetrics(forTextStyle: style.uiKit).scaledValue(for: size)
        return .system(size: scaled, weight: weight, design: .rounded)
    }

    /// Cormorant Garamond Italic — the serif voice used for greetings,
    /// screen titles, and hero numerals.
    static func serif(_ size: CGFloat, weight: SerifWeight = .semiBold, relativeTo style: TextStyle = .title) -> Font {
        .custom(weight.postScriptName, size: size, relativeTo: style)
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

private extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        @unknown default: .body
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
            .font(.rounded(.bold, size, relativeTo: .caption))
            .kerning(size * 0.13)
            .foregroundStyle(color)
    }
}

/// Section label above lists — CSS `.seclbl`
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.rounded(.heavy, 12, relativeTo: .caption))
            .kerning(1.5)
            .foregroundStyle(Aura.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
