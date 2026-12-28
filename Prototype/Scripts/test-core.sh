#!/usr/bin/env bash
# Builds the core and runs its tests, then times it on the sample files.
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/fetch-dependencies.sh
Scripts/make-samples.sh
if [[ "$(uname)" == Darwin ]]; then
  swift build -c release --product CoreTests 2>&1 | grep -E '(error|warning):|Build' | grep -v 'error: CompileC'
  tests="$(swift build -c release --show-bin-path)/CoreTests"
else
  cmake -S . -B build/linux -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo > /dev/null
  cmake --build build/linux --target CoreTests
  tests=build/linux/CoreTests
fi
"$tests"
"$tests" build/samples/{functions-9k.php,tcpdf-25k.php,minified-1mb.js,log-100mb.log}
