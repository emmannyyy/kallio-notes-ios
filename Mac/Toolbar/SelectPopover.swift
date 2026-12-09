import SwiftUI
import XoppCore

/// The select options popover: free-form lasso or a rectangle marquee, whether a resize keeps
/// each stroke's width, quick stroke widths, and the colour the selection takes on pick.
struct SelectPopover: View {
    @Bindable var state: EditorState
    /// The colour shown in the picker: seeded from the pen, but a pick restyles the selection
    /// without changing the pen the user will draw with next.
    @State private var restyleColor: Rgba

    @Environment(\.colorScheme) private var scheme

    init(state: EditorState) {
        self.state = state
        _restyleColor = State(initialValue: state.penColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Select", selection: $state.selectLasso) {
                Text("Lasso").tag(true)
                Text("Rectangle").tag(false)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Toggle("Keep width", isOn: $state.selectKeepWidth)
            sizes
            Divider().overlay(colors.line)
            ColorPickerView(color: restyleColor) { picked in
                restyleColor = picked
                state.onRestyleSelectionColor?(picked)
            }
        }
        .padding(12)
        .frame(width: 240, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var colors: BarColors { BarColors(scheme) }

    private var sizes: some View {
        HStack(spacing: 10) {
            ForEach(Array(defaultPenPresets.sizes.enumerated()), id: \.offset) { _, size in
                Button {
                    state.onRestyleSelectionWidth?(size)
                } label: {
                    Circle()
                        .fill(Color(rgba: restyleColor))
                        .frame(width: dotDiameter(size), height: dotDiameter(size))
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(String(format: "%.2f pt", size))
            }
        }
    }

    /// The same dot formula as the pen popover, so a width looks the same in both.
    private func dotDiameter(_ size: Double) -> CGFloat {
        min(16, 4 + 2.2 * size)
    }
}
