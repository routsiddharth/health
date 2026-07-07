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
                .font(.rounded(kind == .primary ? .heavy : .bold, 15, relativeTo: .body))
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
            withAnimation(.auraSnappy) {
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
                    withAnimation(.auraSnappy) {
                        selection = index
                    }
                } label: {
                    Text(options[index])
                        .font(.rounded(.bold, 13, relativeTo: .subheadline))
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
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Aura.ink.opacity(0.08), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                Text("\(value)")
                    .font(.rounded(.heavy, 12, relativeTo: .caption))
                    .foregroundStyle(Aura.ink)
                    .monospacedDigit()
            }
            .frame(width: 48, height: 48)

            Text(label.uppercased())
                .font(.rounded(.bold, 10, relativeTo: .caption2))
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
                        .font(.rounded(.heavy, valueSize, relativeTo: .title3))
                        .foregroundStyle(Aura.ink)
                        .monospacedDigit()
                    Text(item.label.uppercased())
                        .font(.rounded(.bold, 10, relativeTo: .caption2))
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
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .auraCard()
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
                    .font(.rounded(.bold, 15, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Spacer()
                if let value {
                    Text(chevron ? "\(value) ›" : value)
                        .font(.rounded(.semibold, 12, relativeTo: .footnote))
                        .foregroundStyle(Aura.muted)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .auraCard(radius: Aura.Radius.row)
            .contentShape(RoundedRectangle(cornerRadius: Aura.Radius.row, style: .continuous))
        }
        .buttonStyle(.tapScale)
        .disabled(action == nil)
    }
}

/// A `SettingRow` with a live toggle instead of a value/chevron — for
/// in-app preferences that don't need a whole sub-screen (e.g. Notifications).
struct SettingToggleRow: View {
    var systemImage: String
    var title: String
    @Binding var isOn: Bool

    var body: some View {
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
                .font(.rounded(.bold, 15, relativeTo: .body))
                .foregroundStyle(Aura.ink)
            Spacer()
            AuraToggle(isOn: $isOn)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .auraCard(radius: Aura.Radius.row)
    }
}
