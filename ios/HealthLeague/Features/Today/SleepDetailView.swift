import SwiftUI

/// Sleep drill-down — CSS big stat, 7-night bar chart, stat lines,
/// and the duel comparison bubble.
struct SleepDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var detail: SleepDetail?
    @State private var barsShown = false

    var body: some View {
        AuraScreen {
            PushHeader("Sleep", subtitle: "Last night") { dismiss() }

            if let detail {
                VStack(spacing: 6) {
                    Text("\(detail.score)")
                        .font(.hanken(.extraBold, 58, relativeTo: .largeTitle))
                        .kerning(-1.5)
                        .foregroundStyle(Aura.sleep)
                        .monospacedDigit()
                    KickerText(text: detail.durationLine, size: 11.5)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .accessibilityElement(children: .combine)

                SectionLabel(text: "Last 7 nights")
                    .padding(.top, 16)
                    .padding(.bottom, 6)

                chart(detail)

                VStack(spacing: 0) {
                    statLine("Deep sleep", detail.deepSleep)
                    Divider().overlay(Aura.line)
                    statLine("REM", detail.rem)
                    Divider().overlay(Aura.line)
                    statLine("Resting HR", detail.restingHR)
                }
                .padding(.top, 18)

                Bubble(kind: .system, text: detail.comparison)
                    .padding(.top, 16)
            }
        }
        .task {
            detail = try? await store.api.sleepDetail()
            if reduceMotion {
                barsShown = true
            } else {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.1)) {
                    barsShown = true
                }
            }
        }
    }

    /// 7-night bar chart — CSS `.chart`; bars grow from the baseline.
    private func chart(_ detail: SleepDetail) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(detail.lastSevenNights.enumerated()), id: \.offset) { index, height in
                let isLast = index == detail.lastSevenNights.count - 1
                UnevenRoundedRectangle(
                    topLeadingRadius: 6, bottomLeadingRadius: 3,
                    bottomTrailingRadius: 3, topTrailingRadius: 6,
                    style: .continuous
                )
                .fill(Aura.sleep.opacity(isLast ? 1 : 0.3))
                .frame(maxWidth: .infinity)
                .frame(height: barsShown ? 104 * height : 4)
                .animation(
                    reduceMotion
                        ? nil
                        : .spring(response: 0.55, dampingFraction: 0.8).delay(0.05 * Double(index)),
                    value: barsShown
                )
            }
        }
        .frame(height: 104, alignment: .bottom)
        .padding(.top, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep scores for the last 7 nights")
    }

    private func statLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.hanken(.bold, 14, relativeTo: .body))
                .foregroundStyle(Aura.ink)
            Spacer()
            Text(value)
                .font(.hanken(.extraBold, 14, relativeTo: .body))
                .foregroundStyle(Aura.ink)
                .monospacedDigit()
        }
        .padding(.vertical, 13)
    }
}
