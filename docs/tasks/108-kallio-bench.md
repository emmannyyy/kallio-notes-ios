# 108 — Speed benchmarks for `.kallio` (iPad)

Worktree: `/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f108`, branch `kallio/108-bench`.
Depends on cards 104 and 105. Targets: `/Volumes/Regular Files/Repos/kallio-qa/specs/performance-targets.md` — read
it; the ids T1…T11 below refer to it. Rules: `docs/tasks/1xx-RULES.md`. Existing perf tests to copy the style of:
`Tests/XoppCoreTests/ParsePerfTests.swift`, `WritePerfTests.swift`, `HitPerfTests.swift`,
`Tests/XoppRenderTests/RenderPerfTests.swift`; the app's `App/Debug/LatencyHUD.swift`, `Replay.swift`,
`LaunchTiming.swift`; `Packages/XoppKit/Sources/KallioEditor/PerfCounters.swift`.

## Part A — package benchmarks (`Tests/XoppKallioTests/KallioBenchTests.swift`)

Each test builds its notebook in a temp folder (seeded, same content as the `bench-*` rows of the targets doc),
measures with `ContinuousClock`, takes the **median of 5 runs after 1 warm-up** (except one-shot builds), prints one
line `BENCH <id> <name> <value> <unit> target <target>`, and asserts the **hard ceiling** only inside `#if !DEBUG`.

| Test | Measures | Print |
|---|---|---|
| `testT1aOpen500` | `KallioNotebook.open` of bench-500 (no page loaded) | ms |
| `testT1bScaling` | open of bench-500 ÷ open of a 5-page notebook | ratio |
| `testT2aDecodeDense` | load of the dense page (5,000 × 100 pressure points) into the model (`page.load()`), fresh open each run | ms |
| `testT2bFirstPage500` | open bench-500 + load page 1 + render page 1 at 2× into a bitmap with `PageRenderer` | ms |
| `testT5Erase` | 200 eraser moves across the dense page with the app's eraser hit test + cut (`EraseEdits`), p95 per move; plus moves over an empty corner: points visited (there is no counter today: add a test-visible counter in the eraser
hit test, compiled only under `#if DEBUG` or behind an `internal static var` the test reads) | ms, count |
| `testT6SaveOneStroke` | bench-500 open, insert one stroke on page 250, `planSave` (main-thread part, report separately as T6a) + `write()` incl. fsync | ms, ms, bytes appended (T6b) |
| `testT6Repeated` | 200 one-stroke saves in a row; report the p95 save time and the file's dead bytes, then `compactIfNeeded(force: true)` time (T11) | ms, MB, ms |
| `testT7Export100` | PDF export of 100 pages of a PDF-backed notebook with ink, with the app's PDF exporter (`XoppRender/Export`) | s |
| `testT8Memory` | resident memory (`task_info` `phys_footprint`) after open bench-500 and loading every page once | MB |
| `testT10ImportXopp` | `.xopp` with bench-500's content → `read(data:)` → `KallioNotebook.create` | s |
| `testCompare` | the same open + first page with today's `.xopp` path (`read(data:)` of an equivalent `.xopp`) | ms |

Run in release: `scripts/test.sh -c release --filter KallioBenchTests`.

## Part B — simulator harness (scroll and pen)

Add a DEBUG launch argument `-xwBench <name>` handled in `App/Debug/` (new file `App/Debug/KallioBench.swift`):
1. `-xwBench scroll`: creates bench-500 in the UI-test library (`-xwUITest` space), opens it, waits for the first
   page, then scrolls programmatically (the scroll view's `setContentOffset` in steps driven by `CADisplayLink`, a
   constant 3,000 pt/s, top to bottom, then a fling-like decay) while recording every frame's duration from
   `CADisplayLink.targetTimestamp`/`timestamp` deltas and the number of visible tiles still blank (use the tile
   controller's existing state). At the end it writes the results file and a ready file (as `scripts/p7-shots.sh`
   does) and then calls `exit(0)`. It prints `BENCH T3 scroll p50 <ms> p95 <ms> max <ms> long-frames <n>`
   and `BENCH T3a blank-tile-max <ms>` to the console and writes the same into
   `Library/Caches/kallio-bench.txt`.
2. `-xwBench pen`: opens bench-dense and replays a 240 Hz synthetic stroke for 10 s through the same path
   `App/Debug/Replay.swift` uses; prints `BENCH T4a per-sample p99 <ms> dropped <n> net-retained-bytes <n>` (`malloc_zone_statistics`
   `size_in_use` before/after: this is net retained memory, not an allocation count; the zero-allocation check
   needs Instruments on the owner's iPad and is listed as an owner to-do).
3. `-xwBench open`: cold-open bench-500 from the library 10 times (close the tab between), prints T1 (tap to first
   frame with page frames) and T2 (to all visible tiles final) p50/p95.
4. A script `scripts/kallio-bench.sh` that, through `scripts/sim-guard.sh`, boots the iPad Pro 11-inch (M5)
   simulator (muted: `defaults write com.apple.iphonesimulator MuteAudio -bool YES`… use what `scripts/uitest.sh`
   does), installs the Debug build, runs each of the three with `xcrun simctl launch` (no `--console-pty`; wait for
   the ready file in the app container with a 300 s timeout, then `xcrun simctl terminate`), collects the
   `BENCH` lines into `$1` (an output file), and shuts the simulator down — all in one script so it is one
   `kallio-heavy` job.

## Commands

```bash
cd "/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f108"
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-108-a scripts/test.sh -c release --filter KallioBenchTests
xcodegen generate
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-108-b scripts/kallio-bench.sh "/Volumes/Regular Files/Repos/kallio-qa/tmp/kallio-bench-sim.txt"
```

## Done

Both commands run to the end; the PR body has the full `BENCH` table (value vs target, pass/miss) for Part A (this
Mac, release) and Part B (simulator); PR `Kallio speed benchmarks (card 108)`. Misses are reported, not fixed here
(the lead writes fix cards).

## Do not touch

Production behaviour: everything new is DEBUG-only or test-only. Licence files.
