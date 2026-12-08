# 104 — XoppDocument ⇄ `.kallio` bridge (XoppKallio)

Worktree: `/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f104`, branch `kallio/104-bridge`.
Depends on cards 101 (ZIP), 102 (codec, manifest) and 103 (ids, lazy pages, deferred nodes), all merged first.
Spec: `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-format.md` — read it all once; §3, §4.2, §5, §8, §10
matter most. Rules: `docs/tasks/1xx-RULES.md`.

## Goal

A module `XoppKallio` that opens a `.kallio` file as a lazy `XoppDocument`, saves an open document back by appending
only what changed, creates a new `.kallio` from any `XoppDocument` (this is also the `.xopp` → `.kallio`
conversion), and compacts. It preserves everything it does not understand (spec §7). The app is wired up in
card 105; this card has no UI.

## Files

Change `Packages/XoppKit/Package.swift`: add product `.library(name: "XoppKallio", targets: ["XoppKallio"])`,
target `.target(name: "XoppKallio", dependencies: ["XoppCore", "KallioKit"])`, test target
`.testTarget(name: "XoppKallioTests", dependencies: ["XoppKallio", "XoppCore", "KallioKit", "XoppRender", "XoppLatex"],
path: "Tests/XoppKallioTests", resources: [.copy("Fixtures")])`, and add `"XoppKallioTests"` to the `exclude:` list
of `XoppCoreTests`.

Create:
- `Packages/XoppKit/Sources/XoppKallio/KallioNotebook.swift` — the open-file session (open, load pages, save).
- `Packages/XoppKit/Sources/XoppKallio/ModelToKallio.swift` — `Element`/`Layer`/`Background` → `K*` types.
- `Packages/XoppKit/Sources/XoppKallio/KallioToModel.swift` — `K*` types → model objects and deferred nodes.
- `Packages/XoppKit/Sources/XoppKallio/AssetStore.swift` — image/PDF asset hashing, type sniffing, PNG conversion.
- `Packages/XoppKit/Tests/XoppKallioTests/*.swift` and `Tests/XoppKallioTests/Fixtures/` (copy the `.xopp` files
  from `Tests/Fixtures/kallio/*/doc.xopp` you need, plus `Tests/Fixtures/goldens/whiteboard/web-board.xopp`).

## API

```swift
import Foundation
import XoppCore
import KallioKit

public enum KallioOpenError: Error, Equatable {
    case notKallio, damaged(String), tooNew, invalid(String)
}

public struct KallioSaveInput {                  // what the app adds to a save
    public var title: String
    public var bookmarks: [String: String]       // page id → label ("" = bookmarked without a name)
    public var pdf: URL?                         // the notebook's background PDF file, if it has one (iPad: one per notebook)
    public var cover: (data: Data, pageEtagSource: Int)?   // optional JPEG/PNG cover, drawn from page index 0
    public var generator: String                 // e.g. "Kallio Notes iPad 0.2.0 (12)"
    public var now: Date
}

public struct KallioSaveResult: Sendable {
    public var archive: KallioArchive
    public var manifest: KallioManifest
    public var writtenEntries: [String]          // names appended by this save (for tests and the log)
    public var bytesAppended: UInt64
}

/// One open `.kallio` file and its `XoppDocument`. Main-thread API, like `XoppDocument`; the heavy part of a save
/// runs on any queue through `KallioSavePlan.write()`.
public final class KallioNotebook {
    public let url: URL
    public let document: XoppDocument
    public private(set) var manifest: KallioManifest
    public private(set) var archive: KallioArchive
    public let recovered: Bool                   // §5.3: tell the user once
    public let readOnly: Bool                    // `requires` has an unknown feature (§7 rule 3)
    public var notebookId: String { manifest.id }
    public var title: String { manifest.title }
    /// Bookmark labels by page id, as read from the file.
    public var bookmarks: [String: String] { get }
    /// SHA-256 and name of the PDF asset that PDF backgrounds use (the first one, if several), or nil.
    public var pdfAsset: (sha: String, name: String?)? { get }

    /// Reads only the central directory and `manifest.json`; every page is lazy.
    public static func open(_ url: URL) throws -> KallioNotebook      // throws KallioOpenError
    /// Writes a brand-new file from `document` (every page; loads lazy pages first), then opens it.
    /// `notebookId` nil → a new UUID. Used for new notebooks and for `.xopp` import.
    public static func create(at url: URL, from document: XoppDocument, notebookId: String?,
                              input: KallioSaveInput) throws -> KallioNotebook
    /// Copies the PDF asset's bytes to `destination` (streaming, no full load into memory). Throws if missing.
    public func extractPdf(to destination: URL) throws
    /// Decodes the given pages' entries on a background queue so a later `load()` is fast. Fire and forget.
    public func prefetch(pageIndexes: [Int])

    /// Main thread, cheap: decides what changed and snapshots it. Nil when nothing changed.
    public func planSave(_ input: KallioSaveInput) throws -> KallioSavePlan?
    /// Main thread: records a finished save (call with the result of `plan.write()`).
    public func didSave(_ result: KallioSaveResult, plan: KallioSavePlan)
    /// Background-safe full rewrite (§5.4) if dead bytes are over the threshold, or `force`. Returns the new archive.
    public func compactIfNeeded(force: Bool) throws -> KallioArchive?
}

public final class KallioSavePlan: @unchecked Sendable {
    /// Any queue. Encodes the changed pages, hashes new assets, appends (§5.2). Never touches the model.
    public func write() throws -> KallioSaveResult
}
```

## Behaviour (numbered rules)

### Opening
1. `open`: `KallioArchive.open` (map `KallioZipError.notKallio` → `.notKallio`; `.damaged`, `.tooLarge`, `.io`,
   `.corruptEntry` and `.missingEntry` → `.damaged(<description>)`), read and
   parse `manifest.json` (`invalidManifest` → `.invalid`), `compatibility()`: `.tooNew` → throw `.tooNew`,
   `.readOnly` → `readOnly = true`. Then build the document **without reading any page entry**:
   - one lazy `Page(lazyId:width:height:background:backgroundNode:loader:)` per manifest page (card 103);
   - `XoppDocument(creator: "Kallio Notes", fileversion: 4, title: xoppTitle, pages:, xml:)` whose `xml` root is
     `<xournal creator="Kallio Notes" fileversion="4">` with a `<title>` child (`xoppTitle`) and the page nodes, in
     order, separated by `"\n"` text nodes like `documentFromPdf` in `Format/Create.swift`.
2. Background mapping (manifest → model and `<background>` node):
   - `paper` → `.solid(color:, style:, config:)`; node `<background type="solid" color="#rrggbbaa" style="…"
     config="…">` (omit `config` when empty). Use the existing colour formatter for `.xopp`.
   - `pdf` with an asset → `.pdf(pageIndex: page, filename: asset.name ?? "background.pdf", domain: "absolute")`;
     without (`asset: null`) → the same with `filename: missing ?? "background.pdf"`. Node:
     `<background type="pdf" domain="absolute" filename="…" pageno="page+1">`.
   - `image` → `.pixmap(filename: missing ?? asset name ?? "", domain: "absolute")`, node
     `<background type="pixmap" domain="absolute" filename="…">`. (The iPad does not draw image backgrounds from a
     `.kallio` yet; that is a known gap, card 105 lists it.)
   - unknown `type` → `.solid(color: white, style: "plain", config: "")`.
   Remember, per page id, the `KBackground` read and the model `Background` made from it (rule 12 needs both).
3. The loader (`PageContentLoader`), on first access of a page: `archive.read(page.entryName)` (or the prefetched
   result) → `KallioPageCodec.decode` → model. Throws (→ page `damage`) when the entry is missing, fails CRC,
   decodes badly, or its `pageId` differs. A page with no layers gets one empty layer with a new id and is marked
   changed (rule 11).
4. Element mapping (decode):
   - `KStroke` → `Stroke`: `tool` 0/1/2 → "pen"/"highlighter"/"eraser", other numbers → `toolName` if non-empty else
     "pen"; colour `0xRRGGBBAA` → `Rgba`; `width` = `fromMilli`; points `fromCenti` pairs; pressure: if present,
     point `i < n−1` gets `z = fromMilli(pressure[i])` (negative → 0), the last point `z = noPressure`; if
     `pressure.count < n−1` keep only the first `pressure.count + 1` points (spec §4.2); `fill` nil → −1;
     `cap` 0/1/2 → round/butt/square (other → round); `dashes` = `fromMilli` each; `kshape` = `shape` or nil when
     empty; `fn`/`ts` = `xoppFn`/`xoppTs` or nil when empty; `id` = element id.
   - `KText` → `TextBox`: `kind` = `.link` when `link` else `.text`; `font` ("" → "Sans"), `size`, colour, matrix,
     `wrap`, `align` 0/1/2, `justify`, `url` (nil when empty), `fn`/`ts`, `id`.
   - `KImage` → `ImageBox`: `kind` = `.teximage` when `latex != nil` else `.image`; `matrix` or `legacy` (from
     `frame`); `payload` = `PayloadRef(provider:)` reading the asset entry `assets/<sha>.<ext>` from the archive
     (empty `Data` when `asset` is "" or missing); `latex`; `attachment` = `xoppAttachment` or nil; `id`.
   - `KForeign` with `format == "xopp-xml"` whose `data` parses with `parseXml` → `.unknown(name: root.name, node:
     root)`. Any other `KForeign`, and every `KElement` with `body == .none` → an opaque placeholder:
     `.unknown(name: "kallio-element", node: XmlElement(name: "kallio-element", attrs: [XmlAttr(name: "data",
     value: <base64 of the bytes below>)]))`. The bytes are `KallioPageCodec.encode(KPageContent(pageId: "",
     layers: [KLayer(id: 1, elements: [element])]))` (the codec has no element-level entry point; this wrapper is how
     one element is stored), decoded the same way. On save such a node is written back as that exact element
     (rule 9).
   - Each element's XML node is a **deferred** `XmlElement` (card 103) named `stroke`, `text`/`link` or
     `image`/`teximage`, whose fill returns the attrs and children of `strokeToNode` / `textToNode` /
     `imageToNode` for that model object. Layer nodes: eager `XmlElement(name: "layer")` with `name` attr when the
     name is non-empty, children = the element nodes. `Layer.visible = !hidden`, `Layer.id`, `Layer.name` ("" → nil).
5. **Unknown protobuf fields** on `KPageContent`, `KLayer`, `KElement`, and its body (`KStroke`/`KText`/`KImage`
   and `KFrame`) are kept in a side table keyed by page id / layer id / element id, and put back on save when an
   element with that id is written (also after a move or restyle, which keep the id). `KMatrix` unknowns are
   dropped (accepted gap).
6. Ids: keep a set of every layer and element id seen in loaded pages. A zero or already-seen id gets
   `newElementId()` (`Element.withId`) and the page is marked changed (rule 11).

### Saving
7. Dirty tracking: the notebook keeps, per page object, `(revision at last load/save, etag)`. A page is **changed**
   when it is loaded and its `revision` differs, or it was marked changed (rules 3, 6), or it is new (not in the
   table). An unloaded page is never changed (its entry is reused as it is). A page with `damage` is never
   written (its old entry, or its absence, is kept) even if marked.
8. `planSave` (main thread): returns nil if `readOnly` (callers must not call it then; also assert) or nothing
   changed (no changed page, no page added/removed/moved, same title, bookmarks, pdf and cover). Otherwise snapshot:
   for each changed page its layers as `(id, name, hidden, [Element])` with every `.unknown` node serialised now
   (`serializeElement`) — after this the plan holds no reference to mutable model objects except immutable
   `Stroke`/`TextBox`/`ImageBox` and `PayloadRef` (safe to read off the main thread). Build the new manifest:
   - pages in document order; each keeps its stored `KPageInfo` (and `extra`) when it exists, with `width`,
     `height`, `background`, `etag`, `bookmark` updated; new pages get a new `KPageInfo`;
   - a changed page gets a new etag (`KallioIDs.newEtag()`); its `thumb` is dropped if its etag no longer matches;
   - whiteboard (`document.isWhiteboard`): `width`/`height` = `Whiteboard.savedSize(page, measure:)` with the
     measure the app set on `XoppWriter.boardTextMeasure`; and top-level `extra["whiteboard"] = true`, removed when
     not a whiteboard;
   - `title`, `modified` (RFC 3339 UTC with milliseconds), `generator`, `minorVersion = max(file's, 0)`;
   - assets: the PDF (rule 10), every image/LaTeX asset referenced by any page (loaded or not: for unloaded pages,
     keep every asset the old manifest listed), cover;
   - page ids: a document page whose `id` repeats an earlier page's id gets `newPageId()` first (duplicate pages
     made by old code paths).
9. `KallioSavePlan.write()` (any queue): encode each changed page (`ModelToKallio`, then `KallioPageCodec.encode`),
   stroke mapping = the exact inverse of rule 4 with `KallioQuant.centi`/`milli` (pressure only when
   `strokeHasPressure`; `fill == −1` → nil; tool names not pen/highlighter/eraser → `tool = 0`, `toolName = name`).
   `kallio-element` placeholder nodes → the decoded `KElement` bytes as they were. Images: `payload.decodedData()`
   → if it starts with PNG (`89 50 4E 47`), JPEG (`FF D8 FF`) or PDF (`%PDF`) keep it, else convert to PNG with
   ImageIO (`CGImageSourceCreateWithData` → `CGImageDestination` PNG); empty → `asset = ""`. SHA-256
   (CryptoKit) → key; cache `ObjectIdentifier(payload)` → key so the same payload is hashed once per notebook
   session (keep the payload alive in the cache entry). New assets go in as stored entries. Then
   `KallioZipWriter.append(to:base:changed:removed:order:)` with `changed` = manifest + changed pages + new assets +
   cover, `removed` = entries of deleted pages, assets no page uses any more (an asset is "used" if any image on a
   page written in this save uses it, **or any manifest page background, loaded or not, references it, or it was
   listed in the old manifest and the page using it was not written**; when unsure, keep it), stale thumbs, and `order` =
   `mimetype`, `manifest.json`, pages in document order, then the rest sorted by name.
10. PDF: `input.pdf` (a file URL) → stream SHA-256 (`PdfHash.sha256Hex(url:)` exists in XoppSync but this module
    must not depend on XoppSync: re-implement the 256 KB streaming loop with CryptoKit). Cache by
    (path, file size, modification date) so an unchanged PDF is not re-hashed on every save. If its key is already an
    asset, nothing is written; else add it as a stored entry using `Data(contentsOf:options: .alwaysMapped)`, `name`
    = the URL's last path component, `type` `application/pdf`. Every `.pdf` background → `{type: pdf, asset: key,
    page: pageIndex}`; with no `input.pdf` → `asset: null, missing: filename`.
11. "Mark changed" = put the page in a `forced` set that `planSave` treats as changed and clears after `didSave`.
12. Background on save: if the page's model `Background` equals the one made at load (rule 2), write the stored
    `KBackground` unchanged (keeps unknown types and keys); otherwise build it from the model (`.solid` → paper,
    colour `#rrggbbaa`; `.pdf` → rule 10; `.pixmap` → `{type: image, asset: null, missing: filename}`).
13. `didSave`: store the result's archive and manifest, set each written page's `(revision captured in the plan,
    new etag)`, clear `forced` for them. A page edited after the plan was made keeps a different revision, so the
    next save writes it again.
14. `create(at:from:...)`: loads every page, then writes with `KallioZipWriter.writeNew` (all pages, assets,
    manifest with `created` = `modified` = `input.now`, `id` = `notebookId ?? KallioIDs.newUUID()`), then builds the
    `KallioNotebook` **directly** from `writeNew`'s archive, the new manifest and the caller's (eager) document — do
    not call `open(url)`, which would build lazy pages. The document object is re-used (the document passed in becomes the notebook's document, and
    its page objects are registered as saved at their current revisions — the caller keeps editing it). Bookmarks,
    PDF and cover as in a save.
15. Threading: `planSave`, `didSave`, `didCompact` are main-thread. `KallioSavePlan.write()` and compaction run on
    the caller's **single serial save queue**, never at the same time, and the caller never starts a `planSave` while
    a write or compaction is in flight (DocumentSession already allows one save at a time). The asset hash caches
    used by `write()` are protected by an `NSLock`. Split compaction into
    `func planCompact(force: Bool) -> KallioCompactPlan?` (main; nil when below the threshold) →
    `KallioCompactPlan.run() throws -> KallioArchive` (save queue) → `func didCompact(_ archive: KallioArchive)`
    (main). Rule 16 gives the threshold. (`compactIfNeeded(force:)` in the API above is replaced by these three.)
16. `planCompact(force:)`: when `force` or `deadBytes > 4 MiB && deadBytes > 25 % of the file`, call
    `KallioZipWriter.compact` keeping every live entry (drop nothing extra in this card), same order as rule 9.
    Returns nil when nothing was done. The caller runs it on its save queue.

## Tests (`Tests/XoppKallioTests/`), input → expected

Helpers you write: `assertClose(_ a: XoppDocument, _ b: XoppDocument, tolerance: 0.006)` walking pages (size,
background), layers (name, visible, count), elements (kind, colour, tool, width ±0.001, every point x/y ± tolerance,
z ± 0.001, text fields equal, image kind/matrix/latex equal, payload bytes equal).

1. `testFixturesRoundTrip`: for every fixture `.xopp` → `read(data:)` → `create(at:)` → `open` → load all pages →
   `assertClose(original, reopened)`; then `create` a second file from the reopened document and open it →
   `modelSignature` of the two reopened documents is **equal** (quantisation is idempotent).
2. `testOpenIsLazy`: create a 300-page notebook (each page 20 strokes); `open` it → every page `isLoaded == false`;
   reading `document.pages.count`, every `width`/`height`/`background` keeps them unloaded; touching page 150's
   `layers` loads only page 150.
3. `testAppendSavesOnePage`: open the 300-page file, `insertStroke` on page 150, `planSave` → `write` → `didSave`:
   `writtenEntries == ["manifest.json", "pages/<id150>.kpage"]` (order of the two may differ), `bytesAppended <
   200_000`; reopen → page 150 has 21 strokes and a new etag; page 149's etag unchanged; the file passes
   `/usr/bin/python3 -I "/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-tools/kallio.py" check <file>`
   (exit 0; wrap in `#if os(macOS)`, skip if python3 is missing).
4. `testNothingChangedNoPlan`: open, load a page, `planSave` → nil.
5. `testPageStructureEdits`: delete page 2, move page 5 to 0, duplicate page 3, save, reopen → page order and ids as
   expected (moved page keeps its id; duplicate has a new id); the deleted page's entry is gone from the archive.
6. `testIdsStable`: open, note every element id of page 0, move one stroke with `translateElement` via an `Edit`,
   save, reopen → the moved stroke has the same id; all other ids unchanged.
7. `testUnknownsPreserved`: build with KallioKit directly a file whose manifest has `"future":1` at top level and
   `"zoom":2` on page 0, a background `{"type":"hologram"}` on page 1, an extra entry `extra/notes.txt`, a stroke
   with unknown field bytes `F8 06 2A`, and an element with an unknown body (field 14, bytes `72 00`). Open, add a
   stroke to page 0, save, then read back with KallioKit: all of those still there; page 1's entry bytes unchanged.
8. `testDamagedPageKept`: corrupt one byte of page 1's entry data on disk; open → page 1 `damage != nil`, page 0 fine;
   edit page 0, save → page 1's local entry bytes are identical to before (same offset in the central directory).
9. `testBookmarksAndTitle`: `input.bookmarks = [id0: "Intro", id2: ""]`, title "Bio" → reopen: `bookmarks` equal,
   `title == "Bio"`.
10. `testPdfAsset`: a 3-page PDF made with `TextPdf`/CoreGraphics in the test, `documentFromPdf`, `create(input.pdf:
    url)` → manifest has one `application/pdf` asset whose size equals the file, entry stored; every page background
    references it with `page` 0, 1, 2; `extractPdf(to:)` gives identical bytes; a second save with the same PDF writes
    no asset.
11. `testImagesAndLatex`: a page with a PNG image, a JPEG image, a GIF image, and a teximage → reopen: PNG and JPEG
    payload bytes identical, GIF payload is now PNG, teximage `latex` equal; the same PNG used twice is stored once.
12. `testRecovered`: append 4 KB of garbage to a saved file → `open().recovered == true`; save works and the file then
    passes `kallio.py check`.
13. `testTooNewAndReadOnly`: manifest `version: 2` → throws `.tooNew`; `requires: ["x"]` → `readOnly == true`.
14. `testWhiteboard`: `whiteboardDocument()` with one stroke far out → saved width/height = `Whiteboard.savedSize`;
    manifest has `"whiteboard":true`; reopen → `document.isWhiteboard`.
15. `testExportXoppFromKallio`: open a saved `.kallio` (lazy), `write(document)` (the `.xopp` writer) → `read(data:)`
    → `assertClose` with the kallio document (proves deferred nodes serialise correctly).
16. `testPlanWriteOffMain`: run `write()` on a background `DispatchQueue` while the main thread adds another stroke to
    the same page → after `didSave`, the next `planSave` is non-nil and includes that page.

## Commands

```bash
cd "/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f104"
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-104 scripts/test.sh --filter XoppKallioTests
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-104-all scripts/test.sh
```

## Done

All 16 tests pass; the whole package still passes; PR titled `XoppKallio: open, save and convert .kallio (card 104)`.

## Do not touch

The app, `project.yml`, `KallioKit` sources (if you find a bug there, describe it in your final message instead of
fixing it), `XoppCore` (except a tiny public accessor you cannot do without: say which and why).
