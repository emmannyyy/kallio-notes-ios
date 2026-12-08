# 106 — App: the `.kallio` file type (open in, import, share, damaged pages)

Worktree: `/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f106`, branch `kallio/106-filetype`.
Depends on cards 104 and 105. Spec: `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-format.md` §1, §5.4, §8.
Rules: `docs/tasks/1xx-RULES.md`. Read `AGENTS.md` (machine rules; never hand-edit the Xcode project or Info.plist).

## Goal

The iPad knows `.kallio` files: other apps can send them ("Open in", Files, drag and drop), the document picker
offers them, "Save a copy" sends a `.kallio`, and a damaged page is shown as such and cannot be drawn on.

## Files

- `project.yml` (Info.plist keys live here, under `targets.Xournal.info.properties`).
- `App/Session/ImportController.swift`, `App/Session/AppModel.swift` (`importExternal`, `receiveDrop`,
  `importFile`/`importXournalFilesPicker`, `shareStored`), `App/Canvas/CanvasViewController.swift` (Share menu
  `.copy` case, damaged-page input guard), `App/Toolbar/ShareMenuPopover.swift` (hint text only),
  `App/Library/NotebookCard.swift` and `App/Library/LibraryStore.swift` (library "Save a copy").
- `Packages/XoppKit/Sources/XoppKallio/` — one new file for `writeCompactCopy` (rule 4).
- New: `App/Canvas/DamagedPageOverlayView.swift`.

## Behaviour (numbered rules)

1. `project.yml`, `UTExportedTypeDeclarations`, add (keep the `.xopp` entry):
   ```yaml
   - UTTypeIdentifier: com.studyszn.kallio
     UTTypeDescription: Kallio notebook
     UTTypeConformsTo: [public.data, public.composite-content]
     UTTypeTagSpecification:
       public.filename-extension: [kallio]
       public.mime-type: [application/vnd.kallio.notebook+zip]
   ```
   `CFBundleDocumentTypes`, add first: `CFBundleTypeName: Kallio notebook`, `CFBundleTypeRole: Editor`,
   `LSHandlerRank: Owner`, `LSItemContentTypes: [com.studyszn.kallio]`. Keep `LSSupportsOpeningDocumentsInPlace:
   false` (we always copy into the library). The system draws the document icon from the app icon; no new art.
   Run `xcodegen generate` and check the generated `App/Info.plist` has the keys.
2. Picker: `presentNotebooks` and `presentXournalImport` add `UTType("com.studyszn.kallio")` first in the list.
   Drops (`receiveDrop`): accept `com.studyszn.kallio` like `com.studyszn.xopp`.
3. Importing a `.kallio` (picker, "Open in" via `importExternal`, drop): on a background queue
   a. `LocalStore.prepareToRead` size check as for `.xopp`;
   b. `KallioNotebook.open(url)` to validate (errors → the same messages as card 105 rule 3, file not copied);
   c. choose the library id: the file's `notebookId` if no library notebook has it, else a new UUID (the import is
      then a copy, titled "<title> (copy)" using the existing copy-title helper if there is one);
   d. copy the file into the new notebook folder as `doc.kallio.writing`, rename to `doc.kallio`; if the id changed,
      open it, set the new id with a save (`KallioSaveInput` as in card 105 rule 6; add `KallioNotebook.setNotebookId`
      in `XoppKallio` only if there is no other way, and say so in the PR) — or simpler: `create(at:from:notebookId:)`
      from the opened document;
   e. write `meta.json` (title, page count, `hasBackground`), extract the PDF working copy (card 105 rule 3), then
      open it like any library notebook. The source file is never modified (`asCopy: true` and Inbox cleanup as today
      via `LocalStore.deleteImportedCopy`).
4. "Save a copy" (Share menu `.copy` in the editor, and the library card's "Save a copy"): save the session first
   (existing `saveAndWait`), then on a background queue `KallioZipWriter.compact`-style copy into a temp share folder
   (`ShareStaging.folder`) named `ShareFileName`-style `<title>.kallio` — use `KallioNotebook.compactIfNeeded` is not
   right here (it replaces the library file); instead add `KallioNotebook.writeCompactCopy(to: URL) throws` in
   `XoppKallio` (copies live entries' compressed bytes into a new file, §5.4, without touching the original; 20 lines
   built with `KallioZipWriter.writeNew` from the archive's live entries read with `read(_:)`, in the §5.1 order;
   `compact` replaces the file in place, so it is not usable here, and `KallioKit` must not change). Share that one file. Hint text in `ShareMenuItem`: "A Kallio notebook file you can open
   on any device".
5. "Export for Xournal++" stays exactly as it is (it writes `.xopp` from the model, which works for lazy pages).
6. Damaged pages (`page.damage != nil`, card 103): `DamagedPageOverlayView` over the page, `muted` text 15 pt centred:
   "This page is damaged and can't be shown. The other pages are fine." with `accessibilityIdentifier =
   "page-damaged-<n>"`. Pen, highlighter, eraser, shapes, text and lasso ignore input on that page (look for the
   place where a tool picks its target page and return early), and show the toast "This page is damaged and can't be
   edited." once per page per session. Page commands (delete, move) still work.
7. Read-only notebook (card 105 rule 3): the same input guard for every page, toast "Update Kallio Notes to edit this
   notebook."

## Tests

- Unit: `Tests/XoppKallioTests/CompactCopyTests.swift`: after two appends, `writeCompactCopy(to:)` → the copy has
  `deadBytes == 0`, passes `kallio.py check` (as in card 104 test 3), and the original file's bytes are unchanged.
- UI (Xcode 27, one test): `AppUITests/KallioImportTests.swift` `testOpenKallioFromFiles`. There is no import
  launch argument today, and the app cannot read the UI-test bundle's files. So: copy
  `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-tools/example/example.kallio` to
  `App/Resources/Sample/example.kallio`, add it to the `Xournal` target's resources in `project.yml` next to
  `doc.xopp` (and to the Release `EXCLUDED_SOURCE_FILE_NAMES`), and add a DEBUG launch argument
  `-xwImportSample kallio` that runs the rule 3 import on that bundled file at launch. The test launches with
  `-xwUITest -xwImportSample kallio` → the editor opens with 1 page.
- Screenshots: `scripts/p7-shots.sh --sizes 11-portrait,11-landscape,11-split320 --appearances light,dark <outdir> damaged-page`
  (check `scripts/p7-shots.sh -h` for the exact flags) for the editor with a damaged page (add a `ShotHarness` case
  that opens a notebook whose page 2 entry is corrupted) in light and dark; attach them to the PR description as
  files under `docs/screenshots/kallio/`.

## Commands

```bash
cd "/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f106"
xcodegen generate
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-106 scripts/test.sh --filter XoppKallioTests
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-106-app scripts/build-app.sh
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-106-ui env DEVELOPER_DIR="/Volumes/Regular Files/Xcode/Xcode-27.app/Contents/Developer" scripts/uitest.sh -only-testing:XournalUITests/KallioImportTests
```

## Done

All pass; screenshots checked for clipping at portrait/landscape/320 pt split; PR `App: .kallio file type, import,
Save a copy, damaged pages (card 106)`.

## Do not touch

The cloud, Supabase, the `.xopp` export, licence files, `KallioKit`.
