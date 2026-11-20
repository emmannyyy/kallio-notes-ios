#!/bin/bash
# Release archive for App Store Connect / TestFlight.
# Exports an IPA. Does not upload unless you pass --upload.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/build-lock.sh

upload=0
if [[ "${1:-}" == "--upload" ]]; then
  upload=1
elif [[ -n "${1:-}" ]]; then
  echo "usage: scripts/archive.sh [--upload]" >&2
  exit 1
fi

scripts/make-signing.sh
xcodegen generate

# DerivedData is symlinked onto the external SSD. Refuse anywhere else.
archive_root="${HOME}/Library/Developer/Xcode/DerivedData/Archives"
mkdir -p "$archive_root"
resolved="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$archive_root")"
case "$resolved" in
  "/Volumes/Regular Files/"*) ;;
  *)
    echo "refusing to archive: ${resolved} is not on the external volume" >&2
    exit 1
    ;;
esac

archive="${archive_root}/Xournal.xcarchive"
export_dir="${archive_root}/export"
options="${archive_root}/ExportOptions.plist"
rm -rf "$archive" "$export_dir"

xcodebuild \
  -project Xournal.xcodeproj \
  -scheme Xournal \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  -jobs 4 \
  -allowProvisioningUpdates \
  archive

destination="export"
if [[ "$upload" == "1" ]]; then
  destination="upload"
fi

cat > "$options" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>${destination}</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>VCHP3V7CQM</string>
	<key>uploadSymbols</key>
	<true/>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
EOF

xcodebuild \
  -exportArchive \
  -archivePath "$archive" \
  -exportPath "$export_dir" \
  -exportOptionsPlist "$options" \
  -jobs 4 \
  -allowProvisioningUpdates

if [[ "$upload" == "1" ]]; then
  echo "Uploaded to App Store Connect."
else
  echo "Exported ${export_dir} (not uploaded)."
fi
