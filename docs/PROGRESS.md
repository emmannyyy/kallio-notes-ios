# Progress

One milestone per session. Update this file at the end of each milestone: what landed, test counts, and gaps.

| Milestone | Status | Notes |
| --- | --- | --- |
| M0 Scaffolding | blocked | Package tests and app build passed. UI smoke test not run: `df -g` shows 2 GB free. |
| M1a Core types and stroke builder | not started | |
| M1b Stroke painter and wet-ink planner | not started | |
| M1c Canvas shell | not started | |
| M1d Wet ink and input pipeline | not started | |
| M1e Pen feel and latency numbers | not started | |
| M2a Read .xopp | not started | |
| M2b Write .xopp and round trip | not started | |
| M2c Document session and local library | not started | |
| M2d Draw text, images, formulas, paper | not started | |
| M3a PDF backgrounds | not started | |
| M3b PDF export, print, covers | not started | |
| M4a Eraser, squiggle, Pencil double-tap | not started | |
| M4b Toolbar, presets, prefs, keyboard | not started | |
| M4c Hold-to-snap and shapes | not started | |
| M4d Ruler | not started | |
| M4e Select | not started | |
| M4f Multi-finger commands, clipboard, images | not started | |
| M4g Text tool | not started | |
| M4h LaTeX | not started | |
| M4i Layers and page actions | not started | |
| M4j Page sidebar and paper templates | not started | |
| M5a Sync rules | not started | |
| M5b Supabase, sign-in, access | not started | |
| M5c Library screen | not started | |
| M5d Open, save, sync | not started | |
| M6a Speed and memory | not started | |
| M6b Look and small touches | not started | |
| M6c Release prep | not started | |
| M7 Optional extras | not started | Only if asked. |

## M0 — Scaffolding

Empty iPad app, XoppKit package (four libraries, four test targets), machine-safe scripts, 12 public fixtures copied. Not committed: the smoke UI test has not passed.

- `scripts/test.sh`: 4 tests, 0 failures (XoppCore, XoppRender, XoppLatex, XoppSync). Ran twice on macOS.
- `scripts/build-app.sh`: succeeded. Simulator binary at `Debug-iphonesimulator/Xournal.app` (arm64 + x86_64). Boots nothing.
- `scripts/uitest.sh`: not run. `df -g /System/Volumes/Data` shows 2 GB available (about 2.56 GiB). Section 7 forbids booting a simulator under 3 GB.
- iPad check: none

Gaps: SwiftMath is not linked yet (M4h adds it with the LaTeX renderer). `supabase-swift` is not linked yet (M5b adds it). `scripts/gen-goldens.sh` is a placeholder until M1a and M2b. Source subfolders (`Xml/`, `Ink/`, …) arrive with the files that fill them. No development team, so the project uses an ad-hoc simulator identity (`CODE_SIGN_IDENTITY = -`).
