import AppKit
import UniformTypeIdentifiers
import XoppCore
import XoppRender

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // The saved Appearance goes on the app before any window shows.
        MacSettings().apply()
        // A whiteboard is saved at its content size, which needs real text metrics.
        XoppWriter.boardTextMeasure = measureTextBox
        #if DEBUG
        LaunchArgs.runSmokeIfRequested()
        InkDemo.runIfRequested()
        #endif
        // A shot is a check of the built app, in Debug or Release.
        LaunchArgs.runShotIfRequested()
        LaunchArgs.runSettingsShotIfRequested()
        Bench.runIfRequested()
        BenchCorpus.runIfRequested()
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        // The smoke run, the shots, the benchmarks and the unit tests open their own windows;
        // an untitled window at launch would only add a window to the smoke line.
        LaunchArgs.smokePath == nil
            && LaunchArgs.shotDocument == nil
            && LaunchArgs.shotSettings == nil
            && LaunchArgs.benchPath == nil
            && LaunchArgs.benchCorpus == nil
            && LaunchArgs.inkDemoPath == nil
            && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    func applicationWillTerminate(_ notification: Notification) {
        // A compaction started when a window closed finishes before the process goes.
        _ = KallioSaver.compactions.wait(timeout: .now() + 3)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// Files on the command line are opened by AppKit as well, and a shot passes its output PNG
    /// there: opening that would raise a modal alert that blocks the run. With a shot, only
    /// `runShotIfRequested` opens anything.
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        guard LaunchArgs.shotDocument == nil,
              LaunchArgs.shotSettings == nil,
              LaunchArgs.benchPath == nil,
              LaunchArgs.benchCorpus == nil,
              LaunchArgs.inkDemoPath == nil else { return true }
        NSDocumentController.shared.openDocument(
            withContentsOf: URL(fileURLWithPath: filename),
            display: true
        ) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
        return true
    }

    /// Kallio Notes → Settings… (⌘,). One window for the whole app.
    @objc func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.show()
    }

    @objc func newWhiteboard(_ sender: Any?) {
        let document = NotebookDocument(whiteboard: ())
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        document.showWindows()
    }

    /// File → Import PDF…: each PDF opens as its own notebook with one page per PDF page.
    @objc func importPDF(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK else { return }
            Self.openDocuments(at: panel.urls)
        }
    }

    /// File → Import from Xournal++…: a `.xopp` or `.xoj` opens straight in the editor.
    @objc func importXournal(_ sender: Any?) {
        let panel = NSOpenPanel()
        let exported = UTType.types(tag: "xopp", tagClass: .filenameExtension, conformingTo: nil)
            + UTType.types(tag: "xoj", tagClass: .filenameExtension, conformingTo: nil)
        panel.allowedContentTypes = exported.isEmpty
            ? [UTType(filenameExtension: "xopp"), UTType(filenameExtension: "xoj")].compactMap { $0 }
            : exported
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK else { return }
            Self.openDocuments(at: panel.urls)
        }
    }

    private static func openDocuments(at urls: [URL]) {
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                guard let error else { return }
                DispatchQueue.main.async { _ = NSApp.presentError(error) }
            }
        }
    }
}
