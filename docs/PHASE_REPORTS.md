# Phase reports

## Phases 1 and 2: architecture and playable foundation (2026-12-06)

### Files created
* Config: `project.godot`, `icon.svg`, `.gitignore`, `README.md`
* Data: `data/blocks.json` (46 blocks, 50 texture specs)
* Scenes: `scenes/main_menu.tscn`, `scenes/game.tscn`
* Shaders: `shaders/voxel_opaque.gdshader`, `voxel_cutout.gdshader`, `voxel_water.gdshader`, `selection.gdshader`
* Core: `scripts/core/voxel_const.gd`, `game_state.gd`, `game.gd`, `input_setup.gd`, `mesh_util.gd`
* Blocks: `scripts/blocks/block_def.gd`, `block_registry.gd`, `texture_factory.gd`
* Items: `scripts/items/item_def.gd`, `item_registry.gd`, `item_stack.gd`, `inventory.gd`, `dropped_item.gd`
* World: `scripts/world/chunk_column.gd`, `terrain_generator.gd`, `chunk_mesher.gd`, `voxel_world.gd`, `voxel_body.gd`, `voxel_raycast.gd`
* Player: `scripts/player/player.gd`, `mining_rules.gd`
* Save: `scripts/save/world_storage.gd`
* UI: `scripts/ui/ui_style.gd`, `item_slot.gd`, `hud.gd`, `inventory_screen.gd`, `main_menu.gd`
* Tests and tools: `tests/run_tests.gd`, `tools/check_scripts.gd`, `tools/demo_driver.gd`
* Docs: `docs/ARCHITECTURE.md`, `docs/FEATURES.md`, this file, `docs/screenshots/`

About 4,000 lines of game code plus 900 lines of tests and tools (GDScript).

### Features implemented
Phase 1: engine decision, modular structure, data-driven block registry with
save-safe palette remapping, procedural original textures in a texture array,
16x256x16 chunk columns with 16^3 sections.

Phase 2: threaded chunk streaming (generate/load, mesh, upload under a frame
budget, unload with save), greedy mesher with ambient occlusion and three
surfaces, terrain with hills, mountains, oceans, beaches, deepstone layer,
depth-based ore veins and three tree species, first-person controller (walk,
sprint, sneak with edge guard, jump, swim, creative flight), DDA block
targeting with outline, timed mining with progress bar, dropped items with
magnet pickup, validated block placement, 36-slot inventory with hotbar,
inventory screen (pick, place, swap, split, quick-move) and creative palette,
pause menu, main menu (create with seed/mode/type, play, duplicate, delete),
day/night cycle, autosave and crash-safe save format.

### Features tested (Godot 4.7.2, Linux, 4-core VM)
* `tools/check_scripts.gd`: all 30 scripts and 4 shaders load without errors.
* `tests/run_tests.gd`: **112 checks, 0 failures** across 16 tests: registry and
  textures; generator determinism, ores, trees, flat world; mesher face culling,
  greedy merging, AO, surfaces and triangle winding; raycast; body physics
  (landing, walls, jumping a step, no tunnelling); inventory stacking and JSON
  round-trip; chunk save/load, palette remap, corrupt-file quarantine,
  level.json backup recovery, duplicate/delete world, 64-bit seed round-trip;
  streaming, edits, border remeshing, unloading; player landing, walking speed,
  breaking, timed mining, placing, creative rules, flight, swimming, state
  round-trip; full save, unload and reload of edited terrain.
* `tools/demo_driver.gd` in the real game scene with the Compatibility renderer
  under a virtual display: **PASS, 0 failures**. It spawned, mined a grass
  block by holding the attack input (1.0 s), picked up the dropped dirt,
  placed planks with the use input, built a hut, opened the inventory, quit to
  the title screen, reloaded the world and confirmed the roof, windows,
  hand-placed block, inventory and player position all persisted. The
  screenshots in `docs/screenshots/` come from this run.
* Measured: 1.2-1.7 ms to generate a column and 3.5-4.3 ms to mesh a surface
  section (single thread). First spawn at render distance 8 took ~24 s on the
  software renderer VM; this is not representative of a real GPU and has not
  been measured on real hardware yet.

Not tested: real GPU (Forward+/Mobile renderers), physical gamepad, inventory
screen mouse interactions, Windows/macOS/Android/iOS builds.

### Known bugs and limitations
* No light propagation yet: caves and enclosed rooms are lit like the surface (Phase 5).
* Water is static (no flowing) and translucent only; water side faces at the surface are not lowered.
* Tool tiers are defined but not enforced, so stone and ores drop by hand (Phase 4 turns this on).
* Dropped items are not saved and despawn after 5 minutes.
* Unmodified chunks regenerate from the seed. When Phase 3 changes the generator, worlds created now will show seams between edited (saved) and regenerated chunks; Phase 3 will bump the world format version and keep a legacy generator for old worlds.
* Leaves between leaves are culled (fast-leaves look).
* One file per edited chunk; region files come in Phase 7.
* Creative palette lists blocks only (no tools exist yet).

### Remaining tasks (next: Phase 3)
Biome/climate generation for the listed biomes, 3D caves and caverns,
biome-dependent ores and structures, world creation options (biome size and
frequency, toggles), then dimensions. Full list in `docs/FEATURES.md`.

### Run the latest build
See README.md: open `project.godot` in Godot 4.7.x and press F5, or
`godot --path .` from the project folder.
