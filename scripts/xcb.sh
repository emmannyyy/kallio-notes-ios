#!/bin/bash
# Run any ad-hoc xcodebuild command under the shared build lock.
# Usage: scripts/xcb.sh build-for-testing -project Xournal.xcodeproj -scheme Xournal ...
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/build-lock.sh
exec xcodebuild -jobs 4 "$@"
