import Foundation
import XoppCore

/// The toggles gathered in Settings. The same UserDefaults keys the editor already reads.
struct AppSettings: Equatable {
    var penType: PenType
    var stabilizer: StabilizerLevel
    var fingerDraws: Bool
    var latencyHUD: Bool
    var hideToolbar: Bool

    /// Saved here. The File menu still toggles the live overlay; the canvas does not read this key yet.
    static let latencyKey = "xournal-latency-hud"

    static func load() -> AppSettings {
        let defaults = UserDefaults.standard
        return AppSettings(
            penType: PenType(rawValue: defaults.string(forKey: PrefKeys.penType) ?? "") ?? .fountain,
            stabilizer: storedStabilizer(defaults.string(forKey: PrefKeys.stabilizer) ?? ""),
            fingerDraws: defaults.bool(forKey: PrefKeys.fingerDraws),
            latencyHUD: defaults.string(forKey: latencyKey) == "1",
            hideToolbar: defaults.string(forKey: prefToolbarHidden) == "1"
        )
    }

    func savePenType() {
        UserDefaults.standard.set(penType.rawValue, forKey: PrefKeys.penType)
    }

    func saveStabilizer() {
        UserDefaults.standard.set(stabilizer.rawValue, forKey: PrefKeys.stabilizer)
    }

    func saveFingerDraws() {
        let defaults = UserDefaults.standard
        defaults.set(fingerDraws, forKey: PrefKeys.fingerDraws)
        defaults.set(true, forKey: PrefKeys.fingerDrawsChosen)
    }

    func saveLatency() {
        UserDefaults.standard.set(latencyHUD ? "1" : "0", forKey: Self.latencyKey)
    }

    func saveToolbar() {
        UserDefaults.standard.set(hideToolbar ? "1" : "0", forKey: prefToolbarHidden)
    }

    static var versionLabel: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }
}
