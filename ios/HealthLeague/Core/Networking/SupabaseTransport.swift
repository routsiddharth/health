import Foundation

/// HTTP layer for the Edge Functions API (`{base}/functions/v1/...`).
/// Injects `apikey` + `Authorization: Bearer` on every request, decodes the
/// backend's `{error:{code,message}}` envelope, and on a 401 does one
/// refresh-and-retry (refresh itself is single-flight in `SessionStore`).
actor SupabaseTransport {
    let config: APIConfig
    let sessions: SessionStore
    private let urlSession: URLSession

    init(config: APIConfig, sessions: SessionStore, urlSession: URLSession = .shared) {
        self.config = config
        self.sessions = sessions
        self.urlSession = urlSession
    }

    // MARK: Typed requests

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try await send(method: "GET", path: path, query: query)
    }

    func send<T: Decodable>(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: (some Encodable)? = Optional<Int>.none,
        authenticated: Bool = true
    ) async throws -> T {
        let bodyData = try body.map { try HLJSON.makeEncoder().encode($0) }
        let data = try await perform(
            method: method, path: path, query: query,
            bodyData: bodyData, authenticated: authenticated
        )
        do {
            return try HLJSON.makeDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding("\(path): \(error)")
        }
    }

    /// For endpoints with empty bodies (e.g. `DELETE /me` → 204).
    func sendExpectingNoContent(method: String, path: String) async throws {
        _ = try await perform(method: method, path: path, query: [], bodyData: nil, authenticated: true)
    }

    // MARK: Core

    private func perform(
        method: String,
        path: String,
        query: [URLQueryItem],
        bodyData: Data?,
        authenticated: Bool,
        isRetry: Bool = false
    ) async throws -> Data {
        var url = config.functionsURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        if authenticated {
            let token = try await sessions.validAccessToken()
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let bodyData {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = bodyData
        }

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }

        if http.statusCode == 401, authenticated, !isRetry {
            try await sessions.refresh()
            return try await perform(
                method: method, path: path, query: query,
                bodyData: bodyData, authenticated: authenticated, isRetry: true
            )
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.decodeError(data, status: http.statusCode)
        }
        return data
    }

    /// The app envelope: `{"error": {"code": ..., "message": ...}}`.
    static func decodeError(_ data: Data, status: Int) -> APIError {
        struct Envelope: Decodable {
            struct Inner: Decodable {
                var code: String
                var message: String
            }
            var error: Inner
        }
        if let parsed = try? JSONDecoder().decode(Envelope.self, from: data) {
            return .server(status: status, code: parsed.error.code, message: parsed.error.message)
        }
        return .server(status: status, code: "http_\(status)", message: "Request failed (HTTP \(status)).")
    }
}
