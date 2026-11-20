#!/bin/bash
# Swift package tests on macOS. Does not boot a simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/build-lock.sh

# Debug saves in the app leave this off. Tests compare a cache hit with a fresh walk.
export XOPP_VERIFY_CACHE=1

volume="/Volumes/Regular Files"
scratch="${volume}/XcodeStorage/xournal-ios/spm"

if [[ -d "$volume" ]]; then
  mkdir -p "$scratch"
  exec swift test --package-path Packages/XoppKit --scratch-path "$scratch" -j 4 "$@"
fi

avail="$(df -g /System/Volumes/Data | awk 'NR==1 { for (i = 1; i <= NF; i++) if ($i == "Available") col = i } NR == 2 { print $col }')"
if [[ "${avail:-0}" -lt 5 ]]; then
  echo "refusing to run: external volume not mounted and /System/Volumes/Data has ${avail:-?} GB free (need 5)" >&2
  exit 1
fi

exec swift test --package-path Packages/XoppKit -j 4 "$@"
