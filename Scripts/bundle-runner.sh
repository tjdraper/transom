#!/bin/bash
#
# An Xcode build phase of the Mac app. Builds the transom binary into Contents/Helpers, signs it, and
# writes the LaunchAgent the app registers with SMAppService into Contents/Library/LaunchAgents.
#
# Xcode signs the app itself last, sealing these in, but signs nothing it didn't build, so the binary
# is signed here.

set -euo pipefail

[[ "$PLATFORM_NAME" == macosx ]] || exit 0

# Xcode runs build phases with a minimal PATH.
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
command -v go > /dev/null || { echo "error: Go is missing. Install it with 'brew install go'" >&2; exit 1; }

contents="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"
# Not Contents/MacOS, where the app's own executable, Transom, has the same name on a disk that
# ignores case.
binary="$contents/Helpers/transom"
agent="$contents/Library/LaunchAgents/transom-runner.plist"
work="$TARGET_TEMP_DIR/bundle-runner"

rm -rf "$work"
mkdir -p "$work" "$(dirname "$binary")" "$(dirname "$agent")"

slices=()
for arch in $ARCHS; do
    case "$arch" in
        arm64) goarch=arm64 ;;
        x86_64) goarch=amd64 ;;
        *) echo "error: there's no runner for $arch" >&2; exit 1 ;;
    esac
    target="-isysroot $SDKROOT -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
    (cd "$SRCROOT/../Runner" && env CGO_ENABLED=1 GOOS=darwin GOARCH="$goarch" \
        CC="$(xcrun --find clang) -arch $arch" CGO_CFLAGS="$target" CGO_LDFLAGS="$target" \
        go build -trimpath -ldflags "-X main.version=$MARKETING_VERSION" -o "$work/transom-$arch" ./cmd/transom)
    slices+=("$work/transom-$arch")
done
lipo -create -output "$binary" "${slices[@]}"

timestamp=--timestamp=none
[[ "$CONFIGURATION" != Release || -z "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]] || timestamp=--timestamp
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --options runtime "$timestamp" \
    --identifier "$PRODUCT_BUNDLE_IDENTIFIER.transom" "$binary"

# AssociatedBundleIdentifiers puts the app's name on the runner's entry in Login Items, and on what
# macOS asks when the runner opens a folder. There's no Umask, since the runner makes files in
# projects, which need the user's own.
cat > "$agent" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$PRODUCT_BUNDLE_IDENTIFIER.runner</string>
    <key>BundleProgram</key>
    <string>Contents/Helpers/transom</string>
    <key>ProgramArguments</key>
    <array>
        <string>transom</string>
        <string>runner</string>
    </array>
    <key>AssociatedBundleIdentifiers</key>
    <array>
        <string>$PRODUCT_BUNDLE_IDENTIFIER</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
EOF
plutil -lint -s "$agent"
