import SwiftUI

/// Friend management — Friends / Requests / Find (arena-pulse-plan.md §4.8).
/// Reached from Arena's "Challenge a friend", Pulse empty, You, and
/// friend-request pushes (which open on `.requests`).
struct PeopleView: View {
    var initialSegment: PeopleSegment
    var push: (Route) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var segment: Int
    @State private var searchQuery = ""
    @State private var searchResults: [PersonRef] = []
    @State private var requestedIDs: Set<String> = []
    @State private var challengingID: String?

    init(initialSegment: PeopleSegment, push: @escaping (Route) -> Void) {
        self.initialSegment = initialSegment
        self.push = push
        _segment = State(initialValue: PeopleSegment.allCases.firstIndex(of: initialSegment) ?? 0)
    }

    var body: some View {
        AuraScreen {
            PushHeader("People", onBack: { dismiss() })

            if let people = store.people {
                SegmentedTriple(
                    options: ["Friends", "Requests", "Find"],
                    selection: $segment,
                    badges: [0, people.incomingRequests.count, 0]
                )
                .padding(.bottom, 16)

                switch segment {
                case 0: friendsSegment(people)
                case 1: requestsSegment(people)
                default: findSegment(people)
                }
            } else if store.loadFailures.contains(.people) {
                RetryCard { Task { await store.loadPeople(force: true) } }
            } else {
                Color.clear.frame(height: 200)
            }
        }
        .task { await store.loadPeople() }
    }

    // MARK: Friends

    @ViewBuilder
    private func friendsSegment(_ people: PeopleList) -> some View {
        if people.friends.isEmpty {
            EmptyState(
                headline: "No friends yet",
                subtitle: "Find people to start comparing scores and dueling.",
                ctaTitle: "Find people",
                onCTA: { segment = 2 }
            )
        } else {
            VStack(spacing: 10) {
                ForEach(people.friends) { friend in
                    HStack(spacing: 12) {
                        Orb(hue: friend.person.hue, size: Orb.Size.row, initials: String(friend.person.name.prefix(1)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(friend.person.name)
                                .font(.rounded(.heavy, 15, relativeTo: .body))
                                .foregroundStyle(Aura.ink)
                            Text(friend.subtitle)
                                .font(.rounded(.semibold, 11, relativeTo: .caption))
                                .foregroundStyle(Aura.muted)
                        }
                        Spacer()
                        if friend.isDueling {
                            Text("dueling")
                                .font(.rounded(.bold, 11, relativeTo: .caption))
                                .foregroundStyle(Aura.muted)
                        } else {
                            Button {
                                Task { await sendChallenge(to: friend.person) }
                            } label: {
                                Group {
                                    if challengingID == friend.person.id {
                                        ProgressView().tint(.white)
                                    } else {
                                        Text("Duel")
                                            .font(.rounded(.heavy, 12, relativeTo: .footnote))
                                    }
                                }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(Aura.terra))
                            }
                            .buttonStyle(.tapScale)
                            .disabled(challengingID != nil)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .auraCard(radius: Aura.Radius.row)
                }
            }
        }
    }

    // MARK: Requests

    @ViewBuilder
    private func requestsSegment(_ people: PeopleList) -> some View {
        if people.incomingRequests.isEmpty && people.outgoingRequests.isEmpty {
            Text("No requests right now.")
                .font(.rounded(.semibold, 13, relativeTo: .footnote))
                .foregroundStyle(Aura.muted)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        } else {
            if !people.incomingRequests.isEmpty {
                SectionLabel(text: "Incoming").padding(.bottom, 8)
                VStack(spacing: 10) {
                    ForEach(people.incomingRequests) { request in
                        HStack(spacing: 12) {
                            Orb(hue: request.person.hue, size: Orb.Size.row, initials: String(request.person.name.prefix(1)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(request.person.name)
                                    .font(.rounded(.heavy, 15, relativeTo: .body))
                                    .foregroundStyle(Aura.ink)
                                Text("wants to be rivals")
                                    .font(.rounded(.semibold, 11, relativeTo: .caption))
                                    .foregroundStyle(Aura.muted)
                            }
                            Spacer()
                            Button {
                                Task {
                                    try? await store.api.declineFriend(id: request.id)
                                    await store.loadPeople(force: true)
                                }
                            } label: {
                                Text("Decline")
                                    .font(.rounded(.bold, 11, relativeTo: .footnote))
                                    .foregroundStyle(Aura.muted)
                            }
                            .buttonStyle(.tapScale)
                            Button {
                                Task {
                                    try? await store.api.acceptFriend(id: request.id)
                                    await store.loadPeople(force: true)
                                }
                            } label: {
                                Text("Accept")
                                    .font(.rounded(.heavy, 12, relativeTo: .footnote))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(Aura.terra))
                            }
                            .buttonStyle(.tapScale)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .auraCard(radius: Aura.Radius.row)
                    }
                }
                .padding(.bottom, 16)
            }
            if !people.outgoingRequests.isEmpty {
                SectionLabel(text: "Outgoing").padding(.bottom, 8)
                VStack(spacing: 10) {
                    ForEach(people.outgoingRequests) { request in
                        HStack(spacing: 12) {
                            Orb(hue: request.person.hue, size: Orb.Size.row, initials: String(request.person.name.prefix(1)))
                            Text(request.person.name)
                                .font(.rounded(.heavy, 15, relativeTo: .body))
                                .foregroundStyle(Aura.ink)
                            Spacer()
                            Text("Pending")
                                .font(.rounded(.bold, 11, relativeTo: .caption))
                                .foregroundStyle(Aura.muted)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .auraCard(radius: Aura.Radius.row)
                    }
                }
            }
        }
    }

    // MARK: Find

    @ViewBuilder
    private func findSegment(_ people: PeopleList) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Aura.muted)
            TextField("Search by name or handle", text: $searchQuery)
                .font(.rounded(.medium, 15, relativeTo: .body))
                .onChange(of: searchQuery) { _, query in
                    Task {
                        searchResults = (try? await store.api.searchUsers(query)) ?? []
                    }
                }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .auraCard(radius: Aura.Radius.row)
        .padding(.bottom, 16)

        if !searchQuery.isEmpty {
            VStack(spacing: 10) {
                ForEach(searchResults) { result in
                    findRow(result)
                }
                if searchResults.isEmpty {
                    Text("No one found.")
                        .font(.rounded(.semibold, 13, relativeTo: .footnote))
                        .foregroundStyle(Aura.muted)
                        .padding(.top, 20)
                }
            }
        } else {
            if !people.suggestions.isEmpty {
                SectionLabel(text: "Suggested rivals").padding(.bottom, 8)
                VStack(spacing: 10) {
                    ForEach(people.suggestions) { rival in
                        findRow(rival.person)
                    }
                }
                .padding(.bottom, 16)
            }

            Button {
                push(.invite)
            } label: {
                HStack {
                    Text("Invite from contacts")
                        .font(.rounded(.bold, 13, relativeTo: .subheadline))
                        .foregroundStyle(Aura.ink)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Aura.muted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .auraCard(radius: Aura.Radius.row)
            }
            .buttonStyle(.tapScale)
            .padding(.bottom, 10)

            HStack {
                Text(people.inviteLink)
                    .font(.rounded(.semibold, 12, relativeTo: .footnote))
                    .foregroundStyle(Aura.muted)
                    .lineLimit(1)
                Spacer()
                Button {
                    UIPasteboard.general.string = people.inviteLink
                    Haptics.light()
                } label: {
                    Text("Copy")
                        .font(.rounded(.heavy, 12, relativeTo: .footnote))
                        .foregroundStyle(Aura.terra)
                }
                .buttonStyle(.tapScale)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .auraCard(radius: Aura.Radius.row)
        }
    }

    private func findRow(_ person: PersonRef) -> some View {
        HStack(spacing: 12) {
            Orb(hue: person.hue, size: Orb.Size.row, initials: String(person.name.prefix(1)))
            Text(person.name)
                .font(.rounded(.heavy, 15, relativeTo: .body))
                .foregroundStyle(Aura.ink)
            Spacer()
            Button {
                Task {
                    if let id = UUID(uuidString: person.id) {
                        try? await store.api.sendFriendRequest(userID: id.uuidString)
                        requestedIDs.insert(person.id)
                    } else {
                        requestedIDs.insert(person.id)
                    }
                }
            } label: {
                Text(requestedIDs.contains(person.id) ? "Requested" : "Add")
                    .font(.rounded(.heavy, 12, relativeTo: .footnote))
                    .foregroundStyle(requestedIDs.contains(person.id) ? Aura.muted : .white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(requestedIDs.contains(person.id) ? Aura.ink.opacity(0.06) : Aura.terra)
                    )
            }
            .buttonStyle(.tapScale)
            .disabled(requestedIDs.contains(person.id))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .auraCard(radius: Aura.Radius.row)
    }

    private func sendChallenge(to person: PersonRef) async {
        challengingID = person.id
        defer { challengingID = nil }
        do {
            let challengeID = try await store.api.challenge(userID: person.id)
            await store.loadPeople(force: true)
            push(.duelDetail(challengeID: challengeID))
        } catch {
            // Stay put; the button just re-enables so they can retry.
        }
    }
}
