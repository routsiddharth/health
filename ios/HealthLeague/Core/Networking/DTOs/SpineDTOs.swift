import Foundation

// MARK: - Connections

/// `source_connections` row — `GET /connections`, `POST/DELETE /connections/{source}`.
struct SourceConnectionDTO: Decodable, Sendable {
    var id: UUID
    var userId: UUID
    var source: String
    var status: String
    var connectedAt: String?
    var lastSyncedAt: String?
    var createdAt: String
    var updatedAt: String
}

// MARK: - Ingestion

/// One raw Apple Health sample for `POST /ingest/events`
/// (`_shared/adapters/appleHealth.ts` shape; `source` discriminates).
struct AppleHealthEventDTO: Encodable, Sendable {
    var source = "apple_health"
    /// HealthKit identifier — must be in the backend's TYPE_MAP or the
    /// item is rejected per-row.
    var typeIdentifier: String
    /// HK sample UUID → `source_external_id` (the idempotency key).
    var uuid: String
    var startDate: String
    var endDate: String?
    var value: Double?
    var unit: String?
    /// IANA timezone at event time — the backend buckets `local_date` from it.
    var timezone: String
    var metadata: [String: String]?
}

/// `POST /ingest/events` request body.
struct IngestRequestDTO: Encodable, Sendable {
    var events: [AppleHealthEventDTO]
}

/// `POST /ingest/events` response.
struct IngestResultDTO: Decodable, Sendable {
    var succeeded: Int
    var failed: Int
    var results: [IngestItemResultDTO]
}

struct IngestItemResultDTO: Decodable, Sendable {
    var index: Int
    var status: String
    var event: HealthEventDTO?
    var error: String?
}

// MARK: - Timeline

/// `GET /timeline` response.
struct TimelineDTO: Decodable, Sendable {
    var from: String
    var to: String
    var events: [HealthEventDTO]
}

/// Full `health_events` row. The OpenAPI schema documents a subset; the
/// handler `select('*')`s, so extra columns are optional here.
struct HealthEventDTO: Decodable, Sendable {
    var id: UUID
    var source: String
    var type: String
    var startAt: String
    var endAt: String?
    var value: Double?
    var unit: String?
    var metadata: JSONValue?
    var localDate: String
    var timezoneAtEvent: String?
    var sourceExternalId: String?
    var isManual: Bool
    var ingestedAt: String?
    var updatedAt: String?
}

// MARK: - Sync cursors

/// `GET /sync/cursors` item (includes the join used for the owner filter).
struct SyncCursorDTO: Decodable, Sendable {
    var connectionId: UUID
    var dataType: String
    var cursor: String?
    var updatedAt: String
}

/// `PUT /sync/cursors/{connection}/{type}` request body.
struct CursorPutDTO: Encodable, Sendable {
    var cursor: String?
}

// MARK: - JSONValue

/// Minimal JSON tree for `jsonb` columns (`metadata`, `settings`).
enum JSONValue: Codable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let object = try? container.decode([String: JSONValue].self) {
            self = .object(object)
        } else if let array = try? container.decode([JSONValue].self) {
            self = .array(array)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    /// Convenience string accessor: `metadata?["stage"]?.stringValue`.
    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        numberValue.map { Int($0) }
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }
}
