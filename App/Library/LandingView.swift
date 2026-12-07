import SwiftUI

/// Signed-out actions. The same labels the access tests already look for.
struct LandingView: View {
    var model: AppModel
    var cloud: LibraryCloudChrome?

    var body: some View {
        HStack(spacing: 12) {
            Button("Open a PDF") { model.newFromPDF() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("open-a-pdf")
            if cloud?.showSignIn == true {
                SignInButtons(onGoogle: { cloud?.onSignIn() })
                    .frame(width: SignInButtons.width)
            }
            if cloud?.showSignOut == true {
                Button("Sign out") { cloud?.onSignOut() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("sign-out")
            }
        }
    }
}
