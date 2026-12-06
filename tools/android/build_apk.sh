#!/bin/sh
# Builds and signs a debug APK (arm64) of Deepwild.
# Needs: godot 4.7.2 + Android export templates, JDK 17+, apksig.jar
# (com.android.tools.build:apksig from Maven Central), and a PKCS12 debug keystore:
#   keytool -genkeypair -keystore debug.p12 -storetype PKCS12 -alias androiddebugkey \
#     -storepass android -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Deepwild Debug"
# Godot's own signing needs the Android SDK build-tools; this script signs with apksig
# instead (APK Signature Scheme v2, valid for Android 7.0+).
set -e
APKSIG=${APKSIG:-/tmp/signer/apksig.jar}
KEYSTORE=${KEYSTORE:-debug.p12}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OUT=/tmp/deepwild-signer
X="--add-exports java.base/sun.security.x509=ALL-UNNAMED --add-exports java.base/sun.security.pkcs=ALL-UNNAMED --add-exports java.base/sun.security.util=ALL-UNNAMED"
mkdir -p "$OUT" "$ROOT/build"
javac -d "$OUT" -cp "$APKSIG" "$HERE/Sign.java"
godot --headless --path "$ROOT" --export-debug "Android" "$ROOT/build/deepwild-unsigned.apk"
java $X -cp "$APKSIG:$OUT" Sign "$KEYSTORE" androiddebugkey android \
  "$ROOT/build/deepwild-unsigned.apk" "$ROOT/build/deepwild-debug.apk"
java $X -cp "$APKSIG:$OUT" Sign verify "$ROOT/build/deepwild-debug.apk"
