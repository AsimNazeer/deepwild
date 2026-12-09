# Deepwild release checklist (things only the owner can do)

Everything that could be built and tested on the build machine is done
(see docs/PHASE_REPORTS.md). These steps need you, your accounts or your
devices.

## 1. Your upload key (for Google Play)
Google Play keeps the real app signing key itself ("Play App Signing").
You only need an upload key, which you make on your own PC: the Play kit
(step 3) makes it the first time you run it (deepwild-upload.p12, with a
password you choose). Back the file and its password up in two places
(for example a USB stick and a cloud drive). If it is lost, Google can
reset it, but that takes days. The key on the build machine is only for
the APK you install yourself.

## 2. Test on a real phone and a controller
Install `Deepwild-<version>.apk` on your Android phone. Check: the game
starts, touch controls feel right, a world loads in reasonable time on the
"Low" or "Medium" preset, saving and reopening works. Plug in or pair a game
controller and try moving, mining and the menus.

## 3. Google Play
- Build the App Bundle on your Windows PC: install a JDK (Eclipse Temurin
  21 from https://adoptium.net, tick "Add to PATH"), unzip
  Deepwild-Play-Kit.zip, double-click make_play_bundle.bat. It downloads
  Google's tools, makes your upload key the first time, and writes
  Deepwild-<version>.aab next to it. (The same script is in
  tools/android/make_play_bundle.ps1; tools/android/build_aab.sh does it
  on Linux.)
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
