import SwiftUI
import XoppCore

/// The shared colour picker of the ink popovers: the XoppCore palette as a grid, a hex
/// field that accepts `#2F62E6` or `2f62e6`, and the system colour well for anything else.
struct ColorPickerView: View {
    let color: Rgba
    let onPick: (Rgba) -> Void

    @State private var hexText: String
    /// Set by a rejected entry: the border stays red until the next accepted one.
    @State private var invalid = false
    @Environment(\.colorScheme) private var scheme

    init(color: Rgba, onPick: @escaping (Rgba) -> Void) {
        self.color = color
        self.onPick = onPick
        _hexText = State(initialValue: HexColor.format(color))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(20), spacing: 6), count: 7), alignment: .leading, spacing: 6) {
                ForEach(XoppCore.paletteColors, id: \.name) { entry in
                    swatch(entry.color, name: entry.name)
                }
            }
            HStack(spacing: 8) {
                TextField("Hex", text: $hexText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12).monospaced())
                    .foregroundStyle(colors.ink)
                    .padding(.horizontal, 6)
                    .frame(width: 88, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6).fill(colors.button))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(invalid ? colors.danger : .clear, lineWidth: 1)
                    }
                    .onSubmit(commit)
                ColorPicker("Custom", selection: customColor, supportsOpacity: false)
                    .labelsHidden()
                    .help("Custom colour")
            }
        }
        .onChange(of: color) { _, newColor in
            invalid = false
            hexText = HexColor.format(newColor)
        }
    }

    private var colors: BarColors { BarColors(scheme) }

    private func swatch(_ candidate: Rgba, name: String) -> some View {
        Button {
            onPick(candidate)
        } label: {
            Circle()
                .fill(Color(rgba: candidate))
                .frame(width: 20, height: 20)
                .overlay {
                    if candidate.opaque == color.opaque {
                        Circle().strokeBorder(colors.ring, lineWidth: 2)
                    } else {
                        // Keeps the white swatch visible on the light popover.
                        Circle().strokeBorder(colors.line, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .help(name)
    }

    private var customColor: Binding<Color> {
        Binding(
            get: { Color(rgba: color) },
            set: { picked in
                // A colour AppKit cannot express in sRGB is ignored.
                guard let converted = Rgba(picked) else { return }
                onPick(converted)
            }
        )
    }

    private func commit() {
        guard let parsed = HexColor.parse(hexText) else {
            invalid = true
            hexText = HexColor.format(color)
            return
        }
        invalid = false
        hexText = HexColor.format(parsed)
        onPick(parsed)
    }
}
