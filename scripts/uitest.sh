#!/bin/bash
# Guarded XCUITests. Always shuts simulators down, including on failure.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/build-lock.sh

shutdown_sims() {
  xcrun simctl shutdown all || true
}
trap shutdown_sims EXIT

scripts/sim-guard.sh

xcodebuild test \
  -project Xournal.xcodeproj \
  -scheme Xournal \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' \
  -jobs 4 \
  -parallel-testing-enabled NO \
  "$@"
