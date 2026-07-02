import Foundation

/// Unified error for the live data layer. Server errors carry the backend's
/// `{error: {code, message}}` envelope; GoTrue's differing shapes are
/// normalized into the same case by the transport.
enum APIError: Error, LocalizedError, Sendable {
    /// No session in the keychain (or refresh failed) — sign in again.
    case notSignedIn
    case invalidResponse
    case server(status: Int, code: String, message: String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn:
            "You're signed out. Sign in to continue."
        case .invalidResponse:
            "Unexpected response from the server."
        case .server(_, _, let message):
            message
        case .decoding(let detail):
            "Couldn't read the server response. (\(detail))"
        }
    }

    var isUnauthorized: Bool {
        if case .server(let status, _, _) = self { return status == 401 }
        if case .notSignedIn = self { return true }
        return false
    }
}

/// Shared JSON coding for the whole data layer: DTO properties are camelCase,
/// the wire is snake_case. Dates stay `String` in DTOs (Postgres emits
/// fractional-second timestamps that `JSONDecoder.dateDecodingStrategy
/// .iso8601` rejects); parsing happens in the mappers via `ISODate`.
enum HLJSON {
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }
}

/// Timestamp parsing for API strings — handles both `2026-07-02T12:17:41+00:00`
/// and Postgres's fractional `2026-07-02T12:17:41.388972+00:00`.
enum ISODate {
    private static func makeFormatter(fractional: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fractional
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return formatter
    }

    static func parse(_ string: String) -> Date? {
        makeFormatter(fractional: true).date(from: string)
            ?? makeFormatter(fractional: false).date(from: string)
    }

    static func format(_ date: Date) -> String {
        makeFormatter(fractional: false).string(from: date)
    }
}
