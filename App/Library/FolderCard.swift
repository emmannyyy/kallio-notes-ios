import KallioEditor
import SwiftUI
import XoppSync

struct FolderCard: View {
    var folder: FolderMeta
    var count: Int
    var scheme: ColorScheme
    var onOpen: () -> Void
    var onRename: () -> Void = {}
    var onDelete: () -> Void = {}
    var onRecolor: (String) -> Void = { _ in }
    var onDropNotebooks: ([String]) -> Void = { _ in }

    /// Same shape as a notebook card (#70): the `…` menu sits inside the card, bottom-right.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(uiImage: KallioIcon.folderFilled.image(size: 40))
                        .renderingMode(.template)
                        .foregroundStyle(color)
                        .accessibilityHidden(true)
                    Text(folder.name)
                        .font(.headline)
                        .foregroundStyle(LibraryPalette.text(scheme))
                        .lineLimit(2)
                    Text(count == 1 ? "1 item" : "\(count) items")
                        .font(.caption)
                        .foregroundStyle(LibraryPalette.muted(scheme))
                }
                .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(folder.name)")
            Menu {
                Button("Rename", action: onRename)
                Button("Blue") { onRecolor("#4c8dff") }
                Button("Green") { onRecolor("#34c759") }
                Button("Orange") { onRecolor("#ff9f0a") }
                Button("Delete folder", role: .destructive, action: onDelete)
            } label: {
                KallioGlyph(icon: .more, size: 20)
                    .foregroundStyle(LibraryPalette.muted(scheme))
                    .frame(width: 44, height: 28)
                    // Drawn 28 pt tall, tappable at 44.
                    .contentShape(Rectangle().inset(by: -8))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("Folder actions for \(folder.name)")
            .accessibilityIdentifier("folder-actions-\(folder.name)")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LibraryPalette.card(scheme), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(LibraryPalette.line(scheme), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("folder-card-\(folder.name)")
        .dropDestination(for: String.self) { items, _ in
            guard !items.isEmpty else { return false }
            onDropNotebooks(items)
            return true
        }
    }

    private var color: Color {
        guard let hex = folder.color, hex.count == 7, hex.hasPrefix("#"),
              let value = Int(hex.dropFirst(), radix: 16) else {
            return LibraryPalette.folder(scheme)
        }
        return Color(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}
