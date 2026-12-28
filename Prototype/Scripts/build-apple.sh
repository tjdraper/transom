#!/usr/bin/env bash
# Builds the app for macOS, or for iOS with `simulator` or `device`, and prints only warnings and errors.
set -euo pipefail
cd "$(dirname "$0")/.."
Scripts/fetch-dependencies.sh
case "${1:-mac}" in
  mac) destination="generic/platform=macOS" ;;
  simulator) destination="generic/platform=iOS Simulator" ;;
  device) destination="generic/platform=iOS" ;;
esac
log="build/xcodebuild-${1:-mac}.log"
mkdir -p build
status=0
xcodebuild -project Apple/TransomPrototype.xcodeproj -scheme TransomPrototype -configuration "${CONFIGURATION:-Release}" \
  -destination "$destination" -derivedDataPath build/apple -allowProvisioningUpdates \
  ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build > "$log" 2>&1 || status=$?
grep -E '(error|warning):' "$log" | grep -v appintentsmetadataprocessor | sort -u || true
[[ $status == 0 ]] && echo "Built ${1:-mac}"
exit $status
