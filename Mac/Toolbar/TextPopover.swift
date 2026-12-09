import SwiftUI
import XoppCore

/// The text options popover (card 013): the face, the size presets and slider, and the shared
/// colour picker. Everything writes straight into `EditorState`; an open box restyles in place.
struct TextPopover: View {
    @Bindable var state: EditorState

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            face
            sizes
            sizeSlider
            Divider().overlay(colors.line)
            ColorPickerView(color: state.textColor) { state.setTextColor($0) }
        }
        .padding(12)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var colors: BarColors { BarColors(scheme) }

    // MARK: Face

    /// A face reopened from an external file may not be one of ours: it is still a valid tag.
    private var families: [String] {
        TextFonts.families.contains(state.textFont)
            ? TextFonts.families
            : TextFonts.families + [state.textFont]
    }

    private var face: some View {
        Picker("Font", selection: $state.textFont) {
            ForEach(families, id: \.self) { family in
                Text(TextFonts.label(family)).tag(family)
            }
        }
        .pickerStyle(.menu)
        .controlSize(.small)
    }

    // MARK: Size

    private var sizes: some View {
        HStack(spacing: 6) {
            ForEach(TextFonts.sizes, id: \.self) { size in
                let selected = abs(size - state.textSize) <= 0.001
                Button {
                    state.setTextSize(size)
                } label: {
                    Text("\(Int(size))")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(selected ? colors.onAccent : colors.ink)
                        .frame(width: 34, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(selected ? colors.accent : colors.button)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("\(Int(size)) pt")
            }
        }
    }

    private var sizeSlider: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Size")
                    .font(.system(size: 12))
                    .foregroundStyle(colors.ink)
                Spacer()
                Text("\(Int(state.textSize.rounded())) pt")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(colors.popoverMuted)
            }
            Slider(value: sizeBinding, in: 8...72)
                .controlSize(.small)
        }
    }

    private var sizeBinding: Binding<Double> {
        Binding(
            get: { state.textSize },
            // No `step:`: macOS would draw a tick per point. Snap here instead.
            set: { state.setTextSize($0.rounded()) }
        )
    }
}
