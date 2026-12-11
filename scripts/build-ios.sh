#!/usr/bin/env bash
# Archives the iPhone and iPad app and uploads it to App Store Connect for
# TestFlight. It never submits for App Review: that is a manual, deliberate step
# (docs/RELEASE.md).
#
# Requirements: Xcode signed in to team 5JMD3VSD7N, or an App Store Connect
# API key:
#   ASC_KEY_PATH=~/.appstoreconnect/AuthKey_XXXX.p8 ASC_KEY_ID=XXXX ASC_ISSUER_ID=<uuid>
#
#   BUILD_NUMBER=2 scripts/build-ios.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-$(grep -m1 'MARKETING_VERSION' project.yml | sed -E 's/.*"([^"]+)".*/\1/')}"
BUILD_NUMBER="${BUILD_NUMBER:-$(grep -m1 'CURRENT_PROJECT_VERSION' project.yml | sed -E 's/.*"([^"]+)".*/\1/')}"
ARCHIVE="build/ios/RemoteDisplay.xcarchive"
AUTH=()
if [[ -n "${ASC_KEY_PATH:-}" ]]; then
  AUTH=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

rm -rf build/ios && mkdir -p build/ios
python3 scripts/l10n.py --check
xcodegen generate --quiet

echo "▸ Archiving Remote Display $VERSION ($BUILD_NUMBER)"
xcodebuild archive \
  -project RemoteDisplay.xcodeproj -scheme RemoteDisplayiOS -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates ${AUTH[@]+"${AUTH[@]}"} \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

echo "▸ Uploading to App Store Connect (TestFlight)"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist scripts/export/ExportOptions-ios.plist \
  -exportPath build/ios/export \
  -allowProvisioningUpdates ${AUTH[@]+"${AUTH[@]}"}

echo "✔ Uploaded build $BUILD_NUMBER. It appears in TestFlight after processing."
echo "  App Store submission is NOT automatic."
