import SwiftUI

/// A minimal smooth line chart — the compact sibling of `AuraChart`, for
/// inline trends (Pulse posts, You's 30-day aura). Same Catmull-Rom curve
/// language, optional gradient fill and draw-on entrance.
struct Sparkline: View {
    var points: [Double]
    var stroke: Color = Aura.terra
    var fill: Bool = false
    var showEnd: Bool = true
    var lineWidth: CGFloat = 2.2
    /// Animate the line drawing in on first appearance.
    var drawOn: Bool = false

    @State private var drawProgress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let sampled = ChartMath.smoothSamples(
                ChartMath.normalize(points, in: geo.size, inset: 4)
            )

            ZStack(alignment: .topLeading) {
                if fill, sampled.count > 1 {
                    ChartMath.area(under: sampled, in: geo.size)
                        .fill(
                            LinearGradient(
                                colors: [stroke.opacity(0.22), stroke.opacity(0)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                        .opacity(Double(progress))
                }

                if sampled.count > 1 {
                    ChartMath.line(through: sampled)
                        .trim(from: 0, to: progress)
                        .stroke(stroke, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }

                if showEnd, progress > 0.999, let last = sampled.last {
                    Circle()
                        .fill(stroke)
                        .frame(width: lineWidth * 2.4, height: lineWidth * 2.4)
                        .position(last)
                }
            }
        }
        .onAppear {
            guard drawOn, !reduceMotion else { drawProgress = 1; return }
            withAnimation(.easeOut(duration: 0.9).delay(0.1)) {
                drawProgress = 1
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var progress: CGFloat { drawOn ? drawProgress : 1 }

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
        Sparkline(points: [10, 22, 18, 30, 28, 40, 52], stroke: Aura.terra, fill: true, drawOn: true)
            .frame(height: 60)
        Sparkline(points: [52, 40, 44, 30, 20], stroke: Aura.sleep, showEnd: true)
            .frame(height: 44)
    }
    .padding(24)
    .background(Aura.bg)
}
