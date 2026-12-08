# 009 — Mac Settings window (⌘,), appearance, tips

Phase 9, Lead M. Needs cards 002 and 005 merged (`EditorState`, `KallioActions.showSettings`). Independent of the
canvas input. UI_SPEC §8 "Settings": one Settings place with Pen type, Stabiliser, Appearance, Squiggle to erase, Hold
to snap shapes, tips and About; on the Mac it lives in the app menu (Kallio Notes → Settings… ⌘,). Same UserDefaults
keys as the iPad, so the behaviour matches.

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, `kallio-qa/UI_SPEC.md` and
  public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows`
  forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or
  `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone (path in the task message). Branch from `origin/master`.
- Every build, test and app run goes through the queue, in the foreground:
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>`. Add
  `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` to every `xcodebuild test`. DerivedData only
  under `/Volumes/Regular Files/Repos/kallio-qa/tmp/`. Quit the app inside the same command.
- `project.yml` + `xcodegen generate`, never the `.xcodeproj`. Don't add, change or discuss licence files or licence
  screens. No secrets. Commit only your paths (`git add <paths>`), no `git stash`. End commits with the trailer in
  the task message.
- Another implementer is changing `Mac/Canvas/` at the same time: don't touch it.

## Files
| File | What |
|---|---|
| `Mac/Settings/MacSettings.swift` | `@Observable` model over UserDefaults (tested) |
| `Mac/Settings/SettingsView.swift` | the SwiftUI form |
| `Mac/Settings/SettingsWindowController.swift` | one shared window |
| `Mac/Settings/TipsView.swift` | "Mouse, trackpad and keyboard tips" sheet content |
| `Mac/App/AppDelegate.swift` | `@objc func showSettings(_:)`; apply appearance at launch |
| `Mac/Document/EditorState.swift` | reload pen type, stabiliser and bar-hidden when settings change |
| `MacTests/MacSettingsTests.swift` | tests |

## Types and signatures
```swift
// MacSettings.swift
enum AppAppearance: String, CaseIterable, Identifiable { case system, light, dark
    var id: String { rawValue }
    var label: String { get }                    // "System", "Light", "Dark"
}
@Observable final class MacSettings {
    static let appearanceKey = "xournal-appearance"        // same keys as the iPad's AppSettings
    static let holdToSnapKey = "xournal-hold-shape"
    static let didChange = Notification.Name("KallioSettingsDidChange")
    var penType: PenType            { didSet { save() } }  // PrefKeys.penType, rawValue
    var stabilizer: StabilizerLevel { didSet { save() } }  // PrefKeys.stabilizer, rawValue
    var appearance: AppAppearance   { didSet { save(); apply() } }
    var squiggle: Bool              { didSet { save() } }  // PrefKeys.squiggle: "1"/"0", missing = true
    var holdToSnap: Bool            { didSet { save() } }  // holdToSnapKey: "1"/"0", missing = true
    var hideToolbar: Bool           { didSet { save() } }  // prefToolbarHidden: "1"/"0", missing = false
    init(defaults: UserDefaults = .standard)
    /// NSApp.appearance = nil / .aqua / .darkAqua. Safe to call when NSApp is nil (tests): does nothing.
    func apply()
    static var versionLabel: String { get }      // "0.1.0 (1)" from CFBundleShortVersionString + CFBundleVersion
}

// SettingsWindowController.swift
final class SettingsWindowController: NSWindowController {
    static let shared: SettingsWindowController
    func show()                                  // makeKeyAndOrderFront + center on first show
}
```

## Behaviour
1. **Opening.** `AppDelegate.showSettings(_:)` (`@objc`) calls `SettingsWindowController.shared.show()`. The menu
   item Kallio Notes → Settings… ⌘, already exists and targets `showSettings:`. One window for the whole app,
   titled `Settings`, 460 pt wide, height fits the content, not resizable, `isReleasedWhenClosed = false`, frame
   autosave name `KallioSettings`. Hosts `SettingsView` in an `NSHostingController`.
2. **Form** (`Form { … }.formStyle(.grouped)`), sections and labels exactly:
   - `Pen`: `Pen type` picker (`Ball pen` = `.ball`, `Fountain pen` = `.fountain`), `Stabiliser` picker
     (`Off`, `Light`, `Strong`).
   - `Appearance`: `Appearance` picker, segmented, `System`, `Light`, `Dark`.
   - `Drawing`: toggles `Squiggle to erase`, `Hold to snap shapes`, `Hide toolbar`.
   - `Tips`: a button `Mouse, trackpad and keyboard tips…` opening `TipsView` as a `.sheet`.
   - `About`: the app icon (`NSApp.applicationIconImage`, 32×32), `Kallio Notes` in headline, `Version` with
     `MacSettings.versionLabel`, and the line `Kallio Notes for Mac. The same notebooks open on the iPad and on
     xournal.studyszn.com.` in secondary text. Nothing about licences.
   No Finger draws and no Latency HUD (no touch on the Mac). No Account section yet (sign-in is a later card).
3. **TipsView** (title `Mouse, trackpad and keyboard tips`, a two-column list, `OK` button closes):
   `Two-finger scroll` → `Move around the page`; `Pinch, or ⌘ + scroll` → `Zoom`; `Space + drag` → `Pan with
   the hand`; `P, H, E, T, A, L` → `Pen, highlighter, eraser, text, shapes, laser`; `S or V` → `Select`;
   `⌘Z / ⇧⌘Z` → `Undo / Redo`; `Hold still` → `Snap the stroke to a shape`; `Scribble across ink` → `Erase`;
   `Pen tablet eraser` → `Erase while it touches`.
4. **Live changes.** Every `save()` writes UserDefaults then posts `MacSettings.didChange`. `EditorState` observes
   it (`NotificationCenter`, removed in `deinit`) and reloads `penType`, `stabilizer` and `barHidden` from
   UserDefaults without re-saving (use the existing `loading` guard). A change in Settings therefore reaches every
   open window. `EditorState` keeps writing its own changes as today.
5. **Appearance at launch.** `applicationDidFinishLaunching` calls `MacSettings().apply()` before any window shows.
   `apply()`: `.system` → `NSApp.appearance = nil`, `.light` → `NSAppearance(named: .aqua)`, `.dark` →
   `NSAppearance(named: .darkAqua)`. (Shot runs that force `-kallioAppearance` set it after this, so they still win.)
6. **Defaults** (nothing stored): pen type `.ball`, stabiliser `.light`, appearance `.system`, squiggle on, hold to
   snap on, hide toolbar off. Read with the XoppCore helpers: `storedPenType`, `storedStabilizer`.

## Tests (`MacTests/MacSettingsTests.swift`, each with `UserDefaults(suiteName: UUID().uuidString)`, removed in teardown)
- Defaults as rule 6.
- Set each property, make a new `MacSettings(defaults:)` on the same suite: values persisted; raw stored strings:
  pen type `"fountain"`, stabiliser `"strong"`, appearance `"dark"`, squiggle `"0"`, hold to snap `"0"`, hide
  toolbar `"1"`.
- An unknown stored appearance (`"purple"`) reads as `.system`.
- `didChange` is posted once per property change (use `XCTNSNotificationExpectation`).
- `EditorState(defaults: suite)` reloads `penType` after `MacSettings(defaults: suite).penType = .fountain` posts the
  notification (EditorState must read from the defaults it was given).
- `versionLabel` is not empty and contains `"("`.

## Screenshots (look at each; fix clipping)
Add `-kallioShotSettings <out.png>` to `LaunchArgs` (reuse card 005's capture code): open the Settings window,
apply `-kallioAppearance`, wait 1 s, capture the Settings window, quit. Shoot light and dark into
`/Volumes/Regular Files/Repos/kallio-qa/reports/phase9-shots/mac/009-settings-{light,dark}.png`.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS'
   -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES -default-test-execution-time-allowance 60
   -only-testing:KallioMacTests/MacSettingsTests -only-testing:KallioMacTests/EditorStateTests`
3. The two screenshots.
4. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination
   'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`

## Done means
All pass; screenshots unclipped in both themes; one PR `Mac: Settings window (card 009)`, ending with
`🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Do not touch
`Mac/Canvas/`, `Mac/Toolbar/`, `Mac/Sidebar/`, `Packages/`, `App/`, licence files.

## Amendments (card check, binding; they override anything above)
F1. **Files also changed:** `Mac/Document/EditorViewController.swift` (observe settings changes and call
    `applyBarHidden()` when `state.barHidden` changed), `Mac/Support/LaunchArgs.swift` (settings shot).
F2. **MacSettings internals** (like `EditorState`): `@ObservationIgnored private let defaults: UserDefaults`,
    `@ObservationIgnored private var loading = true` (no save, apply or notification during `init`). Each property's
    `didSet` writes ONLY its own key (as the iPad's `AppSettings` does), then posts `didChange` once. Add
    `func reload()` (sets `loading = true`, rereads all six keys, `loading = false`), called by
    `SettingsWindowController.show()` every time, so changes made from the toolbar or ⌥⌘T are not overwritten.
    Read stabiliser with `storedStabilizer(defaults.string(forKey: PrefKeys.stabilizer) ?? "")`.
F3. **apply():** `NSApp?.appearance = …` (optional chaining). `appearance`'s `didSet` calls `apply()` only when
    `defaults === UserDefaults.standard`, so tests on a suite don't change the test host's appearance.
F4. **EditorState observer:** block API `NotificationCenter.default.addObserver(forName: MacSettings.didChange,
    object: nil, queue: nil)` stored in `@ObservationIgnored private var settingsObserver: NSObjectProtocol?`,
    removed in `deinit`; reload `penType`, `stabilizer`, `barHidden` from `self.defaults` inside
    `loading = true; defer { loading = false }`.
F5. **Window:** `styleMask: [.titled, .closable]`; the `Form` gets `.formStyle(.grouped)`, `.scrollDisabled(true)`,
    `.frame(width: 460)`, `.fixedSize(horizontal: false, vertical: true)`; `hosting.sizingOptions =
    [.preferredContentSize]`. Position: `if !window.setFrameUsingName("KallioSettings") { window.center() }` then
    `window.setFrameAutosaveName("KallioSettings")`.
F6. **SwiftUI details:** `@Bindable var settings: MacSettings`. Pickers use explicit rows:
    `Text("Ball pen").tag(PenType.ball)` etc., `Text("Off").tag(StabilizerLevel.off)` etc. (these XoppCore types
    are not `CaseIterable`). App icon: `if let icon = NSApp?.applicationIconImage { Image(nsImage:
    icon).resizable().frame(width: 32, height: 32) }`. The tips `.sheet(isPresented:)` is attached to the outer
    `Form`, and `TipsView` uses a static `Grid` (not `List`), `.frame(width: 440)`, an `OK` button with
    `@Environment(\.dismiss)` and `.keyboardShortcut(.defaultAction)`.
F7. **versionLabel:** `Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ??
    "0.1.0"` and `"CFBundleVersion"` `?? "1"`, formatted `"<version> (<build>)"`. Test: equals `"0.1.0 (1)"`.
F8. **AppDelegate:** `@objc func showSettings(_ sender: Any?)`.
F9. **Settings shot:** `LaunchArgs.shotSettings: String?` from `-kallioShotSettings <out.png>`; both
    `applicationShouldOpenUntitledFile` and `application(_:openFile:)` also check `LaunchArgs.shotSettings == nil`.
    The shot: `NSApp.setActivationPolicy(.regular)`, show Settings, apply `-kallioAppearance` after `MacSettings().
    apply()`, `NSApp.activate(ignoringOtherApps: true)`, keep card 005's 25 s watchdog, capture the Settings
    window after 1 s, quit.
F10. **Tests:** count `didChange` with a block observer added AFTER `MacSettings(defaults:)` is created (removed in
    teardown) and assert exactly 1 post per property change. The EditorState reload test also checks `stabilizer`
    and `barHidden`. Save and restore `NSApp?.appearance` in `MacSettingsTests.tearDown` as a safety net.
