import AuthenticationServices
import Foundation
import Supabase

/// Google sign-in through `ASWebAuthenticationSession`, return URL `xournal://auth-callback`, and
/// native Sign in with Apple. The SDK keeps the session in the keychain.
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

    /// `idToken` from `ASAuthorizationAppleIDCredential`; `nonce` is the raw value whose hash Apple signed.
    func signInWithApple(_ client: SupabaseClient, idToken: String, nonce: String) async throws -> Session {
        try await client.auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
        )
    }

    /// Apple sends the name only the first time, and not inside the token.
    func saveName(_ client: SupabaseClient, _ components: PersonNameComponents?) async {
        guard let components else { return }
        let name = PersonNameComponentsFormatter().string(from: components)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        _ = try? await client.auth.update(user: UserAttributes(data: ["full_name": .string(name)]))
    }

    /// Local scope only. A global sign-out would revoke this account on the web and on other devices.
    func signOut(_ client: SupabaseClient) async throws {
        try await client.auth.signOut(scope: .local)
    }

    static func isCancellation(_ error: Error) -> Bool {
        if let error = error as? ASAuthorizationError, error.code == .canceled {
            return true
        }
        if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
            return true
        }
        let ns = error as NSError
        return ns.domain == ASWebAuthenticationSessionError.errorDomain
            && ns.code == ASWebAuthenticationSessionError.Code.canceledLogin.rawValue
    }
}
