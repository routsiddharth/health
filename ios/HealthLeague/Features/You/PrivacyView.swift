import SwiftUI

/// Privacy & sharing — what leaves the device, and the (real) account
/// deletion action. `DELETE /me` has always existed backend-side; this is
/// the first UI entry point to it.
struct PrivacyView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var errorMessage: String?

    var body: some View {
        AuraScreen {
            PushHeader("Privacy & sharing", onBack: { dismiss() })

            VStack(alignment: .leading, spacing: 14) {
                privacyRow(icon: "eye.slash", text: "Only scores, deltas, and badges are ever shared with friends or circles — never raw HealthKit samples.")
                privacyRow(icon: "person.2", text: "Posts default to Friends. A circle post is visible only to that circle's members.")
                privacyRow(icon: "app.badge", text: "Screen Time sharing is a single daily total — never app names, domains, or pickups.")
            }
            .padding(16)
            .auraCard()
            .padding(.bottom, 20)

            SectionLabel(text: "Account")
                .padding(.bottom, 10)

            Button {
                showDeleteConfirm = true
            } label: {
                HStack {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Aura.danger)
                        .frame(width: 36, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Aura.danger.opacity(0.1)))
                    Text("Delete my account")
                        .font(.rounded(.bold, 15, relativeTo: .body))
                        .foregroundStyle(Aura.danger)
                    Spacer()
                    if isDeleting { ProgressView() }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .auraCard(radius: Aura.Radius.row)
            }
            .buttonStyle(.tapScale)
            .disabled(isDeleting)

            if let errorMessage {
                Text(errorMessage)
                    .font(.rounded(.semibold, 12, relativeTo: .footnote))
                    .foregroundStyle(Aura.danger)
                    .padding(.top, 8)
            }
        }
        .confirmationDialog(
            "Delete your account?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Account", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes your scores, duels, circles, and posts. This can't be undone.")
        }
    }

    private func privacyRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Aura.terra)
                .frame(width: 20)
                .padding(.top, 1)
            Text(text)
                .font(.rounded(.medium, 12, relativeTo: .footnote))
                .foregroundStyle(Aura.inkWarm)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func deleteAccount() async {
        isDeleting = true
        errorMessage = nil
        do {
            try await store.api.deleteAccount()
            await store.signOut()
        } catch {
            errorMessage = "Couldn't delete your account — try again."
        }
        isDeleting = false
    }
}
