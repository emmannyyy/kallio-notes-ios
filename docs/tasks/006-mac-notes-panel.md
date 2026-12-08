# 006 — Mac Notes panel (the Mac library)

Phase 9, Lead M. Needs card 002 merged (it adds `KallioMac`, `NotebookDocument`, `EditorWindowController` with an
empty, collapsed `notesItem`). This card fills that sidebar with the **Notes panel**: a real folder on disk shown as
a tree of folders and notebooks, where the user creates, opens, renames, moves and deletes notebooks and folders.
This is the desktop form of the library (UI_SPEC §7 "Desktop", §9 "Desktop", §11.4): local files only, real
folders, the OS Trash.

> **The "Amendments" section at the end of this card overrides any rule above that it contradicts.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, `kallio-qa/UI_SPEC.md` and
  public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows`
  forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or
  `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone (path in the task message). Branch from `origin/master`.
- Every build and test goes through the queue, in the foreground:
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>`. DerivedData only under
  `/Volumes/Regular Files/Repos/kallio-qa/tmp/` (path in the task message).
- Never hand-edit `Xournal.xcodeproj`; `project.yml` + `xcodegen generate`.
- Don't add, change or discuss licence files. Never commit secrets. Commit only your paths. No `git stash`.
- End every commit message with the trailer line given in the task message.
- Quit the app after every run inside the same queued command. Leave nothing running.

## Files
| File | What |
|---|---|
| `Mac/Sidebar/NotesLibrary.swift` | file-system model, no AppKit views (tested) |
| `Mac/Sidebar/NotesItem.swift` | one row: folder or notebook |
| `Mac/Sidebar/NotesPanelViewController.swift` | `NSOutlineView` UI, first-run card, `+` menu, context menu |
| `Mac/Sidebar/NotesFolderWatcher.swift` | FSEvents watcher that calls back on the main thread |
| `Mac/Document/EditorWindowController.swift` | use the panel as `notesItem`'s view controller; `toggleNotesPanel(_:)` |
| `MacTests/NotesLibraryTests.swift` | unit tests |

## Types and signatures
```swift
// Mac/Sidebar/NotesItem.swift
struct NotesItem: Hashable {
    enum Kind: Hashable { case folder, notebook }
    let url: URL            // standardized file URL
    let kind: Kind
    var name: String        // folder name, or the file name without its extension
}

// Mac/Sidebar/NotesLibrary.swift
import Foundation
import XoppCore
final class NotesLibrary {
    static let shared = NotesLibrary()
    static let rootKey = "kallio.mac.notesFolder"           // UserDefaults: root folder path
    static let notebookExtensions: Set<String> = ["xopp", "kallio"]
    static let defaultRoot: URL                              // ~/Documents/Kallio Notes
    static let didChange = Notification.Name("KallioNotesLibraryDidChange")
    private(set) var root: URL?                              // nil until the user picks one
    init(defaults: UserDefaults = .standard)
    func setRoot(_ url: URL, create: Bool) throws            // creates the folder when `create`, stores the path, posts didChange
    func children(of folder: URL) throws -> [NotesItem]
    func uniqueURL(in folder: URL, base: String, ext: String?) -> URL
    @discardableResult func createNotebook(in folder: URL, whiteboard: Bool) throws -> URL
    @discardableResult func createFolder(in folder: URL) throws -> URL
    @discardableResult func rename(_ item: NotesItem, to newName: String) throws -> URL
    @discardableResult func move(_ item: NotesItem, into folder: URL) throws -> URL
    func trash(_ item: NotesItem) throws
}
enum NotesError: Error, Equatable { case emptyName, invalidName, nameTaken, notInsideRoot, moveIntoSelf }

// Mac/Sidebar/NotesFolderWatcher.swift
final class NotesFolderWatcher {
    init(url: URL, onChange: @escaping () -> Void)   // FSEventStream, latency 0.3 s, file-level events, callback on main
    func stop()
}

// Mac/Sidebar/NotesPanelViewController.swift
final class NotesPanelViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    init(library: NotesLibrary = .shared)
}
```

## Behaviour
1. **Listing.** `children(of:)` returns the folder's direct children: sub-folders (not packages, not hidden) and
   files whose extension (lower-cased) is in `notebookExtensions`. Hidden files (name starts with `.`) and every
   other file are left out. Order: folders first, then notebooks; inside each group, `localizedStandardCompare` on
   `name` ("Week 2" before "Week 10"). A notebook's `name` drops its extension (`"Lecture 3.xopp"` → `"Lecture 3"`).
2. **Unique names.** `uniqueURL(in:base:ext:)` returns `folder/base.ext` if free, else `base 2.ext`, `base 3.ext`, …
   (first free; a space before the number). `ext == nil` is for folders (`New Folder`, `New Folder 2`). A name is
   "taken" when a file or folder with that name exists, compared case-insensitively (APFS default).
3. **Create notebook.** `createNotebook(in:whiteboard:)` writes `try XoppCore.write(blankLinedDocument())` (or
   `whiteboardDocument()` when `whiteboard`) atomically to `uniqueURL(in:, base: "Untitled", ext: "xopp")` (base
   `"Whiteboard"` for a whiteboard) and returns the URL. The panel then opens it with
   `NSDocumentController.shared.openDocument(withContentsOf: url, display: true)` and selects its row.
4. **Create folder.** `createFolder(in:)` makes `uniqueURL(in:, base: "New Folder", ext: nil)` and the panel starts
   editing its name in place.
5. **Rename.** `rename(_:to:)` trims whitespace. Empty → `.emptyName`. Contains `/` or `:` or starts with `.` →
   `.invalidName`. A notebook keeps its extension (`"Lecture 3"` → `Lecture 3.xopp`). Same name as now (exactly) →
   returns the old URL, no-op. Another item with that name (case-insensitive, not itself) → `.nameTaken`. A rename
   that only changes letter case is allowed. Uses `FileManager.moveItem`. An open `NotebookDocument` follows the
   move by itself (NSDocument is a file presenter); don't add code for that.
6. **Move.** `move(_:into:)` moves an item into another folder under the root. Target outside the root →
   `.notInsideRoot`. A folder into itself or its own descendant → `.moveIntoSelf`. A name clash in the target gets
   `uniqueURL` (`Lecture 3 2.xopp`). The panel supports this by drag and drop of rows onto folder rows and onto the
   empty area (= the root).
7. **Delete.** `trash(_:)` calls `FileManager.default.trashItem(at:resultingItemURL:)` (the OS Trash, so the
   user can put it back). Before trashing, the panel closes any open document whose `fileURL` is that file or is
   inside that folder (`document.close()`), and it asks first with an `NSAlert`: message `Move "<name>" to the
   Trash?`, informative text `You can put it back from the Trash in Finder.`, buttons `Move to Trash` (first,
   `hasDestructiveAction = true`) and `Cancel`.
8. **Root.** `root` is read from `UserDefaults[rootKey]` at init; if the stored folder no longer exists, `root` is
   nil. `setRoot(_:create:)` creates the folder (with intermediates) when `create` is true, stores the path, and
   posts `didChange`.
9. **First run** (root is nil): the panel shows a card instead of the tree, text exactly
   `Keep your notes in one folder on this computer. Kallio shows it here, so you can open and organise them.`, a
   primary button `Use Documents/Kallio Notes` (calls `setRoot(defaultRoot, create: true)`) and a secondary button
   `Choose Folder…` (`NSOpenPanel`, `canChooseDirectories = true`, `canChooseFiles = false`,
   `canCreateDirectories = true`, prompt `Use Folder`, then `setRoot(url, create: false)`).
10. **Tree.** View-based `NSOutlineView`, source-list style (`.sourceList`), one column, row height 28. Folder rows:
    folder icon (`NSImage(systemSymbolName: "folder", ...)` tinted `muted`) + name, expandable. Notebook rows:
    a page icon (`"doc"` symbol, `muted`) + name. The root itself is not a row; its children are the top level.
    Header above the tree: the root folder's name in semibold 13 pt, and a `+` button (`NSButton`, symbol `plus`,
    tooltip `New`) at its trailing edge. An empty root shows `Nothing here yet.` centred in `muted`.
11. **`+` menu** (and the same items at the top of the right-click menu on empty space or on a folder; the target
    folder is the clicked folder, else the root): `Blank notebook`, `Whiteboard`, `Notebook from a PDF…`
    (`NSOpenPanel` for PDFs, then `NSDocumentController.shared.openDocument(withContentsOf:display:)`), separator,
    `New folder`. Wording exactly as written (UI_SPEC §10).
12. **Row context menu** (on a notebook or folder row): `Open` (notebooks only), `Rename` (starts in-place editing),
    `Show in Finder` (`NSWorkspace.shared.activateFileViewerSelecting([url])`), separator, `Move to Trash`.
    For rows: also the `+` items from rule 11 when the row is a folder.
13. **Open.** Single click on a notebook row opens it (`openDocument(withContentsOf:display:true)`); if it is already
    open, AppKit brings its tab to the front. Return key on a selected row starts rename; ⌘⌫ trashes (with rule 7's
    alert).
14. **Live updates.** A `NotesFolderWatcher` on the root reloads the tree (keeping expanded folders and the selection
    by URL) when files change on disk, e.g. a notebook saved from a window or renamed in Finder. Every panel also
    reloads on `NotesLibrary.didChange`.
15. **Errors.** Any thrown error shows an `NSAlert` with a short message: `.nameTaken` → `"<name>" is already
    used here. Choose another name.`; `.emptyName` → `A name can't be empty.`; `.invalidName` → `Names can't
    contain "/" or ":" or start with ".".`; other errors → `localizedDescription`. A failed in-place rename puts the
    old name back.
16. **Panel chrome.** Background UI_SPEC `bar` (`#f7f8fa` / `#1f2430`), divider `line` (`#dfe3ea` / `#343b4c`),
    selection uses the system source-list highlight with the app accent. Text `ink`, secondary `muted`.
17. **Window integration.** `EditorWindowController` uses `NotesPanelViewController()` as `notesItem`'s view
    controller. The panel is visible by default; `toggleNotesPanel(_:)` (View → Show Notes ⌥⌘1, and the toolbar
    Notes button later) animates `notesItem.animator().isCollapsed.toggle()` and stores the state in UserDefaults
    `kallio.mac.notesVisible` (default true); new windows use the stored state. `validateMenuItem` sets the item's
    title to `Hide Notes` when visible, `Show Notes` when hidden.

## Tests (`MacTests/NotesLibraryTests.swift`, each in a fresh temp folder; `UserDefaults(suiteName:)` per test)
- listing: create `b.xopp`, `a.XOPP`, `Week 10.kallio`, `Week 2.xopp`, `notes.txt`, `.hidden.xopp`, folder `Zeta`,
  folder `alpha` → names `["alpha", "Zeta", "a", "b", "Week 2", "Week 10"]`, kinds folder, folder, then notebooks.
- `uniqueURL`: empty folder → `Untitled.xopp`; with `Untitled.xopp` → `Untitled 2.xopp`; with `untitled.xopp`
  only → `Untitled 2.xopp`; folders: `New Folder`, then `New Folder 2`.
- `createNotebook`: the file exists, `XoppCore.read(data:)` of it gives 1 page; a second call gives `Untitled 2.xopp`;
  `whiteboard: true` gives `Whiteboard.xopp`.
- `rename`: `"  Lecture 3 "` → `Lecture 3.xopp`; to `""` throws `.emptyName`; to `"a/b"` throws `.invalidName`;
  to an existing name throws `.nameTaken`; `Lecture 3` → `lecture 3` (case only) succeeds.
- `move`: notebook into folder `F` → `F/Lecture 3.xopp`; clash → `F/Lecture 3 2.xopp`; folder `F` into `F/G` throws
  `.moveIntoSelf`; into `/tmp` (outside root) throws `.notInsideRoot`.
- `trash`: the item no longer exists at its old URL.
- `setRoot(create: true)` on a missing path creates it and a new `NotesLibrary(defaults:)` with the same defaults
  reads it back; when that folder is deleted, a new library's `root` is nil.

## Build and test commands (through the queue; `H` and `DD` as in the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS'
   -derivedDataPath "$DD" -jobs 4 test -only-testing:KallioMacTests/NotesLibraryTests`
3. iPad build still passes: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal
   -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`

## Done means
All three commands pass; one PR titled `Mac: Notes panel (card 006)` whose body lists what works, the command
results, anything changed from the card and why, and ends with
`🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge it.

## Do not touch
`App/`, `AppUITests/`, `Packages/`, `Config/`, licence files, `Mac/Canvas/`, `Mac/Toolbar/`, `Mac/App/MainMenu.swift`
(the menu items already exist), `NotebookDocument.swift`. No cloud, no Recents/Favourites/in-app Trash (UI_SPEC §11.4).

## Amendments (card check, binding)
B1. **Outline items are objects.** `NSOutlineView` identifies items by object identity and does not retain them.
    Keep `struct NotesItem` for `NotesLibrary`, but in the panel wrap every row in a retained
    `private final class OutlineNode { let item: NotesItem; var children: [OutlineNode]?; weak var parent: OutlineNode? }`
    held in a dictionary keyed by URL, and pass only `OutlineNode`s to every `NSOutlineView` API.
B2. **Opening:** always `NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in … }`
    and show any error with rule 15's alert. `Notebook from a PDF…` uses `panel.allowedContentTypes = [.pdf]`
    (`import UniformTypeIdentifiers`).
B3. **Renames and moves go through file coordination** so open documents follow them (a plain
    `FileManager.moveItem` does NOT notify `NSDocument`): `NSFileCoordinator().coordinate(writingItemAt: old,
    options: .forMoving, writingItemAt: new, options: .forReplacing, error: &err) { a, b in
    coordinator.item(at: a, willMoveTo: b); try FileManager.default.moveItem(at: a, to: b);
    coordinator.item(at: a, didMoveTo: b) }` (rethrow errors from inside the block).
B4. **Trash order:** (1) show the alert; (2) only on `Move to Trash`: `let lib = self.library`, close the matching
    open documents, then `try lib.trash(item)`. Change the signature to
    `@discardableResult func trash(_ item: NotesItem) throws -> URL?` (returns `resultingItemURL`); the test removes
    that URL from the Trash in `addTeardownBlock`.
B5. **Paths:** compare URLs after `resolvingSymlinksInPath().standardizedFileURL`. "Inside" means equal, or the
    path starts with `base.path + "/"` (so `Math 2` is not inside `Math`). `move` into the item's own current
    parent is a no-op returning `item.url`. A case-only rename (`old.lowercased() == new.lowercased()`) never throws
    `.nameTaken`. "Taken" compares `lastPathComponent`s case-insensitively against the folder's contents. Folder
    names keep their dots (`Term 1.5` is a folder named `Term 1.5`; never strip or add an extension to a folder).
    `init(defaults:)` treats the stored root as present only if it exists AND is a directory.
B6. **Notifications:** post `didChange` with `object: self`; panels observe with `object: library`. Tests use
    `UserDefaults(suiteName: UUID().uuidString)` and `removePersistentDomain(forName:)` in teardown.
B7. **Watcher:** `FSEventStreamCreate` with flags `kFSEventStreamCreateFlagUseCFTypes |
    kFSEventStreamCreateFlagFileEvents`, latency 0.3, `FSEventStreamSetDispatchQueue(stream, .main)`,
    `FSEventStreamStart` in `init`; `stop()` is idempotent (`Stop`, `Invalidate`, `Release`, `stream = nil`) and
    `deinit` calls it. Pass `self` through the context with `Unmanaged.passUnretained`; that is safe because
    callbacks and `stop()` both run on the main queue. While a row is being edited, don't reload: remember a pending
    reload and do it when editing ends.
B8. **Outline setup:** `outlineView.outlineTableColumn = column`, `outlineView.headerView = nil`,
    `scrollView.drawsBackground = false`, `outlineView.backgroundColor = .clear`, with a `ColorFillView` (from
    card 002) in `bar` behind it. Single click opens via `outlineView.action` (check `clickedRow >= 0` and that the
    row is a notebook), never from `outlineViewSelectionDidChange`. In-place rename: set the row's
    `textField.isEditable = true`, make it first responder, finish in `controlTextDidEndEditing` (Escape or an error
    restores the old name), then `isEditable = false`. Subclass `NSOutlineView` (`NotesOutlineView`) and override
    `keyDown(with:)`: Return starts rename, ⌘⌫ trashes, everything else `super`.
B9. **Drag and drop:** `validateDrop` refuses drops on notebook rows, on the item itself or its descendants, and
    into the item's current parent; a drop on empty space becomes a drop into the root
    (`setDropItem(nil, dropChildIndex: NSOutlineViewDropOnItemIndex)`).
B10. **Window controller:** `EditorWindowController` conforms to `NSMenuItemValidation`; `@objc func
    toggleNotesPanel(_:)`; read the stored state with `UserDefaults.standard.object(forKey:
    "kallio.mac.notesVisible") as? Bool ?? true`; compute `let collapse = !notesItem.isCollapsed`, store
    `!collapse`, then `notesItem.animator().isCollapsed = collapse`.
B11. **Colours:** `ink` `#1b1f2a` / `#f4f6fb`, `muted` `#4f566a` / `#c5cada`, `bar` `#f7f8fa` / `#1f2430`,
    `line` `#dfe3ea` / `#343b4c`.
