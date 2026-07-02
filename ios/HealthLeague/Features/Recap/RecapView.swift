import SwiftUI
import UniformTypeIdentifiers

/// Weekly recap — the shareable sunset card. Redaction is enforced by
/// construction: the card renders only scores, ranks, and streaks.
struct RecapView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var recap: WeeklyRecap?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                PushHeader("Weekly recap", subtitle: "Week 14") { dismiss() }

                if let recap {
                    RecapCard(recap: recap)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 20)
        }
        .background(Aura.bg)
        .task {
            recap = try? await store.api.weeklyRecap()
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: recap == nil)
    }
}

/// The gradient recap card — CSS `.recap`.
struct RecapCard: View {
    var recap: WeeklyRecap

    private let columns = [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)]

    var body: some View {
        VStack(spacing: 0) {
            Orb(size: 92)
                .padding(.top, 26)

            Text(recap.kicker.uppercased())
                .font(.hanken(.extraBold, 10.5, relativeTo: .caption2))
                .kerning(1.7)
                .opacity(0.82)
                .padding(.top, 18)

            Text(recap.headline)
                .font(.serif(29))
                .multilineTextAlignment(.center)
                .lineSpacing(1)
                .padding(.top, 8)

            LazyVGrid(columns: columns, spacing: 11) {
                ForEach(recap.stats) { stat in
                    VStack(spacing: 3) {
                        Text(stat.value)
                            .font(.hanken(.extraBold, 24, relativeTo: .title2))
                            .monospacedDigit()
                        Text(stat.label.uppercased())
                            .font(.hanken(.bold, 10, relativeTo: .caption2))
                            .kerning(0.5)
                            .opacity(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(.white.opacity(0.16))
                    )
                }
            }
            .padding(.vertical, 22)

            shareButton
                .padding(.bottom, 22)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .background(
            RoundedRectangle(cornerRadius: Aura.Radius.hero, style: .continuous)
                .fill(Aura.recapGradient)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Weekly recap: \(recap.headline)")
    }

    /// Renders the card (without the button) to an image and hands it to
    /// the system share sheet — Messages, Instagram, TikTok.
    private var shareButton: some View {
        ShareLink(
            item: RecapCardImage(recap: recap),
            preview: SharePreview("Your week, wrapped", image: RecapCardImage(recap: recap))
        ) {
            Text("Share recap card")
                .font(.hanken(.extraBold, 14, relativeTo: .body))
                .foregroundStyle(Aura.shareTerra)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.white)
                )
        }
        .buttonStyle(.tapScale)
        .simultaneousGesture(TapGesture().onEnded { Haptics.light() })
    }
}

/// Transferable wrapper that renders the recap card to a shareable PNG.
struct RecapCardImage: Transferable {
    var recap: WeeklyRecap

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { card in
            try await card.render()
        }
    }

    @MainActor
    private func render() throws -> Data {
        let renderer = ImageRenderer(
            content: RecapCard(recap: recap)
                .frame(width: 360)
                .padding(24)
                .background(Aura.bg)
        )
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }
}
