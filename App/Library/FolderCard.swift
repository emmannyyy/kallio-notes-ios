import SwiftUI
import XoppSync

struct FolderCard: View {
    var folder: FolderMeta
    var count: Int
    var scheme: ColorScheme
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "folder.fill")
                    .font(.largeTitle)
                    .foregroundStyle(color)
                Text(folder.name)
                    .font(.headline)
                    .foregroundStyle(LibraryPalette.text(scheme))
                    .lineLimit(2)
                Text(count == 1 ? "1 item" : "\(count) items")
                    .font(.caption)
                    .foregroundStyle(LibraryPalette.muted(scheme))
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .padding(12)
            .background(LibraryPalette.card(scheme), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(LibraryPalette.line(scheme), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(folder.name)")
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
