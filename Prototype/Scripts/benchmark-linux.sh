#!/usr/bin/env bash
# Measures the Linux view on the samples, in the desktop session of <ssh host>.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/results
Scripts/run-linux.sh "$1" "rm -f build/bench.json; timeout 100 build/linux/Linux/transom-prototype --benchmark build/samples --output build/bench.json 2>&1 | head -5"
scp -q "$1:transom-prototype/build/bench.json" build/results/linux.json
Scripts/show-results.py build/results/linux.json
