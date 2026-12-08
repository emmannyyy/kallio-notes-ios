import AppKit
import XoppCore
import XoppRender

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // A whiteboard is saved at its content size, which needs real text metrics.
        XoppWriter.boardTextMeasure = measureTextBox
        #if DEBUG
        LaunchArgs.runSmokeIfRequested()
        #endif
        // A shot is a check of the built app, in Debug or Release.
        LaunchArgs.runShotIfRequested()
        Bench.runIfRequested()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        // The smoke run, the shot, the benchmark and the unit tests open their own documents;
        // an untitled window at launch would only add a window to the smoke line.
        LaunchArgs.smokePath == nil
            && LaunchArgs.shotDocument == nil
            && LaunchArgs.benchPath == nil
            && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// Files on the command line are opened by AppKit as well, and a shot passes its output PNG
    /// there: opening that would raise a modal alert that blocks the run. With a shot, only
    /// `runShotIfRequested` opens anything.
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        guard LaunchArgs.shotDocument == nil else { return true }
        NSDocumentController.shared.openDocument(
            withContentsOf: URL(fileURLWithPath: filename),
            display: true
        ) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
        return true
    }

    @objc func newWhiteboard(_ sender: Any?) {
        let document = NotebookDocument(whiteboard: ())
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
    }
}
