import SwiftUI
import UIKit

/// What the local library shows for sign-in. The cloud grid replaces this screen in M5c.
struct LibraryCloudChrome {
    var showSignIn: Bool
    var showSignOut: Bool
    var notice: String?
    var unavailable: String?
    var onSignIn: () -> Void
    var onSignOut: () -> Void
    var onRetry: () -> Void
}

/// Plain grid of notebooks on this iPad. The cloud library replaces this screen later.
struct LocalLibraryScreen: View {
    var model: AppModel
    var cloud: LibraryCloudChrome?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Notebooks")
                .font(.largeTitle.bold())
            HStack(spacing: 12) {
                Button("Blank notebook") { model.newBlank() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("new-blank")
                Button("Whiteboard") { model.newWhiteboard() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("new-whiteboard")
                Button("Notebook from a PDF") { model.newFromPDF() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("new-from-pdf")
            }
            HStack(spacing: 12) {
                Button("Open a PDF") { model.newFromPDF() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("open-a-pdf")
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
            if let unavailable = cloud?.unavailable {
                VStack(alignment: .leading, spacing: 8) {
                    Text(unavailable)
                    if let notice = cloud?.notice {
                        Text(notice)
                    }
                    Button("Retry") { cloud?.onRetry() }
                        .accessibilityIdentifier("access-retry")
                }
                .accessibilityIdentifier("access-unavailable")
            } else if let notice = cloud?.notice {
                Text(notice)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 16)], spacing: 16) {
                    ForEach(model.notebooks) { notebook in
                        Button {
                            model.open(notebook.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                NotebookThumb(id: notebook.id)
                                Text(notebook.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(8)
                            .background(Color(white: 0.96), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("notebook-\(notebook.id)")
                        .contextMenu {
                            Button("Share notebook") { model.shareStored(notebook.id) }
                            Button("Delete", role: .destructive) { model.deleteNotebook(notebook.id) }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(white: 0.93))
    }
}

private struct NotebookThumb: View {
    var id: String

    var body: some View {
        Group {
            if let url = LocalStore.thumbnailURL(id: id),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.white)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 160)
    }
}
