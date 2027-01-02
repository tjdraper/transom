#!/bin/bash
#
# Makes the runner's tarballs, for Linux computers without the app, such as servers. It works on a Mac
# and on Linux:
#
#   build/runner-linux/transom-runner-<version>-<x86_64|aarch64>.tar.gz
#
# Each has one folder, transom, with the static binary, Languages/, and the licenses. To install one,
# or a newer one over it, on the server:
#
#   rm -rf ~/.local/lib/transom
#   mkdir -p ~/.local/lib ~/.local/bin
#   tar -xzf transom-runner-*.tar.gz -C ~/.local/lib
#   ln -sf ~/.local/lib/transom/transom ~/.local/bin/transom
#   ~/.local/lib/transom/transom runner install
#
# A release does the same with `transom update`. What `shipped` lists in Runner/internal/updating has to
# be everything in the folder, or that refuses to replace it.
#
# What the runner keeps is in ~/.local/state/transom, which none of that touches.
#
# Usage: Scripts/package-runner.sh [version]
#   The version defaults to Git's description of the working tree. Scripts/release.sh sets
#   TRANSOM_UPDATE_FEED and TRANSOM_UPDATE_KEY. Without them, what's made never updates itself.

set -euo pipefail

cd -P "$(dirname "${BASH_SOURCE[0]}")/.."

# Root keeps the modes in a tarball when unpacking it, so nobody else may write to these.
umask 022

version="${1:-$(git describe --tags --always --dirty)}"
if [[ ! $version =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
    echo "error: a version has only letters, digits, dots, dashes, and underscores" >&2
    exit 2
fi
out="$PWD/build/runner-linux"

# Root keeps the owners in a tarball too, and this computer's user could be anyone there.
if tar --version | grep -q bsdtar; then
    tar_as_root=(tar --uid 0 --gid 0 --uname root --gname root --no-xattrs --no-mac-metadata)
else
    tar_as_root=(tar --owner=root:0 --group=root:0)
fi

rm -rf "$out"
# The Go that go.mod names, so every build of a version is the same.
GOTOOLCHAIN="go$(sed -n 's/^go //p' Runner/go.mod)"
export GOTOOLCHAIN CGO_ENABLED=0 GOOS=linux

package() {
    local goarch="$1" arch="$2"
    local folder="$out/$arch/transom"
    mkdir -p "$folder"
    (cd Runner && GOARCH="$goarch" go build -trimpath -buildvcs=false \
        -ldflags "-X main.version=$version -X main.updateFeed=${TRANSOM_UPDATE_FEED:-} -X main.updateKey=${TRANSOM_UPDATE_KEY:-}" \
        -o "$folder/transom" ./cmd/transom)
    # A binary that links anything names an interpreter, which a static one doesn't have.
    if LC_ALL=C grep -qa '/ld-\(linux\|musl\)' "$folder/transom"; then
        echo "error: the $arch binary isn't static" >&2
        return 1
    fi
    cp -R Languages LICENSE Runner/ThirdPartyNotices.txt "$folder/"
    find "$folder" -name .DS_Store -delete
    chmod -R u=rwX,go=rX "$folder"
    "${tar_as_root[@]}" -czf "$out/transom-runner-$version-$arch.tar.gz" -C "$out/$arch" transom
}

package amd64 x86_64 &
x86=$!
package arm64 aarch64
wait "$x86"
echo "Made the tarballs of $version in build/runner-linux"
