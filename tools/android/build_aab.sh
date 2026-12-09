#!/bin/sh
# Turns the release APK into a Google Play App Bundle (.aab), signed with the
# release key. Needs: aapt2 (Ubuntu package "aapt" or the Android SDK),
# Google's bundletool jar (BUNDLETOOL=path), Java (jarsigner), zip/unzip.
#   KEYSTORE=... KEY_PASS=... BUNDLETOOL=bundletool-all.jar sh tools/android/build_aab.sh build/Deepwild-X.apk
set -e
APK="$1"
[ -f "$APK" ] || { echo "usage: build_aab.sh <release apk>"; exit 1; }
: "${KEYSTORE:?set KEYSTORE}" "${KEY_PASS:?set KEY_PASS}" "${BUNDLETOOL:?set BUNDLETOOL}"
ALIAS="${KEY_ALIAS:-deepwild}"
OUT="${APK%.apk}.aab"
W=$(mktemp -d)
cp "$APK" "$W/in.apk"
cd "$W"
# Godot leaves out the themed icon file the resource table names; add it if missing.
if ! unzip -l in.apk | grep -q "res/mipmap-anydpi-v26/themed_icon.xml"; then
  mkdir -p x/res/mipmap-anydpi-v26
  unzip -p in.apk res/mipmap-anydpi-v26/icon.xml > x/res/mipmap-anydpi-v26/themed_icon.xml
  (cd x && zip -q ../in.apk res/mipmap-anydpi-v26/themed_icon.xml)
fi
aapt2 convert --output-format proto -o proto.apk in.apk
mkdir mod && cd mod && unzip -q ../proto.apk
mkdir -p base/manifest base/dex base/root
mv AndroidManifest.xml base/manifest/
mv resources.pb res assets base/
[ -d lib ] && mv lib base/
mv classes*.dex base/dex/
rm -rf META-INF
for f in $(ls -A | grep -v '^base$'); do mv "$f" base/root/; done
(cd base && zip -qr ../../base.zip .)
cd ..
java -jar "$BUNDLETOOL" build-bundle --modules=base.zip --output=app.aab
jarsigner -keystore "$KEYSTORE" -storepass "$KEY_PASS" -keypass "$KEY_PASS" -sigalg SHA256withRSA -digestalg SHA-256 app.aab "$ALIAS"
cd - > /dev/null
cp "$W/app.aab" "$OUT"
rm -rf "$W"
echo "wrote $OUT"
