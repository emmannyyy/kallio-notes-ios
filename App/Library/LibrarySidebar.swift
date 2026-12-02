import SwiftUI
import XoppSync

struct LibrarySidebar: View {
    var store: LibraryStore
    var scheme: ColorScheme
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image("BrandMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                Text("Kallio Notes")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(LibraryPalette.text(scheme))
                Spacer(minLength: 4)
                Button("Close sidebar", action: onClose)
                    .font(.caption)
                    .accessibilityLabel("Close sidebar")
            }
            .padding(.bottom, 8)
            side("Documents", section: .browse, icon: "doc.on.doc")
            side("Recents", section: .recents, icon: "clock")
            side("Favourites", section: .favourites, icon: "star")
            Divider().overlay(LibraryPalette.line(scheme))
            ForEach(folderTree(store.folders), id: \.folder.id) { node in
                FolderRow(store: store, scheme: scheme, node: node, depth: 0)
            }
            Spacer(minLength: 8)
            side("Trash", section: .trash, icon: "trash")
        }
        .padding(12)
        .frame(width: 248, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(LibraryPalette.sidebar(scheme))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Library")
    }

    private func side(_ title: String, section: LibrarySection, icon: String) -> some View {
        Button {
            store.openSection(section)
        } label: {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(
                    store.section == section && store.folderId == nil ? LibraryPalette.pressed(scheme) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 10)
                )
        }
        .buttonStyle(.plain)
        .foregroundStyle(store.section == section && store.folderId == nil ? LibraryPalette.accent(scheme) : LibraryPalette.text(scheme))
    }

}

/// A folder and its children. A struct, because a function that returns `some View` and calls
/// itself makes Swift treat the return type as itself and refuse to compile.
private struct FolderRow: View {
    var store: LibraryStore
    var scheme: ColorScheme
    var node: FolderNode
    var depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                store.openFolder(node.folder.id)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(LibraryPalette.folder(scheme))
                    Text(node.folder.name)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.leading, CGFloat(depth) * 16 + 10)
                .frame(minHeight: 44)
                .background(store.folderId == node.folder.id ? LibraryPalette.pressed(scheme) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .foregroundStyle(LibraryPalette.text(scheme))
            .accessibilityLabel(node.folder.name)
            ForEach(node.children, id: \.folder.id) { child in
                FolderRow(store: store, scheme: scheme, node: child, depth: depth + 1)
            }
        }
    }
}
