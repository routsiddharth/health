import SwiftUI
import UniformTypeIdentifiers

/// Weekly recap — personal, full-bleed, hue-derived from the caller's own
/// orb color. Never gated behind circle membership (arena-pulse-plan.md
/// §12) — a circle rank is bonus data that only ever appears for the
/// current week, when one happens to exist.
struct RecapView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var recap: WeeklyRecap?
    @State private var weeksAgo = 0
    @State private var loadFailed = false

    private var hue: Double { recap?.orbHue ?? store.profile?.orbHue ?? 214 }

    var body: some View {
        ZStack {
            Aura.auroraGradient(hue: hue).ignoresSafeArea()

            VStack(spacing: 0) {
                nav
                if let recap {
                    ScrollView(showsIndicators: false) {
                        RecapCard(recap: recap)
                            .padding(.horizontal, Aura.screenPadding)
                            .padding(.top, 12)
                    }
                } else if loadFailed {
                    Spacer()
                    RetryCard(message: "Couldn't load your recap.") {
                        Task { await load(force: true) }
                    }
                    .padding(.horizontal, Aura.screenPadding)
                    Spacer()
                } else {
                    Spacer()
                    ProgressView().tint(.white)
                    Spacer()
                }
            }
        }
        .task { await load() }
        .onChange(of: weeksAgo) { _, _ in Task { await load() } }
        .animation(.auraStandard, value: recap == nil)
    }

    // MARK: Navigation chrome (screen-only — not part of the shareable card)

    private var nav: some View {
        HStack {
            navButton(systemImage: "chevron.left", action: { dismiss() })

            Spacer()

            HStack(spacing: 16) {
                weekArrow(systemImage: "chevron.left", enabled: recap?.hasEarlier ?? false) {
                    weeksAgo += 1
                }
                Text(recap?.weekRangeLabel ?? " ")
                    .font(.rounded(.bold, 13, relativeTo: .subheadline))
                    .kerning(0.4)
                    .foregroundStyle(.white)
                    .frame(minWidth: 120)
                    .contentTransition(.opacity)
                weekArrow(systemImage: "chevron.right", enabled: weeksAgo > 0) {
                    weeksAgo -= 1
                }
            }

            Spacer()

            // Balances the back button so the week nav stays visually centered.
            Color.clear.frame(width: 38, height: 38)
        }
        .padding(.horizontal, Aura.screenPadding)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func navButton(systemImage: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.soft()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(.white.opacity(0.16)))
        }
        .buttonStyle(.tapScale)
    }

    private func weekArrow(systemImage: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard enabled else { return }
            Haptics.light()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.28)
        .disabled(!enabled)
    }

    private func load(force: Bool = false) async {
        if !force { loadFailed = false }
        do {
            recap = try await store.api.weeklyRecap(weeksAgo: weeksAgo)
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }
}

/// The shareable recap content — hero aura number, then a clean divided
/// stat row (Apple Fitness/Screen-Time-summary style: no boxes, just
/// generous whitespace and hairline dividers).
struct RecapCard: View {
    var recap: WeeklyRecap

    var body: some View {
        VStack(spacing: 30) {
            VStack(spacing: 10) {
                Text(recap.headline)
                    .font(.serif(27))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)

                VStack(spacing: 2) {
                    Text("\(recap.auraTotal.formatted())")
                        .font(.serif(76))
                        .foregroundStyle(.white)
                    Text("WEEKLY AURA")
                        .font(.rounded(.heavy, 11, relativeTo: .caption2))
                        .kerning(1.8)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.top, 22)

            statGrid
                .padding(.vertical, 2)

            shareButton
        }
        .padding(.bottom, 30)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Weekly recap: \(recap.headline)")
    }

    private var statGrid: some View {
        // Universal stats first (everyone has these), then the optional
        // circle rank as a bonus. Laid out in rows of three so five or six
        // stats stay legible instead of squeezing into one strip.
        var items: [(value: String, label: String)] = [
            ("\(recap.streakDays)", "day streak"),
            ("\(recap.bestDay)", "best day"),
            ("\(recap.activeDays)/7", "active days"),
            (recap.avgSleepLabel, "avg sleep"),
            ("\(recap.duelsWon)", "duels won"),
        ]
        if let rank = recap.rank {
            items.append(("#\(rank)", recap.leagueName ?? "circle rank"))
        }
        let rows = stride(from: 0, to: items.count, by: 3).map {
            Array(items[$0 ..< min($0 + 3, items.count)])
        }
        return VStack(spacing: 22) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                statRowView(row)
            }
        }
    }

    private func statRowView(_ items: [(value: String, label: String)]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                VStack(spacing: 4) {
                    Text(item.value)
                        .font(.rounded(.heavy, 22, relativeTo: .title3))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(item.label.uppercased())
                        .font(.rounded(.bold, 10, relativeTo: .caption2))
                        .kerning(0.5)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    if index < items.count - 1 {
                        Rectangle().fill(.white.opacity(0.22)).frame(width: 1, height: 34)
                    }
                }
            }
        }
    }

    /// Renders the card (without screen-only nav chrome) to an image and
    /// hands it to the system share sheet — Messages, Instagram, TikTok.
    private var shareButton: some View {
        ShareLink(
            item: RecapCardImage(recap: recap),
            preview: SharePreview("Your week, wrapped", image: RecapCardImage(recap: recap))
        ) {
            Text("Share recap card")
                .font(.rounded(.heavy, 15, relativeTo: .body))
                .foregroundStyle(Aura.shareTerra)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white))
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
                .padding(.horizontal, 20)
                .background(Aura.auroraGradient(hue: recap.orbHue))
        )
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }
}
