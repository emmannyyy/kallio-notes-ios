import Foundation

/// Where the search sidecars live (spec §6.4): `Library/Caches/FindIndex/<space>/<notebook>.json`.
/// Never the notebook's own folder, never backed up, rebuilt if the system purges it.
public struct FindIndexLocation: Sendable {
    public let root: URL
    /// UI tests keep their own folders, so a test run never reads or removes a real index.
    public let uiTest: Bool

    public init(caches: URL, uiTest: Bool) {
        root = caches.appendingPathComponent("FindIndex", isDirectory: true)
        self.uiTest = uiTest
    }

    public func directory(space: String) -> URL {
        root.appendingPathComponent(Self.folder(space, uiTest: uiTest), isDirectory: true)
    }

    public func store(space: String, notebookID: String) -> InkIndexStore {
        InkIndexStore(directory: directory(space: space), notebookID: notebookID)
    }

    /// Words read from scanned PDFs, one file per PDF (by its hash), shared by every notebook
    /// that uses the PDF: never removed with a notebook.
    public var scans: URL {
        root.appendingPathComponent(uiTest ? Self.testPrefix + "pdf" : "pdf", isDirectory: true)
    }

    public func removeScans() {
        try? FileManager.default.removeItem(at: scans)
    }

    /// For a deleted account: what was read from its notebooks goes with it.
    public func removeSpace(_ space: String) {
        try? FileManager.default.removeItem(at: directory(space: space))
    }

    /// Every UI-test folder. Does nothing unless this is the UI-test location.
    public func removeTestSpaces() {
        guard uiTest else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for name in names where name.hasPrefix(Self.testPrefix) {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(name))
        }
    }

    static let testPrefix = "uitest-"

    private static func folder(_ space: String, uiTest: Bool) -> String {
        // The space is a user id or "local"; keep it to one path component whatever it holds.
        var safe = space
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        if safe.isEmpty || safe == "." || safe == ".." || safe == "pdf" { safe = "space-\(safe.count)" }
        return uiTest ? testPrefix + safe : safe
    }
}
