import Foundation

/// Live duel score updates. Live impl wraps the Supabase Realtime client;
/// V1 mock emits scripted momentum changes.
protocol RealtimeClient: Sendable {
    /// Stream of (myScore, opponentScore) updates for the active duel.
    func duelScores() -> AsyncStream<(mine: Int, theirs: Int)>
}

struct MockRealtimeClient: RealtimeClient {
    func duelScores() -> AsyncStream<(mine: Int, theirs: Int)> {
        AsyncStream { continuation in
            let script: [(Int, Int, Duration)] = [
                (847, 812, .seconds(6)),
                (849, 815, .seconds(7)),
                (852, 815, .seconds(8)),
            ]
            let task = Task {
                for (mine, theirs, delay) in script {
                    try await Task.sleep(for: delay)
                    continuation.yield((mine, theirs))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
