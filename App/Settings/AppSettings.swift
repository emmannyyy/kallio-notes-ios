import Foundation
import UIKit
import XoppCore

/// The toggles gathered in Settings. The same UserDefaults keys the editor already reads.
struct AppSettings: Equatable {
    var penType: PenType
    var stabilizer: StabilizerLevel
    var fingerDraws: Bool
    var latencyHUD: Bool
    var hideToolbar: Bool
    var squiggle: Bool = true
    var holdToSnap: Bool = true
    var appearance: AppAppearance = .system

    /// Saved here and observed by open canvases in DEBUG builds.
    static let latencyKey = "xournal-latency-hud"
    static let didChangeNotification = Notification.Name("xournal-settings-changed")
    static let holdToSnapKey = "xournal-hold-shape"
    static let appearanceKey = "xournal-appearance"
    /// Posted by the editor's File menu to open the Settings sheet.
    static let openNotification = Notification.Name("xournal-open-settings")

    static func load() -> AppSettings {
        let defaults = UserDefaults.standard
        return AppSettings(
            penType: PenType(rawValue: defaults.string(forKey: PrefKeys.penType) ?? "") ?? .fountain,
            stabilizer: storedStabilizer(defaults.string(forKey: PrefKeys.stabilizer) ?? ""),
            fingerDraws: defaults.bool(forKey: PrefKeys.fingerDraws),
            latencyHUD: defaults.string(forKey: latencyKey) == "1",
            hideToolbar: defaults.string(forKey: prefToolbarHidden) == "1",
            squiggle: defaults.string(forKey: PrefKeys.squiggle) != "0",
            holdToSnap: defaults.string(forKey: holdToSnapKey) != "0",
            appearance: AppAppearance(rawValue: defaults.string(forKey: appearanceKey) ?? "") ?? .system
        )
    }

    func savePenType() {
        UserDefaults.standard.set(penType.rawValue, forKey: PrefKeys.penType)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func saveStabilizer() {
        UserDefaults.standard.set(stabilizer.rawValue, forKey: PrefKeys.stabilizer)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func saveFingerDraws() {
        let defaults = UserDefaults.standard
        defaults.set(fingerDraws, forKey: PrefKeys.fingerDraws)
        defaults.set(true, forKey: PrefKeys.fingerDrawsChosen)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func saveLatency() {
        UserDefaults.standard.set(latencyHUD ? "1" : "0", forKey: Self.latencyKey)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func saveSquiggle() {
        UserDefaults.standard.set(squiggle ? "1" : "0", forKey: PrefKeys.squiggle)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func saveHoldToSnap() {
        UserDefaults.standard.set(holdToSnap ? "1" : "0", forKey: Self.holdToSnapKey)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func saveAppearance() {
        UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func saveToolbar() {
        UserDefaults.standard.set(hideToolbar ? "1" : "0", forKey: prefToolbarHidden)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    static var versionLabel: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// In-app Appearance choice (UI_SPEC §8, DRK-02). `-xwDark` still forces dark for UI tests.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// The saved choice, or dark when a UI test forces it.
    static var current: AppAppearance {
        if ProcessInfo.processInfo.arguments.contains("-xwDark") { return .dark }
        return AppSettings.load().appearance
    }

    /// Applies the choice to every window, so UIKit chrome, menus and sheets follow it at once.
    @MainActor
    static func applyToWindows() {
        let style = current.style
        for scene in UIApplication.shared.connectedScenes {
            guard let windows = (scene as? UIWindowScene)?.windows else { continue }
            for window in windows { window.overrideUserInterfaceStyle = style }
        }
    }
}
