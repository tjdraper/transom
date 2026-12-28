#!/usr/bin/env bash
# Makes a zip of the Mac app and the sample files that opens on any Mac: signed with Developer ID,
# notarized, and checked as a downloaded copy. Needs a Developer ID Application certificate, and an
# App Store Connect API key in the login Keychain, under the service named below, as the accounts
# key-id, issuer-id, and private-key (base64).
set -euo pipefail
cd "$(dirname "$0")/.."
readonly SERVICE="${ASC_KEYCHAIN_SERVICE:-App Store Connect API Key}"
readonly WORK="build/package"
readonly FOLDER="$WORK/Transom Prototype"
readonly APP="$FOLDER/TransomPrototype.app"
readonly ZIP="$WORK/TransomPrototype.zip"

keychain_value() { security find-generic-password -s "$SERVICE" -a "$1" -w; }
zip_clean() { ditto -c -k --norsrc --noextattr --noacl --keepParent "$1" "$2"; }

Scripts/make-samples.sh
rm -rf "$WORK"
mkdir -p "$FOLDER/Samples"
xcodebuild -quiet -project Apple/TransomPrototype.xcodeproj -scheme TransomPrototype -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath build/apple-package ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO build > "$WORK/build.log" 2>&1 || { grep -E 'error:' "$WORK/build.log"; exit 1; }
ditto build/apple-package/Build/Products/Release/TransomPrototype.app "$APP"
codesign --force --options runtime --timestamp --sign "Developer ID Application" "$APP"
codesign --verify --deep --strict "$APP"

keys="$(mktemp -d)"
trap 'rm -rf "$keys"' EXIT
key_id="$(keychain_value key-id)"
keychain_value private-key | base64 --decode > "$keys/key.p8"
zip_clean "$APP" "$WORK/submission.zip"
xcrun notarytool submit "$WORK/submission.zip" --key "$keys/key.p8" --key-id "$key_id" \
  --issuer "$(keychain_value issuer-id)" --wait | grep -E 'status:' | tail -1
xcrun stapler staple -q "$APP"

cp build/samples/{functions-9k.php,tcpdf-25k.php,minified-1mb.js,log-100mb.log} "$FOLDER/Samples/"
zip_clean "$FOLDER" "$ZIP"

[[ "$(zipinfo -1 "$ZIP" | grep -c '\._' || true)" == 0 ]] || { echo "The zip has ._ files" >&2; exit 1; }
unzip -q "$ZIP" -d "$WORK/unzipped"
downloaded="$WORK/unzipped/Transom Prototype/TransomPrototype.app"
xattr -w com.apple.quarantine "0081;00000000;Safari;" "$downloaded"
spctl -a -vv -t exec "$downloaded" 2>&1 | sed '/^origin=/d'
lipo -archs "$downloaded/Contents/MacOS/TransomPrototype"
ls -lh "$ZIP" | awk '{print $5}'
rm -rf "$WORK/unzipped" "$WORK/submission.zip"
