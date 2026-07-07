import SwiftUI

/// "Start a circle" — a name, then it exists (even solo). The normal
/// Circle detail screen's "Invite a rival" row is the invite/share nudge —
/// no separate gate before you can see your own circle.
struct CreateCircleView: View {
    var onCreated: (String) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var isCreating = false
    @State private var errorMessage: String?
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Start a circle",
                confirmTitle: "Create",
                confirmDisabled: name.trimmingCharacters(in: .whitespaces).isEmpty,
                isWorking: isCreating,
                onCancel: { dismiss() },
                onConfirm: { Task { await create() } }
            )

            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Name your circle")
                        .font(.serif(24))
                        .foregroundStyle(Aura.ink)
                    Text("Friends, family, or your gym — up to 20 people, resets weekly.")
                        .font(.rounded(.medium, 13, relativeTo: .footnote))
                        .foregroundStyle(Aura.muted)
                }

                TextField("e.g. Recovery Club", text: $name)
                    .font(.rounded(.semibold, 15, relativeTo: .body))
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { Task { await create() } }
                    .padding(14)
                    .auraCard(radius: 14)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.rounded(.semibold, 12, relativeTo: .footnote))
                        .foregroundStyle(Aura.danger)
                }

                Spacer()
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, Aura.screenPadding)
        .background(Aura.bg)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .onAppear { nameFocused = true }
    }

    private func create() async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !isCreating else { return }
        isCreating = true
        errorMessage = nil
        do {
            let id = try await store.api.createCircle(name: trimmed)
            dismiss()
            onCreated(id)
        } catch {
            errorMessage = "Couldn't create your circle — try again."
        }
        isCreating = false
    }
}
