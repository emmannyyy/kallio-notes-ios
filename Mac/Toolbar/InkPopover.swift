import SwiftUI
import XoppCore

/// The pen / highlighter options popover (UI_SPEC §5): all five preset colours, the three
/// preset sizes, the width slider with its value, the line style, and for the pen the pen type.
struct InkPopover: View {
    @Bindable var state: EditorState
    /// `.pen` or `.highlighter`: which tool's options are shown.
    let tool: EditorTool

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            colours
            sizes
            width
            styles
            if tool == .pen {
                penTypes
            }
            Divider().overlay(colors.line)
            ColorPickerView(color: state.inkColor) { state.setInkColor($0) }
        }
        .padding(12)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var colors: BarColors { BarColors(scheme) }
    private var range: WidthRange { tool == .highlighter ? highlighterWidthRange : penWidthRange }

    // MARK: Presets

    private var colours: some View {
        HStack(spacing: 10) {
            ForEach(Array(state.inkPresets.colors.enumerated()), id: \.offset) { index, color in
                Button {
                    state.setInkColor(color)
                } label: {
                    Circle()
                        .fill(Color(rgba: color))
                        .frame(width: 24, height: 24)
                        .overlay {
                            if color.opaque == state.inkColor.opaque {
                                Circle().strokeBorder(colors.ring, lineWidth: 2)
                            } else {
                                Circle().strokeBorder(colors.line, lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(colorName(color))
                .contextMenu {
                    Button("Set to current") { state.setInkPresetColor(at: index, state.inkColor) }
                }
            }
        }
    }

    private var sizes: some View {
        HStack(spacing: 10) {
            ForEach(Array(state.inkPresets.sizes.enumerated()), id: \.offset) { index, size in
                Button {
                    state.setInkWidth(size)
                } label: {
                    ZStack {
                        if abs(size - state.inkWidth) <= 0.001 {
                            Circle().fill(colors.buttonHover).frame(width: 24, height: 24)
                        }
                        Circle()
                            .fill(colors.ink)
                            .frame(width: dotDiameter(size), height: dotDiameter(size))
                    }
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(String(format: "%.2f", size))
                .contextMenu {
                    Button("Set to current") { state.setInkPresetSize(at: index, state.inkWidth) }
                }
            }
        }
    }

    /// The inline favourites and the popover use the same dot sizes.
    private func dotDiameter(_ size: Double) -> CGFloat {
        let unit = tool == .highlighter ? 0.45 : 2.2
        return min(16, 4 + unit * size)
    }

    // MARK: Width

    private var width: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Width")
                    .font(.system(size: 12))
                    .foregroundStyle(colors.ink)
                Spacer()
                Text(String(format: "%.2f", state.inkWidth))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(colors.popoverMuted)
            }
            Slider(value: widthBinding, in: range.min...range.max)
                .controlSize(.small)
        }
    }

    private var widthBinding: Binding<Double> {
        Binding(
            get: { state.inkWidth },
            set: { state.setInkWidth(quantised($0)) }
        )
    }

    /// The slider has no `step:` (macOS would draw a tick per step), so the value is snapped here.
    private func quantised(_ value: Double) -> Double {
        let stepped = (value / range.step).rounded() * range.step
        return (stepped * 100).rounded() / 100
    }

    // MARK: Styles

    /// Solid, Dashed, Dash-dot, Dotted: the order of UI_SPEC §5.4.
    private static let styleOrder: [LineStyle] = [.solid, .dash, .dashdot, .dot]

    private var styles: some View {
        Picker("Line style", selection: styleBinding) {
            ForEach(Self.styleOrder, id: \.self) { style in
                Text(style.label).tag(style)
            }
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
        .labelsHidden()
    }

    private var styleBinding: Binding<LineStyle> {
        Binding(
            get: { state.inkStyle },
            set: { state.setInkStyle($0) }
        )
    }

    private var penTypes: some View {
        Picker("Pen type", selection: $state.penType) {
            Text("Ball pen").tag(PenType.ball)
            Text("Fountain pen").tag(PenType.fountain)
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
        .labelsHidden()
    }
}
