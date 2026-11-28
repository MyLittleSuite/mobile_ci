#!/bin/sh
# Smoke test for bundletool, meant to run inside the android image.
#
# `bundletool version` does not run aapt2, which is the part that breaks on the wrong
# architecture. This builds an AAB from a tiny committed base module and converts it to a
# universal APK, the same operation CI jobs do for e2e tests.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

bundletool build-bundle --modules="$here/fixtures/base-module.zip" --output=test.aab
bundletool build-apks --bundle=test.aab --output=test.apks --mode=universal
unzip -p test.apks universal.apk >universal.apk
test -s universal.apk
echo "bundletool smoke test OK ($(wc -c <universal.apk) bytes universal APK)"
