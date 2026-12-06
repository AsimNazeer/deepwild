# Deepwild

An original voxel sandbox survival game built with **Godot 4.7** (GDScript).
Working title "Deepwild": run a trademark search before any commercial release.

Current state: **Phase 3 (world generation)** done, plus flowing liquids, health and creatures. See `docs/FEATURES.md` for the
live tracker and `docs/PHASE_REPORTS.md` for what each phase delivered and how
it was tested.

## Run it

1. Install Godot **4.7.x standard** (not the .NET build): https://godotengine.org/download
2. Open Godot, choose **Import**, select this folder's `project.godot`.
3. Press **F5** (Run Project). The title screen opens.
4. Create a world (name, optional seed, Survival/Creative, Default/Flat/Empty,
   biome size, terrain height, caves and structures on/off) and play.

Command line (from this folder):

```bash
godot --path .                                   # play
godot --path . --rendering-method gl_compatibility   # low-end GPUs / older drivers
```

The first world load generates and meshes ~290 chunk columns in the background;
on a normal desktop this should take a few seconds (on the software-rendered
test VM it took ~75 s at render distance 8 with the Phase 3 terrain). Lower the render distance in the
pause menu if loading is slow.

## Controls

| Action | Keyboard / mouse | Gamepad |
|---|---|---|
| Move | WASD / arrows | Left stick |
| Look | Mouse | Right stick |
| Jump / swim up | Space | A |
| Sprint | Ctrl | Left stick click |
| Sneak (no falling off edges) / descend | Shift | Right stick click |
| Mine (hold) / hit a creature | Left mouse | Right trigger |
| Place block / use bucket | Right mouse | Left trigger |
| Pick block (creative) | Middle mouse | X |
| Hotbar | 1-9, mouse wheel | Bumpers |
| Drop item (Ctrl+Q drops stack) | Q | B |
| Inventory | E or Tab | Y |
| Pause menu (save, quit, render distance, mode, difficulty, dimension travel) | Esc | Start |
| Debug overlay | F3 | |
| Fly (creative) | Double-tap Space | |

Touch controls are in (Android, or force_touch_controls in settings). Android debug APK: see tools/android/build_apk.sh.

## Tests

```bash
# compile check of every script and shader
godot --headless --path . -s res://tools/check_scripts.gd
# unit + integration tests (268 checks)
godot --headless --path . -s res://tests/run_tests.gd
# automated visual play-through in the real game scene, writes PNGs + log
godot --path . --rendering-method gl_compatibility -- --dw-demo=/tmp/deepwild_demo
```

On a headless Linux box, prefix the last command with `xvfb-run -a -s "-screen 0 1280x720x24"`.

## Where things are saved

`user://worlds/<world>/` (Windows: `%APPDATA%\Godot\app_userdata\Deepwild\worlds`,
Linux: `~/.local/share/godot/app_userdata/Deepwild/worlds`, macOS:
`~/Library/Application Support/Godot/app_userdata/Deepwild/worlds`).
Settings are in `user://settings.json`. Resource-pack overrides for block
textures go in `user://resourcepacks/active/blocks/<texture_name>.png` (16x16).
