#!/bin/bash
#
# Builds the Mac app for a release: signed with Developer ID, notarized, zipped, and checked as a
# downloader's Mac would. A rehearsal isn't notarized. Scripts/release.sh runs it, in the copy of the
# sources it made.
#
# Usage: Scripts/release/mac.sh <version> <folder to build in> <zip to make> [--rehearsal]

set -euo pipefail

cd -P "$(dirname "${BASH_SOURCE[0]}")/../.."
# shellcheck source=Scripts/release/common.sh
source Scripts/release/common.sh
# shellcheck source=Scripts/release/notary-key.sh
source Scripts/release/notary-key.sh

readonly VERSION="$1" WORK="$2" ZIP="$3" REHEARSAL="${4:-}"
readonly APP="$WORK/export/Transom.app"

info() {
    plutil -extract "$1" raw "$APP/Contents/Info.plist"
}

# Fails unless the code is signed with everything the notary service asks for.
check_signature() {
    local signature
    codesign --verify --strict "$1" || fail "the signature of $2 is broken"
    signature="$(codesign --display --verbose=2 "$1" 2>&1)"
    grep -q "flags=.*runtime" <<< "$signature" || fail "$2 isn't signed with the hardened runtime"
    grep -q "Authority=Developer ID Application" <<< "$signature" || fail "$2 isn't signed with Developer ID"
    grep -q "^Timestamp=" <<< "$signature" || fail "the signature of $2 has no secure timestamp"
}

zip_app() {
    # Other unzip tools write extended attributes out as files, and Gatekeeper then refuses the app.
    ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" "$1"
}

mkdir -p "$WORK" "$(dirname "$ZIP")"

step "Archiving"
xcodebuild archive -quiet -project "$PROJECT" -scheme Transom -configuration Release \
    -destination "generic/platform=macOS" -derivedDataPath "$WORK/DerivedData" \
    -archivePath "$WORK/Transom.xcarchive" -allowProvisioningUpdates \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$VERSION"

step "Signing with Developer ID"
# Written here, since the team ID stays out of the repository.
plutil -create xml1 "$WORK/ExportOptions.plist"
plutil -insert method -string developer-id "$WORK/ExportOptions.plist"
plutil -insert signingStyle -string automatic "$WORK/ExportOptions.plist"
plutil -insert teamID -string "$(signing_setting DEVELOPMENT_TEAM)" "$WORK/ExportOptions.plist"
xcodebuild -exportArchive -quiet -archivePath "$WORK/Transom.xcarchive" -exportPath "$WORK/export" \
    -exportOptionsPlist "$WORK/ExportOptions.plist" -allowProvisioningUpdates

step "Checking the build"
codesign --verify --deep --strict "$APP" || fail "the app's signature is broken"
check_signature "$APP" "the app"
check_signature "$APP/Contents/Helpers/transom" "the runner"
check_signature "$APP/Contents/Frameworks/Sparkle.framework" "Sparkle"
[[ "$(info CFBundleShortVersionString)" == "$VERSION" ]] || fail "the app isn't version $VERSION"
[[ "$(info CFBundleVersion)" == "$VERSION" ]] || fail "the app's build isn't $VERSION"
[[ "$("$APP/Contents/Helpers/transom" version)" == "transom $VERSION "* ]] || fail "the runner isn't version $VERSION"
# With either of these wrong, nobody's copy would ever update again.
[[ "$(info SUFeedURL)" == "https://$(signing_setting UPDATES_SITE)/appcast.xml" ]] || fail "the app looks for updates at $(info SUFeedURL)"
[[ "$(info SUPublicEDKey)" == "$(signing_setting UPDATES_PUBLIC_KEY)" ]] || fail "the app has another update key"

if [[ -z $REHEARSAL ]]; then
    step "Notarizing, which waits for Apple"
    zip_app "$WORK/submission.zip"
    (with_notary_key submit "$WORK/submission.zip" --wait) | tee "$WORK/notary.log"
    grep -q "status: Accepted" "$WORK/notary.log" || fail "Apple didn't accept the app"
    xcrun stapler staple "$APP"
fi

step "Zipping, and checking it as a downloader's Mac would"
zip_app "$ZIP"
[[ "$(zipinfo -1 "$ZIP" | grep -c '\._' || true)" == 0 ]] || fail "the zip has ._ files in it, which Gatekeeper refuses"
unzipped="$WORK/unzipped"
rm -rf "$unzipped"
mkdir "$unzipped"
unzip -q "$ZIP" -d "$unzipped"
codesign --verify --deep --strict "$unzipped/Transom.app" || fail "the unzipped app's signature is broken"
if [[ -z $REHEARSAL ]]; then
    xattr -w com.apple.quarantine "0081;00000000;Safari;" "$unzipped/Transom.app"
    spctl -a -vv -t exec "$unzipped/Transom.app" 2>&1 | tee "$WORK/gatekeeper.log"
    grep -q "accepted" "$WORK/gatekeeper.log" || fail "Gatekeeper refuses the app"
fi
rm -rf "$unzipped"
