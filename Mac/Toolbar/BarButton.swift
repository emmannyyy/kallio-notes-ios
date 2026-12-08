import KallioEditor
import SwiftUI

/// The 32×32 editor bar button (UI_SPEC §5): idle is transparent, hover is `buttonHover`,
/// the active tool is an `accent` chip with an `onAccent` icon, and a disabled button's
/// icon is drawn at 35 % opacity with no hover fill.
struct BarButton<Label: View>: View {
    var active = false
    var enabled = true
    var help: String
    var action: () -> Void
    @ViewBuilder var label: () -> Label

    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            label()
                .foregroundStyle(active ? colors.onAccent : colors.ink)
                .frame(width: 32, height: 32)
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .background(RoundedRectangle(cornerRadius: 8).fill(fill))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .onHover { inside in
            // No hover chip while disabled.
            hovering = inside && enabled
        }
        .help(help)
    }

    private var colors: BarColors { BarColors(scheme) }

    private var fill: Color {
        if active { return colors.accent }
        if hovering { return colors.buttonHover }
        return .clear
    }
}

/// One row of a popover: an optional icon, a title, and a check when the row is chosen.
/// The whole row is the button, so the target is bigger than the text.
struct PopoverRow: View {
    var icon: KallioIcon? = nil
    var title: String
    var checked = false
    var action: () -> Void

    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    BarIcon(icon: icon, side: 18)
                }
                Text(title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if checked {
                    BarIcon(icon: .check, side: 14)
                }
            }
            .foregroundStyle(colors.ink)
            .padding(.horizontal, 6)
            .frame(height: 26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? colors.buttonHover : .clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var colors: BarColors { BarColors(scheme) }
}
