import SwiftUI

/// Inline failure state for a tab root whose last load failed — the minimal
/// upgrade from silently staying on the loading placeholder forever.
struct RetryCard: View {
    var message = "Couldn't load right now."
    var retry: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text("⚠️")
                .font(.system(size: 26))
            Text(message)
                .font(.hanken(.semiBold, 13.5, relativeTo: .footnote))
                .foregroundStyle(Aura.inkWarm)
                .multilineTextAlignment(.center)
            Button {
                Haptics.light()
                retry()
            } label: {
                Text("Try again")
                    .font(.hanken(.extraBold, 13, relativeTo: .footnote))
                    .foregroundStyle(Aura.terra)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Aura.terra.opacity(0.12)))
            }
            .buttonStyle(.tapScale)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 18)
        .auraCard()
        .padding(.top, 72)
    }
}
