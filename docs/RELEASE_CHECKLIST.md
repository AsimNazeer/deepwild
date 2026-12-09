# Deepwild release checklist (things only the owner can do)

Everything that could be built and tested on the build machine is done
(see docs/PHASE_REPORTS.md). These steps need you, your accounts or your
devices.

## 1. Keep the release signing key safe
The Android release key was made on the build machine. Google Play ties the
app to one key forever, so before uploading:
- either make your own key on your PC (`keytool -genkeypair -keystore
  deepwild-release.p12 -storetype PKCS12 -alias deepwild -keyalg RSA
  -keysize 4096 -validity 10000`) and rebuild the APK with it,
- or ask for the current key to be handed to you, and store it somewhere
  safe (not in the repository).

## 2. Test on a real phone and a controller
Install `Deepwild-<version>.apk` on your Android phone. Check: the game
starts, touch controls feel right, a world loads in reasonable time on the
"Low" or "Medium" preset, saving and reopening works. Plug in or pair a game
controller and try moving, mining and the menus.

## 3. Google Play
- Build the App Bundle: install Java, get `bundletool-all-<ver>.jar` from
  https://github.com/google/bundletool/releases and aapt2 (Android SDK
  build-tools, or the Ubuntu/WSL package `aapt`), then run
  `KEYSTORE=... KEY_PASS=... BUNDLETOOL=bundletool-all.jar sh tools/android/build_aab.sh build/Deepwild-<version>.apk`.
- Create the app in Play Console, upload the .aab.
- Store listing text: docs/store/LISTING.md. Graphics: docs/store/.
- Content rating questionnaire: answers in docs/store/AGE_RATING.md.
- Privacy policy link: share the published privacy page publicly, or host
  docs/privacy.html anywhere public, and paste the link into Play Console.
  Add a contact email in Play Console.
- Data safety form: the game collects and shares no data.

## 4. Name check
"Deepwild" is a working title. Search trademarks before a commercial release.

## 5. iPhone / iPad (needs a Mac)
Needs a Mac with Xcode and an Apple Developer account (paid yearly). Godot
can export an Xcode project; it was not attempted.
