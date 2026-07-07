import SwiftUI

// MARK: - Chart math (shared by AuraChart, Sparkline, AuraBars)

enum ChartMath {
    /// Values → points in `size`, normalized over `domain` (defaults to the
    /// values' own min…max), with a small vertical inset so strokes and end
    /// dots never clip.
    static func normalize(
        _ values: [Double], in size: CGSize,
        domain: ClosedRange<Double>? = nil, inset: CGFloat = 5
    ) -> [CGPoint] {
        guard values.count > 1, size.width > 0, size.height > 0 else { return [] }
        let lower = domain?.lowerBound ?? values.min() ?? 0
        let upper = domain?.upperBound ?? values.max() ?? 1
        let range = max(upper - lower, 0.0001)
        let stepX = size.width / CGFloat(values.count - 1)
        let usableHeight = max(size.height - inset * 2, 1)
        return values.enumerated().map { index, value in
            CGPoint(
                x: CGFloat(index) * stepX,
                y: inset + usableHeight * (1 - CGFloat((value - lower) / range))
            )
        }
    }

    /// Catmull-Rom spline through `points`, densely sampled — the app-wide
    /// "soft curve" line language.
    static func smoothSamples(_ points: [CGPoint], perSegment: Int = 10) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var result: [CGPoint] = [points[0]]
        for i in 0 ..< points.count - 1 {
            let p0 = i == 0 ? points[0] : points[i - 1]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = i + 2 < points.count ? points[i + 2] : p2
            for step in 1 ... perSegment {
                let t = CGFloat(step) / CGFloat(perSegment)
                let t2 = t * t, t3 = t2 * t
                let x = 0.5 * ((2 * p1.x) + (-p0.x + p2.x) * t
                    + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2
                    + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
                let y = 0.5 * ((2 * p1.y) + (-p0.y + p2.y) * t
                    + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2
                    + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
                result.append(CGPoint(x: x, y: y))
            }
        }
        return result
    }

    static func line(through points: [CGPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
        }
    }

    /// Area under a sampled curve, closed to the bottom of `size`.
    static func area(under points: [CGPoint], in size: CGSize) -> Path {
        Path { path in
            guard let first = points.first, let last = points.last else { return }
            path.move(to: CGPoint(x: first.x, y: size.height))
            path.addLine(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            path.addLine(to: CGPoint(x: last.x, y: size.height))
            path.closeSubpath()
        }
    }
}

// MARK: - AuraChart

/// A series on an `AuraChart`.
struct ChartSeries: Identifiable {
    var id: String
    var values: [Double]
    var color: Color
    var lineWidth: CGFloat = 2.4
    /// 1 = the story's protagonist; lower fades a line into supporting cast.
    var emphasis: Double = 1
}

/// The app-wide line chart — smooth Catmull-Rom curves, one shared y-domain,
/// a draw-on entrance, an optional "contested ribbon" filling the gap
/// between the first two series in whoever-leads' color, a pulsing
/// today-dot, and finger scrubbing with haptic ticks.
///
/// Deliberately axis-less (the Aura language is editorial, not dashboard):
/// day ticks below, values surface through the parent's readout via
/// `onScrub`.
struct AuraChart: View {
    var series: [ChartSeries]
    /// Optional labels under the plot (e.g. ["M","T","W","T","F","S","S"]).
    var tickLabels: [String] = []
    /// Fill the gap between series[0] and series[1], tinted per segment by
    /// whichever series is on top.
    var contestedRibbon: Bool = false
    /// Soft gradient fill under series[0] (single-series trend look).
    var areaFill: Bool = false
    /// Index-based scrubbing: `nil` when the finger lifts.
    var onScrub: ((Int?) -> Void)? = nil

    @State private var drawProgress: CGFloat = 0
    @State private var scrubIndex: Int? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var domain: ClosedRange<Double> {
        let all = series.flatMap(\.values)
        let lower = all.min() ?? 0
        let upper = all.max() ?? 1
        return lower...max(upper, lower + 0.0001)
    }

    private var pointCount: Int { series.first?.values.count ?? 0 }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let size = geo.size
                let sampled: [[CGPoint]] = series.map {
                    ChartMath.smoothSamples(ChartMath.normalize($0.values, in: size, domain: domain))
                }

                ZStack {
                    if contestedRibbon, sampled.count >= 2 {
                        ribbon(a: sampled[0], b: sampled[1])
                    }
                    if areaFill, let first = sampled.first, first.count > 1 {
                        ChartMath.area(under: first, in: size)
                            .fill(
                                LinearGradient(
                                    colors: [series[0].color.opacity(0.20), series[0].color.opacity(0)],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                            .opacity(Double(drawProgress))
                    }

                    ForEach(Array(series.enumerated()), id: \.element.id) { index, line in
                        if sampled[index].count > 1 {
                            ChartMath.line(through: sampled[index])
                                .trim(from: 0, to: drawProgress)
                                .stroke(
                                    line.color.opacity(0.35 + 0.65 * line.emphasis),
                                    style: StrokeStyle(
                                        lineWidth: line.lineWidth, lineCap: .round, lineJoin: .round
                                    )
                                )
                            if drawProgress > 0.999, let last = sampled[index].last {
                                endDot(for: line, at: last)
                            }
                        }
                    }

                    if let scrubIndex, pointCount > 1 {
                        scrubLine(at: scrubIndex, in: size, sampled: sampled)
                    }
                }
                .contentShape(Rectangle())
                .gesture(onScrub == nil ? nil : scrubGesture(in: size))
            }

            if !tickLabels.isEmpty {
                GeometryReader { geo in
                    ForEach(Array(tickLabels.enumerated()), id: \.offset) { index, label in
                        let x = geo.size.width * CGFloat(index) / CGFloat(max(tickLabels.count - 1, 1))
                        Text(label)
                            .font(.rounded(.bold, 10, relativeTo: .caption2))
                            .foregroundStyle(
                                scrubIndex == index ? Aura.ink : Aura.muted.opacity(0.8)
                            )
                            .position(x: min(max(x, 8), geo.size.width - 8), y: 8)
                    }
                }
                .frame(height: 16)
            }
        }
        .onAppear {
            if reduceMotion {
                drawProgress = 1
            } else {
                withAnimation(.easeOut(duration: 1.1).delay(0.15)) {
                    drawProgress = 1
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    // MARK: Ribbon

    /// Strip polygons between the two sampled curves, split into runs by
    /// who's on top; each run fills with the leader's color.
    private func ribbon(a: [CGPoint], b: [CGPoint]) -> some View {
        let count = min(a.count, b.count)
        var runs: [(leaderA: Bool, path: Path)] = []
        var runStart = 0
        var leaderA = a.first.map { b[0].y >= $0.y } ?? true  // smaller y = higher = leading

        func closeRun(endIndex: Int) {
            guard endIndex > runStart else { return }
            var path = Path()
            path.move(to: a[runStart])
            for i in runStart...endIndex { path.addLine(to: a[i]) }
            for i in stride(from: endIndex, through: runStart, by: -1) { path.addLine(to: b[i]) }
            path.closeSubpath()
            runs.append((leaderA, path))
        }

        for i in 1 ..< count {
            let nowLeaderA = b[i].y >= a[i].y
            if nowLeaderA != leaderA {
                closeRun(endIndex: i)
                runStart = i
                leaderA = nowLeaderA
            }
        }
        closeRun(endIndex: count - 1)

        return ZStack {
            ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                run.path.fill(
                    (run.leaderA ? series[0].color : series[1].color).opacity(0.13)
                )
            }
        }
        .opacity(Double(drawProgress))
    }

    // MARK: Dots & scrubbing

    @ViewBuilder
    private func endDot(for line: ChartSeries, at point: CGPoint) -> some View {
        // Solid dot with a slow radiating pulse — "today is live".
        Circle()
            .fill(line.color)
            .frame(width: line.lineWidth * 2.6, height: line.lineWidth * 2.6)
            .position(point)
        if line.emphasis == 1, !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let phase = (t / 2.4).truncatingRemainder(dividingBy: 1)
                Circle()
                    .stroke(line.color.opacity(0.5 * (1 - phase)), lineWidth: 1.5)
                    .frame(
                        width: line.lineWidth * 2.6 + CGFloat(phase) * 14,
                        height: line.lineWidth * 2.6 + CGFloat(phase) * 14
                    )
                    .position(point)
            }
        }
    }

    private func scrubLine(at index: Int, in size: CGSize, sampled: [[CGPoint]]) -> some View {
        let x = size.width * CGFloat(index) / CGFloat(max(pointCount - 1, 1))
        return ZStack {
            Rectangle()
                .fill(Aura.ink.opacity(0.18))
                .frame(width: 1.5)
                .position(x: x, y: size.height / 2)
            ForEach(Array(series.enumerated()), id: \.element.id) { seriesIndex, line in
                if index < line.values.count {
                    let y = ChartMath.normalize(line.values, in: size, domain: domain)[index].y
                    Circle()
                        .fill(line.color)
                        .frame(width: 9, height: 9)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        .position(x: x, y: y)
                        .id("scrub-\(seriesIndex)")
                }
            }
        }
    }

    private func scrubGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                let fraction = min(max(gesture.location.x / size.width, 0), 1)
                let index = Int((fraction * CGFloat(pointCount - 1)).rounded())
                if index != scrubIndex {
                    scrubIndex = index
                    Haptics.tick()
                    onScrub?(index)
                }
            }
            .onEnded { _ in
                scrubIndex = nil
                onScrub?(nil)
            }
    }

    private var accessibilitySummary: String {
        guard let primary = series.first, let start = primary.values.first,
              let end = primary.values.last else { return "No chart data" }
        let trend = end > start ? "up" : (end < start ? "down" : "flat")
        if series.count >= 2, let rival = series.last, let rivalEnd = rival.values.last {
            return "Chart: you at \(Int(end)), \(rival.id) at \(Int(rivalEnd))"
        }
        return "Trend from \(Int(start)) to \(Int(end)), \(trend)"
    }
}

// MARK: - AuraBars

/// The app-wide bar chart — rounded-top bars growing from the baseline with
/// a soft stagger; the emphasized bar carries full color, the rest recede.
struct AuraBars: View {
    var values: [Double]          // 0…1 normalized heights
    var color: Color
    var emphasizedIndex: Int? = nil
    var height: CGFloat = 104
    var tickLabels: [String] = []

    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    UnevenRoundedRectangle(
                        topLeadingRadius: 6, bottomLeadingRadius: 3,
                        bottomTrailingRadius: 3, topTrailingRadius: 6,
                        style: .continuous
                    )
                    .fill(color.opacity(index == (emphasizedIndex ?? values.count - 1) ? 1 : 0.3))
                    .frame(maxWidth: .infinity)
                    .frame(height: shown ? max(height * value, 4) : 4)
                    .animation(
                        reduceMotion ? nil : .auraGentle.delay(0.05 * Double(index)),
                        value: shown
                    )
                }
            }
            .frame(height: height, alignment: .bottom)

            if !tickLabels.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(tickLabels.enumerated()), id: \.offset) { _, label in
                        Text(label)
                            .font(.rounded(.bold, 10, relativeTo: .caption2))
                            .foregroundStyle(Aura.muted.opacity(0.8))
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .onAppear { shown = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bar chart, \(values.count) bars")
    }
}

#Preview("AuraChart — duel") {
    VStack(spacing: 30) {
        AuraChart(
            series: [
                ChartSeries(id: "you", values: [82, 168, 240, 355, 470, 610, 847], color: Aura.hslColor(hue: 214, saturation: 0.6, lightness: 0.45)),
                ChartSeries(id: "Jordan", values: [75, 150, 260, 340, 500, 580, 812], color: Aura.hslColor(hue: 40, saturation: 0.6, lightness: 0.45), emphasis: 0.55),
            ],
            tickLabels: ["M", "T", "W", "T", "F", "S", "S"],
            contestedRibbon: true,
            onScrub: { _ in }
        )
        .frame(height: 150)

        AuraChart(
            series: [ChartSeries(id: "aura", values: [720, 740, 705, 760, 780, 812, 800, 830, 847], color: Aura.terra)],
            areaFill: true
        )
        .frame(height: 90)

        AuraBars(
            values: [0.7, 0.85, 0.6, 0.9, 0.75, 0.95, 0.8],
            color: Aura.sleep,
            tickLabels: ["M", "T", "W", "T", "F", "S", "S"]
        )
    }
    .padding(24)
    .background(Aura.bg)
}
