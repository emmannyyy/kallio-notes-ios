import SwiftUI
import XoppSync

struct MoveDialog: View {
    var folders: [FolderMeta]
    var onMove: (String?) -> Void
    var onCancel: () -> Void
    @State private var destination: String?

    var body: some View {
        NavigationStack {
            List {
                Button("Documents") { destination = nil }
                    .accessibilityLabel("Documents")
                ForEach(folderTree(folders), id: \.folder.id) { node in
                    rows(node, depth: 0)
                }
            }
            .navigationTitle("Move to")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Move here") { onMove(destination) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Move to")
    }

    private func rows(_ node: FolderNode, depth: Int) -> AnyView {
        AnyView(
            VStack(alignment: .leading) {
                Button(node.folder.name) { destination = node.folder.id }
                    .padding(.leading, CGFloat(depth) * 16)
                ForEach(node.children, id: \.folder.id) { child in
                    rows(child, depth: depth + 1)
                }
            }
        )
    }
}
