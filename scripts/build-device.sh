#!/bin/bash
# Debug build for a real iPad. Installs when one is connected and paired.
# If none is connected, the build is left in DerivedData and the install command is printed.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/build-lock.sh

scripts/make-signing.sh
xcodegen generate

xcodebuild \
  -project Xournal.xcodeproj \
  -scheme Xournal \
  -configuration Debug \
  -destination 'generic/platform=iOS' \
  -jobs 4 \
  -allowProvisioningUpdates \
  build

settings="$(xcodebuild \
  -project Xournal.xcodeproj \
  -scheme Xournal \
  -configuration Debug \
  -destination 'generic/platform=iOS' \
  -showBuildSettings \
  -jobs 4)"
build_dir="$(printf '%s\n' "$settings" | awk -F ' = ' '/ TARGET_BUILD_DIR / { print $2; exit }')"
app="${build_dir}/Xournal.app"

if [[ ! -d "$app" ]]; then
  echo "The Debug build finished, but ${app} was not found."
  exit 1
fi

echo "Built ${app}"

devices="$(xcrun devicectl list devices 2>/dev/null || true)"
printf '%s\n' "$devices"

# A connected or paired iPad. The identifier is the UUID on that row.
ipad="$(printf '%s\n' "$devices" | grep -i 'iPad' | grep -E -i 'connected|paired|available' | head -1 || true)"
if [[ -z "$ipad" ]]; then
  echo "No iPad is connected. Install later with:"
  echo "  xcrun devicectl device install app --device <UUID> \"${app}\""
  exit 0
fi

device_id="$(printf '%s\n' "$ipad" | grep -oE '[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}' | head -1 || true)"
if [[ -z "$device_id" ]]; then
  echo "An iPad is listed, but its identifier was not on that line:"
  echo "  ${ipad}"
  echo "Install with:"
  echo "  xcrun devicectl device install app --device <UUID> \"${app}\""
  exit 0
fi

echo "Installing on ${device_id}"
xcrun devicectl device install app --device "$device_id" "$app"
