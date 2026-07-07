import SwiftUI

// MARK: - StandingRow

/// One leaderboard row — CSS `.arow` (`.me` variant tinted terracotta).
/// Moved here from `CircleView` so `CircleDetailView` can reuse it (§3).
struct StandingRow: View {
    var member: CircleMember

    var body: some View {
        HStack(spacing: 12) {
            Text("\(member.rank)")
                .font(.rounded(.heavy, 13, relativeTo: .footnote))
                .foregroundStyle(member.isMe ? Aura.terra : Aura.muted)
                .frame(width: 16)
                .monospacedDigit()

            Orb(hue: member.hue, size: Orb.Size.row, initials: member.initial)

            VStack(alignment: .leading, spacing: 1) {
                Text(member.name)
                    .font(.rounded(.heavy, 15, relativeTo: .body))
                    .foregroundStyle(Aura.ink)
                Text(member.subtitle)
                    .font(.rounded(.semibold, 11, relativeTo: .caption))
                    .foregroundStyle(Aura.muted)
            }

            Spacer()

            Text(member.score)
                .font(.rounded(.heavy, 17, relativeTo: .body))
                .foregroundStyle(member.isMe ? Aura.terra : Aura.ink)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: Aura.Radius.card, style: .continuous)
                .fill(rowFill)
                .overlay(
                    RoundedRectangle(cornerRadius: Aura.Radius.card, style: .continuous)
                        .strokeBorder(
                            member.isMe ? Aura.terra.opacity(0.32) : Aura.line,
                            lineWidth: 1
                        )
                )
        )
        .auraCardShadow()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rank \(member.rank), \(member.name), \(member.score) points. \(member.subtitle)")
    }

    private var rowFill: AnyShapeStyle {
        if member.isMe {
            AnyShapeStyle(
                LinearGradient(
                    stops: [
                        .init(color: Aura.terra.opacity(0.13), location: 0),
                        .init(color: Aura.card, location: 0.85),
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
        } else {
            AnyShapeStyle(Aura.card)
        }
    }
}

// MARK: - EmptyState (design brief §"New components")

/// Dim orb / faded cluster + serif headline + muted sub + primary CTA +
/// optional ghost link. Used by every §4.7 cold-start surface.
struct EmptyState: View {
    var headline: String
    var subtitle: String
    var ctaTitle: String
    var onCTA: () -> Void
    var ghostTitle: String? = nil
    var onGhost: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Orb(size: 88, style: .dim)
            Text(headline)
                .font(.serif(24))
                .foregroundStyle(Aura.ink)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            Text(subtitle)
                .font(.rounded(.medium, 13, relativeTo: .footnote))
                .foregroundStyle(Aura.inkWarm)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.horizontal, 12)

            AuraButton(title: ctaTitle, action: onCTA)
                .padding(.top, 10)
                .padding(.horizontal, 24)

            if let ghostTitle, let onGhost {
                Button(action: onGhost) {
                    Text(ghostTitle)
                        .font(.rounded(.bold, 13, relativeTo: .footnote))
                        .foregroundStyle(Aura.muted)
                }
                .buttonStyle(.tapScale)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }
}

// MARK: - SegmentedTriple (People: Friends | Requests | Find)

/// Three-option segmented control — `AuraSegmented` is 2-option only.
struct SegmentedTriple: View {
    var options: [String]
    @Binding var selection: Int
    /// Optional per-option badge count (e.g. pending requests).
    var badges: [Int] = []
    @Namespace private var glide

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                Button {
                    guard selection != index else { return }
                    Haptics.light()
                    withAnimation(.auraSnappy) {
                        selection = index
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(options[index])
                            .font(.rounded(.bold, 12, relativeTo: .subheadline))
                        if index < badges.count, badges[index] > 0 {
                            CountBadge(count: badges[index])
                        }
                    }
                    .foregroundStyle(selection == index ? Aura.ink : Aura.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if selection == index {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Aura.card)
                                .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                                .matchedGeometryEffect(id: "segTriple", in: glide)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == index ? [.isSelected] : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Aura.ink.opacity(0.06)))
    }
}

// MARK: - CountBadge

/// Small terracotta count pill for the pending friend-requests indicator.
struct CountBadge: View {
    var count: Int

    var body: some View {
        Text("\(count)")
            .font(.rounded(.heavy, 10, relativeTo: .caption2))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(Aura.terra))
            .accessibilityLabel("\(count) pending")
    }
}

// MARK: - AvatarStack

/// Overlapping orb pile — circle members, reaction piles.
struct AvatarStack: View {
    var people: [PersonRef]
    var size: CGFloat = 26
    var maxShown: Int = 5

    var body: some View {
        HStack(spacing: -size * 0.35) {
            ForEach(Array(people.prefix(maxShown).enumerated()), id: \.element.id) { index, person in
                Orb(hue: person.hue, size: size, initials: initials(person.name))
                    .overlay(Circle().strokeBorder(Aura.bg, lineWidth: 2))
                    .zIndex(Double(maxShown - index))
            }
            if people.count > maxShown {
                Text("+\(people.count - maxShown)")
                    .font(.rounded(.heavy, size * 0.34, relativeTo: .caption2))
                    .foregroundStyle(Aura.muted)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Aura.card).overlay(Circle().strokeBorder(Aura.bg, lineWidth: 2)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(people.count) people")
    }

    private func initials(_ name: String) -> String {
        String(name.prefix(1))
    }
}

// MARK: - MovementBadge

/// `▲2 / ▼1 / — / new` rank-delta chip.
struct MovementBadge: View {
    /// `nil` = "new" (no prior rank to compare).
    var delta: Int?

    var body: some View {
        Text(text)
            .font(.rounded(.heavy, 10, relativeTo: .caption2))
            .foregroundStyle(color)
            .accessibilityLabel(accessibilityLabel)
    }

    private var text: String {
        guard let delta else { return "new" }
        if delta > 0 { return "▲\(delta)" }
        if delta < 0 { return "▼\(abs(delta))" }
        return "—"
    }

    private var color: Color {
        guard let delta else { return Aura.muted }
        if delta > 0 { return Aura.sage }
        if delta < 0 { return Aura.terra.opacity(0.7) }
        return Aura.muted
    }

    private var accessibilityLabel: String {
        guard let delta else { return "new" }
        if delta > 0 { return "up \(delta)" }
        if delta < 0 { return "down \(abs(delta))" }
        return "unchanged"
    }
}

// MARK: - ChallengeHero

/// The ink-filled "Challenge a friend" card — first-class 1v1 CTA, kept at
/// the top of Arena·Duels whether populated or empty.
struct ChallengeHero: View {
    var action: () -> Void

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Challenge a friend")
                        .font(.rounded(.heavy, 17, relativeTo: .headline))
                        .foregroundStyle(.white)
                    Text("A 1v1 beats any leaderboard invite")
                        .font(.rounded(.semibold, 12, relativeTo: .footnote))
                        .foregroundStyle(.white.opacity(0.72))
                }
                Spacer()
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Aura.ink)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Aura.terra))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Aura.ink))
        }
        .buttonStyle(.tapScale)
    }
}

// MARK: - ComparisonBar

/// Mirrored duel-dimension bar — both sides grow out from the center
/// spine in each player's identity color; the losing side recedes.
struct ComparisonBar: View {
    var label: String
    var mine: Int
    var theirs: Int
    var maxValue: Int = 100
    var mineColor: Color = Aura.terra
    var theirsColor: Color = Aura.sleep
    var appearDelay: Double = 0

    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(mine)")
                    .font(.rounded(.heavy, 13, relativeTo: .footnote))
                    .foregroundStyle(mine >= theirs ? mineColor : Aura.muted)
                    .monospacedDigit()
                Spacer()
                Text(label)
                    .font(.rounded(.bold, 12, relativeTo: .footnote))
                    .foregroundStyle(Aura.ink)
                Spacer()
                Text("\(theirs)")
                    .font(.rounded(.heavy, 13, relativeTo: .footnote))
                    .foregroundStyle(theirs > mine ? theirsColor : Aura.muted)
                    .monospacedDigit()
            }

            GeometryReader { geo in
                let halfWidth = geo.size.width / 2
                let mineFrac = shown ? min(1, Double(mine) / Double(max(maxValue, 1))) : 0
                let theirsFrac = shown ? min(1, Double(theirs) / Double(max(maxValue, 1))) : 0

                ZStack {
                    Capsule().fill(Aura.ink.opacity(0.06))

                    HStack(spacing: 0) {
                        // My half — the bar grows out of the spine, leftward.
                        ZStack(alignment: .trailing) {
                            Color.clear
                            UnevenRoundedRectangle(
                                topLeadingRadius: 4, bottomLeadingRadius: 4,
                                bottomTrailingRadius: 0, topTrailingRadius: 0,
                                style: .continuous
                            )
                            .fill(mineColor.opacity(mine >= theirs ? 1 : 0.4))
                            .frame(width: halfWidth * mineFrac)
                        }
                        // Their half — grows out of the spine, rightward.
                        ZStack(alignment: .leading) {
                            Color.clear
                            UnevenRoundedRectangle(
                                topLeadingRadius: 0, bottomLeadingRadius: 0,
                                bottomTrailingRadius: 4, topTrailingRadius: 4,
                                style: .continuous
                            )
                            .fill(theirsColor.opacity(theirs > mine ? 1 : 0.4))
                            .frame(width: halfWidth * theirsFrac)
                        }
                    }

                    Rectangle().fill(Aura.ink.opacity(0.22)).frame(width: 1.5)
                }
            }
            .frame(height: 8)
        }
        .onAppear {
            if reduceMotion {
                shown = true
            } else {
                withAnimation(.auraGentle.delay(appearDelay)) { shown = true }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): You \(mine), them \(theirs) — \(mine >= theirs ? "you win" : "you\'re behind")")
    }
}
