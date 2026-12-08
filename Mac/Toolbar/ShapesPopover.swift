import SwiftUI
import XoppCore

/// The shapes popover: one row per `ShapeOption` in XoppCore's canonical order, with a
/// checkmark on the chosen shape.
struct ShapesPopover: View {
    @Bindable var state: EditorState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(XoppCore.shapes, id: \.id) { option in
                PopoverRow(title: option.label, checked: state.shapeKind == option.id) {
                    state.shapeKind = option.id
                }
            }
        }
        .padding(8)
        .frame(width: 230)
    }
}
