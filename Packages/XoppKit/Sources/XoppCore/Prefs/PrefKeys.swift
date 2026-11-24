import Foundation

/// UserDefaults keys shared with the web app where the web already has a name.
public enum PrefKeys {
    /// Set once a Pencil has touched this device. A finger then pans unless Finger draws is on.
    public static let penSeen = "xw.penSeen"
    public static let penType = "xournal-pen-type"
    public static let stabilizer = "xournal-stabilizer"
    public static let fingerDraws = "xw.fingerDraws"
    /// The user changed Finger draws. Until then the system Pencil-only setting is the default.
    public static let fingerDrawsChosen = "xw.fingerDrawsChosen"
    /// `"standard"` splits strokes. Missing or anything else is whole-stroke, the web default.
    public static let eraserMode = "xournal-eraser-mode"
    /// `"0"` turns scribble-to-erase off. Missing means on.
    public static let squiggle = "xournal-squiggle"
    /// Last paper style and orientation chosen in the New blank notebook sheet.
    public static let blankPaperStyle = "xournal-blank-paper-style"
    public static let blankPaperOrientation = "xournal-blank-paper-orientation"
}
