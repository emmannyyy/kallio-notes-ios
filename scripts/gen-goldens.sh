#!/bin/bash
# Generate golden vectors by running xournal-web (read-only) with tsx. No browser.
# M1a writes stroke-builder and stabiliser vectors.
# M2a writes per-fixture parse counts and model signatures.
# M2b writes expected.xml per fixture and the edit-case documents.
# M4 writes eraser, recogniser, transform, and structure-edit vectors.
set -euo pipefail
cd "$(dirname "$0")/.."

root="$(pwd)"
web="$(cd "$root/../xournal-web" && pwd)"
tsx="$web/node_modules/.bin/tsx"
out="$root/Packages/XoppKit/Tests/Fixtures/goldens"

if [[ ! -x "$tsx" ]]; then
  echo "tsx not found at $tsx" >&2
  exit 1
fi
case "$out" in
  "$web"|"$web"/*)
    echo "refusing to write inside xournal-web" >&2
    exit 1
    ;;
esac

mkdir -p "$out"
"$tsx" "$root/scripts/goldens/m1a.ts" "$out/m1a.json"
"$tsx" "$root/scripts/goldens/m2a.ts" "$out/m2a.json"
"$tsx" "$root/scripts/goldens/m2b.ts" "$out"
"$tsx" "$root/scripts/goldens/m4.ts" "$out"
