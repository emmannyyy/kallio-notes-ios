#!/bin/bash
# Screenshots of any toolbar popover, sheet or screen, without XCUITest.
# Uses only `xcrun simctl` and the DEBUG launch arguments in App/Debug/ShotHarness.swift.
#
# Usage:  scripts/p7-shots.sh [options] <outdir> [surface ...]
#   no surfaces        every surface the app lists (`-xwShow list`)
#   --list             print the surface names and exit (boots the 11" simulator once)
#   --quick            11" portrait, light, default text size only
#   --sizes a,b        from 11-portrait,11-landscape,13-landscape,11-split320 (default: all four)
#   --appearances a,b  from light,dark (default: both)
#   --dt a,b           from default,xl (default: both; xl is `extra-extra-large`)
#   --doc kind         notebook to open: blank (default), pdf or board
#   --no-build         reuse the app already in DerivedData
#   --build-only       build the app and exit (boots nothing)
#
# Time: about 4 s a shot plus 25 s per simulator boot. 4 surfaces at all sizes (64 shots) took 6
# minutes; every surface at all sizes is 512 shots, about 40 minutes, so name the ones you changed.
#
# Files:  <outdir>/<surface>__ipad<11|13>-<portrait|landscape|split320>__<light|dark>__<dt-default|dt-xl>.png
#         <outdir>/report.tsv lists each shot, whether the app reached the state, and its window size.
#
# On a shared Mac queue the whole run as one job, for example:
#   "/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" p7-shots scripts/p7-shots.sh /path/out pen more
#
# Environment: P7_DD (DerivedData; keep it off a nearly full internal disk), P7_DEVICE_11,
# P7_DEVICE_13 (simulator names), P7_SPLIT (split width in points, default 320).
#
# Split View is simulated: the app's window is narrowed and made compact; it is not real
# multitasking. Simulators boot headless (Simulator.app is not opened), so nothing is heard.
set -euo pipefail
export P7_CWD="${P7_CWD:-$PWD}"
cd "$(dirname "$0")/.."
usage() { sed -n '2,/^set -euo/p' "scripts/p7-shots.sh" | sed '$d' | sed 's/^# \{0,1\}//'; }
TIMEOUT_BIN="$(command -v timeout || command -v gtimeout || true)"
run_timeout() {
  local secs="$1"; shift
  if [[ -n "$TIMEOUT_BIN" ]]; then
    "$TIMEOUT_BIN" "$secs" "$@"
  else
    perl -e 'alarm shift; exec @ARGV' "$secs" "$@"
  fi
}
# Help must not wait for the build lock.
case " $* " in *" -h "*|*" --help "*) usage; exit 0 ;; esac
source scripts/build-lock.sh

BUNDLE=com.studyszn.xournal
DD="${P7_DD:-/Volumes/Regular Files/Repos/kallio-qa/tmp/p7-shots-dd}"
NAME_11="${P7_DEVICE_11:-iPad Pro 11-inch (M5)}"
NAME_13="${P7_DEVICE_13:-iPad Air 13-inch (M3)}"
SPLIT="${P7_SPLIT:-320}"

SIZES="11-portrait,11-landscape,11-split320,13-landscape"
APPEARANCES="light,dark"
TEXT_SIZES="default,xl"
DOC=""
BUILD=1
BUILD_ONLY=0
LIST=0
OUT=""
SURFACES=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --quick) SIZES="11-portrait"; APPEARANCES="light"; TEXT_SIZES="default" ;;
    --sizes) SIZES="$2"; shift ;;
    --appearances) APPEARANCES="$2"; shift ;;
    --dt) TEXT_SIZES="$2"; shift ;;
    --doc) DOC="$2"; shift ;;
    --no-build) BUILD=0 ;;
    --build-only) BUILD_ONLY=1 ;;
    --list) LIST=1 ;;
    -*) echo "unknown option $1" >&2; exit 2 ;;
    *) if [[ -z "$OUT" ]]; then OUT="$1"; else SURFACES+=("$1"); fi ;;
  esac
  shift
done

if [[ $LIST -eq 0 && $BUILD_ONLY -eq 0 ]]; then
  [[ -n "$OUT" ]] || { usage >&2; exit 2; }
  [[ "$OUT" = /* ]] || OUT="$P7_CWD/$OUT"
  mkdir -p "$OUT"
fi

started=$SECONDS

if [[ $BUILD -eq 1 ]]; then
  echo "[p7-shots] building"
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
fi
APP="$DD/Build/Products/Debug-iphonesimulator/Xournal.app"
[[ -d "$APP" ]] || { echo "no app at $APP (run without --no-build)" >&2; exit 1; }
built=$((SECONDS - started))
if [[ $BUILD_ONLY -eq 1 ]]; then
  echo "[p7-shots] built in ${built}s: $APP"
  exit 0
fi

# iPadOS ignores `requestGeometryUpdate` for an app that can be multitasked, so install a copy of
# the built app that asks for full screen. Only the copy's Info.plist changes, never the repo's.
SHOT_APP="$DD/p7-shots-app/Xournal.app"
rm -rf "$SHOT_APP"
mkdir -p "$(dirname "$SHOT_APP")"
cp -R "$APP" "$SHOT_APP"
plutil -replace UIRequiresFullScreen -bool YES "$SHOT_APP/Info.plist"

udid_of() {
  xcrun simctl list devices available |
    awk -v name="$1" '{ line = $0; sub(/^ +/, "", line); if (index(line, name " (") == 1) { rest = substr(line, length(name) + 3); sub(/\).*/, "", rest); print rest; exit } }'
}

BOOTED=""
# SpringBoard keys changed for this run, as "key=old value" ("absent" when it was not set).
CHANGED=()

# In iPadOS "Windowed Apps" or Stage Manager the app floats over the Home Screen and a landscape
# request only reshapes its window, so screenshots need "Full Screen Apps" mode.
full_screen_apps() {
  local key old
  CHANGED=()
  for key in SBChamoisWindowingEnabled SBMedusaMultitaskingEnabled; do
    old="$(xcrun simctl spawn "$BOOTED" defaults read com.apple.springboard "$key" 2>/dev/null || echo absent)"
    [[ "$old" != 0 ]] || continue
    CHANGED+=("$key=$old")
    xcrun simctl spawn "$BOOTED" defaults write com.apple.springboard "$key" -bool NO
  done
  [[ ${#CHANGED[@]} -gt 0 ]] || return 0
  echo "[p7-shots] switching to Full Screen Apps (put back afterwards)"
  xcrun simctl shutdown "$BOOTED"
  xcrun simctl boot "$BOOTED"
  run_timeout 90 xcrun simctl bootstatus "$BOOTED" >/dev/null
}

restore_multitasking() {
  local entry key old
  for entry in ${CHANGED[@]+"${CHANGED[@]}"}; do
    key="${entry%%=*}"
    old="${entry#*=}"
    if [[ "$old" == absent ]]; then
      xcrun simctl spawn "$BOOTED" defaults delete com.apple.springboard "$key" >/dev/null 2>&1 || true
    else
      xcrun simctl spawn "$BOOTED" defaults write com.apple.springboard "$key" -bool YES >/dev/null 2>&1 || true
    fi
  done
  CHANGED=()
}

shutdown_device() {
  [[ -n "$BOOTED" ]] || return 0
  xcrun simctl terminate "$BOOTED" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl ui "$BOOTED" appearance light >/dev/null 2>&1 || true
  xcrun simctl ui "$BOOTED" content_size large >/dev/null 2>&1 || true
  xcrun simctl status_bar "$BOOTED" clear >/dev/null 2>&1 || true
  restore_multitasking
  xcrun simctl shutdown "$BOOTED" >/dev/null 2>&1 || true
  BOOTED=""
}
trap shutdown_device EXIT
trap 'exit 130' INT TERM

boot_device() {
  local name="$1" udid free
  udid="$(udid_of "$name")"
  [[ -n "$udid" ]] || { echo "no simulator named '$name'" >&2; exit 1; }
  free="$(df -g /System/Volumes/Data | awk 'NR == 2 { print $4 }')"
  if [[ "$free" -lt 4 ]]; then
    echo "only ${free} GB free on the internal disk (need 4); not booting" >&2
    exit 1
  fi
  scripts/sim-guard.sh
  echo "[p7-shots] booting $name"
  BOOTED="$udid"
  xcrun simctl boot "$udid"
  run_timeout 90 xcrun simctl bootstatus "$udid" >/dev/null
  full_screen_apps
  xcrun simctl install "$udid" "$SHOT_APP"
  xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 >/dev/null 2>&1 || true
}

# Launch with the harness arguments and wait for its ready file. Sets $READY to its path.
READY=""
launch() {
  xcrun simctl terminate "$BOOTED" "$BUNDLE" >/dev/null 2>&1 || true
  READY="$(xcrun simctl get_app_container "$BOOTED" "$BUNDLE" data)/Library/Caches/xw-shot-ready.txt"
  rm -f "$READY"
  xcrun simctl launch "$BOOTED" "$BUNDLE" -xwUITest -xwResetLibrary -xwLibrary -xwHideDebugChrome "$@" >/dev/null
  local tries=0
  while [[ ! -f "$READY" ]]; do
    tries=$((tries + 1))
    [[ $tries -le 200 ]] || return 1
    sleep 0.2
  done
}

field() { sed -n "s/^$1=//p" "$READY" 2>/dev/null; }

surface_list() {
  launch -xwShow list || { echo "the app did not list its surfaces" >&2; exit 1; }
  field surfaces
}

if [[ $LIST -eq 1 ]]; then
  boot_device "$NAME_11"
  surface_list | tr ' ' '\n'
  exit 0
fi

REPORT="$OUT/report.tsv"
printf 'file\tstatus\twindow\torientation\tstyle\tcontent_size\tproblems\n' > "$REPORT"
shots=0
failed=0

shoot() { # surface size appearance textsize
  local surface="$1" size="$2" appearance="$3" text="$4"
  local device="${size%%-*}" shape="${size#*-}" orient args file status problems
  orient="$shape"
  args=()
  if [[ "$shape" == split320 ]]; then
    orient=landscape
    args+=(-xwSplitWidth "$SPLIT")
    shape="split$SPLIT"
  fi
  [[ -z "$DOC" ]] || args+=(-xwDoc "$DOC")
  file="${surface}__ipad${device}-${shape}__${appearance}__dt-${text}.png"
  xcrun simctl ui "$BOOTED" appearance "$appearance"
  if [[ "$text" == xl ]]; then
    xcrun simctl ui "$BOOTED" content_size extra-extra-large
  else
    xcrun simctl ui "$BOOTED" content_size large
  fi
  shots=$((shots + 1))
  if ! launch -xwShow "$surface" -xwOrient "$orient" ${args[@]+"${args[@]}"}; then
    printf '%s\ttimeout\t\t\t\t\tno ready file (crash or hang)\n' "$file" >> "$REPORT"
    echo "[p7-shots] TIMEOUT $file"
    failed=$((failed + 1))
    return 0
  fi
  status="$(field status)"
  problems="$(field problems)"
  # Check the app really is in the state the file name claims.
  local want_category=UICTContentSizeCategoryL
  [[ "$text" != xl ]] || want_category=UICTContentSizeCategoryXXL
  [[ "$(field orientation)" == "$orient" ]] || { status=problem; problems="$problems; orientation is $(field orientation)"; }
  [[ "$(field style)" == "$appearance" ]] || { status=problem; problems="$problems; style is $(field style)"; }
  [[ "$(field contentSize)" == "$want_category" ]] || { status=problem; problems="$problems; text size is $(field contentSize)"; }
  if [[ "$shape" == split* && "$(field window)" != "${SPLIT}x"* ]]; then
    status=problem
    problems="$problems; window is $(field window)"
  fi
  if ! run_timeout 60 xcrun simctl io "$BOOTED" screenshot --type=png "$OUT/$file" >/dev/null 2>&1; then
    rm -f "$OUT/$file"
    printf '%s\tscreenshot-timeout\t%s\t%s\t%s\t%s\t%s\n' "$file" "$(field window)" "$(field orientation)" \
      "$(field style)" "$(field contentSize)" "simctl io screenshot timed out after 60s or failed" >> "$REPORT"
    echo "[p7-shots] SCREENSHOT TIMEOUT/FAIL $file"
    failed=$((failed + 1))
    return 1
  fi
  upright "$OUT/$file" "$(field orientation)"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$file" "$status" "$(field window)" "$(field orientation)" \
    "$(field style)" "$(field contentSize)" "$problems" >> "$REPORT"
  if [[ "$status" != ok ]]; then
    echo "[p7-shots] PROBLEM $file: $problems"
    failed=$((failed + 1))
  else
    echo "[p7-shots] $file"
  fi
}

# simctl screenshots keep the panel's portrait pixels: turn a landscape app upright.
upright() {
  local file="$1" orientation="$2" w h
  [[ "$orientation" == landscape ]] || return 0
  w="$(sips -g pixelWidth "$file" | awk '/pixelWidth/ { print $2 }')"
  h="$(sips -g pixelHeight "$file" | awk '/pixelHeight/ { print $2 }')"
  if [[ "$w" -lt "$h" ]]; then
    sips -r 270 "$file" >/dev/null
  fi
}

for device in 11 13; do
  sizes=()
  for size in ${SIZES//,/ }; do
    case "$size" in
      11-portrait|11-landscape|11-split320|13-landscape) ;;
      *) echo "unknown size $size" >&2; exit 2 ;;
    esac
    [[ "${size%%-*}" != "$device" ]] || sizes+=("$size")
  done
  [[ ${#sizes[@]} -gt 0 ]] || continue
  if [[ $device == 11 ]]; then boot_device "$NAME_11"; else boot_device "$NAME_13"; fi
  if [[ ${#SURFACES[@]} -eq 0 ]]; then
    read -r -a SURFACES <<< "$(surface_list)"
  fi
  for surface in "${SURFACES[@]}"; do
    for size in "${sizes[@]}"; do
      for appearance in ${APPEARANCES//,/ }; do
        for text in ${TEXT_SIZES//,/ }; do
          if ! shoot "$surface" "$size" "$appearance" "$text"; then
            echo "[p7-shots] aborting remaining shots on device $device after screenshot failure" >&2
            break 4
          fi
        done
      done
    done
  done
  shutdown_device
done

total=$((SECONDS - started))
echo "[p7-shots] $shots shots, $failed with problems, build ${built}s, total ${total}s. Report: $REPORT"
[[ $failed -eq 0 ]]
