import UIKit
import XoppCore

/// Pen type, stabiliser, finger draws, and whether a Pencil has been seen.
struct ToolState {
    var penType: PenType
    var stabilizer: StabilizerLevel
    var fingerDraws: Bool
    var penSeen: Bool
    var fingerDrawsChosen: Bool

    static func load(arguments: [String] = ProcessInfo.processInfo.arguments) -> ToolState {
        let defaults = UserDefaults.standard
        let keep = arguments.contains("-xwKeepPrefs")
        let uiTest = arguments.contains("-xwUITest")
        var penType = PenType(rawValue: defaults.string(forKey: PrefKeys.penType) ?? "") ?? .fountain
        var stabilizer = storedStabilizer(defaults.string(forKey: PrefKeys.stabilizer) ?? "")
        var finger = defaults.bool(forKey: PrefKeys.fingerDraws)
        var seen = defaults.bool(forKey: PrefKeys.penSeen)
        var chosen = defaults.bool(forKey: PrefKeys.fingerDrawsChosen)
        if !chosen {
            // A saved pen means fingers scroll. Until one has been seen, a finger can still draw,
            // unless iPadOS is set to "Only Draw with Apple Pencil".
            var pencilOnly = false
            if #available(iOS 17.5, *) {
                pencilOnly = UIPencilInteraction.prefersPencilOnlyDrawing
            }
            finger = !seen && !pencilOnly
        }
        if uiTest && !keep {
            finger = arguments.contains("-xwFingerDraws")
            seen = arguments.contains("-xwPenSeen")
            chosen = false
            stabilizer = .light
            penType = .fountain
        }
        if let value = argument("-xwPenType", arguments) {
            penType = PenType(rawValue: value) ?? penType
        }
        if let value = argument("-xwStabilizer", arguments) {
            stabilizer = storedStabilizer(value)
        }
        if arguments.contains("-xwFingerDraws") { finger = true }
        if arguments.contains("-xwPenSeen") { seen = true }
        return ToolState(
            penType: penType,
            stabilizer: stabilizer,
            fingerDraws: finger,
            penSeen: seen,
            fingerDrawsChosen: chosen
        )
    }

    func savePenType() {
        UserDefaults.standard.set(penType.rawValue, forKey: PrefKeys.penType)
    }

    func saveStabilizer() {
        UserDefaults.standard.set(stabilizer.rawValue, forKey: PrefKeys.stabilizer)
    }

    func saveFingerDraws() {
        UserDefaults.standard.set(true, forKey: PrefKeys.fingerDrawsChosen)
        UserDefaults.standard.set(fingerDraws, forKey: PrefKeys.fingerDraws)
    }

    func savePenSeen() {
        UserDefaults.standard.set(penSeen, forKey: PrefKeys.penSeen)
    }

    private static func argument(_ name: String, _ arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), arguments.index(after: index) < arguments.endIndex else { return nil }
        let value = arguments[arguments.index(after: index)]
        return value.hasPrefix("-") ? nil : value
    }
}
