import Foundation

/// Live duel scores by polling the active challenge — the interim realtime
/// until B6 lands a websocket channel (supabase Realtime slots in behind
/// this same protocol; DuelView never changes).
struct PollingRealtimeClient: RealtimeClient {
    let backend: SupabaseBackend
    var interval: Duration = .seconds(15)

    func duelScores() -> AsyncStream<(mine: Int, theirs: Int)> {
        let backend = self.backend
        let interval = self.interval
        return AsyncStream { continuation in
            let task = Task {
                guard let me = try? await backend.getMe() else { return }
                while !Task.isCancelled {
                    if let challenge = try? await backend.listChallenges(status: "active").first {
                        let sides = Mapping.sides(of: challenge, myID: me.id)
                        continuation.yield((mine: sides.myTotal, theirs: sides.theirTotal))
                    }
                    try? await Task.sleep(for: interval)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
