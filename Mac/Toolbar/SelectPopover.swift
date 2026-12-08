import SwiftUI

/// The selection options popover: free-form lasso or a rectangle marquee.
struct SelectPopover: View {
    @Bindable var state: EditorState

    var body: some View {
        Picker("Select", selection: $state.selectLasso) {
            Text("Lasso").tag(true)
            Text("Rectangle").tag(false)
        }
        .pickerStyle(.radioGroup)
        .labelsHidden()
        .padding(12)
        .frame(width: 220, alignment: .leading)
    }
}
