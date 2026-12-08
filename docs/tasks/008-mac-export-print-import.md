# 008 — Mac export as PDF, print, share, Export for Xournal++, Import PDF / Xournal++

Phase 9, Lead M. Needs card 002 merged. Independent of the canvas: works from `NotebookDocument.model`. Adds the
document actions behind File → Export as PDF… (⇧⌘E), Print… (⌘P), the Share items (Share as PDF, Export for
Xournal++), File → Import PDF… and Import from Xournal++…, and an `export` number for the benchmark.

> Rules marked **(binding)** override anything else in the card.

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, `kallio-qa/UI_SPEC.md` and
  public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows`
  forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or
  `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone (path in the task message). Branch from `origin/master`.
- Every build, test and app run goes through the queue, in the foreground:
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>`. DerivedData only under
  `/Volumes/Regular Files/Repos/kallio-qa/tmp/` (path in the task message). Quit the app inside the same command.
- `project.yml` + `xcodegen generate`, never the `.xcodeproj`. No licence files, no secrets. Commit only your paths
  (`git add <paths>`), no `git stash`. End commits with the trailer in the task message.
- Don't touch `Mac/Canvas/`, `Mac/Toolbar/`, `Mac/Sidebar/`, `Packages/`, `App/` (another implementer works on the
  canvas at the same time).

## Files
| File | What |
|---|---|
| `Mac/Document/NotebookExport.swift` | pure-ish export functions (tested) |
| `Mac/Document/NotebookDocument+Export.swift` | the `@objc` actions on `NotebookDocument` |
| `Mac/Document/ExportProgress.swift` | a small sheet with a progress bar and a Cancel-less label |
| `Mac/App/KallioActions.swift` | add `@objc optional func shareAsPDF(_ sender: Any?)` and `@objc optional func exportForXournal(_ sender: Any?)` if they are not there yet |
| `Mac/App/AppDelegate.swift` | `importPDF(_:)`, `importXournal(_:)` |
| `MacTests/NotebookExportTests.swift` | tests |

## Types and signatures
```swift
// NotebookExport.swift
import Foundation
import XoppCore
import XoppRender

enum NotebookExport {
    /// A frozen copy of the model for background work: serialise on the main thread, parse the copy off it,
    /// so the user can keep editing while the export runs. (binding)
    static func snapshot(_ model: XoppDocument) throws -> Data                    // XoppCore.write(model)
    static func makePDF(snapshot: Data, pdfURL: URL?, onPage: ((Int, Int) -> Void)? = nil) throws -> Data
    static func xournalFile(snapshot: Data, title: String, pdfURL: URL?) throws -> ExportedFile
    /// "Lecture 3" -> "Lecture 3.pdf" via ExportNames.exportBaseName.
    static func pdfFileName(title: String) -> String
}

// NotebookDocument+Export.swift
extension NotebookDocument {
    /// The PDF this notebook draws on, if any: `PdfLookup.fileURL(beside: fileURL, filename:, domain:)` of the first
    /// PDF background when the notebook has a file, else `pdfSourceURL`.
    var backgroundPDFURL: URL? { get }
    @objc func exportPDF(_ sender: Any?)
    @objc func shareAsPDF(_ sender: Any?)
    @objc func exportForXournal(_ sender: Any?)
    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation
}
```

## Behaviour
1. **makePDF.** `let copy = try XoppCore.read(data: snapshot)`; open the background PDF with
   `try? PdfDocumentHandle(url: pdfURL)` when `pdfURL != nil`; assets = `PdfAssetBag()`; cache = `ImageCache()`;
   return `PdfExporter.makePDF(document: copy, pdf: handle, cache: cache, assets: assets, onPage: onPage)`. Empty
   data → throw `CocoaError(.fileWriteUnknown)`.
2. **xournalFile.** `XournalExport.buildXournalFile(document: try XoppCore.read(data: snapshot), title: title,
   assets: bag)` where `bag = PdfAssetBag(files: [pdfName: pdfBytes])` when `pdfURL` exists (`pdfName` =
   `pdfURL.lastPathComponent`, bytes read with `Data(contentsOf:)`), else an empty bag. The result is a `.zip`
   (notebook + its PDF) or a bare `.xopp` (no PDF), named by `XournalExport`.
3. **Export as PDF… (⇧⌘E).** `NSSavePanel` (`allowedContentTypes = [.pdf]`, name field =
   `pdfFileName(title: displayName)`, `canCreateDirectories = true`) as a sheet on the document window. On OK:
   take the snapshot on the main thread, show `ExportProgress` as a sheet with the text
   `Making your PDF… page N of M`, run `makePDF` on `DispatchQueue.global(qos: .userInitiated)`, write the file
   atomically, close the sheet. Errors: an `NSAlert` with `Could not export the PDF.` and the error's
   `localizedDescription` as informative text. The window stays usable for scrolling while it runs (the sheet
   blocks only that document's editing).
4. **Share as PDF.** Same PDF, written to a fresh folder in `FileManager.default.temporaryDirectory`
   (`kallio-share-<UUID>/<name>.pdf`), then `NSSharingServicePicker(items: [url])` shown relative to the sender's
   view when the sender is an `NSView` (else the window's content view, at its top-right corner). Delete the temp
   folder 10 minutes later (`DispatchQueue.main.asyncAfter`).
5. **Export for Xournal++.** `NSSavePanel` with the `ExportedFile.name` as the default name and
   `allowedContentTypes` from its extension (`.zip` → `.zip`; `.xopp` → `UTType("com.studyszn.xopp")!`); write
   `data` atomically. Same progress and error pattern (`Could not export for Xournal++.`).
6. **Print… (⌘P).** `printOperation(withSettings:)`: make the PDF synchronously from the snapshot (print is
   modal anyway), build `PDFDocument(data:)` (PDFKit), return
   `pdfDocument.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true)!` with
   `jobTitle = displayName`. AppKit's `printDocument(_:)` then shows the standard print panel. Wrong data → throw.
7. **Validation.** `validateUserInterfaceItem` (or `validateMenuItem`) on `NotebookDocument` enables all four
   actions whenever the document has at least one page.
8. **Import PDF…** (`AppDelegate.importPDF(_:)`): `NSOpenPanel` for `.pdf`, multiple selection allowed; each URL is
   opened with `NSDocumentController.shared.openDocument(withContentsOf:display:true) { … }` (card 002 already turns
   a PDF into a new notebook). **Import from Xournal++…** (`importXournal(_:)`): `NSOpenPanel` for
   `com.studyszn.xopp` files; open each the same way (it opens as a notebook; once the `.kallio` format lands, the
   first Save will ask where to save it as `.kallio`).
9. **Benchmark hook.** Add `static func benchmarkExport(_ model: XoppDocument) throws -> (ms: Double, bytes: Int)`
   to `NotebookExport` (snapshot + makePDF timing). The canvas card adds it to the bench JSON as `export_ms`.

## Tests (`MacTests/NotebookExportTests.swift`; fixtures `doc.xopp`, `three-pages.pdf` are already test resources)
- `snapshot` + `makePDF` of `doc.xopp`: data starts with `%PDF`, and `CGPDFDocument` of it has the same page count as
  the model.
- PDF import of `three-pages.pdf` → `makePDF(snapshot:pdfURL: <that pdf>)` → 3 pages, and page 1's media box equals
  the source PDF's page 1 size (±0.5 pt).
- `onPage` is called with `(1, N)` … `(N, N)` in order.
- `xournalFile` without a PDF → name ends with `.xopp`, data starts with the gzip magic `1f 8b`; with
  `three-pages.pdf` → name ends with `.zip`, data starts with `PK`.
- `pdfFileName(title: "Lecture 3")` → `"Lecture 3.pdf"`; `pdfFileName(title: "Lecture 3.xopp")` → `"Lecture 3.pdf"`.
- `printOperation(withSettings: [:])` on a 3-page PDF import returns an operation whose `printInfo` exists and whose
  view is non-nil (do not run it).
- Snapshot isolation: take a snapshot, then remove all pages from the live model, then `makePDF(snapshot:)` still
  has the original page count.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS'
   -derivedDataPath "$DD" -jobs 4 test -only-testing:KallioMacTests/NotebookExportTests`
3. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination
   'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`

## Done means
All commands pass; one PR `Mac: export, print, share, import (card 008)` listing what works and any change from the
card, ending with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Do not touch
See the shared rules. No new menu items (they exist). No licence files.

## Amendments (card check, binding; they override anything above)
D1. **Types.** For `.xopp` use `UTType(filenameExtension: "xopp") ?? .data`, never `UTType("com.studyszn.xopp")!`;
    `.zip` is `UTType.zip`. Import from Xournal++'s open panel allows `UTType.types(tag: "xopp", tagClass:
    .filenameExtension, conformingTo: nil) + UTType.types(tag: "xoj", ...)` (fallback
    `[UTType(filenameExtension: "xopp"), UTType(filenameExtension: "xoj")].compactMap { $0 }`),
    `allowsMultipleSelection = true`, `canChooseDirectories = false`.
D2. **AppDelegate:** `@objc func importPDF(_ sender: Any?)` and `@objc func importXournal(_ sender: Any?)`. In the
    `openDocument` completion, when `error != nil`, call `NSApp.presentError(error)` on the main thread.
D3. **Validation:** `override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool` on
    `NotebookDocument`: for `exportPDF(_:)`, `shareAsPDF(_:)`, `exportForXournal(_:)` and
    `NSDocument.printDocument(_:)` return `!model.pages.isEmpty`; everything else
    `return super.validateUserInterfaceItem(item)`.
D4. **Print:** `import PDFKit`. `let info = (printInfo.copy() as? NSPrintInfo) ?? NSPrintInfo.shared;
    info.dictionary().addEntries(from: printSettings)`; `guard let pdf = PDFDocument(data: data), let op =
    pdf.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else { throw
    CocoaError(.fileWriteUnknown) }`; `op.jobTitle = displayName`. Must not touch `windowForSheet`.
D5. **Export for Xournal++ order:** before the panel, on the main thread: `hasPDF =
    XournalExport.hasPdfBackground(model)`, `ext = hasPDF ? "zip" : "xopp"`, default name
    `"\(ExportNames.exportBaseName(displayName)).\(ext)"`, types per D1. On OK: snapshot (main), progress sheet in
    indeterminate mode (`Exporting for Xournal++…`), `xournalFile` on the background queue, write atomically.
D6. **PDF bag keys:** in `xournalFile`, read the PDF with `try? Data(contentsOf:)`; put the bytes into the bag under
    `pdfURL.lastPathComponent`, the first PDF background's stored `filename`, and `PdfLookup.basename(filename)`
    (like `XournalExport.buildNotebookCopy`). A missing PDF lets `XournalExport` throw its own `missingPdf` error.
D7. **backgroundPDFURL:** the first page whose background is a PDF with a non-empty `filename` (as
    `PdfLookup.findDocumentPdf` does). Found and `fileURL != nil` → `PdfLookup.fileURL(beside:filename:domain:) ??
    pdfSourceURL`; found and no `fileURL` → `pdfSourceURL`; no PDF page → `nil`.
D8. **Progress sheet:** `ExportProgress` has a determinate mode (`Making your PDF… page N of M`) and an indeterminate
    mode. `onPage` runs on the background queue: update the sheet only via `DispatchQueue.main.async`. Use
    `windowForSheet` (bail cleanly if nil). In the save panel's completion call `panel.orderOut(nil)` before
    beginning the progress sheet; end the progress sheet before showing an error alert. (A sheet blocks that
    window; that is fine. Ignore the earlier sentence about scrolling during export.)
D9. **Share as PDF:** runs like Export (progress sheet, same error alert). File name
    `NotebookExport.pdfFileName(title: displayName)` inside a new `kallio-share-<UUID>` folder. Anchor: the sender
    view if it is an `NSView` whose `window != nil`, else `windowForSheet?.contentView` with the rect
    `NSRect(x: bounds.maxX - 1, y: view.isFlipped ? 0 : bounds.maxY - 1, width: 1, height: 1)`,
    `preferredEdge: .minY`.
D10. `static func benchmarkExport(_ model: XoppDocument, pdfURL: URL? = nil) throws -> (ms: Double, bytes: Int)`.
D11. **`snapshot(_:)` runs on the main thread only** (`XoppCore.write` updates the writer cache and whiteboard sizes).
D12. **Tests:** run the snapshot-isolation test and the `onPage` order test on the 3-page PDF import (expect
    `[(1,3),(2,3),(3,3)]`; isolation: snapshot, then `model.pages.removeAll()`, export still has 3 pages). Print
    test: `op.view != nil`, `op.jobTitle == document.displayName`, and `printSettings: [.copies: 2]` shows up in
    `op.printInfo.dictionary()`.
D13. Don't edit `MainMenu.swift` (the File items exist; the toolbar's Share menu is card 005's job).
