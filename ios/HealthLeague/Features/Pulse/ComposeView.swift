import SwiftUI

/// "Share a win" bottom sheet — pick a moment (server fills the live value
/// so it can't be forged), optional caption, live preview
/// (arena-pulse-plan.md §4.8, §7).
struct ComposeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var audience = 0
    @State private var selectedMomentID: String?
    @State private var caption = ""
    @State private var isPosting = false

    private var moments: [MomentOption] {
        var options: [MomentOption] = []
        if let aura = store.today?.aura {
            options.append(MomentOption(id: "aura", icon: "✨", title: "Today's aura", valueLine: "\(aura)", kind: "aura", category: nil, challengeID: nil))
        }
        if let recovery = store.today?.metrics.first(where: { $0.kind == .recovery }) {
            options.append(MomentOption(id: "category:recovery", icon: "💗", title: "Recovery", valueLine: "\(recovery.value)", kind: "category", category: "recovery", challengeID: nil))
        }
        if let sleep = store.today?.metrics.first(where: { $0.kind == .sleep }) {
            options.append(MomentOption(id: "category:sleep", icon: "🌙", title: "Sleep", valueLine: "\(sleep.value)", kind: "category", category: "sleep", challengeID: nil))
        }
        options.append(MomentOption(id: "streak", icon: "🏆", title: "Streak", valueLine: "share it", kind: "streak", category: nil, challengeID: nil))
        if let duel = store.arena?.activeDuels.first {
            let gap = duel.myScore - duel.opponentScore
            options.append(MomentOption(id: "duel:\(duel.id)", icon: "⚔️", title: "Duel vs \(duel.opponent.name)", valueLine: gap >= 0 ? "+\(gap)" : "\(gap)", kind: "duel", category: nil, challengeID: duel.id))
        }
        return options
    }

    private var selectedMoment: MomentOption? {
        moments.first { $0.id == selectedMomentID }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        ProfileFace(size: 36)
                        HStack(spacing: 3) {
                            Text("Maya ·")
                                .font(.hanken(.bold, 13.5, relativeTo: .subheadline))
                                .foregroundStyle(Aura.ink)
                            AudiencePicker(options: ["Friends"], selection: $audience)
                        }
                        Spacer()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(text: "Pick a moment")
                        MomentPicker(options: moments, selectedID: $selectedMomentID)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Caption")
                        TextField("Say something… (optional)", text: $caption, axis: .vertical)
                            .font(.hanken(.medium, 14, relativeTo: .body))
                            .lineLimit(3...6)
                            .padding(12)
                            .auraCard(radius: 14)
                    }

                    if let moment = selectedMoment {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel(text: "Preview")
                            PostCard(
                                post: PulsePostVM(
                                    id: "preview", author: PersonRef(id: "me", name: "Maya", handle: nil, hue: 214),
                                    relativeTime: "now", kind: moment.kind, body: caption.isEmpty ? nil : caption,
                                    metricLabel: moment.kind == "aura" ? "aura" : (moment.kind == "category" ? moment.title.lowercased() : nil),
                                    metricValue: (moment.kind == "aura" || moment.kind == "category") ? Int(moment.valueLine) : nil,
                                    sparkline: nil,
                                    duelMini: moment.kind == "duel" ? DuelMiniVM(challengeID: moment.challengeID ?? "", myScore: 0, opponentName: "", opponentScore: 0, gap: Int(moment.valueLine) ?? 0) : nil,
                                    trophyEmoji: moment.kind == "streak" ? "🔥" : nil,
                                    trophyName: moment.kind == "streak" ? "Streak" : nil,
                                    reactions: [:], myReactions: [], isMine: true
                                ),
                                onReact: { _ in }
                            )
                        }
                    }

                    Text("Only scores are shared — never your raw health data.")
                        .font(.hanken(.semiBold, 10.5, relativeTo: .caption2))
                        .foregroundStyle(Aura.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 4)
                }
                .padding(20)
            }
            .background(Aura.bg)
            .navigationTitle("Share a win")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Post") {
                        Task { await post() }
                    }
                    .disabled(selectedMoment == nil || isPosting)
                    .font(.hanken(.extraBold, 15, relativeTo: .body))
                }
            }
        }
    }

    private func post() async {
        guard let moment = selectedMoment else { return }
        isPosting = true
        defer { isPosting = false }
        _ = try? await store.api.createPost(
            kind: moment.kind, body: caption.isEmpty ? nil : caption, visibility: "friends",
            leagueID: nil, category: moment.category, challengeID: moment.challengeID, trophyKind: nil
        )
        await store.loadPulse(force: true)
        dismiss()
    }
}
