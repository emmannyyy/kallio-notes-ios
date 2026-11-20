import SwiftUI

/// Toolbar chip. Unlinked notebooks use it as the first "Save to cloud".
struct CloudStatusChip: View {
    var label: String
    var title: String
    var tappable: Bool
    var action: () -> Void

    var body: some View {
        Group {
            if tappable {
                Button(action: action) {
                    Text(label)
                }
                .buttonStyle(.bordered)
            } else {
                Text(label)
            }
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityIdentifier("cloud-status")
        .accessibilityLabel(title)
    }
}
