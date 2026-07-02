import Foundation
import HealthKit

/// Persists one `HKQueryAnchor` per sample type (frontend-plan §6: "persist
/// the anchor as the sync cursor"). Anchors live in UserDefaults; losing them
/// (reinstall) is safe — ingestion is idempotent, worst case a full re-sync.
struct AnchorStore: Sendable {
    private func key(_ identifier: String) -> String { "hk.anchor.\(identifier)" }

    func anchor(for identifier: String) -> HKQueryAnchor? {
        guard
            let base64 = UserDefaults.standard.string(forKey: key(identifier)),
            let data = Data(base64Encoded: base64)
        else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }

    func save(_ anchor: HKQueryAnchor, for identifier: String) {
        guard let base64 = serialize(anchor) else { return }
        UserDefaults.standard.set(base64, forKey: key(identifier))
    }

    /// Base64 form — also what gets mirrored to `PUT /sync/cursors`.
    func serialize(_ anchor: HKQueryAnchor) -> String? {
        let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true)
        return data?.base64EncodedString()
    }

    func clearAll(identifiers: [String]) {
        for identifier in identifiers {
            UserDefaults.standard.removeObject(forKey: key(identifier))
        }
    }
}
