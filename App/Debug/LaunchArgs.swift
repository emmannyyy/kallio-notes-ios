import Foundation

/// The app's launch arguments, as UI tests pass them (`-xwUITest`, `-xwResetLibrary`, `-xwFailSaves`, …).
///
/// #81: they are test-only. A Release build sees none, so no `-xw…` switch can change what a
/// shipping build does (and the optimizer drops the checks). A Release build for perf runs that
/// needs them is built with the extra compilation condition:
/// `xcodebuild -configuration Release SWIFT_ACTIVE_COMPILATION_CONDITIONS=XW_TEST_HOOKS …`.
enum LaunchArgs {
    #if DEBUG || XW_TEST_HOOKS
    static let current: [String] = ProcessInfo.processInfo.arguments
    #else
    static let current: [String] = []
    #endif
}
