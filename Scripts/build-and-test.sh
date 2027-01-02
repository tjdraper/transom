#!/bin/bash
#
# Builds, lints, and tests everything this computer can build. Fails if any step fails or logs a
# single warning.
#
# Everywhere: checks the files for secrets and private names, checks that the parsers and RE2 are as released
# and the core has the current language modules, tests the Git hooks, tests and lints the runner, and makes its tarballs for Linux on x86_64 and arm64, without cgo.
# On a Mac: also lints and builds the runner for macOS, tests the core, there and in an iPhone
# simulator that no window shows, tests TransomKit, and the Mac app,
# and builds the app for macOS and iOS. Nothing is signed or shown, so it needs no certificate and no
# screen.
# On Linux: also builds, lints, and tests the core and the Linux app. Only this runs clang-format
# and clang-tidy, since Xcode has no clang-tidy, and its clang-format is a different version.
#
# The parts run at the same time. Each step's log is in build/build-and-test/.
#
# Each part that passes is recorded with a hash of its files (tested-code.sh), for the pre-commit
# hook to check, and is skipped until one of them changes. A new version of Xcode, Go, or Qt doesn't
# change the hash, so run it with --again after one.
#
# Usage: Scripts/build-and-test.sh [--again]
#   --again   also runs the parts whose files have already passed

set -uo pipefail

# The real path, without symlinks, so every run reaches the same build folder by the same path.
cd -P "$(dirname "$0")/.." || exit 1

# shellcheck source=Scripts/tested-code.sh
source Scripts/tested-code.sh

again=
case "$*" in
    "") ;;
    --again) again=1 ;;
    *) sed -n '/^# Usage:/,/^$/s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac

logs="$PWD/build/build-and-test"

case "$(uname -s)" in
    Darwin)
        platform=mac
        tools=(go golangci-lint python3 xcodebuild swift)
        install_hint="Xcode, and 'brew install go golangci-lint'"
        ;;
    Linux)
        platform=linux
        tools=(go golangci-lint python3 cmake ninja clang-format clang-tidy)
        install_hint="what Linux/AGENTS.md lists"
        ;;
    *)
        echo "error: Transom builds on macOS and Linux only" >&2
        exit 1
        ;;
esac
for tool in "${tools[@]}"; do
    if ! command -v "$tool" > /dev/null; then
        echo "error: $tool is missing. Install $install_hint" >&2
        exit 1
    fi
done
mkdir -p "$logs"

# Runs a command in a folder, and prints one line, or its problems if it has any.
run_step() {
    local name="$1" folder="$2" status problems
    local log="$logs/$name.log"
    shift 2
    (cd "$folder" && "$@") > "$log" 2>&1
    status=$?

    # A diagnostic starts its line or follows a location, once the colors are taken out. Xcode logs
    # the App Intents line for every target that doesn't use them, and it isn't about our code.
    # A log can hold bytes that aren't text, which would stop sed, or have grep leave its matches out.
    problems=$(LC_ALL=C sed $'s/\x1b\\[[0-9;]*m//g' "$log" \
        | LC_ALL=C grep -aE '(^|[[:space:]]|: )(warning|error|Warning|Error): |^CMake (Deprecation )?Warning' \
        | LC_ALL=C grep -av 'Metadata extraction skipped, no AppIntents.framework dependency found' \
        | LC_ALL=C sort -u)
    if [[ $status -eq 0 && -z $problems ]]; then
        printf '%-20s ok\n' "$name"
        return 0
    fi
    [[ -n $problems ]] || problems=$(tail -n 30 "$log")
    # One command, so parts running at the same time can't mix their lines.
    printf '%-20s FAILED (log: %s)\n%s\n' "$name" "$log" "$(printf '%s\n' "$problems" | cut -c1-400 | sed 's/^/    /')"
    return 1
}

run_xcode_step() {
    local name="$1" action="$2" destination="$3"
    # Warnings are errors here, so one can't pass once its file is cached by an incremental build.
    run_step "$name" . xcodebuild "$action" \
        -project Apple/Transom.xcodeproj -scheme Transom -configuration Debug \
        -destination "$destination" -derivedDataPath "$logs/DerivedData" \
        CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES
}

test_scripts() {
    run_step git-hooks . python3 Scripts/tests/test_hooks.py
}

test_runner() {
    local failed=0
    # -count=1, since Go caches results without noticing changes outside its module, such as fixtures.
    run_step runner-test Runner go test -race -count=1 ./... || failed=1
    run_step runner-lint-linux Runner env GOOS=linux CGO_ENABLED=0 golangci-lint run ./... || failed=1
    run_step runner-notices . Scripts/write-third-party-notices.py --check runner || failed=1
    run_step runner-tarballs . Scripts/package-runner.sh || failed=1
    if [[ $platform == mac ]]; then
        run_step runner-lint-macos Runner golangci-lint run ./... || failed=1
        run_step runner-macos Runner go build -o "$logs/runner/macos/transom" ./cmd/transom || failed=1
    fi
    return $failed
}

# The newest iPhone the simulator has, as an ID.
newest_iphone() {
    xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
version = lambda runtime: [int(part) for part in runtime.split("iOS-")[-1].split("-")[:2]]
found = [(version(runtime), device["name"], device["udid"]) for runtime, listed in devices.items() if ".iOS-" in runtime
         for device in listed if device["name"].startswith("iPhone")]
print(max(found)[2])'
}

test_core_on_iphone() {
    local phone
    if ! phone="$(newest_iphone 2> /dev/null)"; then
        echo "core-iphone          FAILED: Xcode has no iPhone simulator. Add one in its settings, under Components" >&2
        return 1
    fi
    run_step core-iphone Core xcodebuild test -scheme Core-Package -destination "id=$phone" \
        -derivedDataPath "$logs/core-iphone" CODE_SIGNING_ALLOWED=NO
}

test_core() {
    local failed=0 iphone
    test_core_on_iphone &
    iphone=$!
    # A folder of its own for the sanitized build, so the two don't rebuild each other's files.
    run_step core-test Core swift run --scratch-path "$logs/core-sanitized" --sanitize address CoreTests || failed=1
    run_step core-from-swift Core swift test --scratch-path "$logs/core" -Xswiftc -warnings-as-errors || failed=1
    wait "$iphone" || failed=1
    return $failed
}

test_transomkit() {
    run_step transomkit-test Apple/TransomKit swift test --scratch-path "$logs/transomkit" -Xswiftc -warnings-as-errors
}

test_apple() {
    local failed=0 transomkit
    test_transomkit &
    transomkit=$!
    run_xcode_step app-macos build "generic/platform=macOS" || failed=1
    # These run inside the app, which shows nothing and connects to nothing while they do.
    run_xcode_step app-test test "platform=macOS,arch=$(uname -m)" || failed=1
    # SwiftPM throws away the warnings of the SwiftLint plugin, and the app's build doesn't reach the
    # tests, so this lints everything with the copy that build downloaded.
    run_step swift-lint . "$logs/DerivedData/SourcePackages/artifacts/swiftlintplugins/SwiftLintBinary/SwiftLintBinary.artifactbundle/macos/swiftlint" \
        lint --strict --quiet --config Apple/.swiftlint.yml || failed=1
    # It reads the copy of Sparkle that the build above downloaded.
    run_step app-notices . Scripts/write-third-party-notices.py --check apple || failed=1
    run_xcode_step app-ios build "generic/platform=iOS" || failed=1
    wait "$transomkit" || failed=1
    return $failed
}

test_linux() {
    run_step linux-test . Linux/bin/test
}

# Runs a part's tests, and records its code when they pass.
test_and_record() {
    local part="$1" code="$2"
    "test_$part" || return 1
    if [[ "$(code_hash "$part" worktree)" == "$code" ]]; then
        add_record "$part" "$code"
    else
        echo "note: files changed while $(part_title "$part") was being tested, so this pass isn't recorded. Run it again before committing." >&2
    fi
}

failed=0
# Always, since it reads every file and the private notes, which no part's hash covers.
run_step public-files . Scripts/check-public.py files || failed=1
run_step grammars . Scripts/update-grammars.py --check || failed=1
run_step re2 . Scripts/update-re2.py --check || failed=1
run_step languages . Scripts/embed-languages.py --check || failed=1

running=()
for part in $(tested_parts); do
    code="$(code_hash "$part" worktree)" || exit 1
    if [[ -z $again ]] && has_record "$part" "$code"; then
        echo "Already passed: $(part_title "$part")"
        continue
    fi
    test_and_record "$part" "$code" &
    running+=($!)
done
# Bash 3.2 takes an empty array for an unset one.
for job in ${running[@]+"${running[@]}"}; do
    wait "$job" || failed=1
done
[[ $failed -eq 0 ]] && echo "Everything passed."
exit $failed
