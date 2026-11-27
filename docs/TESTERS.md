# Kallio Notes for iPad — tester note

Build **0.1.0 (1)**. Bundle id `com.studyszn.xournal`. This is the native iPad app for the same notebooks as [xournal.studyszn.com](https://xournal.studyszn.com).

## What to try

- Sign in with the same Google account you use on the web. An account that is not approved should see the not-authorised screen, with Sign out.
- Open a notebook, write with Apple Pencil, then leave and come back. The stroke should still be there.
- Two-finger tap undoes. Three-finger tap redoes. Three-finger pinch in copies and pinch out pastes. A three-finger swipe left undoes and right redoes.
- Hold the pen still to snap a shape. Scribble across ink to erase it. Double-tap the Pencil to switch tools (the action in Settings → Apple Pencil).
- Settings has the pen type, the stabiliser, Finger draws, the latency HUD, and Hide toolbar. Gesture tips can be opened again from Settings.
- Open the same notebook on the web and check that the new strokes are there.

## How to report

Send the iPad model, the iPadOS version, the version from Settings → About, what you did, what you expected, and a screenshot if the screen looks wrong.

## Universal links (owner, web host)

The app claims `applinks:xournal.studyszn.com` and opens `https://xournal.studyszn.com/?notebook=<id>`.

The site has to serve [aasa.json](aasa.json) at:

`https://xournal.studyszn.com/.well-known/apple-app-site-association`

- HTTPS, no redirect.
- `Content-Type: application/json`.
- The URL has no `.json` suffix.
- The App ID `VCHP3V7CQM.com.studyszn.xournal` needs the Associated Domains capability.

That file lives in the web host repo. This repo does not publish it.

## TestFlight

`scripts/archive.sh` builds a Release archive and exports an IPA for App Store Connect. It does not upload. `scripts/archive.sh --upload` is the upload, and it is an owner decision. Signing uses team `VCHP3V7CQM` from `Config/Signing.local.xcconfig` (`scripts/make-signing.sh`). The Apple Developer Program License Agreement has to be accepted on that team before a signed archive will succeed.
