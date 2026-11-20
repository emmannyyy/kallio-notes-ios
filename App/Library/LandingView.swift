import SwiftUI

/// Signed-out actions. The same labels the access tests already look for.
struct LandingView: View {
    var model: AppModel
    var cloud: LibraryCloudChrome?

    var body: some View {
        HStack(spacing: 12) {
            Button("Open a file") { model.importFile() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("open-a-file")
            if cloud?.showSignIn == true {
                Button("Sign in with Google") { cloud?.onSignIn() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("sign-in-google")
            }
            if cloud?.showSignOut == true {
                Button("Sign out") { cloud?.onSignOut() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("sign-out")
            }
        }
    }
}
