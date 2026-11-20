import Foundation
import Supabase
import XoppSync

/// Reads `SupabaseHost` and `SupabaseAnonKey` from Info.plist. Nil when they are missing,
/// so a build without `Secrets.xcconfig` stays local-only and does not crash.
enum SupabaseClientProvider {
    struct Endpoint {
        let url: URL
        let anonKey: String
    }

    static func endpoint(bundle: Bundle = .main) -> Endpoint? {
        guard
            let host = plistString(bundle, "SupabaseHost"),
            let key = plistString(bundle, "SupabaseAnonKey"),
            usableSupabaseSettings(host: host, anonKey: key),
            let url = URL(string: "https://\(host)")
        else {
            return nil
        }
        return Endpoint(url: url, anonKey: key)
    }

    /// Session is stored in the keychain by the SDK. Flow is PKCE. The anon key is not logged.
    static func client(_ endpoint: Endpoint) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: endpoint.url,
            supabaseKey: endpoint.anonKey,
            options: SupabaseClientOptions(
                auth: .init(
                    redirectToURL: AuthController.callback,
                    flowType: .pkce,
                    emitLocalSessionAsInitialSession: true
                )
            )
        )
    }

    static func identity(from session: Session) -> AccessIdentity? {
        let userId = session.user.id.uuidString.lowercased()
        let email = session.user.email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if userId.isEmpty || email.isEmpty { return nil }
        return AccessIdentity(userId: userId, email: email)
    }

    private static func plistString(_ bundle: Bundle, _ key: String) -> String? {
        guard let raw = bundle.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
