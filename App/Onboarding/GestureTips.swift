import SwiftUI

/// Shown once, and again from Settings. The gestures are the web's two- and three-finger taps
/// plus pinch, swipe, hold-to-snap, scribble-to-erase, and the Pencil double-tap.
enum GestureTips {
    static let seenKey = "xournal-gesture-tips-seen"

    static let rows: [(gesture: String, effect: String)] = [
        ("Two-finger tap", "Undo"),
        ("Three-finger tap", "Redo"),
        ("Three-finger pinch out", "Paste"),
        ("Three-finger pinch in", "Copy"),
        ("Three-finger swipe left", "Undo"),
        ("Three-finger swipe right", "Redo"),
        ("Hold still", "Snap the stroke to a shape"),
        ("Scribble across ink", "Erase"),
        ("Hold on PDF text (Select tool)", "Select it to copy"),
        ("Double-tap Apple Pencil", "Switch tool"),
    ]

    /// UI-test launches stay quiet unless `-xwShowTips`. `-xwResetTips` clears the seen flag first.
    static func shouldAutoPresent(
        arguments: [String] = LaunchArgs.current,
        defaults: UserDefaults = .standard
    ) -> Bool {
        if arguments.contains("-xwResetTips") {
            defaults.removeObject(forKey: seenKey)
        }
        if arguments.contains("-xwUITest"), !arguments.contains("-xwShowTips") {
            return false
        }
        return defaults.string(forKey: seenKey) != "1"
    }

    static func markSeen(defaults: UserDefaults = .standard) {
        defaults.set("1", forKey: seenKey)
    }
}

struct GestureTipsSheet: View {
    var onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            List(GestureTips.rows, id: \.gesture) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.gesture).font(.headline)
                    Text(row.effect).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .navigationTitle("Gesture tips")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK", action: onDismiss)
                        .accessibilityIdentifier("gesture-tips-dismiss")
                }
            }
        }
        .accessibilityIdentifier("gesture-tips-sheet")
    }
}
