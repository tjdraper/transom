#!/bin/bash
#
# Builds the working tree and opens it where it can be tried out, on a Mac. On Linux, use
# Linux/bin/run.
#
# --mac builds a Debug copy, as Xcode's Run does, quits the copy it built last time, and opens the
# new one. macOS gives a build started this way the permissions of whatever started it, so it can't
# show how permissions, entitlements, signing, or registering the runner behave.
#
# --mac-installed builds a copy signed with Developer ID, puts it in /Applications in place of the
# one there, and opens it, which can show those. It isn't notarized: a build made on this Mac has no
# quarantine flag, so Gatekeeper never checks it.
#
# Usage:
#   Scripts/install-test-build.sh --mac
#   Scripts/install-test-build.sh --mac-installed

set -euo pipefail

# The real path, without symlinks, so the running copy it quits is matched by the path it was
# opened from.
cd -P "$(dirname "${BASH_SOURCE[0]}")/.."
readonly PROJECT="Apple/Transom.xcodeproj"
readonly SIGNING="Apple/Configuration/Signing.local.xcconfig"

fail() {
    echo "error: $*" >&2
    exit 1
}

step() {
    echo "==> $*"
}

# Prints a setting from the signing file.
signing_setting() {
    sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\([^[:space:]]*\).*/\1/p" "$SIGNING" | tail -n 1
}

# Quits the process started from the executable at $1, matched by its path, so another copy, such
# as one running from Xcode, is left alone.
quit_copy_at() {
    local pattern
    # pkill takes a regular expression, and the Debug app's path has parentheses.
    pattern="^$(printf '%s' "$1" | sed 's/[][\.*^$()+?{}|]/\\&/g')"
    pkill -TERM -f "$pattern" || return 0
    for _ in {1..50}; do
        pgrep -f "$pattern" > /dev/null || return 0
        sleep 0.1
    done
    fail "$1 did not quit"
}

run_on_mac() {
    local derived_data="$PWD/build/mac"
    local app="$derived_data/Build/Products/Debug/Transom (Debug).app"

    step "Building"
    xcodebuild build -quiet -project "$PROJECT" -scheme Transom -configuration Debug \
        -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$derived_data" -allowProvisioningUpdates

    step "Opening"
    quit_copy_at "$app/Contents/MacOS/Transom (Debug)"
    open "$app"
}

install_on_mac() {
    local work="$PWD/build/test-build"
    local archive="$work/Transom.xcarchive"
    local installed="/Applications/Transom.app"
    local team

    [[ -f $SIGNING ]] || fail "copy Apple/Configuration/Signing.template.xcconfig to $SIGNING and fill it in"
    team="$(signing_setting DEVELOPMENT_TEAM)"
    [[ -n $team && -n "$(signing_setting BUNDLE_ID_PREFIX)" ]] || fail "set DEVELOPMENT_TEAM and BUNDLE_ID_PREFIX in $SIGNING"
    security find-identity -v -p codesigning | grep "Developer ID Application" | grep -q "($team)" \
        || fail "the keychain has no Developer ID Application certificate for that team"

    rm -rf "$work"
    mkdir -p "$work"

    step "Archiving"
    xcodebuild archive -quiet -project "$PROJECT" -scheme Transom -configuration Release \
        -destination "generic/platform=macOS" -archivePath "$archive" -allowProvisioningUpdates

    step "Signing with Developer ID"
    # Written here, since the team ID stays out of the repository.
    plutil -create xml1 "$work/ExportOptions.plist"
    plutil -insert method -string developer-id "$work/ExportOptions.plist"
    plutil -insert signingStyle -string automatic "$work/ExportOptions.plist"
    plutil -insert teamID -string "$team" "$work/ExportOptions.plist"
    xcodebuild -exportArchive -quiet -archivePath "$archive" -exportPath "$work/export" \
        -exportOptionsPlist "$work/ExportOptions.plist" -allowProvisioningUpdates
    codesign --verify --deep --strict "$work/export/Transom.app"

    step "Installing in /Applications"
    quit_copy_at "$installed/Contents/MacOS/Transom"
    [[ ! -e $installed ]] || trash "$installed"
    ditto "$work/export/Transom.app" "$installed"

    step "Opening"
    open "$installed"
}

[[ "$(uname -s)" == Darwin ]] || fail "this is for a Mac. On Linux, use Linux/bin/run"
case "$*" in
    --mac) run_on_mac ;;
    --mac-installed) install_on_mac ;;
    *) sed -n '/^# Usage:/,/^$/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
esac
