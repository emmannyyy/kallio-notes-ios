import SwiftUI
import XoppSync

struct NotebookCard: View {
    var notebook: NotebookMeta
    var layout: LibraryViewMode
    var scheme: ColorScheme
    var refresh: Int
    var selected: Bool
    var onOpen: () -> Void
    var onStar: () -> Void
    var onMove: () -> Void
    var onTrash: () -> Void
    var onRestore: () -> Void
    var onRename: () -> Void
    var onDuplicate: () -> Void
    var onSaveCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 8) {
                        if layout == .grid {
                            CoverLoader(id: notebook.id, title: notebook.title, refresh: refresh, updatedAt: notebook.updatedAt)
                                .frame(maxWidth: .infinity)
                                .frame(height: 168)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        Text(notebook.title)
                            .font(.headline)
                            .foregroundStyle(LibraryPalette.text(scheme))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if notebook.version < 1 {
                            Text("not in cloud")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(LibraryPalette.pressed(scheme), in: Capsule())
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("notebook-\(notebook.id)")
                .accessibilityLabel("Open \(notebook.title)")
                Button(action: onStar) {
                    KallioGlyph(icon: notebook.starred ? .starFilled : .star, size: 20)
                        .foregroundStyle(notebook.starred ? Color.orange : LibraryPalette.muted(scheme))
                }
                .buttonStyle(.plain)
                .frame(width: 44, height: 44)
                .accessibilityLabel(notebook.starred ? "Remove \(notebook.title) from Favourites" : "Add \(notebook.title) to Favourites")
            }
            Menu {
                if notebook.trashedAt == nil {
                    Button("Rename", action: onRename)
                    Button("Duplicate", action: onDuplicate)
                    Button("Save a copy", action: onSaveCopy)
                    Button("Move to…", action: onMove)
                    Button(notebook.starred ? "Remove from Favourites" : "Add to Favourites", action: onStar)
                    Button("Move to Trash", role: .destructive, action: onTrash)
                } else {
                    Button("Restore", action: onRestore)
                    Button("Delete forever", role: .destructive, action: onTrash)
                }
            } label: {
                KallioGlyph(icon: .more, size: 20)
                    .foregroundStyle(LibraryPalette.muted(scheme))
                    .frame(width: 44, height: 28)
                    // Drawn 28 pt tall, tappable at 44.
                    .contentShape(Rectangle().inset(by: -8))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("Actions for \(notebook.title)")
        }
        .draggable(notebook.id)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LibraryPalette.card(scheme), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(selected ? LibraryPalette.accent(scheme) : LibraryPalette.line(scheme), lineWidth: selected ? 2 : 1)
        )
    }
}
