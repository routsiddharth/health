import SwiftUI

/// Invite a rival — orb hero, copyable link, contact suggestions.
struct InviteView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var info: InviteInfo?
    @State private var copied = false
    @State private var invited: Set<UUID> = []

    var body: some View {
        AuraScreen {
            PushHeader("Invite", subtitle: "Duels need a rival") { dismiss() }

            VStack(spacing: 0) {
                Orb(size: 104)
                Text("Bring a rival.")
                    .font(.serif(27))
                    .foregroundStyle(Aura.ink)
                    .padding(.top, 18)
                    .padding(.bottom, 6)
                Text("You both get a free month when they finish their first duel.")
                    .font(.hanken(.medium, 13.5, relativeTo: .footnote))
                    .foregroundStyle(Aura.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 220)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            .padding(.bottom, 18)

            if let info {
                linkBox(info)

                SectionLabel(text: "From contacts")
                    .padding(.bottom, 8)

                ForEach(info.contacts) { contact in
                    contactRow(contact)
                }
            }
        }
        .task {
            info = try? await store.api.inviteInfo()
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: info == nil)
    }

    /// Copy-link card — CSS `.linkbox`. Copies the real string; the label
    /// flips to "Copied ✓" with a success tap.
    private func linkBox(_ info: InviteInfo) -> some View {
        HStack(spacing: 10) {
            Text(info.link)
                .font(.hanken(.bold, 13, relativeTo: .footnote))
                .foregroundStyle(Aura.ink)
            Spacer()
            Button {
                // Opaque invite code only — no health data in the link.
                UIPasteboard.general.string = "https://\(info.link)"
                Haptics.success()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    copied = true
                }
            } label: {
                Text(copied ? "Copied ✓" : "Copy")
                    .font(.hanken(.extraBold, 13, relativeTo: .footnote))
                    .foregroundStyle(Aura.terra)
                    .contentTransition(.opacity)
            }
            .buttonStyle(.tapScale)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .auraCard(radius: 14)
        .padding(.bottom, 18)
    }

    private func contactRow(_ contact: InviteContact) -> some View {
        HStack(spacing: 12) {
            InitialAvatar(initial: contact.initial, palette: contact.palette)
            VStack(alignment: .leading, spacing: 1) {
                Text(contact.name)
                    .font(.hanken(.extraBold, 14, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Text(contact.subtitle)
                    .font(.hanken(.semiBold, 11.5, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }
            Spacer()
            Button {
                Haptics.light()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    invited.insert(contact.id)
                }
            } label: {
                Text(invited.contains(contact.id) ? "Sent" : "Invite")
                    .font(.hanken(.extraBold, 12.5, relativeTo: .footnote))
                    .foregroundStyle(Aura.terra)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Aura.terra.opacity(0.12))
                    )
                    .contentTransition(.opacity)
            }
            .buttonStyle(.tapScale)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 2)
    }
}
