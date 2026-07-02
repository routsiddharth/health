import Foundation

/// Minimal GoTrue (`{base}/auth/v1`) client: token refresh + DEBUG dev login.
/// Kept separate from `SupabaseTransport` because GoTrue has its own error
/// shapes and must not recurse into the 401→refresh path.
struct GoTrueClient: Sendable {
    var config: APIConfig
    var urlSession: URLSession = .shared

    func refresh(refreshToken: String) async throws -> GoTrueSessionDTO {
        try await request(
            path: "token", query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
            body: ["refresh_token": refreshToken]
        )
    }

    #if DEBUG
    func passwordGrant(email: String, password: String) async throws -> GoTrueSessionDTO {
        try await request(
            path: "token", query: [URLQueryItem(name: "grant_type", value: "password")],
            body: ["email": email, "password": password]
        )
    }

    /// Email signup — local config has confirmations off, so this returns a
    /// session immediately and fires the same `handle_new_user` provisioning
    /// trigger as Apple sign-in.
    func signUp(email: String, password: String, givenName: String, familyName: String) async throws -> GoTrueSessionDTO {
        struct SignUpBody: Encodable {
            var email: String
            var password: String
            var data: [String: String]
        }
        return try await request(
            path: "signup", query: [],
            body: SignUpBody(email: email, password: password, data: [
                "given_name": givenName, "family_name": familyName,
            ])
        )
    }
    #endif

    private func request(path: String, query: [URLQueryItem], body: some Encodable) async throws -> GoTrueSessionDTO {
        var url = config.authURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw Self.decodeError(data, status: http.statusCode)
        }
        do {
            return try HLJSON.makeDecoder().decode(GoTrueSessionDTO.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    /// GoTrue error bodies vary by version/endpoint:
    /// `{error, error_description}`, `{code, msg}`, `{error_code, msg}`.
    static func decodeError(_ data: Data, status: Int) -> APIError {
        struct GoTrueError: Decodable {
            var error: String?
            var errorDescription: String?
            var errorCode: String?
            var code: JSONValue?
            var msg: String?
            var message: String?
        }
        if let parsed = try? HLJSON.makeDecoder().decode(GoTrueError.self, from: data) {
            let code = parsed.errorCode
                ?? parsed.error
                ?? parsed.code?.stringValue
                ?? "auth_error"
            let message = parsed.errorDescription ?? parsed.msg ?? parsed.message ?? "Authentication failed."
            return .server(status: status, code: code, message: message)
        }
        return .server(status: status, code: "auth_error", message: "Authentication failed (HTTP \(status)).")
    }
}
