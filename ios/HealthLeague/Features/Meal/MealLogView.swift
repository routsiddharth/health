import SwiftUI

/// Diet photo logging — snap a plate, see detected items & macros,
/// add to today. Analysis is stubbed (frontend-plan §9); the UI is real.
struct MealLogView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var analysis: MealAnalysis?
    @State private var detecting = false
    @State private var added = false
    @State private var extraItems: [String] = []

    var body: some View {
        AuraScreen {
            PushHeader("Log lunch", subtitle: "Just snap it") { dismiss() }

            photoCard

            SectionLabel(text: "In your plate")
                .padding(.top, 18)
                .padding(.bottom, 10)

            itemChips

            if let analysis {
                StatStrip(
                    items: [
                        .init(value: "\(analysis.kcal)", label: "Kcal"),
                        .init(value: "\(analysis.protein)g", label: "Protein"),
                        .init(value: "\(analysis.carbs)g", label: "Carbs"),
                        .init(value: "\(analysis.fat)g", label: "Fat"),
                    ],
                    valueSize: 19
                )
                .padding(.top, 18)
            }

            addButton
                .padding(.top, 16)
        }
        .task {
            guard analysis == nil else { return }
            await detect()
        }
    }

    // MARK: Photo

    private var photoCard: some View {
        ZStack(alignment: .bottomLeading) {
            Image("MealPhoto")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(height: 210)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Aura.Radius.media, style: .continuous))

            // detection status pill
            HStack(spacing: 5) {
                Text(detecting ? "✨ Detecting…" : (analysis?.detectionLine ?? "✨ Detecting…"))
            }
            .font(.hanken(.extraBold, 11, relativeTo: .caption))
            .kerning(0.3)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Aura.ink.opacity(0.6)))
            .padding(14)
            .animation(.easeInOut(duration: 0.2), value: detecting)
        }
        .overlay(alignment: .topTrailing) {
            Button {
                Haptics.light()
                Task { await detect() }
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Aura.ink)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(.white.opacity(0.92)))
            }
            .buttonStyle(.tapScale)
            .padding(14)
            .accessibilityLabel("Retake photo")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Photo of your lunch")
    }

    // MARK: Detected items

    private var itemChips: some View {
        FlowLayout(spacing: 8) {
            ForEach((analysis?.items ?? []) + extraItems, id: \.self) { item in
                Text(item)
                    .font(.hanken(.bold, 12.5, relativeTo: .footnote))
                    .foregroundStyle(Aura.ink)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(Aura.card)
                            .overlay(Capsule().strokeBorder(Aura.line, lineWidth: 1))
                    )
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }

            Button {
                Haptics.soft()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    extraItems.append("Lemon")
                }
            } label: {
                Text("+ add item")
                    .font(.hanken(.bold, 12.5, relativeTo: .footnote))
                    .foregroundStyle(Aura.terra)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(Aura.terra.opacity(0.1))
                            .overlay(Capsule().strokeBorder(Aura.terra.opacity(0.3), lineWidth: 1))
                    )
            }
            .buttonStyle(.tapScale)
        }
    }

    // MARK: Save

    private var addButton: some View {
        Button {
            guard !added else { return }
            Haptics.success()
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                added = true
            }
        } label: {
            Text(added ? "✓ Added to today" : "Add to today")
                .font(.hanken(.extraBold, 15, relativeTo: .body))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: Aura.Radius.button, style: .continuous)
                        .fill(added ? Aura.sage : Aura.terra)
                )
                .contentTransition(.opacity)
        }
        .buttonStyle(.tapScale)
        .auraCTAShadow()
    }

    private func detect() async {
        withAnimation { detecting = true }
        // Stubbed analyzer — see Core/Meal/MealAnalyzer.swift
        let result = try? await store.mealAnalyzer.analyze(nil)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            analysis = result
            detecting = false
        }
    }
}

/// Minimal wrapping flow layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: proposal, subviews: subviews)
        for (subview, position) in zip(subviews, result.positions) {
            subview.place(
                at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var positions: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            totalWidth = max(totalWidth, x - spacing)
        }
        return (CGSize(width: totalWidth, height: y + rowHeight), positions)
    }
}
