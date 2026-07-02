import Foundation

/// Where the backend lives. Resolved once at launch by `AppEnvironment`;
/// `nil` means "no backend configured" and the app runs on mocks.
struct APIConfig: Sendable {
    /// Supabase project root, e.g. `http://127.0.0.1:54321`.
    var baseURL: URL
    /// Supabase anon key — sent as the `apikey` header on every request
    /// (the edge gateway rejects requests without it, bearer or not).
    var anonKey: String

    /// Edge Functions base: `{base}/functions/v1`. Function paths append
    /// directly (`me`, `auth/apple`, `ingest/events`, …).
    var functionsURL: URL { baseURL.appending(path: "functions/v1") }
    /// GoTrue base: `{base}/auth/v1`. Used for refresh + DEBUG dev login.
    var authURL: URL { baseURL.appending(path: "auth/v1") }

    /// Values injected from Config/*.xcconfig via Info.plist. Empty ⇒ nil.
    static func fromInfoPlist() -> APIConfig? {
        guard
            let urlString = Bundle.main.object(forInfoDictionaryKey: "HLSupabaseURL") as? String,
            let key = Bundle.main.object(forInfoDictionaryKey: "HLSupabaseAnonKey") as? String,
            !urlString.isEmpty, !key.isEmpty,
            let url = URL(string: urlString)
        else { return nil }
        return APIConfig(baseURL: url, anonKey: key)
    }

    #if DEBUG
    /// Local Supabase stack (`cd backend && npx supabase start`) with the
    /// CLI's standard demo anon key. Real key: `npx supabase status`.
    static let localFallback = APIConfig(
        baseURL: URL(string: "http://127.0.0.1:54321")!,
        anonKey: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
    )
    #endif

    /// Info.plist config, else the DEBUG localhost fallback, else nil (mocks).
    static func resolve() -> APIConfig? {
        if let config = fromInfoPlist() { return config }
        #if DEBUG
        return .localFallback
        #else
        return nil
        #endif
    }
}
