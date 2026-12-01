#!/bin/sh
# Archive Signet Go and send it to App Store Connect (TestFlight), or only export the IPA.
#   scripts/testflight.sh            archive, then upload
#   scripts/testflight.sh --export   archive, then write build/export/Signet.ipa
# Signs with the Apple Distribution certificate of team CP8YGC8C4P through the account signed
# in to Xcode (automatic signing). Version and build come from git (scripts/stamp-version.sh):
# commit and tag first, so the build matches a commit and is not stamped "-dirty".
set -eu
cd "$(dirname "$0")/.."

# /usr/bin/rsync (used by the export) starts its server half from PATH; Homebrew's rsync 3.x
# rejects its -E option and the export fails with "Copy failed". Keep to the system tools.
PATH=/usr/bin:/bin:/usr/sbin:/sbin:$(dirname "$(xcrun -f xcodebuild)")
export PATH

DESTINATION=upload
[ "${1:-}" = "--export" ] && DESTINATION=export

if [ -n "$(git status --porcelain)" ]; then
  echo "warning: uncommitted changes; the build will be stamped -dirty" >&2
fi

command -v xcodegen >/dev/null 2>&1 || PATH=$PATH:/opt/homebrew/bin
xcodegen generate

rm -rf build/SignetGo.xcarchive build/export
xcodebuild -project SignetGo.xcodeproj -scheme SignetGo -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/SignetGo.xcarchive \
  -allowProvisioningUpdates archive | grep -E "error:|Stamped|\*\* ARCHIVE"

OPTIONS="$(mktemp -t signet-export).plist"
cat > "$OPTIONS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$DESTINATION</string>
<key>teamID</key><string>CP8YGC8C4P</string>
<key>signingStyle</key><string>automatic</string>
<key>uploadSymbols</key><true/>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath build/SignetGo.xcarchive -exportPath build/export \
  -exportOptionsPlist "$OPTIONS" -allowProvisioningUpdates
rm -f "$OPTIONS"
