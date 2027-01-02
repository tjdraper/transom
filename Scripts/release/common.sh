#!/bin/bash
#
# What the release's scripts share. Sourced by them in the repository's root, in macOS's Bash 3.2.

# What's built keeps the modes it's made with, and others have to be able to read it.
umask 022

readonly PROJECT="Apple/Transom.xcodeproj"
readonly GITHUB_REPO="tjdraper/transom"
readonly SIGNING="Apple/Configuration/Signing.local.xcconfig"

fail() {
    echo "error: $*" >&2
    exit 1
}

step() {
    echo
    echo "==> $*"
}

# Prints a setting from the signing file.
signing_setting() {
    sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\([^[:space:]]*\).*/\1/p" "$SIGNING" | tail -n 1
}
