#!/bin/bash
# Run by the App Store lanes (store/ship.json "prebuild"): the .xcodeproj is generated and git-ignored.
# xcodegen also rewrites App/Info.plist. The committed file is put back, and a difference is an error
# because project.yml and App/Info.plist must agree before anything is archived (issue #89).
set -euo pipefail
cd "$(dirname "$0")/.."

saved="$(mktemp)"
cp App/Info.plist "$saved"
trap 'cp "$saved" App/Info.plist; rm -f "$saved"' EXIT

xcodegen generate --quiet

if ! cmp -s "$saved" App/Info.plist; then
  echo "store-prebuild: xcodegen changes App/Info.plist (restored). Fix info.properties in project.yml." >&2
  diff "$saved" App/Info.plist >&2 || true
  exit 1
fi
