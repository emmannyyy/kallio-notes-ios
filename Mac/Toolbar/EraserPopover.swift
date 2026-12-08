import SwiftUI
import XoppCore

/// The eraser options popover: which strokes go, and whether highlighters are left alone.
struct EraserPopover: View {
    @Bindable var state: EditorState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Eraser", selection: $state.eraserMode) {
                Text("Whole stroke").tag(EraserMode.stroke)
                Text("Split stroke").tag(EraserMode.standard)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Toggle("Highlighter only", isOn: $state.eraserHighlighterOnly)
        }
        .padding(12)
        .frame(width: 220, alignment: .leading)
    }
}
