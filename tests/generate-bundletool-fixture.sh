#!/bin/sh
# Regenerates tests/fixtures/base-module.zip, the minimal (code-less) base module used by
# tests/bundletool-smoke.sh. Only needed if the fixture has to change; it is committed so the
# smoke test does not depend on the aapt2/android.jar combination available in the image.
#
# usage: tests/generate-bundletool-fixture.sh <path/to/aapt2> <path/to/android.jar>
set -eu

# The script changes directory below: make caller-relative paths absolute first. A bare
# command name for aapt2 (no slash) is looked up through PATH as usual.
abs_path() { echo "$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; }
case "$1" in
  */*) aapt2=$(abs_path "$1") ;;
  *) aapt2=$1 ;;
esac
android_jar=$(abs_path "$2")
out=$(cd "$(dirname "$0")" && pwd)/fixtures/base-module.zip

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

cat >AndroidManifest.xml <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="ci.smoke.test" android:versionCode="1" android:versionName="1.0">
  <uses-sdk android:minSdkVersion="24" android:targetSdkVersion="34"/>
  <application android:label="smoke" android:hasCode="false"/>
</manifest>
XML

# Proto-format resources, manifest under manifest/ (the layout bundletool expects)
"$aapt2" link --proto-format -o base.apk -I "$android_jar" --manifest AndroidManifest.xml
mkdir module
(cd module && unzip -q ../base.apk && mkdir manifest && mv AndroidManifest.xml manifest/)
mkdir -p "$(dirname "$out")"
rm -f "$out"
jar --create --no-manifest --file "$out" -C module .
echo "wrote $out"
