#!/bin/bash
#
# Builds the working tree and puts it where it can be tried out.
#
# --mac builds a Debug copy, as Xcode's Run does, quits the copy it built last time, and opens the
# new one. macOS gives a build started this way the permissions of whatever started it, so it can't
# show how permissions, entitlements, signing, or registering the runner behave.
#
# --mac-installed builds a copy signed with Developer ID, puts it in /Applications in place of the
# one there, restarts the runner if that's turned on, and opens the app, which can show those. It
# isn't notarized: a build made on this Mac has no quarantine flag, so Gatekeeper never checks it.
#
# --runner, on Linux, builds the runner, puts it in ~/.local/share/transom, and installs it as a
# service, in place of the one there. To try the Linux app, use Linux/bin/run.
#
# Usage:
#   Scripts/install-test-build.sh --mac
#   Scripts/install-test-build.sh --mac-installed
#   Scripts/install-test-build.sh --runner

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
    local team runner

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

    # launchd keeps running the old copy's runner until it's restarted.
    runner="gui/$(id -u)/$(signing_setting BUNDLE_ID_PREFIX).Transom.runner"
    if launchctl print "$runner" > /dev/null 2>&1; then
        step "Restarting the runner"
        launchctl kickstart -k "$runner"
    fi

    step "Opening"
    open "$installed"
}

install_runner() {
    local folder="$HOME/.local/share/transom"

    step "Building the runner"
    mkdir -p "$folder"
    # Renamed into place, since Linux won't write over a program that's running.
    (cd Runner && CGO_ENABLED=0 go build -trimpath -o "$folder/transom.new" ./cmd/transom)
    mv -f "$folder/transom.new" "$folder/transom"

    step "Installing the runner"
    "$folder/transom" runner install
}

need() {
    [[ "$(uname -s)" == "$1" ]] || fail "$2"
}

case "$*" in
    --mac) need Darwin "that's for a Mac"; run_on_mac ;;
    --mac-installed) need Darwin "that's for a Mac"; install_on_mac ;;
    --runner) need Linux "on a Mac, the app carries the runner. Use --mac-installed"; install_runner ;;
    *) sed -n '/^# Usage:/,/^$/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
esac
