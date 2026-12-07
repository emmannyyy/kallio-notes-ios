import SwiftUI
import XoppSync

/// Account deletion, step one: what goes, and what to do with this iPad's copies.
/// Step two is the "Delete permanently" alert.
struct AccountDeletionView: View {
    var email: String
    var onDelete: (_ removeLocal: Bool) -> Void

    @State private var removeLocal = false
    @State private var confirming = false

    var body: some View {
        Form {
            Section {
                if !email.isEmpty {
                    Text(email)
                        .font(.headline)
                }
                Text(accountDeletionWarning(removeLocal: removeLocal))
                    .accessibilityIdentifier("account-delete-warning")
                Text("Cloud notebooks that were never opened on this iPad can't be recovered.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Also remove this account's notebooks from this iPad", isOn: $removeLocal)
                    .accessibilityIdentifier("account-delete-local")
            }
            Section {
                Button("Delete account", role: .destructive) { confirming = true }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("account-delete-continue")
            }
        }
        .navigationTitle("Delete account")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Delete permanently?", isPresented: $confirming) {
            Button("Delete permanently", role: .destructive) { onDelete(removeLocal) }
                .accessibilityIdentifier("account-delete-confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removeLocal
                ? "Your StudySzn account, its cloud notebooks and this account's notebooks on this iPad will be deleted. This cannot be undone."
                : "Your StudySzn account and its cloud notebooks will be deleted. This cannot be undone.")
        }
        #if DEBUG
        // Screenshot harness: open the second step.
        .task {
            if ShotHarness.requested == .accountDeleteConfirm {
                try? await Task.sleep(nanoseconds: 700_000_000)
                confirming = true
            }
        }
        #endif
    }
}
