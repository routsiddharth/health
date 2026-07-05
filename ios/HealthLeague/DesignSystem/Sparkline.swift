import SwiftUI

/// A minimal line chart — the reference leans on these everywhere (duel
/// gap, Pulse post trend, You's 30-day aura). The single most-reused new
/// primitive introduced by the Arena/Pulse restructure.
struct Sparkline: View {
    var points: [Double]
    var stroke: Color = Aura.terra
    var fill: Bool = false
    var showEnd: Bool = true
    var lineWidth: CGFloat = 2.2

    var body: some View {
        GeometryReader { geo in
            let normalized = normalizedPoints(in: geo.size)

            ZStack(alignment: .topLeading) {
                if fill, normalized.count > 1 {
                    fillPath(normalized, in: geo.size)
                        .fill(
                            LinearGradient(
                                colors: [stroke.opacity(0.22), stroke.opacity(0)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                }

                if normalized.count > 1 {
                    linePath(normalized)
                        .stroke(stroke, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }

                if showEnd, let last = normalized.last {
                    Circle()
                        .fill(stroke)
                        .frame(width: lineWidth * 2.4, height: lineWidth * 2.4)
                        .position(last)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard points.count > 1, size.width > 0, size.height > 0 else { return [] }
        let minValue = points.min() ?? 0
        let maxValue = points.max() ?? 1
        let range = max(maxValue - minValue, 0.0001)
        let stepX = size.width / CGFloat(points.count - 1)
        // Small vertical inset so the line/end-dot never clips.
        let inset: CGFloat = 4
        let usableHeight = max(size.height - inset * 2, 1)

        return points.enumerated().map { index, value in
            let x = CGFloat(index) * stepX
            let normalizedY = (value - minValue) / range
            let y = inset + usableHeight * (1 - CGFloat(normalizedY))
            return CGPoint(x: x, y: y)
        }
    }

    private func linePath(_ points: [CGPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            for point in points.dropFirst() {
                path.addLine(to: point)
            }
        }
    }

    private func fillPath(_ points: [CGPoint], in size: CGSize) -> Path {
        Path { path in
            guard let first = points.first, let last = points.last else { return }
            path.move(to: CGPoint(x: first.x, y: size.height))
            path.addLine(to: first)
            for point in points.dropFirst() {
                path.addLine(to: point)
            }
            path.addLine(to: CGPoint(x: last.x, y: size.height))
            path.closeSubpath()
        }
    }

    private var accessibilitySummary: String {
        guard let start = points.first, let end = points.last, points.count > 1 else {
            return "No trend data"
        }
        let delta = end - start
        let trend = delta > 0 ? "up" : (delta < 0 ? "down" : "flat")
        return "Trend from \(Int(start)) to \(Int(end)), \(trend) \(abs(Int(delta)))"
    }
}

#Preview("Sparkline") {
    VStack(spacing: 24) {
        Sparkline(points: [10, 22, 18, 30, 28, 40, 52], stroke: Aura.terra, fill: true)
            .frame(height: 60)
        Sparkline(points: [52, 40, 44, 30, 20], stroke: Aura.sleep, showEnd: true)
            .frame(height: 44)
    }
    .padding(24)
    .background(Aura.bg)
}
