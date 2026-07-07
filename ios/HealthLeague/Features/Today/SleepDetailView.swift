import SwiftUI

/// Sleep drill-down — CSS big stat, 7-night bar chart, stat lines,
/// and the duel comparison bubble.
struct SleepDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var detail: SleepDetail?

    var body: some View {
        AuraScreen {
            PushHeader("Sleep", subtitle: "Last night") { dismiss() }

            if let detail {
                VStack(spacing: 6) {
                    Text("\(detail.score)")
                        .font(.serif(64, relativeTo: .largeTitle))
                        .kerning(-1)
                        .foregroundStyle(Aura.sleep)
                    KickerText(text: detail.durationLine, size: 11.5)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .accessibilityElement(children: .combine)

                SectionLabel(text: "Last 7 nights")
                    .padding(.top, 16)
                    .padding(.bottom, 6)

                AuraBars(
                    values: detail.lastSevenNights,
                    color: Aura.sleep,
                    tickLabels: Self.lastSevenNightLabels()
                )
                .padding(.top, 6)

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
        }
    }

    /// Weekday letters for the trailing 7 nights, oldest first, ending today.
    private static func lastSevenNightLabels(today: Date = .now) -> [String] {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEEE"
        return (0..<7).reversed().map { daysAgo in
            formatter.string(from: Calendar.current.date(byAdding: .day, value: -daysAgo, to: today) ?? today)
        }
    }

    private func statLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.rounded(.bold, 15, relativeTo: .body))
                .foregroundStyle(Aura.ink)
            Spacer()
            Text(value)
                .font(.rounded(.heavy, 15, relativeTo: .body))
                .foregroundStyle(Aura.ink)
                .monospacedDigit()
        }
        .padding(.vertical, 12)
    }
}
