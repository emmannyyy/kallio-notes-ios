#!/bin/bash
# Generate the Xcode project and compile for the simulator. Boots nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/build-lock.sh

xcodegen generate
xcodebuild \
  -project Xournal.xcodeproj \
  -scheme Xournal \
  -destination 'generic/platform=iOS Simulator' \
  -jobs 4 \
  -quiet \
  build \
  CODE_SIGNING_ALLOWED=NO
