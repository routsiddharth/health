import Foundation
import HealthKit

/// HealthKit behind the `HealthProvider` seam: phased permissions, anchored
/// queries per type, idempotent ingestion, anchors persisted locally and
/// mirrored to `/sync/cursors`. Foreground sync only for now — observer
/// queries + background delivery come with Stage 5.
actor LiveHealthProvider: HealthProvider {
    private let backend: SupabaseBackend
    private let anchors = AnchorStore()
    private let store = HKHealthStore()
    private var connectionID: UUID?

    /// Initial permission bundle (frontend-plan §6 — minimal first ask).
    /// The remaining TYPE_MAP identifiers (body, dietary, VO₂ max, distance)
    /// join in a later phase when a feature needs them.
    private static let initialQuantityTypes: [HKQuantityTypeIdentifier] = [
        .stepCount, .heartRate, .restingHeartRate, .heartRateVariabilitySDNN,
        .activeEnergyBurned, .appleExerciseTime,
    ]

    private static let connectedFlagKey = "hl.health.connected"
    private static let connectionIDKey = "hl.health.connectionID"
    private static let workoutAnchorKey = "HKWorkoutTypeIdentifier"

    init(backend: SupabaseBackend) {
        self.backend = backend
    }

    var isConnected: Bool {
        HKHealthStore.isHealthDataAvailable()
            && UserDefaults.standard.bool(forKey: Self.connectedFlagKey)
    }

    // MARK: Connect

    /// HK read authorization + registers the connection server-side
    /// (`POST /connections/apple_health`), capturing the connection id used
    /// for cursor mirroring.
    func requestInitialPermissions() async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }

        var readTypes: Set<HKObjectType> = [
            HKCategoryType(.sleepAnalysis),
            .workoutType(),
        ]
        for identifier in Self.initialQuantityTypes {
            readTypes.insert(HKQuantityType(identifier))
        }

        var shareTypes: Set<HKSampleType> = []
        #if DEBUG
        if shouldSeedSamples { shareTypes = Self.seedShareTypes }
        #endif
        try await store.requestAuthorization(toShare: shareTypes, read: readTypes)

        let connection = try await backend.connectSource("apple_health")
        connectionID = connection.id
        UserDefaults.standard.set(connection.id.uuidString, forKey: Self.connectionIDKey)
        UserDefaults.standard.set(true, forKey: Self.connectedFlagKey)

        #if DEBUG
        if shouldSeedSamples { try await writeSeedSamples() }
        #endif
        return true
    }

    // MARK: Sync

    func sync() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        var collected: [AppleHealthEventDTO] = []
        var advanced: [(identifier: String, anchor: HKQueryAnchor)] = []

        // Quantity + sleep via generic sample predicates…
        var sampleTypes: [HKSampleType] = Self.initialQuantityTypes.map { HKQuantityType($0) }
        sampleTypes.append(HKCategoryType(.sleepAnalysis))

        for sampleType in sampleTypes {
            let identifier = sampleType.identifier
            let descriptor = HKAnchoredObjectQueryDescriptor(
                predicates: [.sample(type: sampleType)],
                anchor: anchors.anchor(for: identifier)
            )
            // Denied read access surfaces as empty results, not an error —
            // that's HealthKit's privacy model, so empty is never a failure.
            let result = try await descriptor.result(for: store)
            collected += result.addedSamples.compactMap { HealthKitSampleMapper.map($0) }
            advanced.append((identifier, result.newAnchor))
        }

        // …workouts via their own typed predicate.
        let workoutDescriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.workout()],
            anchor: anchors.anchor(for: Self.workoutAnchorKey)
        )
        let workoutResult = try await workoutDescriptor.result(for: store)
        collected += workoutResult.addedSamples.compactMap { HealthKitSampleMapper.map($0) }
        advanced.append((Self.workoutAnchorKey, workoutResult.newAnchor))

        // Ingest in contract-sized batches. Anchors only advance after every
        // batch lands — a failed upload re-syncs the same samples next time
        // (safe: ingestion is idempotent on the HK sample UUID).
        for chunk in stride(from: 0, to: collected.count, by: 500) {
            let batch = Array(collected[chunk..<min(chunk + 500, collected.count)])
            _ = try await backend.ingestEvents(batch)
        }

        for (identifier, anchor) in advanced {
            anchors.save(anchor, for: identifier)
        }
        await mirrorCursors(advanced)
    }

    // MARK: Cursor mirror

    /// Best-effort copy of each anchor to `PUT /sync/cursors/{connection}/{type}`
    /// — recoverability metadata, never a sync failure.
    private func mirrorCursors(_ advanced: [(identifier: String, anchor: HKQueryAnchor)]) async {
        guard let connection = await ensureConnectionID() else { return }
        for (identifier, anchor) in advanced {
            guard let serialized = anchors.serialize(anchor) else { continue }
            _ = try? await backend.putCursor(
                connectionID: connection, dataType: identifier, cursor: serialized
            )
        }
    }

    #if DEBUG
    // MARK: Simulator seed data (`-seed-health` launch argument)

    /// The simulator's Health store is empty and can't be scripted from
    /// outside, so the DEBUG connect flow can write a plausible day of
    /// samples — proving the full HK → anchored query → /ingest pipeline.
    private var shouldSeedSamples: Bool {
        ProcessInfo.processInfo.arguments.contains("-seed-health")
    }

    private static let seedShareTypes: Set<HKSampleType> = [
        HKQuantityType(.stepCount),
        HKQuantityType(.activeEnergyBurned),
        HKCategoryType(.sleepAnalysis),
    ]

    private static let seedMetadataKey = "HLSeed"

    private func writeSeedSamples() async throws {
        // The simulator's HK store outlives app installs and dev users —
        // clear anything this app previously wrote (HK only lets an app
        // delete its own samples) or repeated runs compound into 22h days.
        // Seed-path only; real users never hit this.
        let ownSamples = HKQuery.predicateForObjects(from: HKSource.default())
        for type in Self.seedShareTypes {
            _ = try? await store.deleteObjects(of: type, predicate: ownSamples)
        }

        let calendar = Calendar.current
        let now = Date.now
        let today8am = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: now) ?? now
        let tag: [String: Any] = [Self.seedMetadataKey: true]

        var samples: [HKSample] = [
            HKQuantitySample(
                type: HKQuantityType(.stepCount),
                quantity: HKQuantity(unit: .count(), doubleValue: 8432),
                start: today8am, end: today8am.addingTimeInterval(30 * 60),
                metadata: tag
            ),
            HKQuantitySample(
                type: HKQuantityType(.activeEnergyBurned),
                quantity: HKQuantity(unit: .kilocalorie(), doubleValue: 487),
                start: today8am.addingTimeInterval(3600), end: today8am.addingTimeInterval(2 * 3600),
                metadata: tag
            ),
        ]

        // Last night, in stages: 23:15 core → 01:00 deep → 02:30 REM → 6:45 core.
        let lastNight = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        let sleepStart = calendar.date(bySettingHour: 23, minute: 15, second: 0, of: lastNight) ?? now
        let stages: [(HKCategoryValueSleepAnalysis, TimeInterval)] = [
            (.asleepCore, 105 * 60), (.asleepDeep, 90 * 60),
            (.asleepREM, 125 * 60), (.asleepCore, 130 * 60),
        ]
        var cursor = sleepStart
        for (stage, duration) in stages {
            samples.append(HKCategorySample(
                type: HKCategoryType(.sleepAnalysis),
                value: stage.rawValue,
                start: cursor, end: cursor.addingTimeInterval(duration),
                metadata: tag
            ))
            cursor = cursor.addingTimeInterval(duration)
        }

        try await store.save(samples)
    }
    #endif

    private func ensureConnectionID() async -> UUID? {
        if let connectionID { return connectionID }
        if let stored = UserDefaults.standard.string(forKey: Self.connectionIDKey),
           let uuid = UUID(uuidString: stored) {
            connectionID = uuid
            return uuid
        }
        // Reinstall path: the server still has the connection row.
        let connection = try? await backend.listConnections()
            .first { $0.source == "apple_health" && $0.status == "connected" }
        if let connection {
            connectionID = connection.id
            UserDefaults.standard.set(connection.id.uuidString, forKey: Self.connectionIDKey)
        }
        return connection?.id
    }
}
