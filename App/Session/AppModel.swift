import KallioEditor
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import XoppCore
import XoppKallio
import XoppRender
import XoppSync

/// In-memory resources for a currently loaded tab (active + at most 2 recent).
/// Evicted tabs drop this object (freeing document, tiles, PDF handle, and undo history)
/// while keeping a light `TabRecord` in `AppModel.tabState`.
final class LoadedTab {
    let id: String
    let session: DocumentSession
    /// Being put away: the canvas is gone and the document waits for its save before it is dropped.
    var evicting = false
    var initialPdf: PdfDocumentHandle?
    var initialBanner: String?
    var initialViewport: TabViewport?
    var controller: CanvasViewController?

    init(
        id: String,
        session: DocumentSession,
        initialPdf: PdfDocumentHandle? = nil,
        initialBanner: String? = nil,
        initialViewport: TabViewport? = nil
    ) {
        self.id = id
        self.session = session
        self.initialPdf = initialPdf
        self.initialBanner = initialBanner
        self.initialViewport = initialViewport
    }
}

/// Library, open notebook tabs, and file import.
/// Keeps the active tab plus at most 2 recent tabs fully loaded; evicts older tabs to light records.
@Observable
final class AppModel {
    static let shared = AppModel()

    enum Route {
        case library
        case editor(fromLibrary: Bool)
        case legacy
    }

    enum AlertKind {
        case message
        case saveFailed
    }

    struct PendingSamePdf {
        var existingId: String
        var existingTitle: String
        var stagedURL: URL
        var displayName: String
        var hash: String
    }

    private enum PendingLeave {
        case close
        case closeTab(String)
        /// Only the save itself (the share button, or an account switch): nothing to continue after it.
        case saveOnly
        case newBlank(BlankPaperStyle, PageOrientation)
        case newWhiteboard
        case newPDF
        case newPhotos
        case importFile
        case open(String)
    }

    var route: Route = .library
    var notebooks: [LocalNotebookMeta] = []
    var session: DocumentSession?
    private(set) var tabState = TabStoreState()
    /// Bumped when the active tab's view controller changes (switch or reload), driving `CanvasTabsHost`.
    var tabRenderRevision = 0
    var openingText: String?
    var pendingSamePdf: PendingSamePdf?
    var onAttachDroppedPdf: ((URL) -> Void)?
    var alertTitle = "Couldn’t open the notebook"
    var alertMessage: String?
    var alertKind: AlertKind = .message
    /// Bumped after the account folder changes so the library reloads even when the counts match.
    var libraryEpoch = 0
    var pendingLink: String?
    var linkSettled = false

    private var loadedTabs: [String: LoadedTab] = [:]
    private var restoredPDF: PdfDocumentHandle?
    private var restoredBanner: String?
    private var openToken = 0
    private var pendingLeave: PendingLeave?
    /// The notebook whose save failed (held strongly: its unsaved edits live only here until the
    /// user retries, shares a copy, or discards).
    private var failedSession: DocumentSession?
    /// The evicted tab being read back from disk (or downloaded), and the tab to go back to if that fails.
    private var reloadingTabId: String?
    /// #79: tabs whose newer cloud save is downloading (one reload per tab at a time).
    private var cloudReloadIds: Set<String> = []
    private var reloadFallbackId: String?
    /// Tabs whose × is being handled (a second tap must not run a second close).
    private var closingTabs = Set<String>()
    private var accountSwitch = 0
    private var accountBusy = false
    private let importer = ImportController()
    private let photoImporter = PhotoNotebookController()
    private var memoryObserver: NSObjectProtocol?

    var tabs: [TabRecord] { tabState.tabs }
    var activeTabId: String? { tabState.activeId }
    /// Tabs counted as loaded (active + recent). A tab being put away is not counted.
    var loadedTabCount: Int { tabState.loadedIds.count }
    /// Documents actually in memory, including tabs still waiting for their save before they go.
    var residentTabCount: Int { loadedTabs.count }
    var loadedTabIds: [String] { tabState.loadedIds }

    private init() {
        ShareController.cleanup()
        #if DEBUG || XW_TEST_HOOKS
        if LaunchArgs.current.contains("-xwResetLibrary") {
            LocalStore.reset()
        }
        #endif
        LocalStore.migrateIfNeeded()
        if PreviewLibrary.isOn {
            installPreviewLibrary()
        }
        notebooks = LocalStore.list()
        importer.onPick = { [weak self] url in
            self?.importExternal(url)
        }
        importer.onPickMultiple = { [weak self] urls in
            Task { @MainActor in
                await self?.importXournalFiles(urls)
            }
        }
        importer.onPickPDF = { [weak self] url in
            self?.newNotebookFromPickedPDF(url)
        }
        photoImporter.onProgress = { [weak self] text in
            self?.openingText = text
        }
        photoImporter.onImageFiles = { [weak self] files, names, title, folder in
            Task { @MainActor in
                await self?.importPhotoFiles(files, names: names, title: title, folder: folder)
            }
        }
        photoImporter.onError = { [weak self] message in
            // A failed download must not leave "Adding photo i of n…" over the alert.
            self?.openingText = nil
            self?.alertKind = .message
            self?.alertTitle = "Couldn’t create notebook"
            self?.alertMessage = message
        }
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleMemoryWarning()
        }
        Task { @MainActor in
            CloudSession.shared.onTabUnsavedChange = { [weak self] id, unsaved in
                guard let self, self.tabState.record(for: id)?.cloudUnsaved != unsaved else { return }
                self.tabState.updateCloudUnsaved(id: id, unsaved: unsaved)
            }
        }

        let args = LaunchArgs.current
        let uiTest = args.contains("-xwUITest")
        if args.contains("-xwRestoreTabs") {
            if !restoreSavedTabs(enterEditor: true, fromLibrary: true) {
                route = .library
            }
        } else if args.contains("-xwOpenLast") {
            // The legacy test canvas opens notebooks without tabs: when the last one opened is not
            // in the saved tab list, that list is from an earlier run, so open the last one alone.
            let last = LocalStore.lastOpenedId
            let savedIds = LocalStore.loadSavedTabs()?.tabs.map(\.id) ?? []
            if last.map({ !savedIds.contains($0) }) == true {
                tabState.clearAll()
                persistTabs()
            }
            if !restoreSavedTabs(enterEditor: true, fromLibrary: false),
               let id = LocalStore.lastOpenedId {
                route = .editor(fromLibrary: false)
                openExisting(id, fromLibrary: false, viewport: nil)
            } else if tabState.activeId == nil {
                route = .library
            }
        } else if uiTest && !args.contains("-xwLibrary") {
            route = .legacy
        } else if uiTest {
            _ = restoreSavedTabs(enterEditor: false, fromLibrary: true)
            route = .library
        } else {
            if !restoreSavedTabs(enterEditor: true, fromLibrary: true) {
                route = .library
            }
        }

        #if DEBUG || XW_TEST_HOOKS
        // `-xwImportSample kallio`: open the bundled spec example through the real import, for UI tests.
        if Self.launchValue(args, "-xwImportSample") == "kallio",
           let sample = Bundle.main.url(forResource: "example", withExtension: "kallio") {
            Task { @MainActor in
                await self.importKallio(sample)
            }
        }
        #endif

        let owner = LocalStore.directory.spaceId == LibrarySpace.local ? nil : LocalStore.directory.spaceId
        let preview = PreviewLibrary.isOn
        LaunchTiming.onFirstFrame {
            Task { @MainActor in
                CloudSession.shared.prepare(ownerId: owner, preview: preview)
                CloudSession.shared.drainUnsent()
            }
        }
    }

    /// Returns (or lazily instantiates) the cached `CanvasViewController` for a loaded tab.
    func canvasController(for tabId: String) -> CanvasViewController? {
        guard let loaded = loadedTabs[tabId] else { return nil }
        if let existing = loaded.controller {
            return existing
        }
        let controller = CanvasViewController(
            session: loaded.session,
            initialPdf: loaded.initialPdf,
            initialBanner: loaded.initialBanner,
            initialViewport: loaded.initialViewport
        )
        loaded.initialPdf = nil
        loaded.initialBanner = nil
        loaded.initialViewport = nil
        loaded.controller = controller
        return controller
    }

    /// Signed-in notebooks live under the user id. Nil keeps the local space.
    /// Open notebooks are saved and closed first, so queued writes stay in the space they came from.
    func applyAccount(_ userId: String?) {
        let next = LocalLayout.isSafeId(userId ?? "") ? userId! : LibrarySpace.local
        if next == LocalStore.directory.spaceId {
            openPendingLink()
            return
        }
        accountSwitch += 1
        openToken += 1
        cancelSamePdf()
        let token = accountSwitch
        accountBusy = true
        Task { @MainActor in
            await self.closeAllTabsForAccountSwitch()
            guard token == self.accountSwitch else { return }
            LocalStore.useAccount(userId)
            let owner = LocalStore.directory.spaceId == LibrarySpace.local ? nil : LocalStore.directory.spaceId
            CloudSession.shared.prepare(ownerId: owner, preview: PreviewLibrary.isOn)
            self.notebooks = LocalStore.list()
            self.libraryEpoch += 1
            LibraryStore.shared.resetForAccount()
            self.accountBusy = false
            CloudSession.shared.drainUnsent()
            let args = LaunchArgs.current
            let shouldAutoRestore = !args.contains("-xwUITest") || args.contains("-xwRestoreTabs")
            if self.pendingLink == nil, shouldAutoRestore, self.tabs.isEmpty {
                _ = self.restoreSavedTabs(enterEditor: true, fromLibrary: true)
            }
            self.openPendingLink()
        }
    }

    func noteDeepLink(_ id: String) {
        pendingLink = id
    }

    func openPendingLink() {
        guard linkSettled, !accountBusy, let id = pendingLink else { return }
        pendingLink = nil
        open(id)
    }

    /// Saves and uploads every open tab before signing out. False when one could not be saved.
    @MainActor
    @discardableResult
    func flushBeforeSignOut() async -> Bool {
        await closeAllTabsForAccountSwitch()
    }

    /// A deleted account's notebooks were moved or removed on disk: read the library again.
    @MainActor
    func reloadAfterAccountRemoval() {
        notebooks = LocalStore.list()
        libraryEpoch += 1
        LibraryStore.shared.resetForAccount()
    }

    func adopt(_ session: DocumentSession) {
        self.session = session
    }

    func takePDF() -> PdfDocumentHandle? {
        let handle = restoredPDF
        restoredPDF = nil
        return handle
    }

    func takeBanner() -> String? {
        let banner = restoredBanner
        restoredBanner = nil
        return banner
    }

    func newBlank(style: BlankPaperStyle = .lined, orientation: PageOrientation = .portrait) {
        Task { @MainActor in
            await self.makeBlank(style: style, orientation: orientation)
        }
    }

    func newWhiteboard() {
        Task { @MainActor in
            await self.makeWhiteboard()
        }
    }

    /// Library, start page and the editor's own "New from PDF". Always a new notebook, through the
    /// same-PDF check ("Continue your notes" / "Start a fresh copy"). Never attaches the PDF to the
    /// open notebook, even when that one's PDF is missing.
    func newFromPDF() {
        #if DEBUG || XW_TEST_HOOKS
        if LaunchArgs.current.contains("-xwUITest"),
           let url = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            newNotebookFromPickedPDF(url)
            return
        }
        #endif
        guard let controller = topController() else { return }
        importer.presentPDF(from: controller)
    }

    private func newNotebookFromPickedPDF(_ url: URL) {
        Task { @MainActor in
            await self.importPDF(url, displayName: url.lastPathComponent)
        }
    }

    func newFromPhotos() {
        guard !photoImporter.isBusy, let controller = topController() else { return }
        photoImporter.presentPhotos(from: controller)
    }

    func newFromCameraScan() {
        guard !photoImporter.isBusy, let controller = topController() else { return }
        photoImporter.presentScanner(from: controller)
    }

    func importFile() {
        #if DEBUG || XW_TEST_HOOKS
        if LaunchArgs.current.contains("-xwUITest"),
           let url = Bundle.main.url(forResource: "doc", withExtension: "xopp") {
            Task { @MainActor in
                await self.importXopp(url)
            }
            return
        }
        #endif
        guard let controller = topController() else { return }
        importer.presentNotebooks(from: controller)
    }

    func importXournalFilesPicker() {
        #if DEBUG || XW_TEST_HOOKS
        let args = LaunchArgs.current
        if args.contains("-xwUITest") {
            let mode = Self.launchValue(args, "-xwImportTestMode") ?? "blank"
            Task { @MainActor in
                let urls = Self.uiTestXournalImportFiles(mode: mode)
                await self.importXournalFiles(urls)
            }
            return
        }
        #endif
        guard let controller = topController() else { return }
        importer.presentXournalImport(from: controller)
    }

    func continueExistingPdf() {
        guard let pending = pendingSamePdf else { return }
        pendingSamePdf = nil
        try? FileManager.default.removeItem(at: pending.stagedURL)
        open(pending.existingId)
    }

    func startFreshPdfCopy() {
        guard let pending = pendingSamePdf else { return }
        pendingSamePdf = nil
        Task { @MainActor in
            await self.importPDF(
                pending.stagedURL,
                displayName: pending.displayName,
                forceFresh: true,
                precomputedHash: pending.hash
            )
        }
    }

    func cancelSamePdf() {
        guard let pending = pendingSamePdf else { return }
        pendingSamePdf = nil
        try? FileManager.default.removeItem(at: pending.stagedURL)
    }

    func importExternal(_ url: URL) {
        guard url.isFileURL else { return }
        Task { @MainActor in
            switch url.pathExtension.lowercased() {
            case "pdf":
                if case .editor = self.route, self.session?.missingPdf != nil, let attach = self.onAttachDroppedPdf {
                    attach(url)
                    return
                }
                await self.importPDF(url, displayName: url.lastPathComponent)
            case "kallio":
                await self.importKallio(url)
            default:
                await self.importXopp(url)
            }
        }
    }

    func open(_ id: String) {
        Task { @MainActor in
            await self.openNotebook(id)
        }
    }

    /// Leave the editor canvas to browse the Library while keeping open tabs intact.
    func closeEditor() {
        Task { @MainActor in
            await self.showLibrary()
        }
    }

    /// Return from the Library back to the active open tab.
    func returnToEditor() {
        guard let target = tabState.activeId ?? tabState.recentIds.first else { return }
        selectTab(target)
    }

    /// Switch to an open tab: at once when it is loaded, after a reload from disk when it was evicted.
    func selectTab(_ id: String, fromLibrary: Bool = true) {
        focusTab(id, enterEditor: true, fromLibrary: fromLibrary)
    }

    /// Makes `id` the active tab. `enterEditor == false` keeps the Library on screen (a tab closed
    /// from the Library), and an evicted tab then stays evicted until it is picked.
    private func focusTab(_ id: String, enterEditor: Bool, fromLibrary: Bool = true) {
        guard tabState.contains(id) else { return }
        if tabState.activeId != id {
            captureActiveViewport()
            kickLocalSaveOnActive()
        }
        guard enterEditor || loadedTabs[id] != nil else {
            // Library only: point at the tab without loading it.
            _ = tabState.activateWithoutLoading(id: id)
            session = nil
            persistTabs()
            return
        }
        let outcome = tabState.activate(id: id)
        guard outcome.found else { return }
        // A reload still running for another tab must not take the screen when it lands.
        if reloadingTabId != nil, reloadingTabId != id {
            openToken += 1
            openingText = nil
            if let stale = reloadingTabId, loadedTabs[stale] == nil {
                tabState.markEvicted(id: stale)
            }
            reloadingTabId = nil
        }
        evictTabs(outcome.evictedIds)

        if let loaded = loadedTabs[id] {
            // Loaded, or still being put away (its save had not finished): keep it.
            loaded.evicting = false
            if loaded.controller == nil {
                // Its canvas went with the eviction: the new one starts where the tab was, on its PDF.
                loaded.initialViewport = tabState.record(for: id)?.viewport
                if loaded.initialPdf == nil {
                    let store = LocalStore.directory.pinned()
                    if store.hasBackground(id: id), let url = store.fileURL(id: id, name: LocalNotebookName.background) {
                        loaded.initialPdf = try? PdfDocumentHandle(url: url)
                    }
                }
            }
            session = loaded.session
            let live = loaded.session
            let pdfName = Self.pdfReference(live.document)?.name
            MainActor.assumeIsolated {
                CloudSession.shared.attach(live, pdfName: pdfName)
            }
            LocalStore.rememberOpen(id)
            if enterEditor {
                route = .editor(fromLibrary: fromLibrary)
            }
            tabRenderRevision += 1
            persistTabs()
            return
        }

        session = nil
        tabRenderRevision += 1
        if enterEditor {
            route = .editor(fromLibrary: fromLibrary)
        }
        persistTabs()
        let viewport = tabState.record(for: id)?.viewport
        reloadingTabId = id
        reloadFallbackId = outcome.previousActiveId
        if fileIsOnDisk(id) {
            openExisting(id, fromLibrary: fromLibrary, viewport: viewport)
        } else {
            Task { @MainActor in
                await self.downloadAndOpenTab(id, viewport: viewport, fromLibrary: fromLibrary)
            }
        }
    }

    /// Something else took the screen (another notebook opened, the Library) while an evicted tab was
    /// being read back: forget that reload so the tab does not count as loaded without a document.
    private func abandonReload(except id: String? = nil) {
        guard let stale = reloadingTabId, stale != id else { return }
        let fallback = reloadFallbackId
        reloadingTabId = nil
        reloadFallbackId = nil
        guard loadedTabs[stale] == nil else { return }
        tabState.markEvicted(id: stale)
        // Never leave an empty editor behind if what replaced the reload is cancelled or fails.
        if let fallback, fallback != stale, loadedTabs[fallback] != nil {
            focusTab(fallback, enterEditor: isEditorRoute, fromLibrary: currentFromLibrary)
        } else if isEditorRoute {
            route = .library
        }
    }

    /// The Library button state of the editor route now on screen.
    private var currentFromLibrary: Bool {
        if case .editor(let fromLibrary) = route { return fromLibrary }
        return true
    }

    /// A tab that could not be loaded again: go back to the tab shown before it, else the Library.
    private func reloadFailed(_ id: String) {
        guard reloadingTabId == id else { return }
        reloadingTabId = nil
        tabState.markEvicted(id: id)
        let fallback = reloadFallbackId
        reloadFallbackId = nil
        if let fallback, fallback != id, loadedTabs[fallback] != nil {
            focusTab(fallback, enterEditor: true)
        } else {
            route = .library
            notebooks = LocalStore.list()
        }
        persistTabs()
    }

    /// Hardware keyboard `Cmd+1…9` (9 is the last tab).
    // MARK: - SAV-06: reload a tab in place with the cloud's newer save

    /// Download the newer save of `id` and show it in the same tab, at the same page and zoom.
    /// The tab's own unsaved edits are dropped (Load theirs, or already kept as a copy); a clean
    /// tab has none.
    func reloadFromCloud(_ id: String) {
        guard !cloudReloadIds.contains(id),
              let loaded = loadedTabs[id],
              let cloud = MainActor.assumeIsolated({ CloudSession.shared.cloudStoreForReload }) else { return }
        if let viewport = loaded.controller?.captureViewport() {
            tabState.updateViewport(id: id, viewport: viewport)
        }
        let session = loaded.session
        // #79: the generation the download replaces. Anything drawn after this is kept, not dropped.
        let startGeneration = session.document.generation
        session.stopWriting()
        // What the download supersedes, in case it is abandoned.
        let before = try? LocalStore.directory.readMeta(id: id)
        cloudReloadIds.insert(id)
        // #79: no ink while the newer save downloads. The overlay takes every touch and Pencil
        // stroke on the canvas until the tab is swapped.
        if tabState.activeId == id {
            openingText = Self.reloadingText
        }
        let directory = LocalStore.directory.pinned()
        let openTabIds = Set(tabState.tabs.map(\.id))
        let cloudId = (try? directory.readMeta(id: id))?.cloudId ?? id
        #if DEBUG
        let delay = Self.debugReloadDelay
        #endif
        SyncEngine.shared.queue.async { [weak self] in
            #if DEBUG
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            #endif
            do {
                guard let meta = try cloud.getNotebook(id: cloudId), meta.id == id else {
                    throw LocalStoreError.unreadable
                }
                _ = try NotebookDownloader.download(
                    meta: meta,
                    store: cloud,
                    directory: directory,
                    protecting: id,
                    alsoProtecting: openTabIds
                )
                DispatchQueue.main.async {
                    self?.finishReloadFromCloud(
                        id, session: session, startGeneration: startGeneration, before: before, directory: directory
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.endCloudReload(id)
                    // The tab stays: whatever is drawn on it from now on must be saved again.
                    if self.loadedTabs[id]?.session === session {
                        Self.abandonDownload(session, before: before, directory: directory)
                        session.resumeWriting()
                    }
                    self.fail(error, title: "Couldn't load the other device's version; open it from Documents.")
                }
            }
        }
    }

    static let reloadingText = "Loading the newer version…"

    #if DEBUG
    /// UI tests (#79): hold the reload's download this long so a test can act while it runs.
    private static let debugReloadDelay: TimeInterval = {
        let args = LaunchArgs.current
        guard let index = args.firstIndex(of: "-xwCloudReloadDelayMs"), args.indices.contains(index + 1),
              let ms = Double(args[index + 1]) else { return 0 }
        return ms / 1000
    }()
    #endif

    private func endCloudReload(_ id: String) {
        cloudReloadIds.remove(id)
        if openingText == Self.reloadingText {
            openingText = nil
        }
    }

    /// The tab keeps its own `.kallio`: take back the one a download set aside, with the PDF and the
    /// cloud version it goes with. A `.xopp` session just writes its file again.
    private static func abandonDownload(_ session: DocumentSession, before: LocalNotebookMeta?, directory: LocalDirectory) {
        guard let notebook = session.notebook else { return }
        let id = session.notebookId
        let restored = directory.writer.sync { () -> Bool in
            guard directory.restoreSetAsideKallio(id: id) else { return false }
            if let before {
                try? directory.patchMeta(id: id) { meta in
                    meta.baseVersion = before.baseVersion
                    meta.cloudPdfPath = before.cloudPdfPath
                    meta.byteSize = before.byteSize
                }
            }
            return true
        }
        if restored {
            KallioLibrary.preparePdf(notebook, id: id, in: directory)
        }
    }

    private func finishReloadFromCloud(
        _ id: String,
        session: DocumentSession,
        startGeneration: Int,
        before: LocalNotebookMeta?,
        directory: LocalDirectory
    ) {
        endCloudReload(id)
        guard let loaded = loadedTabs[id], loaded.session === session else { return }
        if session.document.generation != startGeneration {
            // #79: something was drawn or changed while the download ran (the overlay blocks
            // touches, not every input path). Keep it: write it again and let the stale check ask
            // Keep mine as a copy / Load theirs instead of replacing it with the downloaded save.
            Self.abandonDownload(session, before: before, directory: directory)
            session.resumeWriting()
            MainActor.assumeIsolated { CloudSession.shared.recheckAfterEdit(notebookId: id) }
            return
        }
        MainActor.assumeIsolated { CloudSession.shared.detach(notebookId: id, session: session) }
        session.onTabChange = nil
        loadedTabs.removeValue(forKey: id)
        tabState.markEvicted(id: id)
        MainActor.assumeIsolated { CloudSession.shared.noteReloadedInPlace() }
        notebooks = LocalStore.list()
        if tabState.activeId == id {
            focusTab(id, enterEditor: isEditorRoute, fromLibrary: currentFromLibrary)
        } else {
            tabRenderRevision += 1
            persistTabs()
        }
    }

    /// "Keep mine as a copy" made a new notebook: show it in the Library.
    func refreshLibraryAfterCopy() {
        notebooks = LocalStore.list()
    }

    func activateTab(number: Int) {
        guard let id = tabState.tabId(forShortcutNumber: number), id != tabState.activeId else { return }
        selectTab(id, fromLibrary: currentFromLibrary)
    }

    /// Hardware keyboard `Ctrl+Tab` (`+1`) / `Ctrl+Shift+Tab` (`-1`).
    func cycleTab(delta: Int) {
        guard let id = tabState.cycledTabId(delta: delta), id != tabState.activeId else { return }
        selectTab(id, fromLibrary: currentFromLibrary)
    }

    /// TAB-11: a tab dragged along the strip. Nothing reloads; the order is stored.
    func moveTab(_ id: String, to index: Int) {
        guard tabState.move(id: id, to: index) else { return }
        persistTabs()
    }

    /// Close a tab via its × button. Saves locally and flushes the cloud, or warns, as leaving does.
    func closeTab(_ id: String) {
        Task { @MainActor in
            await self.performCloseTab(id)
        }
    }

    /// Evict every non-active loaded tab when iOS reports memory pressure (or the debug memory hook).
    func handleMemoryWarning() {
        captureActiveViewport()
        let evicted = tabState.evictForMemoryWarning()
        guard !evicted.isEmpty else { return }
        evictTabs(evicted)
        persistTabs()
    }

    /// A Library rename of a notebook that is open in a tab. The tab's next save writes the new title.
    func noteNotebookRenamed(_ id: String, title: String) {
        tabState.updateTitle(id: id, title: title)
        if let live = loadedTabs[id]?.session {
            live.title = title
            replaceDocumentTitle(live.document, title: title)
            live.noteMetadataEdit()
        }
        Task { @MainActor in
            CloudSession.shared.noteRenamed(notebookId: id, title: title)
        }
        persistTabs()
    }

    /// True while a session in memory writes this notebook's `doc.kallio`: nothing else may.
    func holdsKallio(_ id: String) -> Bool {
        allLiveSessions().contains { $0.notebookId == id && $0.notebook != nil }
    }

    /// Notebooks trashed or deleted from the Library close their tabs. A trashed notebook is saved
    /// first (it can be restored); a deleted one stops writing.
    func noteNotebooksRemoved(_ ids: [String], permanent: Bool) {
        let wasActive = tabState.activeId
        let removed = tabState.removeTabs(ids: Set(ids))
        guard !removed.isEmpty else { return }
        for id in removed {
            guard let loaded = loadedTabs.removeValue(forKey: id) else { continue }
            loaded.evicting = false
            loaded.session.onTabChange = nil
            loaded.controller?.releaseHeavyMemory()
            loaded.controller = nil
            let live = loaded.session
            if permanent {
                live.stopWriting()
            }
            Task { @MainActor in
                if permanent {
                    // Deleted for good: drop the link without a last upload racing the delete.
                    CloudSession.shared.detach(notebookId: id, session: live)
                } else {
                    _ = await live.saveAndWait()
                    await CloudSession.shared.leave(notebookId: id, session: live)
                    // Also drops the pending idle compaction of a session that is going away.
                    await live.compact()
                }
            }
        }
        if let wasActive, removed.contains(wasActive) {
            session = nil
            if let next = tabState.activeId {
                focusTab(next, enterEditor: isEditorRoute)
            } else if isEditorRoute {
                route = .library
            }
        }
        tabRenderRevision += 1
        persistTabs()
    }

    func retryFailedSave() {
        let retry = pendingLeave
        let failed = failedSession
        failedSession = nil
        alertMessage = nil
        alertKind = .message
        Task { @MainActor in
            switch retry {
            case .close:
                await self.showLibrary()
            case .closeTab(let id):
                await self.performCloseTab(id)
            case .newBlank(let style, let orientation):
                await self.makeBlank(style: style, orientation: orientation)
            case .newWhiteboard:
                await self.makeWhiteboard()
            case .newPDF:
                self.newFromPDF()
            case .newPhotos:
                self.newFromPhotos()
            case .importFile:
                self.importFile()
            case .open(let id):
                await self.openNotebook(id)
            case nil, .saveOnly:
                let target = failed ?? self.session
                let ok = await target?.saveAndWait() ?? true
                if !ok { self.noteSaveFailed(for: target) }
            }
        }
    }

    /// The share button failed to write. Do not hand out the live file.
    func noteSaveFailed(for target: DocumentSession? = nil) {
        pendingLeave = nil
        failedSession = target ?? session
        alertKind = .saveFailed
        alertTitle = "Couldn’t save this notebook"
        let detail = failedSession?.lastError ?? "Could not save this notebook."
        alertMessage = detail + " Free up space on this iPad, then try again."
    }

    func shareRecoveryCopy() {
        guard let target = failedSession ?? session else { return }
        alertMessage = nil
        alertKind = .message
        let xml = target.document.saver.xml(target.document)
        let title = target.title
        let pdfURL = LocalStore.pdfURL(id: target.notebookId)
        let pdfName = Self.pdfReference(target.document)?.filename
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let data = try encodeXopp(xml)
                let folder = try ShareStaging.folder(tmp: FileManager.default.temporaryDirectory)
                let xopp = folder.appendingPathComponent(ShareFileName.xopp(title))
                try data.write(to: xopp)
                var urls = [xopp]
                if let pdfURL, FileManager.default.fileExists(atPath: pdfURL.path) {
                    let dest = folder.appendingPathComponent(ShareFileName.pdf(pdfName))
                    if dest.standardizedFileURL != pdfURL.standardizedFileURL {
                        try FileManager.default.copyItem(at: pdfURL, to: dest)
                    }
                    urls.append(dest)
                }
                DispatchQueue.main.async {
                    guard let self, let controller = self.topController() else { return }
                    ShareController.present(urls: urls, from: controller, source: controller.view, folder: folder)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.fail(error, title: "Couldn’t share a copy")
                }
            }
        }
    }

    func discardFailedEdits() {
        let action = pendingLeave
        let target = failedSession ?? session
        alertMessage = nil
        alertKind = .message
        pendingLeave = nil
        failedSession = nil
        openingText = nil

        if let target {
            let doomedId = target.notebookId
            target.stopWriting()
            target.onTabChange = nil
            if let loaded = loadedTabs[doomedId], loaded.session === target {
                loadedTabs.removeValue(forKey: doomedId)
                loaded.evicting = false
                loaded.controller?.releaseHeavyMemory()
                loaded.controller = nil
            }
            Task { @MainActor in
                await CloudSession.shared.leave(notebookId: doomedId, session: target)
            }
            let outcome = tabState.close(id: doomedId)
            if session === target {
                session = nil
            }
            tabRenderRevision += 1
            persistTabs()
            // The Library button (`.close`) still goes to the Library. Otherwise stay in the editor
            // on the next tab, or on the tab that was already shown.
            let toLibrary: Bool
            if case .close = action { toLibrary = true } else { toLibrary = false }
            if !toLibrary, isEditorRoute, let nextId = outcome.nextActiveId {
                if outcome.wasActive {
                    focusTab(nextId, enterEditor: true, fromLibrary: currentFromLibrary)
                }
                notebooks = LocalStore.list()
                return
            }
        }
        restoredPDF = nil
        restoredBanner = nil
        route = .library
        notebooks = LocalStore.list()
    }

    func deleteNotebook(_ id: String) {
        guard !tabState.contains(id), session?.notebookId != id else { return }
        LocalStore.removeNotebook(id)
        notebooks = LocalStore.list()
    }

    func shareStored(_ id: String) {
        let store = LocalStore.directory.pinned()
        guard store.documentKind(id: id) != nil else { return }
        let title = notebooks.first { $0.id == id }?.title ?? "Notebook"
        // The store's writer queue, so no save lands half way through the copy.
        store.writer.async { [weak self] in
            var folder: URL?
            do {
                let staged = try ShareStaging.folder(tmp: FileManager.default.temporaryDirectory)
                folder = staged
                let fileURL = try KallioShare.copy(id: id, title: title, in: store, folder: staged)
                DispatchQueue.main.async {
                    guard let self, let controller = self.topController() else {
                        try? FileManager.default.removeItem(at: staged)
                        return
                    }
                    ShareController.present(urls: [fileURL], from: controller, source: controller.view, folder: staged)
                }
            } catch {
                if let folder { try? FileManager.default.removeItem(at: folder) }
                DispatchQueue.main.async {
                    self?.fail(error, title: "Couldn’t share the notebook")
                }
            }
        }
    }

    /// Control Centre and the app switcher. Local files are saved and tabs persisted; cloud waits for background.
    func saveLocalForInactive() {
        captureActiveViewport()
        persistTabs()
        let sessions = allLiveSessions()
        for live in sessions {
            live.saveForBackground { }
        }
    }

    func saveForBackground() {
        captureActiveViewport()
        persistTabs()
        let sessions = allLiveSessions()
        guard !sessions.isEmpty else { return }
        let application = UIApplication.shared
        var task: UIBackgroundTaskIdentifier = .invalid
        task = application.beginBackgroundTask(withName: "Save notebooks") {
            if task != .invalid {
                application.endBackgroundTask(task)
                task = .invalid
            }
        }
        let group = DispatchGroup()
        for live in sessions {
            group.enter()
            live.saveForBackground {
                group.leave()
            }
        }
        group.notify(queue: .main) {
            Task { @MainActor in
                CloudSession.shared.background {
                    if task != .invalid {
                        application.endBackgroundTask(task)
                        task = .invalid
                    }
                }
            }
        }
    }

    func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
        if pendingSamePdf != nil { return false }
        var tasks: [(index: Int, provider: NSItemProvider, type: String?)] = []
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                tasks.append((tasks.count, provider, nil))
            } else if provider.hasItemConformingToTypeIdentifier("com.studyszn.kallio") {
                tasks.append((tasks.count, provider, "com.studyszn.kallio"))
            } else if provider.hasItemConformingToTypeIdentifier("com.studyszn.xopp") {
                tasks.append((tasks.count, provider, "com.studyszn.xopp"))
            } else if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
                tasks.append((tasks.count, provider, UTType.pdf.identifier))
            }
        }
        guard !tasks.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var collected = Array<URL?>(repeating: nil, count: tasks.count)

        for task in tasks {
            group.enter()
            let finish: (URL?) -> Void = { url in
                lock.lock()
                collected[task.index] = url
                lock.unlock()
                group.leave()
            }
            if let type = task.type {
                loadDroppedRepresentation(task.provider, type: type, completion: finish)
            } else {
                loadDroppedFileURL(task.provider, completion: finish)
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let urls = collected.compactMap { $0 }
            guard !urls.isEmpty else { return }
            if urls.count == 1 {
                self.importExternal(urls[0])
            } else {
                Task { @MainActor in
                    await self.importXournalFiles(urls)
                }
            }
        }
        return true
    }

    // MARK: - Tab lifecycle helpers

    /// Brings back the tabs this space had open. Only the active tab loads; the rest load when picked.
    /// `enterEditor` opens the active tab when the editor was on screen at the time they were saved.
    private func restoreSavedTabs(enterEditor: Bool, fromLibrary: Bool) -> Bool {
        guard let persisted = LocalStore.loadSavedTabs(), !persisted.tabs.isEmpty else {
            return false
        }
        let existing = Set(notebooks.filter { $0.trashedAt == nil }.map(\.id))
        let titles = Dictionary(notebooks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let activeId = tabState.restore(from: persisted, existingIds: existing, titlesById: titles)
        persistTabs()
        guard let activeId else { return false }
        if enterEditor, persisted.editorShown != false {
            route = .editor(fromLibrary: fromLibrary)
            selectTab(activeId, fromLibrary: fromLibrary)
            return true
        }
        return false
    }

    private var isEditorRoute: Bool {
        if case .editor = route { return true }
        return false
    }

    private func persistTabs() {
        LocalStore.saveTabs(tabState.persisted(editorShown: isEditorRoute))
        refreshActiveDebug()
    }

    /// The UI tests read tab counts from the shown canvas's debug label, which otherwise only
    /// refreshes on canvas events.
    private func refreshActiveDebug() {
        guard let id = tabState.activeId, let controller = loadedTabs[id]?.controller, controller.isViewLoaded else { return }
        controller.publishDebug()
    }

    private func captureActiveViewport() {
        guard let activeId = tabState.activeId,
              let loaded = loadedTabs[activeId],
              let controller = loaded.controller else { return }
        tabState.updateViewport(id: activeId, viewport: controller.captureViewport())
    }

    private func kickLocalSaveOnActive() {
        guard let activeId = tabState.activeId,
              let loaded = loadedTabs[activeId] else { return }
        if loaded.session.dirty {
            loaded.session.save()
        }
    }

    /// Every document in memory: loaded tabs, tabs still being put away, and the legacy canvas's.
    private func allLiveSessions() -> [DocumentSession] {
        var result: [DocumentSession] = []
        var seen = Set<ObjectIdentifier>()
        for loaded in loadedTabs.values where seen.insert(ObjectIdentifier(loaded.session)).inserted {
            result.append(loaded.session)
        }
        if let session, seen.insert(ObjectIdentifier(session)).inserted {
            result.append(session)
        }
        return result
    }

    /// Puts tabs away to save memory. The canvas (tiles, previews, decoded images) goes at once.
    /// The document and its undo history stay until the local save has landed and the cloud has
    /// been flushed; if the save fails the tab stays loaded, so unsaved work is never dropped.
    /// Picking the tab again before that finishes keeps it loaded.
    private func evictTabs(_ ids: [String]) {
        for id in ids {
            guard let loaded = loadedTabs[id], !loaded.evicting else { continue }
            if let controller = loaded.controller {
                tabState.updateViewport(id: id, viewport: controller.captureViewport())
                controller.releaseHeavyMemory()
            }
            loaded.controller = nil
            loaded.initialPdf = nil
            loaded.initialBanner = nil
            loaded.initialViewport = nil
            loaded.evicting = true
            tabRenderRevision += 1
            let dying = loaded.session
            Task { @MainActor in
                let ok = await dying.saveAndWait()
                guard self.loadedTabs[id] === loaded, loaded.evicting else { return }
                guard ok, !dying.dirty else {
                    // Keep it in memory (save failed, or edited by a late commit). Its autosave keeps
                    // retrying; closing it shows the usual warning.
                    loaded.evicting = false
                    self.tabState.markLoaded(id: id)
                    return
                }
                await CloudSession.shared.leave(notebookId: id, session: dying)
                await dying.compact()
                await dying.writeCover(force: true)
                CloudSession.shared.uploadCover(notebookId: id, reason: "leave")
                guard self.loadedTabs[id] === loaded, loaded.evicting else { return }
                if dying.dirty {
                    // Edited while the cloud flushed: keep it, and link it to the cloud again.
                    loaded.evicting = false
                    self.tabState.markLoaded(id: id)
                    let pdfName = Self.pdfReference(dying.document)?.name
                    CloudSession.shared.attach(dying, pdfName: pdfName, makeActive: self.tabState.activeId == id)
                    return
                }
                dying.onTabChange = nil
                self.loadedTabs.removeValue(forKey: id)
                self.refreshActiveDebug()
            }
        }
    }

    @MainActor
    private func performCloseTab(_ id: String) async {
        guard closingTabs.insert(id).inserted else { return }
        defer { closingTabs.remove(id) }
        if tabState.activeId == id {
            captureActiveViewport()
        }
        if let loaded = loadedTabs[id] {
            let live = loaded.session
            // The same steps as leaving a notebook: save (or warn), flush the cloud, write the cover.
            openingText = "Saving…"
            let ok = await live.saveAndWait()
            if !ok {
                openingText = nil
                showSaveFailed(.closeTab(id), session: live)
                return
            }
            openingText = "Saving to the cloud…"
            await CloudSession.shared.leave(notebookId: id, session: live)
            await live.compact()
            await live.writeCover(force: true)
            CloudSession.shared.uploadCover(notebookId: id, reason: "leave")
            openingText = nil
            live.onTabChange = nil
            loaded.evicting = false
            loaded.controller?.releaseHeavyMemory()
            loaded.controller = nil
            if loadedTabs[id] === loaded {
                loadedTabs.removeValue(forKey: id)
            }
        }
        if reloadingTabId == id {
            openToken += 1
            reloadingTabId = nil
            openingText = nil
        }
        let outcome = tabState.close(id: id)
        if session.map({ $0.notebookId == id }) == true {
            session = nil
        }
        tabRenderRevision += 1
        notebooks = LocalStore.list()

        if let nextId = outcome.nextActiveId {
            if outcome.wasActive {
                focusTab(nextId, enterEditor: isEditorRoute)
            }
        } else {
            session = nil
            restoredPDF = nil
            restoredBanner = nil
            route = .library
        }
        persistTabs()
    }

    /// The Library button: save the shown tab (or warn) and flush its cloud upload. Tabs stay open.
    @MainActor
    private func showLibrary() async {
        captureActiveViewport()
        if reloadingTabId != nil {
            openToken += 1
            openingText = nil
            abandonReload()
        }
        guard await requireSave(.close) else { return }
        if let active = session {
            openingText = "Saving to the cloud…"
            await CloudSession.shared.flush(notebookId: active.notebookId)
            await active.writeCover(force: true)
            CloudSession.shared.uploadCover(notebookId: active.notebookId, reason: "leave")
        }
        route = .library
        // The Library's cloud chip must not act on the hidden tab.
        CloudSession.shared.setActive(notebookId: nil)
        openingText = nil
        notebooks = LocalStore.list()
        persistTabs()
    }

    /// Before the account (and so the local space) changes: save, flush, and unload every tab.
    /// The tab list stays stored under the old space and comes back when that account signs in.
    @MainActor
    @discardableResult
    private func closeAllTabsForAccountSwitch() async -> Bool {
        captureActiveViewport()
        // A second call (sign-out flushes, then the account change runs this again) has no tabs:
        // writing then would erase the list just stored for this space.
        if !tabState.tabs.isEmpty {
            persistTabs()
        }
        let sessions = allLiveSessions()
        var failed: DocumentSession?
        if !sessions.isEmpty {
            openingText = "Saving to the cloud…"
            for live in sessions {
                if await live.saveAndWait() {
                    await live.writeCover(force: true)
                } else if failed == nil {
                    failed = live
                }
            }
            await CloudSession.shared.leaveAll()
            for live in sessions where live !== failed {
                CloudSession.shared.uploadCover(notebookId: live.notebookId, reason: "leave")
            }
        }
        reloadingTabId = nil
        reloadFallbackId = nil
        openToken += 1
        for loaded in loadedTabs.values {
            loaded.evicting = false
            loaded.session.onTabChange = nil
            loaded.controller?.releaseHeavyMemory()
            loaded.controller = nil
        }
        loadedTabs.removeAll()
        tabState.clearAll()
        session = nil
        restoredPDF = nil
        restoredBanner = nil
        tabRenderRevision += 1
        route = .library
        openingText = nil
        if let failed {
            // Its edits stay in memory (writing to the old space) until Try again, Share a copy or Discard.
            showSaveFailed(.saveOnly, session: failed)
        }
        return failed == nil
    }

    // MARK: - Open & create notebooks

    @MainActor
    private func makeBlank(style: BlankPaperStyle, orientation: PageOrientation) async {
        prepareNewTab()
        createAndOpen(blankDocument(style: style, orientation: orientation), title: "Untitled")
    }

    /// Issue #14 (web #30): one plain page marked by a `Whiteboard` layer that grows as you pan.
    /// Opens in a new tab, like a new blank notebook.
    @MainActor
    private func makeWhiteboard() async {
        prepareNewTab()
        createAndOpen(whiteboardDocument(), title: "Whiteboard")
    }

    /// A new notebook opens beside the others: keep the active tab's viewport and start its save.
    @MainActor
    private func prepareNewTab() {
        captureActiveViewport()
        kickLocalSaveOnActive()
        abandonReload()
    }

    /// Writes a new local notebook for `document` and opens it.
    @MainActor
    private func createAndOpen(_ document: XoppDocument, title: String) {
        let pageCount = document.pages.count
        let id = LocalLayout.newNotebookId()
        let token = beginOpening("Opening…")
        let store = LocalStore.directory.pinned()
        // Nothing else holds the new document until it is back on the main queue.
        let carried = MainThreadValue(document)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let now = LocalLayout.timestamp()
                let meta = LocalNotebookMeta(
                    id: id,
                    title: title,
                    pageCount: pageCount,
                    createdAt: now,
                    updatedAt: now,
                    hasBackground: false,
                    missingPdf: nil
                )
                let notebook: MainThreadValue<KallioNotebook>
                do {
                    notebook = MainThreadValue(try KallioLibrary.create(
                        id: id, in: store, document: carried.value, title: title
                    ))
                    try store.writeMeta(meta)
                } catch {
                    store.removeNotebook(id)
                    throw error
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: carried.value,
                        history: History(),
                        title: title,
                        saved: true,
                        store: store,
                        notebook: notebook.value
                    )
                    LocalStore.rememberOpen(id)
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    @MainActor
    private func openNotebook(_ id: String) async {
        if tabState.contains(id) {
            // Never open a notebook twice: go to its tab.
            selectTab(id, fromLibrary: true)
            return
        }
        captureActiveViewport()
        kickLocalSaveOnActive()
        abandonReload()
        if fileIsOnDisk(id) {
            openExisting(id, fromLibrary: true, viewport: nil)
            return
        }
        await downloadAndOpenTab(id, viewport: nil, fromLibrary: true)
    }

    @MainActor
    private func downloadAndOpenTab(_ id: String, viewport: TabViewport?, fromLibrary: Bool) async {
        guard let cloud = libraryCloudStore() else {
            reloadFailed(id)
            fail(LocalStoreError.unreadable, title: "Couldn’t open the notebook")
            return
        }
        let token = beginOpening("Downloading…")
        let directory = LocalStore.directory.pinned()
        let instant = cloud is InMemoryStore
        Task { @MainActor in
            if instant {
                // The preview store has no network. Hold "Downloading…" long enough to be
                // seen (and for a UI test's tap to finish waiting for idle before it looks).
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
            guard self.openToken == token else { return }
            self.downloadCloudNotebook(id, token: token, cloud: cloud, directory: directory, viewport: viewport, fromLibrary: fromLibrary)
        }
    }

    private func downloadCloudNotebook(
        _ id: String,
        token: Int,
        cloud: NotebookDirectory,
        directory: LocalDirectory,
        viewport: TabViewport?,
        fromLibrary: Bool
    ) {
        let openTabIds = Set(tabState.tabs.map(\.id))
        SyncEngine.shared.queue.async { [weak self] in
            do {
                guard let meta = try cloud.getNotebook(id: id) else {
                    throw LocalStoreError.unreadable
                }
                _ = try NotebookDownloader.download(
                    meta: meta,
                    store: cloud,
                    directory: directory,
                    protecting: id,
                    alsoProtecting: openTabIds
                ) { sent, expected in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        if expected > 0 {
                            self.openingText = "Downloading… \(sent) / \(expected)"
                        } else {
                            self.openingText = "Downloading…"
                        }
                    }
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = "Opening…"
                    self.openExisting(id, fromLibrary: fromLibrary, viewport: viewport)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    if self.reloadingTabId == id {
                        self.reloadFailed(id)
                    } else if self.session == nil {
                        self.route = .library
                    }
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    private func openExisting(_ id: String, fromLibrary: Bool, viewport: TabViewport?) {
        let token = beginOpening("Opening…")
        let store = LocalStore.directory.pinned()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                // Converts a `.xopp` notebook first, before any session can edit it.
                let opened = try KallioLibrary.open(id: id, in: store)
                let document = opened.document
                let meta = try? store.readMeta(id: id)
                let pdfFile: URL? = store.hasBackground(id: id) ? store.fileURL(id: id, name: LocalNotebookName.background) : nil
                var handle: PdfDocumentHandle?
                var locked = false
                if let pdfFile {
                    do {
                        handle = try PdfDocumentHandle(url: pdfFile)
                        if meta?.pdfHash == nil, let hash = try? PdfHash.sha256Hex(url: pdfFile) {
                            LocalStore.recordPdfHash(hash, for: id)
                        }
                    } catch PdfOpenError.locked {
                        locked = true
                    } catch {
                        handle = nil
                    }
                }
                let banner = opened.banner ?? (locked ? "This PDF is password protected." : nil)
                let missing = handle == nil && !locked
                    ? PdfLookup.resolve(document, bag: PdfAssetBag()).missingName
                    : nil
                let notebook = opened.notebook.map(MainThreadValue.init)
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: document,
                        history: History(),
                        title: meta?.title ?? "Notebook",
                        missingPdf: missing,
                        saved: true,
                        store: store,
                        notebook: notebook?.value
                    )
                    Task { @MainActor in
                        await self.present(session, fromLibrary: fromLibrary, pdf: handle, banner: banner, viewport: viewport)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    if self.reloadingTabId == id {
                        self.reloadFailed(id)
                    } else if self.session == nil {
                        self.route = .library
                    }
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    @MainActor
    private func importXournalFiles(_ urls: [URL]) async {
        if let kallio = urls.first(where: { $0.pathExtension.lowercased() == "kallio" }) {
            await importKallio(kallio)
            return
        }
        let picked = PdfLookup.pickFiles(urls)
        if let notebookURL = picked.notebook {
            await importXopp(notebookURL, pickedPdfs: picked.pdfs)
            return
        }
        if let pdf = picked.pdfs.last {
            await importPDF(pdf, displayName: pdf.lastPathComponent)
            return
        }
        alertKind = .message
        alertTitle = "Couldn’t open the file"
        alertMessage = "That file can't be opened here. Choose a PDF to start a notebook."
    }

    /// A `.kallio` sent by another app, picked in Files or dropped: checked, copied into a notebook
    /// folder of its own (the file that came in is never written), then opened like any notebook.
    /// A file whose notebook id is already in the library becomes a copy with a new id and title.
    @MainActor
    private func importKallio(_ url: URL) async {
        captureActiveViewport()
        kickLocalSaveOnActive()
        abandonReload()
        let token = beginOpening("Opening…")
        let scoped = url.startAccessingSecurityScopedResource()
        let store = LocalStore.directory.pinned()
        let takenIds = Set(notebooks.map(\.id))
        let takenTitles = Set(notebooks.map(\.title))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var created: String?
            do {
                try LocalStore.prepareToRead(url)
                let source = try Self.openKallioForImport(url)
                let name = Self.kallioTitle(source.title, url: url)
                let fm = FileManager.default
                let prepared = try store.writer.sync {
                    () -> (id: String, isCopy: Bool, title: String, dest: URL, writing: URL) in
                    var id = takenIds.contains(source.notebookId) ? LocalLayout.newNotebookId() : source.notebookId
                    let firstFolder = store.fileURL(id: id, name: LocalNotebookName.kallio)?.deletingLastPathComponent()
                    if firstFolder.map({ fm.fileExists(atPath: $0.path) }) ?? true {
                        // A folder we did not list (or an id we cannot use): this is a copy after all.
                        id = LocalLayout.newNotebookId()
                    }
                    let isCopy = id != source.notebookId
                    let title = isCopy ? duplicateTitle(name, taken: takenTitles) : name
                    guard let dest = store.fileURL(id: id, name: LocalNotebookName.kallio),
                          let writing = store.fileURL(id: id, name: LocalNotebookName.kallioWriting) else {
                        throw LocalStoreError.badId
                    }
                    try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? fm.removeItem(at: writing)
                    return (id, isCopy, title, dest, writing)
                }
                let id = prepared.id
                let title = prepared.title
                created = id
                if prepared.isCopy {
                    // Its own notebook: every entry kept, new manifest id and title (spec §3.1, §7).
                    try source.writeCompactCopy(to: prepared.writing, notebookId: id, title: title)
                } else {
                    // The whole file as it came, unknown entries included.
                    try fm.copyItem(at: url, to: prepared.writing)
                }
                let now = LocalLayout.timestamp()
                try store.writer.sync {
                    try fm.moveItem(at: prepared.writing, to: prepared.dest)
                    try store.writeMeta(LocalNotebookMeta(
                        id: id,
                        title: title,
                        pageCount: source.document.pages.count,
                        createdAt: now,
                        updatedAt: now,
                        hasBackground: false,
                        missingPdf: nil
                    ))
                }
                // Extracts the PDF working copy, writes its hash and names the notices (card 105 rule 3).
                let opened = try KallioLibrary.open(id: id, in: store)
                LocalStore.deleteImportedCopy(url)
                let pdfFile = store.hasBackground(id: id)
                    ? store.fileURL(id: id, name: LocalNotebookName.background)
                    : nil
                var handle: PdfDocumentHandle?
                if let pdfFile {
                    handle = try? PdfDocumentHandle(url: pdfFile)
                }
                let missing = handle == nil ? PdfLookup.resolve(opened.document, bag: PdfAssetBag()).missingName : nil
                let notebook = opened.notebook.map(MainThreadValue.init)
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: opened.document,
                        history: History(),
                        title: title,
                        missingPdf: missing,
                        saved: true,
                        store: store,
                        notebook: notebook?.value
                    )
                    LocalStore.rememberOpen(id)
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true, pdf: handle, banner: opened.banner)
                    }
                }
            } catch {
                if let created {
                    store.writer.sync { store.removeNotebook(created) }
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    /// `KallioNotebook.open`, with the sentences of card 105 rule 3 and spec §8 for a file that will not open.
    private static func openKallioForImport(_ url: URL) throws -> KallioNotebook {
        do {
            return try KallioNotebook.open(url)
        } catch KallioOpenError.notKallio {
            throw LocalStoreError.refused(KallioLibrary.notKallioMessage)
        } catch KallioOpenError.tooNew {
            throw LocalStoreError.refused(KallioLibrary.tooNewMessage)
        } catch {
            throw LocalStoreError.refused(KallioLibrary.damagedMessage)
        }
    }

    /// The notebook's own title, or its file name when the manifest has none.
    private static func kallioTitle(_ title: String, url: URL) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let name = url.deletingPathExtension().lastPathComponent
        return name.isEmpty ? "Notebook" : name
    }

    @MainActor
    private func importXopp(_ url: URL, pickedPdfs: [URL] = []) async {
        captureActiveViewport()
        kickLocalSaveOnActive()
        abandonReload()
        let token = beginOpening("Opening…")
        let scoped = url.startAccessingSecurityScopedResource()
        let scopedPdfs = pickedPdfs.map { ($0, $0.startAccessingSecurityScopedResource()) }
        let id = LocalLayout.newNotebookId()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
                for (pdfURL, accessed) in scopedPdfs where accessed {
                    pdfURL.stopAccessingSecurityScopedResource()
                }
            }
            do {
                try LocalStore.prepareToRead(url)
                let data = try Data(contentsOf: url)
                let document = try read(data: data)
                _ = document.saver.xml(document)
                let title = titleFromFilename(url.lastPathComponent)
                let reference = Self.pdfReference(document)
                var missing: String?
                var sidecar: URL?

                switch PdfLookup.matchPickedPdf(for: document, pickedPdfs: pickedPdfs) {
                case .noneNeeded:
                    missing = nil
                    sidecar = nil
                case .matched(let matchedURL, let expectedName):
                    sidecar = matchedURL
                    missing = expectedName
                case .missing(let expectedName):
                    missing = expectedName
                    if let reference,
                       let beside = PdfLookup.fileURL(beside: url, filename: reference.filename, domain: reference.domain) {
                        sidecar = beside
                    }
                }

                if let candidate = sidecar {
                    let extra = (try? candidate.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                    try LocalStore.prepareToRead(url, extraBytes: extra)
                }

                var handle: PdfDocumentHandle?
                var pdfHash: String?
                if let candidate = sidecar {
                    do {
                        _ = try LocalStore.stagePDF(candidate, notebook: id)
                        let stored = try LocalStore.commitStagedPDF(id)
                        handle = try PdfDocumentHandle(url: stored)
                        pdfHash = try? PdfHash.sha256Hex(url: stored)
                        missing = nil
                    } catch {
                        LocalStore.discardStagedPDF(id)
                        handle = nil
                    }
                }
                let now = LocalLayout.timestamp()
                let meta = LocalNotebookMeta(
                    id: id,
                    title: title,
                    pageCount: document.pages.count,
                    createdAt: now,
                    updatedAt: now,
                    hasBackground: handle != nil,
                    missingPdf: handle == nil ? missing : nil,
                    pdfHash: pdfHash
                )
                let store = LocalStore.directory.pinned()
                var notebook: MainThreadValue<KallioNotebook>?
                do {
                    notebook = MainThreadValue(try KallioLibrary.create(
                        id: id,
                        in: store,
                        document: document,
                        title: title,
                        pdfName: reference?.name
                    ))
                    try store.writeMeta(meta)
                } catch {
                    // Keep the file as it came; it is converted when it is next opened.
                    NSLog("kallio-import-kept-xopp %@ %@", id, String(describing: error))
                    if let url = store.fileURL(id: id, name: LocalNotebookName.kallio) {
                        try? FileManager.default.removeItem(at: url)
                    }
                    notebook = nil
                    try store.storeNotebook(meta, xopp: data)
                }

                LocalStore.deleteImportedCopy(url)
                for pdfURL in pickedPdfs {
                    LocalStore.deleteImportedCopy(pdfURL)
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: id,
                        document: document,
                        history: History(),
                        title: title,
                        missingPdf: handle == nil ? missing : nil,
                        saved: true,
                        store: store,
                        notebook: notebook?.value
                    )
                    LocalStore.rememberOpen(id)
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true, pdf: handle, banner: nil)
                    }
                }
            } catch {
                LocalStore.removeNotebook(id)
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the notebook")
                }
            }
        }
    }

    /// Photo files fetched one at a time by `PhotoNotebookController`. The PDF is streamed to disk
    /// photo by photo, then the files and their folder are deleted.
    @MainActor
    private func importPhotoFiles(_ files: [URL], names: [String?], title: String, folder: URL) async {
        let photos = photoImporter
        prepareNewTab()
        let initial = files.count == 1 ? "Preparing your photo…" : "Preparing photo 1 of \(files.count)…"
        let token = beginOpening(initial)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(LocalLayout.newNotebookId())-\(title).pdf")
            defer {
                try? FileManager.default.removeItem(at: temp)
                try? FileManager.default.removeItem(at: folder)
                DispatchQueue.main.async { photos.endImport() }
            }
            do {
                try PhotosPdfBuilder.writePDF(photoCount: files.count, to: temp, imageFile: { files[$0] }) { index, count in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        self.openingText = count == 1 ? "Preparing your photo…" : "Preparing photo \(index) of \(count)…"
                    }
                }
                let opened = try LocalStore.createFromPDF(source: temp, displayName: "\(title).pdf", title: title) { index, count in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        self.openingText = "Preparing page \(index) of \(count)…"
                    }
                }
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: opened.id,
                        document: opened.document,
                        history: History(),
                        title: title,
                        saved: true,
                        notebook: opened.notebook
                    )
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true, pdf: opened.handle, banner: nil)
                    }
                }
            } catch PhotosPdfError.unreadableImage(let index) {
                let rawName = names.indices.contains(index) ? names[index]?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                let message = (rawName?.isEmpty == false)
                    ? "Could not read “\(rawName!)”. Choose a photo saved as JPEG or PNG."
                    : "Could not make a notebook from those photos."
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.alertKind = .message
                    self.alertTitle = "Couldn’t create notebook"
                    self.alertMessage = message
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.alertKind = .message
                    self.alertTitle = "Couldn’t create notebook"
                    self.alertMessage = "Could not make a notebook from those photos."
                }
            }
        }
    }

    @MainActor
    private func importPDF(
        _ url: URL,
        displayName: String,
        forceFresh: Bool = false,
        precomputedHash: String? = nil
    ) async {
        captureActiveViewport()
        kickLocalSaveOnActive()
        abandonReload()
        let token = beginOpening(forceFresh ? "Opening the PDF…" : "Checking your notebooks…")
        let scoped = url.startAccessingSecurityScopedResource()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                try LocalStore.prepareToRead(
                    url,
                    tooLarge: "That PDF is too large to open on this iPad."
                )
                let hash = precomputedHash ?? (try? PdfHash.sha256Hex(url: url))
                if !forceFresh, let hash,
                   let existing = PdfHash.findExisting(hash: hash, in: LocalStore.list()) {
                    let staged = FileManager.default.temporaryDirectory
                        .appendingPathComponent("\(LocalLayout.newNotebookId())-\(displayName)")
                    if FileManager.default.fileExists(atPath: staged.path) {
                        try? FileManager.default.removeItem(at: staged)
                    }
                    try FileManager.default.copyItem(at: url, to: staged)
                    LocalStore.deleteImportedCopy(url)
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else {
                            try? FileManager.default.removeItem(at: staged)
                            return
                        }
                        self.openingText = nil
                        self.pendingSamePdf = PendingSamePdf(
                            existingId: existing.id,
                            existingTitle: existing.title,
                            stagedURL: staged,
                            displayName: displayName,
                            hash: hash
                        )
                    }
                    return
                }
                let opened = try LocalStore.createFromPDF(source: url, displayName: displayName, pdfHash: hash) { index, count in
                    DispatchQueue.main.async {
                        guard let self, self.openToken == token else { return }
                        self.openingText = "Preparing page \(index) of \(count)…"
                    }
                }
                LocalStore.deleteImportedCopy(url)
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    let session = DocumentSession(
                        notebookId: opened.id,
                        document: opened.document,
                        history: History(),
                        title: opened.title,
                        saved: true,
                        notebook: opened.notebook
                    )
                    Task { @MainActor in
                        await self.present(session, fromLibrary: true, pdf: opened.handle, banner: nil)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.openToken == token else { return }
                    self.openingText = nil
                    self.fail(error, title: "Couldn’t open the PDF")
                }
            }
        }
    }

    @MainActor
    private func present(
        _ session: DocumentSession,
        fromLibrary: Bool,
        pdf: PdfDocumentHandle? = nil,
        banner: String? = nil,
        viewport: TabViewport? = nil
    ) async {
        if let old = self.session, old !== session {
            captureActiveViewport()
            if old.dirty {
                old.save()
            }
        }

        let id = session.notebookId
        abandonReload(except: id)
        if reloadingTabId == id {
            reloadingTabId = nil
            reloadFallbackId = nil
        }
        if let existing = loadedTabs[id], existing.session !== session {
            // Already in memory (it may hold edits the copy just read from disk lacks): keep that one
            // and make sure the fresh copy never writes.
            session.stopWriting()
            openingText = nil
            focusTab(id, enterEditor: true, fromLibrary: fromLibrary)
            return
        }
        let outcome = tabState.open(id: id, title: session.title, viewport: viewport)
        session.onTabChange = { [weak self, weak session] in
            guard let self, let session else { return }
            // Reading first: a write to the observed tab state re-renders the tab bar, and every stroke reports here.
            guard self.tabState.record(for: session.notebookId)?.dirty != session.dirty else { return }
            self.tabState.updateDirty(id: session.notebookId, dirty: session.dirty)
        }
        let loaded = LoadedTab(
            id: id,
            session: session,
            initialPdf: pdf,
            initialBanner: banner,
            initialViewport: viewport ?? tabState.record(for: id)?.viewport
        )
        loadedTabs[id] = loaded
        evictTabs(outcome.evictedIds)

        restoredPDF = nil
        restoredBanner = nil
        self.session = session
        CloudSession.shared.prepare(
            ownerId: LocalStore.directory.spaceId == LibrarySpace.local ? nil : LocalStore.directory.spaceId,
            preview: PreviewLibrary.isOn
        )
        CloudSession.shared.attach(session, pdfName: Self.pdfReference(session.document)?.name)
        LocalStore.rememberOpen(id)

        let stamp = LocalLayout.timestamp()
        let directory = LocalStore.directory.pinned()
        let cloud = libraryCloudStore()
        directory.writer.async {
            guard var meta = try? directory.readMeta(id: id) else { return }
            meta.lastOpenedAt = stamp
            try? directory.writeMeta(meta)
            guard let cloudId = meta.cloudId, (meta.baseVersion ?? 0) >= 1, let cloud else { return }
            SyncEngine.shared.queue.async {
                _ = try? cloud.patchMeta(id: cloudId, patch: NotebookLibraryPatch(openedAt: .set(stamp)))
            }
        }
        if let meta = try? LocalStore.directory.readMeta(id: id),
           meta.pageCount != session.document.pages.count || meta.missingPdf != session.missingPdf {
            session.refreshListing()
        }
        if LocalStore.thumbnailURL(id: id) == nil {
            session.scheduleCover(force: true)
        }
        tabRenderRevision += 1
        route = .editor(fromLibrary: fromLibrary)
        openingText = nil
        notebooks = LocalStore.list()
        persistTabs()
    }

    @MainActor
    private func requireSave(_ retry: PendingLeave) async -> Bool {
        guard let session else { return true }
        openingText = "Saving…"
        let ok = await session.saveAndWait()
        if !ok {
            openingText = nil
            showSaveFailed(retry, session: session)
            return false
        }
        openingText = nil
        return true
    }

    private func showSaveFailed(_ retry: PendingLeave, session target: DocumentSession? = nil) {
        pendingLeave = retry
        failedSession = target ?? session
        alertKind = .saveFailed
        alertTitle = "Couldn’t save this notebook"
        let detail = failedSession?.lastError ?? "Could not save this notebook."
        alertMessage = detail + " Free up space on this iPad, then try again."
    }

    private func beginOpening(_ text: String) -> Int {
        openToken += 1
        openingText = text
        return openToken
    }

    private func fail(_ error: Error, title: String) {
        alertKind = .message
        alertTitle = title
        if let format = error as? XoppFormatError {
            alertMessage = format.message
        } else if let pdf = error as? PdfOpenError, pdf == .locked {
            alertMessage = "This PDF is password protected."
        } else if let local = error as? LocalStoreError {
            switch local {
            case .locked:
                alertMessage = "This PDF is password protected."
            case .refused(let message):
                alertMessage = message
            default:
                alertMessage = Self.openFailureCopy(title)
            }
        } else {
            alertMessage = Self.openFailureCopy(title)
        }
    }

    /// The same sentences as the web banners for a file or a notebook that would not open.
    private static func openFailureCopy(_ title: String) -> String {
        let lower = title.lowercased()
        if lower.contains("open"), lower.contains("notebook") {
            return "Could not open that notebook."
        }
        return "Could not open that file."
    }

    private func copyDropPreservingFilename(from sourceURL: URL) -> URL? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Drop-\(LocalLayout.newNotebookId())", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent(sourceURL.lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: sourceURL, to: dest)
            return dest
        } catch {
            return nil
        }
    }

    private func loadDroppedFileURL(_ provider: NSItemProvider, completion: @escaping (URL?) -> Void) {
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
            let url: URL?
            if let item = item as? URL {
                url = item
            } else if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else {
                url = nil
            }
            guard let self, let url else {
                completion(nil)
                return
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            let coordinator = NSFileCoordinator()
            var coordinationError: NSError?
            var copied: URL?
            coordinator.coordinate(readingItemAt: url, options: [.withoutChanges], error: &coordinationError) { readURL in
                copied = self.copyDropPreservingFilename(from: readURL)
            }
            completion(copied)
        }
    }

    private func loadDroppedRepresentation(
        _ provider: NSItemProvider,
        type: String,
        completion: @escaping (URL?) -> Void
    ) {
        provider.loadFileRepresentation(forTypeIdentifier: type) { [weak self] url, _ in
            guard let self, let url else {
                completion(nil)
                return
            }
            completion(self.copyDropPreservingFilename(from: url))
        }
    }

    private struct PDFReference {
        var filename: String?
        var domain: String?
        var name: String
    }

    private static func pdfReference(_ document: XoppDocument) -> PDFReference? {
        for page in document.pages {
            guard case .pdf(_, let filename, let domain) = page.background else { continue }
            let name = filename.map { PdfLookup.basename($0) } ?? "background.pdf"
            return PDFReference(filename: filename, domain: domain, name: name)
        }
        return nil
    }

    private func fileIsOnDisk(_ id: String) -> Bool {
        LocalStore.directory.documentKind(id: id) != nil
    }

    @MainActor
    private func libraryCloudStore() -> NotebookDirectory? {
        if PreviewLibrary.isOn { return PreviewCloud.store }
        if LocalStore.directory.spaceId != LibrarySpace.local { return AccessStore.shared.directory }
        return nil
    }

    private static func launchValue(_ args: [String], _ flag: String) -> String? {
        guard let index = args.firstIndex(of: flag), args.index(after: index) < args.endIndex else {
            return nil
        }
        return args[args.index(after: index)]
    }

    #if DEBUG || XW_TEST_HOOKS
    /// Deterministic fixture files for UI testing "Import from Xournal++" without a system picker.
    private static func uiTestXournalImportFiles(mode: String) -> [URL] {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("xw-import-\(UUID().uuidString.lowercased())", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        if mode == "blank" {
            if let doc = Bundle.main.url(forResource: "doc", withExtension: "xopp") {
                return [doc]
            }
            return []
        }
        let pdfPages: [(width: Double, height: Double)] = mode == "missing-mismatch"
            ? [(width: 220, height: 100), (width: 220, height: 140)]
            : [(width: 220, height: 100), (width: 220, height: 140), (width: 220, height: 160)]
        let doc = documentFromPdf(filename: "three-pages.pdf", pages: pdfPages)
        let stroke = Stroke(
            tool: "pen",
            color: Rgba(r: 220, g: 30, b: 30),
            width: 2,
            points: [StrokePoint(x: 20, y: 30, z: -1), StrokePoint(x: 120, y: 30, z: -1)]
        )
        _ = try? insertStroke(doc, pageIndex: 0, stroke: stroke)
        let xoppURL = tmp.appendingPathComponent("Worksheet.xopp")
        if let bytes = try? write(doc) {
            try? bytes.write(to: xoppURL)
        }
        if mode == "paired",
           let bundled = Bundle.main.url(forResource: "three-pages", withExtension: "pdf") {
            let pdfCopy = tmp.appendingPathComponent("three-pages.pdf")
            try? FileManager.default.copyItem(at: bundled, to: pdfCopy)
            return [xoppURL, pdfCopy]
        }
        return [xoppURL]
    }
    #endif

    func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard var controller = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else { return nil }
        while let presented = controller.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        return controller
    }
}

/// `AppModel` lives on the main thread. Background work captures it (weakly) only to hop back to
/// the main queue before touching it, so passing the reference across is safe (#80).
extension AppModel: @unchecked Sendable {}

/// A main-thread value carried through a background hop without being touched there (#80).
struct MainThreadValue<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

/// "Save a copy": one `<title>.kallio` file in a share folder, never the library's own file.
enum KallioShare {
    static func fileName(_ title: String) -> String {
        ShareFileName.sanitized(title) + ".kallio"
    }

    /// Writes the copy and returns the file to share. Run it on `store.writer` (a session may be
    /// saving) or off the main thread for a notebook no session holds. `xopp`/`pdf`, when given,
    /// are the bytes of a notebook that is only in the cloud; the copy is then built from them.
    /// Set `newId` for "Save a copy" (spec §3.1); leave false when sharing/moving the same notebook.
    @discardableResult
    static func copy(
        id: String,
        title: String,
        in store: LocalDirectory,
        folder: URL,
        xopp: Data? = nil,
        pdf: Data? = nil,
        newId: Bool = false
    ) throws -> URL {
        let destination = folder.appendingPathComponent(fileName(title))
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        if xopp == nil,
           let url = store.fileURL(id: id, name: LocalNotebookName.kallio),
           fm.fileExists(atPath: url.path) {
            // Compacted: no dead bytes, so no deleted ink travels with it (spec §5.4).
            let notebookId = newId ? LocalLayout.newNotebookId() : nil
            try KallioNotebook.open(url).writeCompactCopy(to: destination, notebookId: notebookId)
            return destination
        }
        // A `.xopp` notebook, or one only in the cloud: build the `.kallio` from its bytes.
        let source = try xopp ?? store.readDocument(id: id)
        let document = try read(data: source)
        var pdfURL: URL?
        if let pdf {
            let file = folder.appendingPathComponent("background.pdf")
            try pdf.write(to: file)
            pdfURL = file
        } else if let background = store.fileURL(id: id, name: LocalNotebookName.background),
                  fm.fileExists(atPath: background.path) {
            pdfURL = background
        }
        let targetId = newId ? nil : (UUID(uuidString: id) == nil ? nil : id.lowercased())
        _ = try KallioNotebook.create(
            at: destination,
            from: document,
            notebookId: targetId,
            input: KallioSaveInput(title: title, pdf: pdfURL, generator: KallioLibrary.generator)
        )
        if pdf != nil {
            try? fm.removeItem(at: folder.appendingPathComponent("background.pdf"))
        }
        return destination
    }
}
