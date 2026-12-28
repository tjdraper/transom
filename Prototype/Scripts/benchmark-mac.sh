#!/usr/bin/env bash
# Measures one editor on the samples: `core-text`, the prototype's, or `textkit`, the system's.
# Copies the samples out of the repository first, since macOS asks before an app reads an external drive.
set -euo pipefail
cd "$(dirname "$0")/.."
editor="${1:-core-text}"
samples=/private/tmp/transom-a2
mkdir -p "$samples" build/results
for file in functions-9k.php tcpdf-25k.php minified-1mb.js log-100mb.log; do
  [[ -f "$samples/$file" ]] || cp "build/samples/$file" "$samples/"
done
output="$samples/mac-$editor.json"
rm -f "$output"
arguments=(--benchmark "$samples" --output "$output")
[[ "$editor" == textkit ]] && arguments+=(--textkit)
open -n -W -a "$PWD/build/apple/Build/Products/Release/TransomPrototype.app" --args "${arguments[@]}"
cp "$output" "build/results/mac-$editor.json"
Scripts/show-results.py "build/results/mac-$editor.json"
