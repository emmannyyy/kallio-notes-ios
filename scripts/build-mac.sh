#!/bin/bash
# Usage: scripts/build-mac.sh [Debug|Release]   Prints the .app path on the last line.
# Builds the macOS app (KallioMac). Run it through the build queue: it compiles.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-Debug}"
DD="${KALLIO_DD:?set KALLIO_DD to a DerivedData folder under kallio-qa/tmp}"
xcodegen generate >/dev/null
xcodebuild -project Xournal.xcodeproj -scheme KallioMac -configuration "$CONFIG" \
  -destination 'platform=macOS' -derivedDataPath "$DD" -jobs 4 -quiet build
echo "$DD/Build/Products/$CONFIG/Kallio Notes.app"
