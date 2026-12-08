# AGENTS.md — Kallio Notes for iPad

Read [docs/PLAN.md](docs/PLAN.md) and [docs/PROGRESS.md](docs/PROGRESS.md) before doing anything else.

## Standing rules

- `../xournal-web` is read-only. Never edit it. Never read, copy, or mention `../xournal-web/fixtures/private/` (student data). Use only the fixtures in `Packages/XoppKit/Tests/Fixtures/`.
- Never hand-edit `*.xcodeproj`. Change `project.yml` and run `xcodegen generate` (`/opt/homebrew/bin/xcodegen`). The generated project is gitignored. `App/Info.plist` is also generated from `info.properties` in `project.yml`: add Info.plist keys there, never only in the plist, or the next `xcodegen generate` deletes them (issue #89).
- Never commit secrets (`Config/Secrets.xcconfig`, `Config/Signing.local.xcconfig`, `.env*`). `scripts/make-secrets.sh` writes the secrets file and prints only `written`.
- Never copy, translate or port code from Xournal++ (`../xournalpp*`) or from the web app's old translated modules (`src/render/contour.ts`, `src/render/background.ts`, `src/ink/erase.ts`, `src/ink/stabilizer.ts`, `src/ink/strokeInput.ts`). They were removed from this app by a clean-room rewrite ([CLEANROOM.md](CLEANROOM.md)); the behaviour reference is `docs/cleanroom/specs/`. Other xournal-web modules are the owner's own code and may still be ported.
- Finish each milestone with `scripts/test.sh`, `scripts/build-app.sh`, that milestone's UI test if it has one, an update to `docs/PROGRESS.md`, and a commit.

## How to run tests

From the repo root:

- `scripts/test.sh` — `swift test` for XoppKit on macOS. No simulator. This is the default for model, format, geometry, render, and sync logic.
- `scripts/build-app.sh` — `xcodegen generate`, then an iOS Simulator compile. Boots nothing.
- `scripts/uitest.sh` — runs `scripts/sim-guard.sh`, then XCUITests on "iPad Pro 11-inch (M5)", then shuts every simulator down. Optional extra arguments are passed to `xcodebuild` (for example `-only-testing:XournalUITests/SmokeTests`).
- `scripts/p7-shots.sh <outdir> [surface ...]` — screenshots of any popover, sheet or screen on the two iPad simulators (portrait, landscape, 320 pt split, light/dark, two text sizes) using `simctl` and DEBUG launch arguments only, no XCUITest. `--quick` for one shot each, `--list` for surface names, `-h` for the options. Look at the images and at `report.tsv`. A new popover or sheet needs a case in `App/Debug/ShotHarness.swift`.
- `scripts/make-secrets.sh` — writes `Config/Secrets.xcconfig` from `../xournal-web/.env.local`. Prints only `written`.
- `XOPP_REGEN_FIXTURES=1` with the `FixtureGenerator` test rewrites `Tests/Fixtures/kallio` (notebooks and reference renders), its goldens and the app's sample notebook. Do that only when a change to the files or the drawing is meant.

## Machine rules

```
MACHINE RULES — this is a 16 GB Mac that shut down twice on 19–20 Nov 2026. Follow these exactly.

1. One heavy thing at a time, machine-wide: one simulator, one Xcode build, one browser. Never start
   a second xcodebuild, never boot a second simulator, never run tests in parallel.
2. Before booting a simulator or running UI tests, run:  pgrep -fl "playwright|chrome-headless"
   If anything is listed, another job is using a browser: wait (check every 30 s) until it is gone.
   scripts/uitest.sh does this for you (scripts/sim-guard.sh). Only run UI tests through that script.
3. Disk: the internal disk has about 3 GB free. Check with:  df -g /System/Volumes/Data
   Do not boot a simulator under 3 GB free. DerivedData is symlinked to an external SSD
   (/Volumes/Regular Files/...), but simulators cannot run from the SSD, so they use internal space.
   Do not download simulator runtimes, do not create new simulator devices, do not clear caches.
4. Prefer `scripts/test.sh` (swift test on macOS) for all model, format, geometry, render and sync logic.
   It needs no simulator. Use `scripts/build-app.sh` (compiles for the simulator, boots nothing) to
   check the app builds. Boot a simulator only for the milestone's XCUITests, once, at the end.
5. Always pass `-jobs 4` to xcodebuild and `-j 4` to swift build/test (the scripts do).
6. Shut the simulator down when done:  xcrun simctl shutdown all   (scripts/uitest.sh does it on exit).
   Do not leave Simulator.app or Xcode open.
7. Never run anything in ../xournal-web that starts a browser (`npm run visual`, playwright). You may
   read its source.
8. Never commit secrets. The Supabase host and publishable anon key come from xournal-web's .env.local
   (VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY) into the gitignored Config/Secrets.xcconfig, written by
   scripts/make-secrets.sh. Never print them, never paste them into code, logs, tests or docs.
9. Never read, copy or mention ../xournal-web/fixtures/private/ (student data). Use only the public
   fixtures already in Packages/XoppKit/Tests/Fixtures/.
10. Never hand-edit the .xcodeproj. Edit project.yml and run `xcodegen generate` (/opt/homebrew/bin/xcodegen).
11. If a command hangs or the machine feels slow (swap), stop, shut down the simulator, and report
    instead of retrying in a loop.
```

## Two agents at once (since 2026-11-20)

Up to two implementation agents may work in this checkout at the same time, each in its own file area named in its brief.

- Every build, test and simulator run goes through the scripts (`scripts/test.sh`, `build-app.sh`, `uitest.sh`, `build-device.sh`, `xournalpp-check.sh`) or `scripts/xcb.sh <xcodebuild args>` for ad-hoc xcodebuild. They take `/tmp/xournal-ios-build.lock` and wait for the other agent. Never call `swift test`, `swift build` or `xcodebuild` directly.
- Stay inside your file area. If you must touch a shared file (`project.yml`, `docs/PROGRESS.md`, `AGENTS.md`), keep the edit small and re-read it just before committing.
- Commit only your own paths (`git add <paths>`, never `git add -A` or `git commit -a`). Don't revert, reformat or "fix" the other agent's uncommitted changes. If the build breaks in the other agent's area, wait a few minutes and retry rather than editing their files.

## Sister repos and parity

This is **Kallio Notes** for iPad (repo `emmannyyy/kallio-notes-ios`, formerly `xournal-ios`). Its sisters, all private under `emmannyyy`: `kallio-notes-web` (the reference), `kallio-notes-android`, `kallio-notes-linux`, `kallio-notes-windows`. Local checkouts keep their old `xournal-*` folder names, side by side in `~/Desktop/All Repos/`. See README.md "Sister apps". Brand rules (what to rename, what must keep `xournal`): `docs/BRAND.md`.
- When you finish a feature, check whether the other two apps have it. If not, say so in your report (and in the PR) so a sub-issue can be opened in that repo.
- Never change the .xopp format or the Supabase tables in only one app without flagging it as a cross-app change.
- Read-only access to sister checkouts unless your brief says otherwise.
