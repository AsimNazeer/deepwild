#!/bin/sh
# Builds and signs the release APK (arm64) of Deepwild with your release key.
#   KEYSTORE=deepwild-release.p12 KEY_ALIAS=deepwild KEY_PASS=... sh tools/android/build_release_apk.sh
# Make the key once (keep it and its password safe: every update must be
# signed with the same key):
#   keytool -genkeypair -keystore deepwild-release.p12 -storetype PKCS12 -alias deepwild \
#     -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Deepwild"
# Signs with Google's apksig library (APK Signature Scheme v2, Android 7.0+).
set -e
APKSIG=${APKSIG:-/tmp/signer/apksig.jar}
: "${KEYSTORE:?set KEYSTORE}" "${KEY_PASS:?set KEY_PASS}"
KEY_ALIAS=${KEY_ALIAS:-deepwild}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
VERSION=$(sed -n 's/^version\/name="\(.*\)"/\1/p' "$ROOT/export_presets.cfg" | head -1)
OUT=/tmp/deepwild-signer
X="--add-exports java.base/sun.security.x509=ALL-UNNAMED --add-exports java.base/sun.security.pkcs=ALL-UNNAMED --add-exports java.base/sun.security.util=ALL-UNNAMED"
mkdir -p "$OUT" "$ROOT/build"
javac -d "$OUT" -cp "$APKSIG" "$HERE/Sign.java"
godot --headless --path "$ROOT" --export-release "Android" "$ROOT/build/deepwild-export.apk"
# Android TV / Google TV (e.g. Sony Bravia): add the TV launcher entry
python3 "$HERE/tv_manifest.py" "$ROOT/build/deepwild-export.apk" "$ROOT/build/deepwild-release-unsigned.apk"
java $X -cp "$APKSIG:$OUT" Sign "$KEYSTORE" "$KEY_ALIAS" "$KEY_PASS" \
  "$ROOT/build/deepwild-release-unsigned.apk" "$ROOT/build/Deepwild-$VERSION.apk"
java $X -cp "$APKSIG:$OUT" Sign verify "$ROOT/build/Deepwild-$VERSION.apk"
