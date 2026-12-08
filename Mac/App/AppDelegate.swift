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
        Bench.runIfRequested()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        // The smoke run, the benchmark and the unit tests open their own documents; an
        // untitled window at launch would only add a window to the smoke line.
        LaunchArgs.smokePath == nil
            && LaunchArgs.benchPath == nil
            && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    @objc func newWhiteboard(_ sender: Any?) {
        let document = NotebookDocument(whiteboard: ())
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
    }
}
