#!/usr/bin/env bash
# Drives the app by touch in a simulator, and puts the screenshots in build/ios-screenshots:
# Scripts/test-ios.sh <simulator id> [test name]
set -euo pipefail
cd "$(dirname "$0")/.."
only="TransomPrototypeUITests/TouchEditorTests${2:+/$2}"
rm -rf build/ios-tests.xcresult build/ios-screenshots
status=0
xcodebuild -project Apple/TransomPrototype.xcodeproj -scheme TransomPrototype -destination "id=$1" \
  -derivedDataPath build/apple -resultBundlePath build/ios-tests.xcresult -only-testing:"$only" \
  ARCHS=arm64 test > build/ios-tests.log 2>&1 || status=$?
grep -E '(error|warning):|Test Case .*(passed|failed)' build/ios-tests.log | grep -v appintents | sort -u || true
xcrun xcresulttool export attachments --path build/ios-tests.xcresult --output-path build/ios-screenshots > /dev/null
exit $status
