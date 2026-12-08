import SwiftUI

/// "Mouse, trackpad and keyboard tips" (UI_SPEC §8): the gestures the Mac app has, and no
/// keyboard-only feature the canvas does not have.
struct TipsView: View {
    @Environment(\.dismiss) private var dismiss

    /// Gesture on the left, what it does on the right.
    private static let tips: [(gesture: String, action: String)] = [
        ("Two-finger scroll", "Move around the page"),
        ("Pinch, or ⌘ + scroll", "Zoom"),
        ("Space + drag", "Pan with the hand"),
        ("P, H, E, T, A, L", "Pen, highlighter, eraser, text, shapes, laser"),
        ("S or V", "Select"),
        ("⌘Z / ⇧⌘Z", "Undo / Redo"),
        ("Hold still", "Snap the stroke to a shape"),
        ("Scribble across ink", "Erase"),
        ("Pen tablet eraser", "Erase while it touches"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Mouse, trackpad and keyboard tips")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                ForEach(Array(Self.tips.enumerated()), id: \.offset) { _, tip in
                    GridRow {
                        Text(tip.gesture)
                            .fontWeight(.medium)
                        Text(tip.action)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                Spacer()
                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
