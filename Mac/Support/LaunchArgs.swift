import AppKit

/// The `-kallioSmoke <path>` launch argument: open one notebook, print one line, quit.
/// It exists so a build can be checked without anyone touching the app. The code is
/// compiled in Debug and Release; it does nothing unless the argument is present.
enum LaunchArgs {
    static var smokePath: String? { value(after: "-kallioSmoke") }

    /// `-kallioBench <out.json>`: run the benchmark (`Bench`) and quit.
    static var benchPath: String? { value(after: "-kallioBench") }

    /// `-kallioBenchScale <n>`: benchmark as if the display had `n` pixels per point.
    static var benchScale: Double? { value(after: "-kallioBenchScale").flatMap(Double.init) }

    private static func value(after flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    static func runSmokeIfRequested() {
        guard let path = smokePath else { return }
        let url = URL(fileURLWithPath: path)
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, _, error in
            if let error {
                print("KALLIO_SMOKE fail \(error)")
            } else {
                let notebook = document as? NotebookDocument
                let pages = notebook?.model.pages.count ?? 0
                let windows = NSApp.windows.filter(\.isVisible).count
                let title = notebook?.windowControllers.first?.window?.title ?? ""
                print("KALLIO_SMOKE ok pages=\(pages) windows=\(windows) title=\(title)")
            }
            fflush(stdout)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                // An edited PDF import would otherwise ask to save on close and hang the run.
                for document in NSDocumentController.shared.documents {
                    document.updateChangeCount(.changeCleared)
                    document.close()
                }
                NSApp.terminate(nil)
            }
        }
    }
}
