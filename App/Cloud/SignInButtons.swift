import AuthenticationServices
import SwiftUI

/// The system Sign in with Apple button: black on light, white on dark.
struct AppleSignInButton: View {
    /// Runs after a completed or failed attempt, not after a cancelled one.
    var onFinished: () -> Void = {}
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SignInWithAppleButton(.signIn) { request in
            AccessStore.shared.prepareAppleRequest(request)
        } onCompletion: { result in
            if case .failure(let error) = result, AuthController.isCancellation(error) { return }
            Task { await AccessStore.shared.completeAppleSignIn(result) }
            onFinished()
        }
        .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
        // The system button keeps the style it was made with.
        .id(scheme)
        .frame(maxWidth: SignInButtons.width)
        .frame(height: SignInButtons.height)
        .accessibilityIdentifier("sign-in-apple")
    }
}

/// Apple and Google together, the same size (App Store Guideline 4.8).
struct SignInButtons: View {
    static let width: CGFloat = 260
    static let height: CGFloat = 44

    var googleIdentifier = "sign-in-google"
    var onGoogle: () -> Void
    var onAppleFinished: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            AppleSignInButton(onFinished: onAppleFinished)
            Button(action: onGoogle) {
                Text("Sign in with Google")
                    .font(.system(size: 19, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(Color.primary)
                    .frame(maxWidth: Self.width)
                    .frame(height: Self.height)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.6), lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(googleIdentifier)
        }
        .frame(maxWidth: .infinity)
    }
}
