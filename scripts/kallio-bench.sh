#!/bin/bash
# Card 108, part B: the simulator speed benchmarks (T1, T2, T3, T3a, T4a).
#
# Builds the Debug app, boots iPad Pro 11-inch (M5) muted and headless, copies the generated
# corpus notebooks into the app's tmp folder, runs `-xwBench scroll`, `-xwBench pen` and
# `-xwBench open` one at a time (`xcrun simctl launch`, no `--console-pty`), waits up to 300 s
# per mode for Library/Caches/kallio-bench.ready, and appends the BENCH lines to <out>.
# Shuts every simulator down on exit. Run the whole thing as one kallio-heavy job:
#
#   "/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-108-b \
#     scripts/kallio-bench.sh "/Volumes/Regular Files/Repos/kallio-qa/tmp/kallio-bench-sim.txt"
#
# Environment: KALLIO_BENCH_DD (DerivedData, keep it on the SSD), KALLIO_BENCH_DEVICE.
set -euo pipefail
export KALLIO_BENCH_CWD="${KALLIO_BENCH_CWD:-$PWD}"
cd "$(dirname "$0")/.."
TIMEOUT_BIN="$(command -v timeout || command -v gtimeout || true)"
run_timeout() {
  local secs="$1"; shift
  if [[ -n "$TIMEOUT_BIN" ]]; then
    "$TIMEOUT_BIN" "$secs" "$@"
  else
    perl -e 'alarm shift; exec @ARGV' "$secs" "$@"
  fi
}
source scripts/build-lock.sh

OUT="${1:-}"
[[ -n "$OUT" ]] || { echo "usage: scripts/kallio-bench.sh <output file>" >&2; exit 2; }
[[ "$OUT" = /* ]] || OUT="$KALLIO_BENCH_CWD/$OUT"

BUNDLE=com.studyszn.xournal
DD="${KALLIO_BENCH_DD:-/Volumes/Regular Files/Repos/kallio-qa/tmp/kallio-bench-dd}"
NAME="${KALLIO_BENCH_DEVICE:-iPad Pro 11-inch (M5)}"
CORPUS="/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-corpus/bench"
MODES=(scroll pen open)

shutdown_sims() { xcrun simctl shutdown all >/dev/null 2>&1 || true; }
trap shutdown_sims EXIT

scripts/sim-guard.sh
# Headless boots still route audio through CoreSimulator; keep the Mac quiet.
defaults write com.apple.iphonesimulator MuteAudio -bool YES

echo "[kallio-bench] building Debug for the simulator"
xcodegen generate --quiet
scripts/xcb.sh build \
  -project Xournal.xcodeproj \
  -scheme Xournal \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$DD" \
  -quiet \
  ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO

APP="$DD/Build/Products/Debug-iphonesimulator/Xournal.app"
[[ -d "$APP" ]] || { echo "[kallio-bench] no app at $APP" >&2; exit 1; }

udid_of() {
  xcrun simctl list devices available |
    awk -v name="$1" '{ line = $0; sub(/^ +/, "", line); if (index(line, name " (") == 1) { rest = substr(line, length(name) + 3); sub(/\).*/, "", rest); print rest; exit } }'
}

UDID="$(udid_of "$NAME")"
[[ -n "$UDID" ]] || { echo "[kallio-bench] no simulator named '$NAME'" >&2; exit 1; }

echo "[kallio-bench] booting $NAME ($UDID)"
xcrun simctl boot "$UDID"
run_timeout 90 xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl install "$UDID" "$APP"

CONTAINER="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)"
CACHE="$CONTAINER/Library/Caches/kallio-bench.txt"
READY="$CONTAINER/Library/Caches/kallio-bench.ready"
mkdir -p "$CONTAINER/tmp"
for file in bench-500.kallio bench-dense.kallio; do
  if [[ -f "$CORPUS/$file" ]]; then
    cp -f "$CORPUS/$file" "$CONTAINER/tmp/$file"
  else
    echo "[kallio-bench] $CORPUS/$file missing; the app will build a small fallback" >&2
  fi
done

mkdir -p "$(dirname "$OUT")"
: > "$OUT"
failures=0

for mode in "${MODES[@]}"; do
  echo "[kallio-bench] $mode"
  rm -f "$CACHE" "$READY"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE" \
    -xwUITest -xwResetLibrary -xwLibrary -xwHideDebugChrome -xwBench "$mode" >/dev/null

  tries=0
  while [[ ! -f "$READY" ]]; do
    tries=$((tries + 1))
    if [[ $tries -gt 1500 ]]; then
      echo "[kallio-bench] $mode: no ready file after 300 s" >&2
      failures=$((failures + 1))
      break
    fi
    sleep 0.2
  done

  if [[ -f "$READY" ]]; then
    status="$(cat "$READY" 2>/dev/null || true)"
    if [[ "$status" != "ok" ]]; then
      echo "[kallio-bench] $mode: $status" >&2
      failures=$((failures + 1))
    fi
    if [[ -f "$CACHE" ]]; then
      grep '^BENCH ' "$CACHE" >> "$OUT" || true
      sed -n 's/^BENCH-NOTE /[kallio-bench] /p' "$CACHE"
    fi
  fi
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
done

echo "[kallio-bench] results in $OUT"
cat "$OUT"
if [[ $failures -gt 0 ]]; then
  echo "[kallio-bench] $failures mode(s) failed" >&2
  exit 1
fi
