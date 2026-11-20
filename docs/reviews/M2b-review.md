# M2b review (Fable, read-only, e8dcd5b) — apply at the start of the next milestone

Read from the diff `91f7af8..e8dcd5b` and the web sources. Nothing was built or run (another agent is using the repo), so every finding below is from reading the code, not from a failing test. Paths are under `Packages/XoppKit/Sources/XoppCore/` unless they start with `Tests/` or `scripts/`.

Verdict: the serializer, element writers and edit splices match the web line for line, and the fixture goldens are a real byte-equality proof. One must-fix in the page cache. Save is safe off the main thread only in the shape described under "M2c".

## Must-fix

1. **Page cache can return another page's bytes** — `Format/XoppWriter.swift:16, 40-50`.
   The cache is keyed by `ObjectIdentifier(page)` but holds no reference to the page, and entries are never removed. Once a `Page` is freed (page deleted and its history step dropped, or an undone insert whose redo stack is cleared by the next edit — `History.swift:69-70`), the allocator can hand the same address to a new `Page`. If its `revision` equals the stale entry's, `bytes(for:)` returns the old page's XML. Example: insert page, draw one stroke, autosave, undo twice, insert page, draw one stroke, autosave. The file can contain the old stroke. Nothing reports it. It is latent today (no page operations yet) but M2c autosave plus any structure step makes it reachable.
   Fix: keep the page in the entry and drop entries for pages no longer in the document.
   ```swift
   private struct PageBytes { let page: Page; var revision: Int; var bytes: Data }
   // bytes(for:): hit only when `hit.page === page && hit.revision == page.revision`
   // end of xml(_:): let live = Set(document.pages.map(ObjectIdentifier.init))
   //                 cache = cache.filter { live.contains($0.key) }
   ```
   The strong reference stops the address being reused while the entry exists; the prune frees deleted pages' bytes at the next save (today they are held until the document closes). Add a test: save, remove page A from `document.pages` and the root, add a new page at revision equal to A's, save, compare with `serializeXml(document.xml)`.

## Should-fix

2. **Nothing checks the cache against a fresh walk** — `Format/XoppWriter.swift:42-45`. Every revision hole listed below is silent. Add a debug check so tests catch them: on a cache hit under `#if DEBUG` (or a `verifiesCache` flag the tests turn on), `assert(hit.bytes == serializeElement(page.node))`. The perf test should turn it off.

3. **Revision holes that exist now**
   - `Edit/Edit.swift:80-85` `ensureTopLayer` adds a `<layer>` node without bumping `page.revision`. `editingLayer` is public (`:54`), so a caller that only asks for the layer changes the tree behind the cache. Fix: `page.revision += 1` inside `ensureTopLayer` when it creates the layer.
   - `Model/Page.swift:2-4, 10` `width`, `height`, `background` and `revision` are public `var`s with no link to the node or the cache. Fix now: make `revision` `public internal(set)` and add `public func touch() { revision += 1 }` for structure code, so there is one named call to grep for.

4. **No document-level change counter** — `Model/XoppDocument.swift`. M2c needs "is the file on disk current?". Page revisions cannot answer it: page delete, reorder, and root children sit outside them, and a sum goes down when a page is deleted. Fix: `public private(set) var generation = 0` on `XoppDocument`, bumped in `applyEdit`/`revertEdit` (`Edit/Edit.swift:42, 49`) and by `History` around every structure `undo`/`redo` (`History.swift:84, 95`) and `pushStructure`.

5. **Split the save API so gzip cannot land on the main thread by accident** — `Format/XoppWriter.swift:36-38`, `Format/DocumentIO.swift:9-11`. `write(document)` walks the tree and gzips on the caller. On the perf document gzip is cheap only because the image is 5 MB of `A`; real base64 will take hundreds of ms. Keep `write` for tests, and document on both that the app must call `saver.xml(document)` on the main thread and `encodeXopp` on a background queue. Better: mark `XoppWriter.xml` and `XoppDocument.saver` main-thread-only in the doc comment and add `dispatchPrecondition(condition: .onQueue(.main))` in debug builds of the app target wrapper.

6. **`xml(_:)` grows its buffer by doubling** — `Format/XoppWriter.swift:28`. For a 20 MB document that is about 40 MB of copying on the main thread per save. Fix: remember the last total and `data.reserveCapacity(lastByteCount + 4096)`.

7. **Owned text is escaped one byte at a time** — `Xml/XmlSerializer.swift:7-20` (and `:22-41`). `data.append(byte)` per byte is fine for stroke text but slow for a pasted image, whose base64 is an owned `String` (M4f), and that page is re-serialised on every stroke drawn on it. Fix: `string.utf8.withContiguousStorageIfAvailable`, scan for the next byte needing an escape, append the clean run in one call.

8. **Golden coverage gaps** (the comparison itself is sound, see "Goldens" below)
   - The 12 fixtures contain only `&amp;` (once), `&#10;` and `&#13;`. No `&lt;`/`&gt;`/`&quot;`, comment, CDATA, `>` in text, single-quoted attribute, multibyte text or unknown element goes through a web-generated golden. `Tests/XoppCoreTests/XmlSerializerTests.swift` covers some with hand-written expectations. Fix: add one synthetic source string with all of those to `scripts/goldens/m2b.ts`, write `edits/escapes-before.xml` (raw) and `escapes-after.xml` (web parse + serialise), compare in Swift.
   - `Tests/XoppCoreTests/ElementXmlTests.swift` expectations for link, rotated text, image and teximage nodes are copied by hand from `elementXml.test.ts`; only the moved-text attribute order comes from `m2b.json`. Fix: have `m2b.ts` emit `nodes: [{ model, xml }]` for about eight models (link, rotated text, scaled text, wrap/align/justify, image with matrix + natural size, rotated image, legacy-frame image, teximage with a newline in `text`) and compare the serialised node strings.
   - Add `.gitattributes` with `Packages/XoppKit/Tests/Fixtures/** -text` so no checkout setting can rewrite line endings in files that are compared byte for byte.
   - Add `scripts/gen-goldens.sh --check` (generate into a temp dir, `diff -r`) so stale goldens are detectable after a web change.

9. **Plan items not yet covered** — 4.5 item 4 lists erase half a stroke, add a layer, insert a page. PROGRESS.md defers them to M4a/M4i, which is reasonable, but the plan acceptance line still reads as done. Add those three cases to the M4a and M4i acceptance lines in PLAN.md so they are not lost.

10. **Xournal++ check did not cover a text or image node that we wrote** — `Tests/XoppCoreTests/RoundTripTests.swift:98`. The three dumped files only add a stroke; the one with text is the 1.3 fixture that 1.2 cannot open anyway. Dump one fileversion-4 document with an inserted text box (`x`/`y` form) and a replaced image (`left/top/right/bottom`) and run it through `scripts/xournalpp-check.sh`.

11. **A unit test writes into the repo on every run** — `Tests/XoppCoreTests/RoundTripTests.swift:44-46, 100-110`. Gate `dumpEdited` behind an environment variable (for example `XOPP_DUMP=1`) so the default run has no file side effects.

## Checked and fine

- **Web parity**: `ElementXml.swift` matches `elementXml.ts` attribute for attribute (text, link, image, teximage, matrix tests, `natural_size`). `spliceContent` (`Edit/Edit.swift:89-112`) matches `document.ts:57-72`; the append fast path at `:91-95` gives the same index as the web's walk, including a layer with trailing text. `contentChildIndex`, `insertElements`, `replaceElement` match.
- **Undo whitespace**: after delete or replace then undo, the newline that followed the element sits before it (`remove-text-undo.xml`). That is the web's behaviour, it does not accumulate, and Xournal++ ignores it. The plan's "undo restores byte for byte" holds for appends only; say so in PLAN.md M2b acceptance.
- **Serializer is read-only on the tree**: `XmlText.appendSerialized` (`Xml/XmlNode.swift:64-86`) never caches, so a save does not copy image payloads into `String`s. Tests assert this.
- **Root children between pages, page add/remove/reorder**: handled. Only `<page>` subtrees are cached; the root is walked every save, so order and non-page children always come from the live tree (`Format/XoppWriter.swift:29-32`).
- **Undo and revision**: `revertEdit` adds 1, never subtracts (`Edit/Edit.swift:49`), so an undone page is re-serialised.
- **Gzip** (`Format/Gzip.swift:70-116`): correct `Z_FINISH` loop, valid for empty input, header mtime 0 so output is deterministic on one OS version.
- **Failed saves do not poison the cache**: the cache is keyed by content revision, not by "saved" state.

## Goldens: do they prove byte equality?

Yes for what they cover. `scripts/goldens/m2b.ts:108-109` runs the web's own `readXoppXml` + `serializeXml` on each public fixture; `:114-150` runs the web's `applyEdit`/`replaceElement`/`insertElements`/`revertEdit`. Swift compares `Data == Data` (`RoundTripTests.swift:19-23`, `DocumentEditTests.swift`). The script refuses to write into xournal-web and reads only `Fixtures/public`. Limits are in should-fix 8.

## Output Xournal++ could reject (all match the web today; decide before the tools ship)

- **Rotated or non-uniformly scaled text in a fileversion ≤ 4 document** is written with `matrix` and no `x`/`y` (`ElementXml.swift:35-38`). The agent's own check shows desktop 1.2 aborts on text without `x`/`y`. So rotating a text box on iPad makes the file crash 1.2. Links always use `matrix` (`:54-66`). Options for M4e/M4g: also write `x`/`y` alongside `matrix`, or block rotation of text in ≤ 4 files. Needs an owner decision; the web has the same gap.
- **Moving an image drops its `<attachment>` child** — `ElementXml.swift:122` writes one text child only (web `elementXml.ts:101-106` does the same). An image stored by path with an empty payload loses its only reference. Fix in M4e in both clients: copy the attachment element into the new node.
- **Strokes with fewer than two points**: `strokeToNode` writes whatever it is given. From memory, Xournal++'s loader reports an error for a stroke with too few coordinates; I did not verify the exact rule. Make sure the M1 builder's tap-dot case commits two points, and add an assert in `insertStroke`.
- **Control characters** (U+0000–U+001F except tab, LF, CR) in typed or pasted text are written raw. Strip them at text entry (M4g).
- **`<preview>`** from 1.3 files is kept unchanged, so it goes stale after edits. Harmless to loaders.

## Notes for M2c (document session, autosave)

- **Thread shape that is safe**: on the main thread, `let xml = document.saver.xml(document)` and `let gen = document.generation`; then on one serial background queue, `encodeXopp(xml)` and the file write. `xml` is a value with its own storage (cached page bytes are copied in), so the user can keep drawing while it is compressed. Nothing else may touch the tree or the saver off the main thread. `XoppWriter` has no lock and must stay main-only.
- **Image payload race**: with the M2a fix (#1 in `docs/reviews/M2a-review.md`) background decode reads the source bytes without mutating. Check after that fix that `ElementXml.swift:133` (`payload.text` for multi-node payloads) and `ModelSignature` no longer cache into the node, otherwise the main thread still writes `owned`/`source` while a raster thread reads them.
- **Warm the cache before hand-off**: parse runs on a background task. Call `document.saver.xml(document)` there, before the document reaches the main thread, so the first autosave serialises one page instead of all of them.
- **Ordering**: give each save a sequence number; a save that finishes after a newer one has landed must be dropped. Coalesce: at most one running and one pending.
- **Atomic replace**: write to a temp file in the same directory, then `FileManager.replaceItemAt` (or `Data.write(options: .atomic)` for the app's own container). For Files-provider URLs do it inside `NSFileCoordinator` with the security scope held. Never truncate the live file in place. Keep the M2a rule: no `.mappedIfSafe` reads.
- **Before replacing**: require `encodeXopp` to have succeeded and the output to be non-empty; never autosave a document whose load threw.
- **Dirty state**: `savedGeneration = gen` only after the rename succeeds. On failure keep the document dirty and retry on the next edit or timer.
- **Background and close**: wrap the final save in `beginBackgroundTask`; the tree walk is synchronous on main, the gzip and write finish inside the task.
- **Memory**: source buffer + page cache + joined XML + gzip output is about 3× the XML size at the peak. If M6a needs it down, pass the background queue an array of page `Data` pieces and stream them through `deflate` instead of joining.

## Notes for M5 (sync)

- Gzip bytes differ from the web (zlib vs fflate) and may differ between OS versions. Never compare or hash the gzip bytes across clients; hash the XML, or use generation/updated-at.
- Upload the exact `Data` that was written to disk; do not serialise a second time for upload (the tree may have moved on).
- `lastPageWrites == 0` does not mean "nothing changed" (root children and page order are outside the cache). Use `generation`.
- Structure operations ported from `edit/structure.ts` must bump the revision of every page whose subtree they touch. The non-obvious one is `carryPdfFilename` (`structure.ts:211-235`): deleting or moving the first PDF page rewrites the `<background>` attributes of a different page. Also `writeLayerName`, `setPagePaper`, layer add/delete/move. With should-fix 2 in place, tests catch a miss.
- `XoppDocument.title`, `creator` and `fileversion` are plain vars; the writer reads the tree, so changing them does not change the file. A rename must edit the `<title>` node.
