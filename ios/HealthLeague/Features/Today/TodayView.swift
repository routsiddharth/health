import SwiftUI

/// Home — the daily aura. Orb counts up, rings sweep in, timeline below.
struct TodayView: View {
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store

    var body: some View {
        AuraScreen(clearsTabBar: true) {
            if let today = store.today {
                header(today)
                orbSection(today)
                ringsRow(today)

                SectionLabel(text: "Today so far")
                    .padding(.top, 20)
                    .padding(.bottom, 12)
                    .cascadeIn(5)

                timeline(today)
                    .cascadeIn(6)
            } else if store.loadFailures.contains(.today) {
                RetryCard {
                    Task { await store.loadToday(force: true) }
                }
            } else {
                loadingPlaceholder
            }
        }
        .task { await store.loadToday() }
        .task { await store.loadProfile() }
        .animation(.auraGentle, value: store.today == nil)
    }

    // MARK: Header

    private func header(_ today: TodaySnapshot) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                KickerText(text: today.dateLine)
                Text(today.greeting)
                    .font(.serif(26))
                    .foregroundStyle(Aura.ink)
                SourceChip(text: today.sourcesLine)
                    .padding(.top, 2)
            }
            Spacer()
            Orb(hue: store.profile?.orbHue, size: Orb.Size.header, initials: store.profile?.initial ?? "")
        }
        .padding(.top, 8)
    }

    // MARK: Orb + delta

    private func orbSection(_ today: TodaySnapshot) -> some View {
        VStack(spacing: 8) {
            Orb(hue: store.profile?.orbHue, size: Orb.Size.hero, value: today.aura, label: "Today's aura", animate: true, interactive: true, countUp: true)
                .padding(.top, 14)

            Button {
                Haptics.light()
                // Active duel → straight to the battlefront; otherwise the
                // Arena tab (Duels segment), which owns the invite-a-rival
                // empty state (arena-pulse-plan.md §4.6).
                if let challengeID = today.activeChallengeID {
                    push(.duelDetail(challengeID: challengeID))
                } else {
                    withAnimation(.auraStandard) {
                        store.tab = .arena
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    let delta = today.deltaFromYesterday
                    Text("\(delta < 0 ? "▼" : "▲") \(abs(delta)) from yesterday ·")
                        .font(.rounded(.bold, 13, relativeTo: .footnote))
                        .foregroundStyle(delta < 0 ? Aura.muted : Aura.sage)
                    if let duelLine = today.duelLine {
                        Text("\(duelLine) ›")
                            .font(.rounded(.heavy, 13, relativeTo: .footnote))
                            .foregroundStyle(Aura.terra)
                    }
                }
            }
            .buttonStyle(.tapScale)
        }
        .frame(maxWidth: .infinity)
        .scrollTransition(.interactive) { content, phase in
            content
                .scaleEffect(1 - 0.12 * abs(phase.value))
                .opacity(1 - 0.3 * abs(phase.value))
        }
    }

    // MARK: Metric rings

    private func ringsRow(_ today: TodaySnapshot) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(today.metrics.enumerated()), id: \.element.id) { index, metric in
                Button {
                    guard metric.kind == .sleep else { return }
                    Haptics.soft()
                    push(.sleep)
                } label: {
                    MetricRing(
                        value: metric.value,
                        color: metric.kind.color,
                        label: metric.kind.label,
                        appearDelay: 0.35 + 0.08 * Double(index)
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.tapScale)
            }
        }
        .padding(.top, 12)
    }

    // MARK: Timeline

    private func timeline(_ today: TodaySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(today.timeline.enumerated()), id: \.element.id) { index, entry in
                TimelineRow(entry: entry, isLast: index == today.timeline.count - 1) {
                    switch entry.destination {
                    case .sleep: push(.sleep)
                    case .meal: push(.meal)
                    case .none: break
                    }
                }
            }
        }
    }

    private var loadingPlaceholder: some View {
        VStack {
            Spacer(minLength: 220)
            Orb(size: Orb.Size.hero, style: .dim)
                .frame(maxWidth: .infinity)
            Spacer()
        }
    }
}

/// One event on the day's rail — CSS `.tli` with the `.tl` rail.
struct TimelineRow: View {
    var entry: TimelineEntry
    var isLast: Bool = false
    var onTap: () -> Void

    private var isTappable: Bool { entry.destination != .none }

    var body: some View {
        Button {
            guard isTappable else { return }
            Haptics.soft()
            onTap()
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Text(entry.emoji)
                    .font(.system(size: 10))
                    .frame(width: 20, height: 20)
                    .background(
                        Circle()
                            .fill(Aura.card)
                            .overlay(Circle().strokeBorder(Aura.terra, lineWidth: 2))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.time)
                        .font(.rounded(.bold, 11, relativeTo: .caption))
                        .kerning(0.3)
                        .foregroundStyle(Aura.muted)
                    Text(entry.title)
                        .font(.rounded(.heavy, 15, relativeTo: .body))
                        .foregroundStyle(Aura.ink)
                    Text(entry.detail)
                        .font(.rounded(.semibold, 13, relativeTo: .footnote))
                        .foregroundStyle(Aura.muted)
                }

                Spacer(minLength: 12)

                Text(entry.value)
                    .font(.rounded(.heavy, 15, relativeTo: .subheadline))
                    .foregroundStyle(Aura.terra)
                    .padding(.top, 2)
            }
            .padding(.bottom, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.tapScale)
        .disabled(!isTappable)
        .background(alignment: .topLeading) {
            // the vertical rail behind the dots; stops at the final dot
            Rectangle()
                .fill(Aura.line)
                .frame(width: 2)
                .frame(maxHeight: isLast ? 12 : .infinity, alignment: .top)
                .padding(.leading, 9)
                .padding(.top, isLast ? 0 : 8)
        }
    }
}
