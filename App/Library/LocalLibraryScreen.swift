import SwiftUI
import UIKit

/// Plain grid of notebooks on this iPad. The cloud library replaces this screen later.
struct LocalLibraryScreen: View {
    var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Notebooks")
                .font(.largeTitle.bold())
            HStack(spacing: 12) {
                Button("New blank") { model.newBlank() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("new-blank")
                Button("New from PDF") { model.newFromPDF() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("new-from-pdf")
                Button("Import") { model.importFile() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("import-xopp")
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
                            Button("Share file") { model.shareStored(notebook.id) }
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
