import AppKit
import Observation
import XoppCore

/// The whole app's Settings choice (UI_SPEC §8). One model over the same UserDefaults keys as the
/// iPad's `AppSettings`, so a notebook behaves the same on both and on the web.
@Observable
final class MacSettings {
    static let appearanceKey = "xournal-appearance"
    static let holdToSnapKey = "xournal-hold-shape"
    /// Posted once after every saved change, so open editors pick it up.
    static let didChange = Notification.Name("KallioSettingsDidChange")

    var penType: PenType = defaultPenType {
        didSet { save(PrefKeys.penType, penType.rawValue) }
    }

    var stabilizer: StabilizerLevel = .light {
        didSet { save(PrefKeys.stabilizer, stabilizer.rawValue) }
    }

    var appearance: AppAppearance = .system {
        didSet {
            save(Self.appearanceKey, appearance.rawValue)
            // Only the app's own defaults own the app's appearance: a test suite must not
            // repaint the test host.
            if defaults === UserDefaults.standard { apply() }
        }
    }

    var squiggle: Bool = true {
        didSet { save(PrefKeys.squiggle, squiggle ? "1" : "0") }
    }

    var holdToSnap: Bool = true {
        didSet { save(Self.holdToSnapKey, holdToSnap ? "1" : "0") }
    }

    var hideToolbar: Bool = false {
        didSet { save(prefToolbarHidden, hideToolbar ? "1" : "0") }
    }

    @ObservationIgnored private let defaults: UserDefaults
    /// Set while reading, so a read never writes back or posts a change.
    @ObservationIgnored private var loading = true

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reload()
    }

    /// Rereads every key. Called when the Settings window opens, so a change made from the
    /// toolbar (Hide Toolbar, ⌥⌘T) is not shown, and then written back, as the old value.
    func reload() {
        loading = true
        defer { loading = false }
        penType = storedPenType(defaults.string(forKey: PrefKeys.penType))
        stabilizer = storedStabilizer(defaults.string(forKey: PrefKeys.stabilizer) ?? "")
        appearance = AppAppearance(rawValue: defaults.string(forKey: Self.appearanceKey) ?? "") ?? .system
        squiggle = defaults.string(forKey: PrefKeys.squiggle) != "0"
        holdToSnap = defaults.string(forKey: Self.holdToSnapKey) != "0"
        hideToolbar = defaults.string(forKey: prefToolbarHidden) == "1"
    }

    /// Puts `appearance` on the whole app. `.system` follows the Mac's own setting.
    /// Does nothing when there is no application yet (unit tests without a host).
    func apply() {
        let style: NSAppearance?
        switch appearance {
        case .system: style = nil
        case .light: style = NSAppearance(named: .aqua)
        case .dark: style = NSAppearance(named: .darkAqua)
        }
        NSApp?.appearance = style
    }

    /// "0.1.0 (1)" from the bundle, the same label the iPad shows.
    static var versionLabel: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    /// Writes one key and tells every open editor. A read (`reload`) writes nothing.
    private func save(_ key: String, _ value: String) {
        guard !loading else { return }
        defaults.set(value, forKey: key)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}

/// Appearance choice (UI_SPEC §8, DRK-02): the same three values the iPad stores.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}
