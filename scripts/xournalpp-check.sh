#!/bin/bash
# Open a .xopp written by XoppCore in desktop Xournal++ and export a PNG.
# Not part of scripts/test.sh. One file at a time. Output goes to .diff/ (gitignored).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/build-lock.sh

bin="/Applications/Xournal++.app/Contents/MacOS/xournalpp"
if [[ ! -x "$bin" ]]; then
  echo "Xournal++ not found at $bin" >&2
  exit 1
fi
if [[ $# -lt 1 ]]; then
  echo "usage: scripts/xournalpp-check.sh file.xopp [more.xopp...]" >&2
  exit 1
fi

mkdir -p .diff
for file in "$@"; do
  if [[ ! -f "$file" ]]; then
    echo "missing $file" >&2
    exit 1
  fi
  base="$(basename "$file" .xopp)"
  out=".diff/${base}.png"
  rm -f "$out" ".diff/${base}-"*.png
  echo "checking $file"
  "$bin" --create-img="$out" --export-png-dpi=72 "$file"
  shopt -s nullglob
  pngs=( ".diff/${base}.png" ".diff/${base}-"*.png )
  shopt -u nullglob
  if [[ ${#pngs[@]} -eq 0 ]]; then
    echo "Xournal++ wrote no png for $file" >&2
    exit 1
  fi
  for png in "${pngs[@]}"; do
    if [[ ! -s "$png" ]]; then
      echo "empty png $png" >&2
      exit 1
    fi
    echo "wrote $png"
  done
done
