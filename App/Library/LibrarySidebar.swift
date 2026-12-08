import KallioEditor
import SwiftUI
import XoppSync

struct LibrarySidebar: View {
    static let width: CGFloat = 248
    var store: LibraryStore
    var scheme: ColorScheme
    /// True when the sidebar is a drawer over a collapsed layout: it shows the Hide sidebar toggle.
    var collapsible: Bool = false
    var onSettings: () -> Void = {}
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
                if collapsible {
                    Button(action: onClose) {
                        KallioGlyph(icon: .sidebar, size: 20)
                            .foregroundStyle(LibraryPalette.text(scheme))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hide sidebar")
                    .accessibilityIdentifier("sidebar-hide")
                }
            }
            .frame(minHeight: 44)
            .padding(.bottom, 8)
            side("Documents", section: .browse, icon: .docs)
            side("Recents", section: .recents, icon: .clock)
            side("Favourites", section: .favourites, icon: .star)
            Divider().overlay(LibraryPalette.line(scheme))
            ForEach(folderTree(store.folders), id: \.folder.id) { node in
                FolderRow(store: store, scheme: scheme, node: node, depth: 0)
            }
            Spacer(minLength: 8)
            side("Trash", section: .trash, icon: .trash)
            Divider().overlay(LibraryPalette.line(scheme))
            Button(action: onSettings) {
                HStack(spacing: 10) {
                    KallioGlyph(icon: .settings, size: 18)
                    Text("Settings")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(LibraryPalette.text(scheme))
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("open-settings")
        }
        .padding(12)
        .frame(width: Self.width, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(LibraryPalette.sidebar(scheme))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Library")
    }

    private func side(_ title: String, section: LibrarySection, icon: KallioIcon) -> some View {
        Button {
            store.openSection(section)
        } label: {
            HStack(spacing: 10) {
                KallioGlyph(icon: icon, size: 18)
                Text(title)
            }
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
                    Image(uiImage: KallioIcon.folderFilled.image(size: 18))
                        .renderingMode(.template)
                        .foregroundStyle(LibraryPalette.folder(scheme))
                        .accessibilityHidden(true)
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
