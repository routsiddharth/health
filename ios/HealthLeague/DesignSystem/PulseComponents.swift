import SwiftUI

// MARK: - ReactionBar

/// The 🔥 👏 😤 kudos row — on/off state, optimistic toggle upstream.
struct ReactionKind: Identifiable {
    var id: String { key }
    var key: String
    var emoji: String
}

struct ReactionBar: View {
    static let kinds: [ReactionKind] = [
        ReactionKind(key: "fire", emoji: "🔥"),
        ReactionKind(key: "clap", emoji: "👏"),
        ReactionKind(key: "muscle", emoji: "😤"),
    ]

    var reactions: [String: Int]
    var mine: [String]
    var onToggle: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Self.kinds) { kind in
                let count = reactions[kind.key] ?? 0
                let isMine = mine.contains(kind.key)
                Button {
                    Haptics.light()
                    onToggle(kind.key)
                } label: {
                    HStack(spacing: 5) {
                        Text(kind.emoji).font(.system(size: 14))
                        if count > 0 {
                            Text("\(count)")
                                .font(.rounded(.bold, 12, relativeTo: .footnote))
                                .foregroundStyle(isMine ? Aura.terra : Aura.muted)
                                .monospacedDigit()
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(isMine ? Aura.terra.opacity(0.14) : Aura.ink.opacity(0.05))
                    )
                }
                .buttonStyle(.tapScale)
                .accessibilityLabel("\(kind.key), \(count)")
                .accessibilityAddTraits(isMine ? [.isSelected] : [])
            }
        }
    }
}

// MARK: - PostComposer

/// "Share a win…" row with a camera affordance — opens the Compose sheet.
struct PostComposer: View {
    var name: String
    var hue: Double
    var onTap: () -> Void

    var body: some View {
        Button {
            Haptics.soft()
            onTap()
        } label: {
            HStack(spacing: 10) {
                Orb(hue: hue, size: Orb.Size.row, initials: String(name.prefix(1)))
                Text("Share a win, \(name)…")
                    .font(.rounded(.semibold, 13, relativeTo: .footnote))
                    .foregroundStyle(Aura.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "camera.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Aura.terra))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .auraCard(radius: Aura.Radius.row)
        }
        .buttonStyle(.tapScale)
    }
}

// MARK: - AudiencePicker

/// "to Friends ▾" audience chip — Friends or a specific Circle.
struct AudiencePicker: View {
    var options: [String]
    @Binding var selection: Int

    var body: some View {
        Menu {
            ForEach(options.indices, id: \.self) { index in
                Button(options[index]) { selection = index }
            }
        } label: {
            HStack(spacing: 3) {
                Text("to \(options.indices.contains(selection) ? options[selection] : "Friends")")
                    .font(.rounded(.bold, 13, relativeTo: .footnote))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Aura.terra)
        }
    }
}

// MARK: - MomentPicker

/// Selectable "pick a moment" cards — server fills the live value so it
/// can't be forged (§7). Selected card gets a terracotta ring.
struct MomentPicker: View {
    var options: [MomentOption]
    @Binding var selectedID: String?

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(options) { option in
                Button {
                    Haptics.light()
                    selectedID = option.id
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(option.icon).font(.system(size: 18))
                        Text(option.title.uppercased())
                            .font(.rounded(.bold, 10, relativeTo: .caption2))
                            .kerning(0.4)
                            .foregroundStyle(Aura.muted)
                        Text(option.valueLine)
                            .font(.serif(20))
                            .foregroundStyle(Aura.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Aura.card)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(
                                        selectedID == option.id ? Aura.terra : Aura.line,
                                        lineWidth: selectedID == option.id ? 2 : 1
                                    )
                            )
                    )
                }
                .buttonStyle(.tapScale)
                .accessibilityAddTraits(selectedID == option.id ? [.isSelected] : [])
            }
        }
    }
}
