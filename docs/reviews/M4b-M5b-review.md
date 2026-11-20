# M4 logic fixes, M4b toolbar, M5b sign-in review (Fable, read-only, 784bb0f)

Read from `git show e930d18`, `e4166bc` and `784bb0f`, and the web sources (`ui/prefs.ts`, `ui/tools.ts`, `ui/Viewer.tsx` key and preset handlers, `cloud/useAccess.ts`, `ui/AccessGate.tsx`, `cloud/supabaseStore.ts`, `cloud/paths.ts`, `supabase/migrations/*`). I also read `signOut`, `currentSession` and `signInWithOAuth` in supabase-swift v2.55.7 from the SwiftPM cache. Nothing was built or run, and no sign-in was attempted. Line numbers are at `784bb0f`. Toolbar looks (icons, chips, spacing) are not reviewed.

Verdict:

- **M4 logic fixes (`e930d18`)**: all three are correct. No must-fix.
- **M4b toolbar (`e4166bc`)**: the presets port matches `prefs.ts`, but tool state has six behaviour bugs (must-fix 1 to 6).
- **M5b sign-in (`784bb0f`)**: queries, paths, RLS assumptions and secret handling are right. Two must-fix: the editor is torn down on every network change (7), and an open notebook can be saved into another account's folder (8).

## M4 logic fixes (e930d18): checked, no action

| Fix | Result |
| --- | --- |
| Box pre-check in `strokeHitsRect`, `elementHitsLasso(polyBox:)`, `indexesInLasso` (`HitTest.swift`) | Same results as before: every hit needs the boxes to overlap, and `strokeBox` is already grown by the half width. The lasso box is built once. |
| `strokeHalfWidth` from `bounds.maxWidth` (`ElementBox.swift:95`) | Constant time. Same value as the old loop. |
| `structureGeneration` (`XoppDocument.swift`, `Structure.swift:243`) | `splicePages` is the only place the page list changes, so insert, delete, move, undo and redo all bump it. It is in `FrameKey`, `TileKey`, the preview key and the preview job id, and `install` and the preview callback both reject a stale generation. |
| Rotated image dual-write (`ElementXml.swift:116-129`) | Writes the bounding-box frame plus `matrix`. Confirmed against Xournal++ 1.2 in `DECISIONS.md`. Axis-aligned images are unchanged. The PNG/JPEG size fallback is a sound extension. |
| `replaceElements`, `rotateSelection`, `setLayerVisible`, `#if DEBUG` counters, the NaN guards, the `eraseAt` skip | All as specified in the M4 logic review. |

Two small notes, both should-fix (items 9 and 10 below).

## Must-fix

### M4b toolbar

1. **Hide toolbar never survives a relaunch outside UI tests** — `App/Canvas/CanvasViewController.swift:853`.
   `let hidden = keep && …` and `keep` is the `-xwKeepPrefs` test argument, so a normal launch always shows the bar. The commit message says it stays hidden.
   Fix:
   ```swift
   let uiTest = args.contains("-xwUITest")
   let hidden = (!uiTest || keep) && UserDefaults.standard.string(forKey: prefToolbarHidden) == "1"
   ```
   The existing UI test passes only because it sets `-xwKeepPrefs`. Add nothing new; the unit of proof is a normal launch on the iPad.

2. **A hidden toolbar still takes taps** — `App/Toolbar/EditorToolbar.swift:179-189`.
   The `hitTest` override asks the pill, the presets bar and the zoom control before calling `super`, and those children are not hidden themselves. After Hide toolbar, the invisible colour slots, size slots and zoom button still swallow touches at the top of the page: the pen cannot draw there (`isChrome` is true) and a tap changes the colour with nothing on screen.
   Fix, first line of `hitTest`:
   ```swift
   guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return nil }
   ```
   Add the same guard to `point(inside:with:)` at line 171.

3. **Pen and highlighter share one colour and one width** — `App/Canvas/CanvasViewController.swift:53-54`, `App/Canvas/CanvasInk.swift:54-65, 851-871`.
   The web keeps `penColor`/`penWidth` and `highlighterColor`/`highlighterWidth` apart (`Viewer.tsx:305-315`). Here there is one `inkColor` and one `inkWidth`, and `setEditorTool` does not change them. Switch pen to highlighter and the bar shows yellow and 8.5 selected while the stroke is drawn blue at 1.41.
   Fix: store four values (`penColor`, `penWidth`, `highlighterColor`, `highlighterWidth`), with the web defaults (`PEN_BLUE`, 0.85, yellow, 8.5). `toolbar.onColor` and `toolbar.onWidth` write the highlighter pair when `editorTool == .highlighter`, otherwise the pen pair (this is `presetFor()` in `Viewer.tsx:2998`). `pipeline.begin` (`CanvasInk.swift:481-482, 730-731`) reads the pair for `drawingTool`. `pencil.onColor` (line 23) and `applySizeSlot` (line 886) follow the same rule.

4. **The selected slot is forgotten on every tool change, and can start wrong** — `App/Toolbar/EditorToolbar.swift:51-54, 222-229`.
   `penColorIndex`, `penSizeIndex`, `highlighterColorIndex` and `highlighterSizeIndex` are never written. `PenPresetsBar` keeps its own copy, and `applyPresetView` resets it to slot 0 / slot 1 each time the tool changes, so the highlight no longer matches the ink.
   Fix: do what the web does and derive the marked slot from the live value instead of storing an index. Give `EditorToolbar` a `setInk(color: Rgba, width: Double)` that the controller calls after any change in item 3 and in `setEditorTool`; `PenPresetsBar.show` marks the slot whose colour equals `color` and whose size equals `width` (none if no slot matches). Delete the four index properties.

5. **A size slot tapped under the eraser sets the eraser to a pen width** — `App/Canvas/CanvasInk.swift:54-61`.
   The bar shows pen presets for every tool except the highlighter, but `onWidth` writes `eraser.width` when the eraser is active, so tapping "0.85" gives a 0.85 pt eraser. On the web a preset never touches the eraser (`applyPreset`, `Viewer.tsx:2999-3009`).
   Fix: remove the `editorTool == .eraser` branch; with item 3 the handler is only "highlighter pair or pen pair".

6. **The highlighter size editor uses the pen range** — `App/Toolbar/PenPresetsBar.swift:23`, `App/Toolbar/SizeControl.swift:9, 46`.
   `SizeControl` is built once with `penWidthRange` and its `range` is a `let`. Editing a highlighter slot clamps to 0.2…12, so the default thick slot (19.84) cannot be re-entered, and a value under 1 is saved and then thrown away by `storedPresets` on the next launch (it is outside 1…40).
   Fix: make `SizeControl.range` a `var`, and set `sizeEditor.range = range` in `PenPresetsBar.show(_:range:colorIndex:sizeIndex:)`.

### M5b sign-in

7. **Every network change rebuilds the editor** — `App/Cloud/AccessStore.swift:120`, `App/RootView.swift:11-18`.
   `probeNow` sets `.checking` on every online probe. `NWPathMonitor` fires on any path change (Wi-Fi to cellular, VPN, a new interface). `.checking` swaps the whole root to `AccessGateView`, which removes `CanvasHost`; when the role comes back a new `CanvasViewController` is made. A member who is drawing loses the stroke in progress, the zoom and the scroll position, several times a lesson on school Wi-Fi. The web avoids this: `apply` in `useAccess.ts:47-52` keeps `member`, `denied` and `unavailable` for the same email while it re-checks.
   Fix, replacing line 120:
   ```swift
   switch state {
   case .member(_, let email, _) where email == identity.email,
        .denied(let email) where email == identity.email,
        .unavailable(let email, _) where email == identity.email:
       break   // keep what is on screen while the role is re-checked
   default:
       state = .checking
   }
   ```
   Also start in the right state so a signed-in launch does not flash the signed-out library: in `init` (line 53) use `state = identity == nil ? .local(configured: configured) : .checking`. `libraryOwnerId` already returns the user id for `.checking`.
   Test (XoppSync, pure): move the rule into a `nextWhileProbing(current:identity:)` function next to `launchAccess` and cover member, denied, unavailable, a different email, and local.

8. **An open notebook, or a save still in the queue, is written into whichever account is current at write time** — `Packages/XoppKit/Sources/XoppSync/LocalLayout.swift:399-415`, `App/Session/DocumentSession.swift:32, 272-286`, `App/Session/AppModel.swift:66-70`, `App/RootView.swift:35-37`.
   `LocalDirectory.spaceId` is a plain `var` on a shared object. `DocumentSession` holds that shared object and `writeDocument(id:)`, `updateListing`, `writeThumbnail` and `fileURL` all resolve the folder when they run, on the writer queue or the cover queue. `applyAccount` flips `spaceId` on the main thread whenever `libraryOwnerId` changes, without looking at `model.session`. So:
   - Close a notebook and tap Sign out (or Sign in) straight away: `leaveEditor` queues a cover (`scheduleCover(force: true)`), and any save still queued lands in the new space. `createDirectory(withIntermediateDirectories: true)` makes `<other space>/<id>/` for it. One account's page content or cover is now in another account's library.
   - A member whose role is revoked while the editor is open goes to `.denied`; `libraryOwnerId` becomes nil; the next autosave or background save writes the notebook into `local/`, where it is visible after sign-out.
   - `spaceId` is read off the main thread while the main thread writes it: a data race on a `String`.
   Fix:
   - `LocalDirectory`: make `spaceId` private behind an `NSLock`, and add
     ```swift
     /// A fixed view of one space that shares this directory's writer queue.
     public func pinned() -> LocalDirectory
     ```
     (an init that takes `root`, `spaceId` and the existing `writer`). A pinned directory ignores `useSpace`.
   - `DocumentSession.swift:32`: `private let store = LocalStore.directory.pinned()`, captured at init, and use `store` for the cover and thumbnail writes too. Every write for a session then goes to the space it was opened from.
   - `AppModel.applyAccount`: if the owner changes while `session != nil`, save and close first, then switch:
     ```swift
     func applyAccount(_ userId: String?) {
         Task { @MainActor in
             if session != nil { await leaveEditor() }
             LocalStore.useAccount(userId)
             notebooks = LocalStore.list()
         }
     }
     ```
     (skip the whole thing when the space is already that id).
   - `LocalStore.lastOpenedId` (`LocalStore.swift:42`) is one key for every account. Key it by space (`"\(openedKey)-\(spaceId)"`) so one account's last notebook id is not offered to the next.
   Tests (XoppSync): a pinned directory keeps writing to its space after `useSpace` on the parent; two spaces with the same notebook id do not see each other's files.

## Should-fix

### M4 and M4b

9. **Structural undo leaves index-based UI state** — `App/Canvas/CanvasViewController.swift:1386`. `flushPageIndexCaches` should also call `dropHeldInk()` and hide the eraser ring: both hold a page index or a page view that `relayout` has just replaced. Needed before M4i adds page delete.
10. **A rotated formula with a PDF payload still stops 1.2** — `ElementXml.swift:119`. `imagePixelSize` reads PNG and JPEG only. `DECISIONS.md` already says unknown sizes stay matrix-only; when M4h lands, pass the formula's rendered size so `teximage` gets a frame too.
11. **The bar covers the top of page 1** — `CanvasViewController.swift:162, 626`. The scroll view fills the screen with `contentInsetAdjustmentBehavior = .never` and no top inset, and the opaque bar sits over it, so about 80 pt at the top of the first page cannot be seen or written on (visible in `docs/screenshots/toolbar-landscape.png`). Set `scrollView.contentInset.top` and `verticalScrollIndicatorInsets.top` to `safeAreaInsets.top + barHeight` while the bar is shown and to `safeAreaInsets.top` when hidden; the offset clamps at `DocumentScrollView.swift:187-190, 335-338` already read `contentInset.top`. Check `InkGeometry` anchors still map correctly after the change. If the look agent is moving the bar, hand this to them.
12. **Current colour, width and tool are not saved** — the web writes `xournal-pen-color`, `xournal-highlighter-color`, `xournal-pen-width`, `xournal-highlighter-width` (`Viewer.tsx:1124-1130`) and reads them with `storedColor` / `storedWidth` (0 < n < 100). Only the slots are saved here. `storedColor` is already ported; add `storedWidth` and the four keys to `Presets.swift`, and write them where item 3 sets the values.
13. **Key commands are missing the web's zoom keys and can go dead** — `App/Toolbar/KeyCommands.swift`, `CanvasViewController.swift:874-882`.
    - Add Cmd `=`/`+` (× 1.2), Cmd `-` (÷ 1.2) and Cmd `0` (fit width), as in `Viewer.tsx:2901-2915`. `L` and `R` wait for the laser and read tools.
    - The controller becomes first responder only in `viewDidAppear`. After the page field or the size field resigns, nothing is first responder. Call `becomeFirstResponder()` when either field ends editing, and check with a hardware keyboard: jump to a page, then press `P`.
    - `commands(target:)` takes a target it does not use; drop the parameter.
14. **Zoom buttons** — `CanvasViewController.swift:837-838`, `DocumentScrollView.swift:127`. The steps are 0.8 and 1.25; the web uses 1/1.2 and 1.2. `nudgeZoom` does not end with a settle: call `sync(.settled)` after it, as `onFit` does, so page origins are snapped and tiles are drawn at the new scale.
15. **Go to page can leave the view past the end** — `DocumentScrollView.swift:121-125`. Clamp `y` to `max(minY, contentSize.height - bounds.height + contentInset.bottom)`. Without it, jumping to a short last page leaves blank space until the next touch.
16. **The ruler button lights up and does nothing** — `EditorToolbar.swift:289-294`; `onRuler` is never set. Until M4d, disable the button or do not toggle its state.
17. **Preset editors only close on another slot tap** — `PenPresetsBar.swift`. Close them when the tool changes (already done in `show`), when the toolbar hides, and on a tap or pen-down on the canvas.
18. **Two copies of the widths** — `CanvasInk.swift:886-895` hard-codes the slot widths for the Pencil squeeze. Read the user's edited slots from the presets so the squeeze and the bar agree.
19. **`UserDefaultsPrefs` and `readPref`/`writePref` are unused in the app** — `EditorToolbar.swift:245-255` and `CanvasViewController.swift:849-869` call `UserDefaults` directly. Use the one wrapper, or delete it.

The presets port itself is right: defaults, ranges, palette, key names, `colorToHex`, `hexToColor`, `storedPresets` (slot-by-slot fallback, range check, bad JSON) and `presetsToPref` match `prefs.ts` and `tools.ts`. `presetsToPref` sorts keys, so the string differs from the web's key order; nothing compares the strings, so that is fine.

### M5b

20. **No auth-state listener** — `App/Cloud/AccessStore.swift`. The web drives everything from `onAuthStateChange`, which also re-checks the role on each hourly token refresh. Here the role is checked only at sign-in, on a network change and on Retry, and a session the server has revoked is never noticed: the SDK drops it and emits `signedOut`, but `identity` stays set, the next RPC goes out with the anon key and the user sees "Couldn't check…" or the not-authorised screen instead of the sign-in button. Add one task in `init`:
    ```swift
    Task { [weak self] in
        for await (event, session) in client.auth.authStateChanges {
            await self?.authChanged(event, session)
        }
    }
    ```
    `signedOut` → `identity = nil`, `probeToken += 1`, `.local`. `signedIn`, `tokenRefreshed`, `userUpdated` → update `identity`, then `probeNow()` (item 7 keeps the screen steady). Also re-probe when the scene becomes active.
21. **"Checking access…" can last a minute with no way out** — `AccessStore.swift:121`. `NWPath` says satisfied on a captive portal or a weak signal, and the RPC then waits for the default 60 s timeout behind a full-screen gate with no button. Race the RPC against 8 s and treat a timeout as `.failed("The network is slow. …")`, which keeps the local library and shows Retry. Only matters for a first check after item 7.
22. **Sign-out is global** — `App/Cloud/AuthController.swift:21`. `signOut()` defaults to `scope: .global`, which revokes the user's refresh tokens everywhere, so signing out on the iPad also signs them out of Xournal Web and Fortify on their laptop. Use `client.auth.signOut(scope: .local)`. (The web has the same default; worth changing there too.) The local session is removed before the network call, so sign-out works offline; that part is right.
23. **`SupabaseStore.sync` blocks its caller with a semaphore** — `App/Cloud/SupabaseStore.swift:275-288`. Called on the main thread it freezes the UI for the whole upload; called from a Swift task it parks a cooperative-pool thread and can deadlock the pool on a 4-core iPad. Add `dispatchPrecondition(condition: .notOnQueue(.main))` at the top and a comment that M5c/M5d must call the store from their own `DispatchQueue`, never from `Task {}`. There is also no cancel path for a transfer: keep the `URLSessionTask` in `ByteTask` and expose `cancel()` before M5d adds a progress sheet.
24. **Double tap on Sign in starts two sessions** — `AccessStore.swift:59`. Add a `signingIn` flag; return when it is set, and disable the button while it is.
25. **Placeholders and wrong keys are accepted** — `Packages/XoppKit/Sources/XoppSync/RowMapping.swift:169-179`. The comment says placeholders are refused, but `example.supabase.co` / `your-anon-key` from `Secrets.xcconfig.example` pass. Refuse those two strings. Also refuse a key that starts with `sb_secret_` or whose JWT payload has `"role":"service_role"`, so a secret key pasted into `Secrets.xcconfig` by mistake never ships in `Info.plist`.
26. **Uploads do not send `cache-control`** — `SupabaseStore.swift:228-239`. supabase-js sends `cache-control: max-age=3600` with every upload. Add the header so objects written by the iPad and the web have the same metadata.
27. **Docs** — `PROGRESS.md` M5b says the access states match `useAccess.ts`; add the "keep the current state while re-checking" rule once item 7 is in, and record that the OAuth flow has not been run yet ("No sign-in was started").

## Checked and correct (M5b)

- **OAuth**: `signInWithOAuth(provider:redirectTo:)` in 2.55.7 opens `ASWebAuthenticationSession` with the `xournal` callback scheme, supplies its own presentation anchor, and exchanges the code through `session(from:)`. The client is built with `flowType: .pkce`. The session is in the keychain (SDK default). `currentSession` reads it without the network, so a signed-in user is recognised offline. Cancelling the sheet is silent. `xournal://` URLs are ignored by the import handler.
- **Owner step still open**: `xournal://auth-callback` must be on the Supabase Auth redirect allow-list, or Google returns to the web site inside the sheet and the sheet never closes. This is the first thing to check on the iPad.
- **Queries**: table names, select columns, insert body, content update (`eq id` + `eq version`, library columns left out), folder insert without `owner_id` (the column defaults to `auth.uid()`), `maybeSingle` where the web uses it, ordering, `patchMeta` with an empty patch, `remove` (list 100, then objects, then the row), `removeObjects`, signed URLs, the 100 MB check and its message all match `supabaseStore.ts`. `getVersion` matches.
- **Paths and RLS**: the user id is lower-cased before it is used (`SupabaseClientProvider.swift:41`). That matters: Swift prints UUIDs in upper case and the storage policies compare the first folder with `auth.uid()::text`, which is lower case. Bucket `xournal-notebooks`, RPC `xournal_access_role` (execute granted to `authenticated` only, so an anon call is an error and maps to `unavailable`, not `denied`).
- **Access rules**: no session → local; role string → member; null or empty → denied; RPC error → unavailable; offline → unavailable on the local library (the recorded deviation). The gate copy matches `AccessGate.tsx` apart from the product name.
- **Secrets**: `Config/Secrets.xcconfig` is ignored and not in history. `App/Info.plist` and `project.yml` hold `$(SUPABASE_HOST)` and `$(SUPABASE_ANON_KEY)` only. No JWT, `sb_` key or `service_role` string in any commit. No `print`, `NSLog` or logger in `App/Cloud`. Error text shown to the user is filtered for `eyJ` and `sb_`. `make-secrets.sh` prints only "written" and writes the file with mode 600. The built app exposes the host and the publishable anon key, nothing else.
- **Offline**: a build without secrets and an `-xwUITest` launch create no client. Airplane mode with a stored session lands on the local library under the user's folder with Retry.
- **Store location**: `Application Support/Notebooks/<space>/`, which the Files app does not show. Sign-out leaves the account's notebooks on disk under its id and switches to `local`; nothing is deleted.
