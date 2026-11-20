import AuthenticationServices
import Foundation
import Supabase

/// Google sign-in through `ASWebAuthenticationSession`, return URL `xournal://auth-callback`.
/// The SDK keeps the session in the keychain.
@MainActor
final class AuthController {
    nonisolated static let callback = URL(string: "xournal://auth-callback")!

    func signIn(_ client: SupabaseClient) async throws -> Session {
        try await client.auth.signInWithOAuth(
            provider: .google,
            redirectTo: Self.callback
        ) { session in
            session.prefersEphemeralWebBrowserSession = false
        }
    }

    /// Local scope only. A global sign-out would revoke this account on the web and on other devices.
    func signOut(_ client: SupabaseClient) async throws {
        try await client.auth.signOut(scope: .local)
    }

    static func isCancellation(_ error: Error) -> Bool {
        if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
            return true
        }
        let ns = error as NSError
        return ns.domain == ASWebAuthenticationSessionError.errorDomain
            && ns.code == ASWebAuthenticationSessionError.Code.canceledLogin.rawValue
    }
}
