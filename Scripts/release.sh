#!/bin/bash
#
# Builds a release of the Mac app and of the runner for Linux, from one commit under one version, on a
# Mac. It writes the version and the two feeds in docs/, and publishes nothing: it ends with the
# commands that do. If anything fails to build, nothing in the repository has changed.
#
# With --rehearsal, it builds the same from the working tree for trying an update, with feeds for a
# server on this Mac. It isn't notarized, and changes nothing outside build/rehearsal/.
#
# Scripts/README.md has the setup that's needed once.
#
# Usage:
#   Scripts/release.sh <version>               such as 2027.1, or 2027.1.1 for a fix
#   Scripts/release.sh --rehearsal <version>
#   Scripts/release.sh store-notary-key <AuthKey_KEYID.p8> <issuer ID>

set -euo pipefail

cd -P "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=Scripts/release/common.sh
source Scripts/release/common.sh
# shellcheck source=Scripts/release/notary-key.sh
source Scripts/release/notary-key.sh
# shellcheck source=Scripts/tested-code.sh
source Scripts/tested-code.sh

readonly VERSION_FILE="Apple/Configuration/Version.xcconfig"
readonly REHEARSAL_PORT=8486
readonly LINUX_CHECKOUT="${TRANSOM_LINUX_CHECKOUT:-git/transom}"

usage() {
    sed -n '/^# Usage:/,/^$/s/^# \{0,1\}//p' "${BASH_SOURCE[0]}" >&2
    exit 2
}

rehearsal=
case "${1:-}" in
    store-notary-key)
        [[ $# -eq 3 ]] || usage
        store_notary_key "$2" "$3"
        exit
        ;;
    --rehearsal) rehearsal=--rehearsal; shift ;;
esac
[[ $# -eq 1 ]] || usage
readonly VERSION="$1" TAG="v$1" NOTES="docs/release-notes/$1.md"
# Sparkle and `transom update` compare it number by number.
[[ $VERSION =~ ^[0-9]{4}\.[0-9]{1,6}(\.[0-9]{1,6})?$ ]] || usage

# --- Checks ---

check_tools() {
    [[ "$(uname -s)" == Darwin ]] || fail "releases are made on a Mac"
    [[ -f $SIGNING ]] || fail "copy Apple/Configuration/Signing.template.xcconfig to $SIGNING and fill it in"
    local setting
    for setting in DEVELOPMENT_TEAM BUNDLE_ID_PREFIX UPDATES_SITE UPDATES_PUBLIC_KEY; do
        [[ -n "$(signing_setting "$setting")" ]] || fail "set $setting in $SIGNING"
    done
    grep -q "Developer ID Application.*($(signing_setting DEVELOPMENT_TEAM))" <<< "$(security find-identity -v -p codesigning)" \
        || fail "the keychain has no Developer ID Application certificate for that team"
    sparkle="$(Scripts/sparkle-tools.sh)"
    [[ "$("$sparkle/generate_keys" -p 2> /dev/null)" == "$(signing_setting UPDATES_PUBLIC_KEY)" ]] \
        || fail "the update key in the Keychain isn't the one in $SIGNING (see Scripts/README.md)"
    # macOS asks for a password the first time, which is better now than after the build.
    "$sparkle/sign_update" -p LICENSE > /dev/null || fail "the update key can't be used (see Scripts/README.md)"
}

# The release commit goes on top of the commit that's built, so that one has to be the latest.
check_commit() {
    [[ -z "$(git status --porcelain -uall | grep -v "^?? $NOTES\$")" ]] || fail "the working tree has changes. Commit them first"
    [[ "$(git rev-parse --abbrev-ref HEAD)" == main ]] || fail "releases are made from main"
    git fetch --quiet --tags origin main
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "main isn't the same as GitHub's. Push or pull first"
    ! git rev-parse --verify --quiet "refs/tags/$TAG" > /dev/null || fail "$TAG is tagged already, and a release never changes"
}

check_tests() {
    local part hash records untested=""
    for part in $(tested_parts); do
        has_record "$part" "$(code_hash "$part" HEAD)" || untested+="$(part_title "$part"), on this Mac"$'\n'
    done
    if [[ -n ${TRANSOM_LINUX_HOST:-} ]]; then
        for part in scripts runner; do
            hash="$(code_hash "$part" HEAD)"
            records="$(ssh -o BatchMode=yes "$TRANSOM_LINUX_HOST" "cat $LINUX_CHECKOUT/.git/transom-tested/$part" < /dev/null)" || true
            grep -q "^$hash " <<< "$records" || untested+="$(part_title "$part"), on $TRANSOM_LINUX_HOST"$'\n'
        done
    else
        echo "note: TRANSOM_LINUX_HOST isn't set, so whether the runner passed its tests on Linux wasn't checked"
    fi
    [[ -z $untested ]] || fail "these haven't passed Scripts/build-and-test.sh as they are in this commit:"$'\n'"$untested"
}

# Apple's own answer is the only clue to most refusals, such as an agreement that has to be accepted.
check_notary() {
    local answer
    answer="$(with_notary_key history 2>&1)" || fail "Apple's notary service refused the key: $answer"
}

# Last, so that once they're written, nothing else is in the way.
check_notes() {
    [[ -s $NOTES ]] || fail "everything else is ready. Write what's new, as Markdown, in $NOTES, and run this again"
}

step "Checking"
check_tools
if [[ -n $rehearsal ]]; then
    work="$PWD/build/rehearsal/$VERSION"
    feeds="$PWD/build/rehearsal"
    downloads="http://127.0.0.1:$REHEARSAL_PORT/$VERSION/files"
    # The runner takes nothing over plain HTTP.
    runner_downloads="https://$(signing_setting UPDATES_SITE)/$VERSION/files"
else
    check_commit
    check_tests
    (check_notary)
    check_notes
    work="$PWD/build/release/$VERSION"
    feeds="$PWD/docs"
    downloads="https://github.com/$GITHUB_REPO/releases/download/$TAG"
    runner_downloads="$downloads"
    commit="$(git rev-parse HEAD)"
fi

# --- Building ---

rm -rf "$work"
mkdir -p "$work/files" "$work/source"
# From a copy, so that nothing another program changes meanwhile gets in.
if [[ -n $rehearsal ]]; then
    git ls-files --cached --others --exclude-standard | while IFS= read -r path; do
        [[ ! -e $path ]] || printf '%s\n' "$path"
    done | rsync -a --files-from=- ./ "$work/source/"
else
    git archive "$commit" | tar -x -C "$work/source"
fi
cp "$SIGNING" "$work/source/$SIGNING"
if [[ -s $NOTES ]]; then cp "$NOTES" "$work/notes.md"; else echo "A rehearsal of $VERSION." > "$work/notes.md"; fi

step "Building the runner for Linux"
TRANSOM_UPDATE_FEED="https://$(signing_setting UPDATES_SITE)/runner-appcast.xml" \
    TRANSOM_UPDATE_KEY="$(signing_setting UPDATES_PUBLIC_KEY)" \
    "$work/source/Scripts/package-runner.sh" "$VERSION"
cp "$work/source/build/runner-linux/"*.tar.gz "$work/files/"

"$work/source/Scripts/release/mac.sh" "$VERSION" "$work/mac" "$work/files/Transom-$VERSION.zip" $rehearsal
rm -rf "$work/source" "$work/mac/DerivedData"

if [[ -z $rehearsal ]]; then
    [[ "$(git rev-parse HEAD)" == "$commit" && -z "$(git status --porcelain -uall | grep -v "^?? $NOTES\$")" ]] \
        || fail "the repository changed during the build. Run this again"
fi

# --- The feeds ---

step "Signing the updates, and adding them to the feeds"
# generate_appcast takes a whole folder, and finds the notes by the zip's name.
stage="$work/appcast"
mkdir -p "$stage"
cp "$work/files/Transom-$VERSION.zip" "$stage/"
cp "$work/notes.md" "$stage/Transom-$VERSION.md"
[[ ! -f $feeds/appcast.xml ]] || cp "$feeds/appcast.xml" "$stage/"
"$sparkle/generate_appcast" --download-url-prefix "$downloads/" --embed-release-notes \
    --link "https://github.com/$GITHUB_REPO" -o "$stage/appcast.xml" "$stage"
"$sparkle/sign_update" --verify "$stage/appcast.xml" || fail "the app's feed isn't signed"

[[ ! -f $feeds/runner-appcast.xml ]] || cp "$feeds/runner-appcast.xml" "$stage/"
tarballs=()
for processor in x86_64 aarch64; do
    tarball="$work/files/transom-runner-$VERSION-$processor.tar.gz"
    tarballs+=("$processor=$tarball=$("$sparkle/sign_update" -p "$tarball")")
done
Scripts/release/add-to-runner-feed.py "$stage/runner-appcast.xml" "$VERSION" "$runner_downloads" "${tarballs[@]}"
"$sparkle/sign_update" --disable-signing-warning "$stage/runner-appcast.xml"
"$sparkle/sign_update" --verify "$stage/runner-appcast.xml" || fail "the runner's feed isn't signed"
cp "$stage/appcast.xml" "$stage/runner-appcast.xml" "$feeds/"

if [[ -n $rehearsal ]]; then
    cat << END

Built a rehearsal of $VERSION in $work. Nothing was notarized or published.

To have an installed release update to it, serve it, which keeps this terminal:

  python3 -m http.server --bind 127.0.0.1 --directory "$feeds" $REHEARSAL_PORT

Then point the app at it, and afterward back at its own feed:

  defaults write $(signing_setting BUNDLE_ID_PREFIX).Transom SUFeedURL http://127.0.0.1:$REHEARSAL_PORT/appcast.xml
  defaults delete $(signing_setting BUNDLE_ID_PREFIX).Transom SUFeedURL
END
    exit
fi

# The build number is the version too, since Sparkle compares that one.
sed -i '' -E "s/^((MARKETING|CURRENT_PROJECT)_VERSION) = .*/\1 = $VERSION/" "$VERSION_FILE"

cat << END

Built Transom $VERSION. To publish it, run these in order. The files wait in a draft until main and
the tag are on GitHub:

  git add $VERSION_FILE docs
  git commit -m "Release $VERSION"
  git tag $TAG
  gh release create $TAG "$work/files/"* --repo $GITHUB_REPO --draft --title $VERSION --notes-file $NOTES
  git push --atomic origin main $TAG
  gh release edit $TAG --repo $GITHUB_REPO --draft=false

To stop here instead, and undo what this wrote:

  git checkout -- $VERSION_FILE docs
END
