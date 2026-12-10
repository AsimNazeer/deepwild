# Deepwild

An original voxel sandbox survival game built with **Godot 4.7** (GDScript),
for Windows and Android. Working title "Deepwild": run a trademark search
before any commercial release.

Version **2.0.0**: all 25 phases are done. `docs/FEATURES.md` is the full
feature tracker, `docs/PHASE_REPORTS.md` says what each phase delivered and
how it was tested, `docs/ARCHITECTURE.md` explains how the code fits together.

## Play it

* **Windows:** unzip `Deepwild-Windows-<version>.zip` and double-click
  `Deepwild.exe`. Nothing to install.
* **Android:** copy `Deepwild-<version>.apk` to the phone and open it (allow
  installs from this source when asked).
* **Android TV / Google TV (for example a Sony Bravia):** install the same
  APK on the TV (for example with a USB stick and a file manager app, or the
  "Send files to TV" app). Deepwild then appears on the TV home screen. Pair
  a Bluetooth game controller to play; the TV remote alone is not enough.
* **From the source:** install Godot **4.7.x standard** (not .NET), choose
  Import, pick this folder's `project.godot`, press F5.

```bash
godot --path .                                       # play
godot --path . --rendering-method gl_compatibility   # older GPUs / drivers
godot --headless --path . -- --dw-server=<world> --dw-port=24680   # dedicated server
```

## What is in it

* Endless worlds with many biomes, caves, springs, waterfalls and oceans with
  sea plants, fish, Driftbells and Murkfangs.
* Three more realms reached through rifts: Emberdeep, Skylands and the
  Hollow Reach, home of the Hollow King.
* Survival: health, hunger, air, weather, day and night, beds, farming,
  fishing, animals that breed.
* Crafting from wood to diamond, emerald and Abyssite; enchanting, anvils,
  potions; bows and special arrows.
* Villages of Wayfolk who trade, raids, dungeons, ruins, shipwrecks, buried
  treasure with Treasure Maps, and sunken Tide Temples.
* Companions: Duskpaws that follow and defend you, Gallopers to ride, boats;
  two can ride together.
* Glowdust circuits: trails, levers, buttons, plates, lamps, doors, pushers,
  relays with delays, inverters, clinging pushers, power through blocks.
* Maps, minimap, compass, waypoints.
* Creative mode with a world editor and chat commands.
* Multiplayer: host a world on your network or over the internet (the game
  asks your router to open the port; see docs/INTERNET_PLAY.md), or run a
  dedicated server. Players can fight each other; the host can switch that
  off in the pause menu or with `/pvp off`.
* Touch controls, game controllers, graphics presets from Low to Ultra,
  accessibility options (text size, colour filters), rolling backups.
* No ads, no purchases, no accounts, nothing collected.

## Controls

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
| Move | WASD / arrows | Left stick |
| Look | Mouse | Right stick |
| Jump / swim up | Space | A |
| Sprint | Ctrl (or double-tap W) | Left stick click |
| Sneak / get out of a boat or saddle | Shift | Right stick click |
| Mine (hold) / hit | Left mouse | Right trigger |
| Place / use / ride / open | Right mouse | Left trigger |
| Pick block (creative) | Middle mouse | X |
| Hotbar | 1-9, mouse wheel | Bumpers |
| Drop item (Ctrl+Q drops the stack) | Q | B |
| Eat | L | D-pad down |
| Inventory | E or Tab | Y |
| Map | M | D-pad up |
| Chat and commands | T or Enter | |
| Pause menu | Esc | Start |
| Debug overlay | F3 | Back |
| Fly (creative) | Double-tap Space | |

Every key and mouse button can be changed in Settings, Controls.

## Tests

```bash
godot --headless --path . --import                         # once, in a fresh copy
godot --headless --path . -s res://tools/check_scripts.gd  # compile check
godot --headless --path . -s res://tests/run_tests.gd      # about 1200 checks
DW_ONLY=test_boats,test_two_riders godot --headless --path . -s res://tests/run_tests.gd

# play-throughs in the real game (screenshots + log), one per phase:
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-method gl_compatibility \
    -- --dw-demo=/tmp/shots --dw-phase23
# two game copies playing together (start the host first, then the client):
godot --path . -- --dw-nettest=host --dw-out=/tmp/nt --dw-port=24690
godot --path . -- --dw-nettest=client --dw-out=/tmp/nt --dw-port=24690
```

## Builds

* Windows: `godot --headless --path . --export-release "Windows" build/windows/Deepwild.exe`
* Android APK: `KEYSTORE=... KEY_PASS=... sh tools/android/build_release_apk.sh`
* Google Play bundle: `KEYSTORE=... KEY_PASS=... BUNDLETOOL=bundletool-all.jar sh tools/android/build_aab.sh build/Deepwild-<version>.apk`

The release signing key is not in this repository. Keep it safe: every update
on Google Play must be signed with the same key.

## Where things are saved

`user://worlds/<world>/` (Windows: `%APPDATA%\Godot\app_userdata\Deepwild\worlds`,
Android: the app's private storage). Columns are kept in region files
(`chunks/r_X_Z.dwr`), other realms in `dim_<name>/`. Backups go to
`user://backups`, settings to `user://settings.json`, logs to `user://logs`.
Block textures can be replaced with 16x16 PNGs in
`user://resourcepacks/active/blocks/<texture_name>.png`.
