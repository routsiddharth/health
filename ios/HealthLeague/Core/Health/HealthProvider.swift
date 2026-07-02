import Foundation

/// Passive health-data boundary (HealthKit behind it in Live).
/// Phased permissions per frontend-plan §6 — request the minimal bundle
/// first, expand when a feature needs more.
protocol HealthProvider: Sendable {
    var isConnected: Bool { get async }
    /// Request the initial read bundle (sleep, steps, heart).
    func requestInitialPermissions() async throws -> Bool
    /// Kick a foreground sync; Live impl runs anchored queries and
    /// advances the persisted anchor cursor.
    func sync() async throws
}

/// V1 mock — pretends permissions succeed and sync completes instantly.
struct MockHealthProvider: HealthProvider {
    var isConnected: Bool { true }

    func requestInitialPermissions() async throws -> Bool {
        try await Task.sleep(for: .milliseconds(350))
        return true
    }

    func sync() async throws {
        try await Task.sleep(for: .milliseconds(200))
    }
}
