import SwiftUI

// MARK: - Buttons

/// Primary terracotta CTA — CSS `.btn`.
struct AuraButton: View {
    enum Kind { case primary, ghost }

    var title: String
    var kind: Kind = .primary
    var action: () -> Void

    var body: some View {
        Button {
            if kind == .primary { Haptics.light() }
            action()
        } label: {
            Text(title)
                .font(.hanken(kind == .primary ? .extraBold : .bold, 15, relativeTo: .body))
                .foregroundStyle(kind == .primary ? .white : Aura.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, kind == .primary ? 16 : 13)
                .background {
                    if kind == .primary {
                        RoundedRectangle(cornerRadius: Aura.Radius.button, style: .continuous)
                            .fill(Aura.terra)
                    }
                }
        }
        .buttonStyle(.tapScale)
        .auraCTAShadow(enabled: kind == .primary)
    }
}

private extension View {
    @ViewBuilder
    func auraCTAShadow(enabled: Bool) -> some View {
        if enabled { auraCTAShadow() } else { self }
    }
}

// MARK: - Toggle

/// Warm-paper switch — CSS `.tgl` (sage when on).
struct AuraToggle: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            Haptics.soft()
            withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) {
                isOn.toggle()
            }
        } label: {
            Capsule()
                .fill(isOn ? Aura.sage : Aura.toggleOff)
                .frame(width: 48, height: 29)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle()
                        .fill(.white)
                        .frame(width: 23, height: 23)
                        .shadow(color: .black.opacity(0.2), radius: 2.5, y: 2)
                        .padding(3)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

// MARK: - Segmented control

/// Two-option segment — CSS `.seg`, with the active card sliding across.
struct AuraSegmented: View {
    var options: [String]
    @Binding var selection: Int
    @Namespace private var glide

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                Button {
                    guard selection != index else { return }
                    Haptics.light()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        selection = index
                    }
                } label: {
                    Text(options[index])
                        .font(.hanken(.bold, 13, relativeTo: .subheadline))
                        .foregroundStyle(selection == index ? Aura.ink : Aura.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if selection == index {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Aura.card)
                                    .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                                    .matchedGeometryEffect(id: "seg", in: glide)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == index ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Aura.ink.opacity(0.06))
        )
    }
}

// MARK: - Metric ring

/// Small category progress ring — CSS `.mring` (conic fill, card core).
/// The arc draws in with an ease-out sweep on first appearance.
struct MetricRing: View {
    var value: Int          // 0–100
    var color: Color
    var label: String
    var appearDelay: Double = 0

    @State private var progress: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                Circle()
                    .stroke(Aura.ink.opacity(0.08), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                Text("\(value)")
                    .font(.hanken(.extraBold, 12, relativeTo: .caption))
                    .foregroundStyle(Aura.ink)
                    .monospacedDigit()
            }
            .frame(width: 48, height: 48)

            Text(label.uppercased())
                .font(.hanken(.bold, 10, relativeTo: .caption2))
                .kerning(0.3)
                .foregroundStyle(Aura.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value) out of 100")
        .onAppear {
            if reduceMotion {
                progress = Double(value) / 100
            } else {
                withAnimation(.easeOut(duration: 0.9).delay(appearDelay)) {
                    progress = Double(value) / 100
                }
            }
        }
    }
}

// MARK: - Avatars

/// Initial-in-a-circle avatar — CSS `.aav` / `.duo .a`.
struct InitialAvatar: View {
    var initial: String
    var palette: AvatarPalette
    var size: CGFloat = 40

    var body: some View {
        Text(initial)
            .font(.hanken(.extraBold, size * 0.33, relativeTo: .footnote))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(Aura.avatarGradient(palette)))
    }
}

/// The user's own sandy profile face — CSS `.face`.
struct ProfileFace: View {
    var initial: String = "M"
    var size: CGFloat = 46

    var body: some View {
        Text(initial)
            .font(.hanken(.extraBold, size * 0.37, relativeTo: .body))
            .foregroundStyle(Aura.faceInk)
            .frame(width: size, height: size)
            .background(Circle().fill(Aura.faceGradient))
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 5, y: 4)
    }
}

// MARK: - Stat strip

/// Evenly-divided stat card — CSS `.prof-stats` / `.macro`.
struct StatStrip: View {
    struct Item: Identifiable {
        var id: String { label }
        var value: String
        var label: String
    }

    var items: [Item]
    var valueSize: CGFloat = 22

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                VStack(spacing: 3) {
                    Text(item.value)
                        .font(.hanken(.extraBold, valueSize, relativeTo: .title3))
                        .foregroundStyle(Aura.ink)
                        .monospacedDigit()
                    Text(item.label.uppercased())
                        .font(.hanken(.bold, 10, relativeTo: .caption2))
                        .kerning(0.5)
                        .foregroundStyle(Aura.muted)
                }
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    if index < items.count - 1 {
                        Rectangle()
                            .fill(Aura.line)
                            .frame(width: 1)
                            .padding(.vertical, 2)
                    }
                }
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 6)
        .auraCard()
    }
}

// MARK: - CTA banner

/// Gradient action row — CSS `.cta-line` (emoji, title/sub, arrow bubble).
struct CTABanner: View {
    var emoji: String
    var title: String
    var subtitle: String
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 12) {
                Text(emoji)
                    .font(.system(size: 22))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.hanken(.extraBold, 14, relativeTo: .subheadline))
                    Text(subtitle)
                        .font(.hanken(.semiBold, 11.5, relativeTo: .caption))
                        .opacity(0.88)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.white.opacity(0.22)))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Aura.ctaGradient)
            )
        }
        .buttonStyle(.tapScale)
    }
}

// MARK: - Settings row

/// Profile settings row — CSS `.setrow`.
struct SettingRow: View {
    var systemImage: String
    var title: String
    var value: String?
    var chevron: Bool = false
    var action: (() -> Void)?

    var body: some View {
        Button {
            if action != nil { Haptics.soft() }
            action?()
        } label: {
            HStack(spacing: 13) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Aura.terra)
                    .frame(width: 36, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Aura.terra.opacity(0.12))
                    )
                Text(title)
                    .font(.hanken(.bold, 14, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Spacer()
                if let value {
                    Text(chevron ? "\(value) ›" : value)
                        .font(.hanken(.semiBold, 12.5, relativeTo: .footnote))
                        .foregroundStyle(Aura.muted)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .auraCard(radius: Aura.Radius.row)
            .contentShape(RoundedRectangle(cornerRadius: Aura.Radius.row, style: .continuous))
        }
        .buttonStyle(.tapScale)
        .disabled(action == nil)
    }
}
