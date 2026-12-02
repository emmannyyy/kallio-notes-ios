import SwiftUI

/// Signed-in but not allowed, or the short online check. Offline uses the local library instead.
struct AccessGateView: View {
    var checking: Bool
    var email: String
    var onSignOut: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image("BrandMark")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            Text("Kallio Notes")
                .font(.largeTitle.bold())
            if checking {
                Text("Checking access…")
                    .accessibilityIdentifier("access-checking")
            } else {
                Text("\(email) doesn't have Kallio Notes access yet.")
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("access-denied")
                Text("Approved StudySzn students and teachers can sign in. If your StudySzn account is still waiting for approval, ask your teacher. You can also sign out and work on notebooks on this device only.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Sign out", action: onSignOut)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("sign-out")
            }
        }
        .padding(32)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.93))
    }
}
