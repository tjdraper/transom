#!/usr/bin/env bash
# Copies the prototype to a Linux computer and builds it there: Scripts/sync-linux.sh <ssh host> [target]
set -euo pipefail
cd "$(dirname "$0")/.."
host="$1"
target="${2:-all}"
rsync -a --delete --exclude /build --exclude /.build --exclude /ThirdParty --exclude '*.local.xcconfig' \
  ./ "$host:transom-prototype/"
ssh -o BatchMode=yes "$host" bash -s -- "$target" <<'REMOTE'
set -euo pipefail
cd transom-prototype
mkdir -p build
Scripts/fetch-dependencies.sh
Scripts/make-samples.sh &
cmake -S . -B build/linux -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo > build/configure.log
cmake --build build/linux --target "$1" > build/build.log 2>&1 || { grep -E -A2 '(error|warning):' build/build.log; exit 1; }
wait
echo "Built $1"
REMOTE
