import SwiftUI

/// Pick your identity color — the one hue that drives every orb rendering
/// of you across the app (Today, Arena, People, Pulse, share cards).
struct OrbColorPickerView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var hue: Double
    @State private var isSaving = false

    private let presets: [Double] = [18, 40, 90, 150, 190, 214, 260, 300, 330]

    init(initialHue: Double) {
        _hue = State(initialValue: initialHue)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Orb color",
                confirmTitle: "Save",
                isWorking: isSaving,
                onCancel: { dismiss() },
                onConfirm: { Task { await save() } }
            )
            .padding(.horizontal, Aura.screenPadding)

            VStack(spacing: 28) {
                Orb(hue: hue, size: 120, initials: store.profile?.initial ?? "", animate: true, interactive: true)
                    .padding(.top, 12)

                VStack(spacing: 10) {
                    Slider(value: $hue, in: 0...359)
                        .tint(Aura.hslColor(hue: hue, saturation: 0.6, lightness: 0.5))
                        .padding(.horizontal, 4)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 9), spacing: 10) {
                        ForEach(presets, id: \.self) { preset in
                            Button {
                                Haptics.light()
                                withAnimation(.auraSnappy) { hue = preset }
                            } label: {
                                Circle()
                                    .fill(Aura.hslColor(hue: preset, saturation: 0.6, lightness: 0.55))
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Circle().strokeBorder(Aura.ink, lineWidth: abs(hue - preset) < 3 ? 2 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 20)

                Spacer()
            }
            .padding(.top, 16)
        }
        .background(Aura.bg)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.api.updateOrbHue(Int(hue.rounded()))
            await store.loadProfile(force: true)
            dismiss()
        } catch {
            // Sheet stays open; the Save button just re-enables to retry.
        }
    }
}
