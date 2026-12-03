import SwiftUI

/// Toolbar chip. Unlinked notebooks use it as the first "Save to cloud".
struct CloudStatusChip: View {
    var label: String
    var title: String
    var tappable: Bool
    /// #83: a narrow Library header shows the cloud icon only (the label stays for VoiceOver).
    var compact = false
    var action: () -> Void

    var body: some View {
        Group {
            if tappable {
                Button(action: action) {
                    content
                }
                .buttonStyle(.bordered)
            } else {
                content
            }
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityIdentifier("cloud-status")
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private var content: some View {
        if compact {
            KallioGlyph(icon: tappable ? .cloudUp : .cloud, size: 18)
        } else {
            Text(label).lineLimit(1).fixedSize()
        }
    }
}
