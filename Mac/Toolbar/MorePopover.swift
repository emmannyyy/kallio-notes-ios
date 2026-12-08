import SwiftUI

/// The More tools popover (UI_SPEC §5): the tools that do not get a top-level button.
/// Picking one of the two tools closes the popover; the ruler stays open as a toggle.
struct MorePopover: View {
    @Bindable var state: EditorState
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PopoverRow(icon: .latex, title: "LaTeX formula", checked: state.tool == .latex) {
                state.tool = .latex
                close()
            }
            PopoverRow(icon: .laser, title: "Laser pointer", checked: state.tool == .laser) {
                state.tool = .laser
                close()
            }
            PopoverRow(icon: .ruler, title: "Ruler", checked: state.rulerOn) {
                state.rulerOn.toggle()
            }
        }
        .padding(8)
        .frame(width: 220)
    }
}
