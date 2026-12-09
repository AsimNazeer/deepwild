# Deepwild technical architecture (Phase 1)

## 1. Engine choice

| | Godot 4.7 (chosen) | Unity 6 | Unreal Engine 5 |
|---|---|---|---|
| Licence / fees | MIT, no royalties, no runtime fee, full source | Per-seat subscription; licence terms changed in 2023 (runtime fee announced, later withdrawn) | 5% royalty above USD 1M gross per product |
| Targets needed here | Windows, macOS, Linux, Android, iOS from one project | All | All, but heavy on mobile |
| Voxel suitability | Full control of meshes via ArrayMesh, WorkerThreadPool, GDExtension (C++) for hot loops | Very good (Burst/Jobs) | Good with C++ plugins, engine overhead high for mobile |
| Networking | Built-in ENet/WebSocket/WebRTC + high-level multiplayer API, dedicated headless server export | Netcode for GameObjects / third party | Strong replication, server builds need source engine |
| Mobile footprint | ~40-60 MB export, Mobile + Compatibility (GLES3) renderers | Good | Large, demanding |
| Iteration speed | GDScript hot reload, tiny editor | Medium | Slow builds |

Decision: **Godot 4.7**, as you asked, and it is a sound fit: no revenue share,
one codebase for desktop and mobile, a GLES3 Compatibility renderer for low-end
Android, and the ability to move hot code (meshing, generation) to C++ through
GDExtension without changing the architecture. Trade-off: Godot's top-end
rendering (GI, volumetrics) is behind Unreal, and console ports go through third
parties. Neither matters for a stylised voxel game on PC and mobile.

Language: **GDScript** for all systems now. Measured cost on the 4-core test
VM: 1.2-1.7 ms to generate a column, 3.5-4.3 ms to greedy-mesh a surface
section, all on worker threads. When terrain and caves get heavier (Phase 3)
the generator and mesher are the candidates for a C++ GDExtension port; they
are pure functions over packed arrays, so they can be swapped without touching
the rest.

Renderers: Forward+ on desktop, Mobile on phones (set in project.godot), and
Compatibility (OpenGL 3/GLES3) as the fallback. Every terrain shader is written
to behave the same on all three (fog is computed in the shader, not the
Environment, for that reason). The automated visual test runs on Compatibility.

## 2. Project structure

```
project.godot            engine config, autoload GameState
data/blocks.json         block + texture definitions (data-driven, moddable)
scenes/                  main_menu.tscn, game.tscn (thin; UI built in code)
shaders/                 voxel_opaque / voxel_cutout / voxel_water / selection
scripts/core/            VC constants, GameState autoload, Game session root,
                         InputSetup (keyboard/mouse/gamepad map), MeshUtil
scripts/blocks/          BlockDef, BlockRegistry, TextureFactory
scripts/items/           ItemDef, ItemRegistry, ItemStack, Inventory, DroppedItem
scripts/world/           ChunkColumn, TerrainGenerator, ChunkMesher, VoxelWorld,
                         VoxelBody (collision), VoxelRaycast (DDA)
scripts/player/          Player, MiningRules
scripts/save/            WorldStorage
scripts/ui/              UiStyle, ItemSlot, Hud, InventoryScreen, main_menu
tests/run_tests.gd       headless unit + integration tests
tools/check_scripts.gd   compile check, tools/demo_driver.gd visual play-through
docs/                    this file, FEATURES.md, PHASE_REPORTS.md, screenshots
```

Systems are kept separate as the brief requires. Dependencies flow one way:
`blocks/items` (data) <- `world` (simulation) <- `player` <- `ui`/`core`.
Nothing in `world` knows about the UI or the player.

## 3. Block and item data

* `data/blocks.json` defines every block: render type (none / cube / cutout /
  liquid), solidity, opacity, hardness, preferred tool and tier, drop, light
  level, sound group, and per-face texture names. 46 blocks today.
* `BlockRegistry` assigns numeric ids in load order and builds flat lookup
  tables (`opaque_tbl`, `solid_tbl`, `render_tbl`, `face_tex`) as packed arrays
  so worker threads can read them without touching objects.
* Ids are session-local. Every save stores a **palette** (id -> key). On load,
  `WorldStorage.prepare_palette` builds a remap table, so adding, removing or
  reordering blocks in future updates never corrupts old worlds (tested).
* Textures are generated procedurally by `TextureFactory` from small specs
  (16x16 pixel art, all original). A PNG in
  `user://resourcepacks/active/blocks/<name>.png` overrides any texture, which
  is the resource-pack hook. All textures live in one `Texture2DArray`.
* Items are referenced by **string key** everywhere (inventory, saves, later
  recipes and network packets). Every block registers a matching item; tools,
  food and armour (Phase 4) register through the same `ItemRegistry.register`.
  `ItemStack.meta` carries durability/enchantments later without format changes.

## 4. World and chunk data

* World height 256 (y 0-255), sea level 64. A **chunk column** is 16x256x16
  voxels in a `PackedInt32Array` (65,536 entries, 256 KB): low 16 bits block
  id, high 16 bits block state (orientation, growth, water level later).
* Index = `x | z<<4 | y<<8`, so each 16-high **section** is a contiguous 4,096
  slice. Sections are the unit of meshing; per-section counts of non-air and
  opaque blocks let the mesher skip empty sections and fully buried ones.
* `VoxelWorld` (main thread) owns the column dictionary, streams columns in a
  circle around the player (render distance + 1 for data, + 2 more before
  unloading), and applies edits.
* Background work uses `WorkerThreadPool`: load-or-generate a column, compute
  its section stats, and greedy-mesh a section from an 18x18x18 padded copy of
  the 3x3 column neighbourhood. Workers only touch packed arrays and pure
  functions; results return through mutex-guarded queues and are uploaded to
  `MeshInstance3D`s on the main thread under a 5 ms per-frame budget.
* Each section mesh job carries a version number; a stale result can never
  replace a newer mesh. Player edits go to an urgent queue that bypasses the
  concurrency cap; edits on a section or column border also remesh the
  neighbours (including diagonals, for ambient occlusion).

## 5. Meshing and rendering

* Greedy meshing per face direction: faces with the same texture and uniform
  ambient occlusion merge into large quads; faces with an AO gradient stay 1x1
  so the shading stays correct. A 16x16 floor becomes one quad.
* UVs are in block units and the shader wraps them inside the texture-array
  layer, so merged quads tile correctly. Per-vertex AO is baked into vertex
  colour, with the quad diagonal flipped to avoid AO artefacts.
* Three surfaces per section: opaque, cutout (leaves, glass, alpha-tested),
  and liquid (translucent water). Winding is verified by a test against
  Godot's clockwise front-face convention.
* Day/night: procedural sky + directional sun with shadows; per-pixel
  horizontal fog hides chunk edges.

## 6. Physics and interaction

* `VoxelBody` is an engine-independent AABB with swept, per-axis collision
  against the voxel grid (sub-stepped, no tunnelling at terminal velocity).
  The player, dropped items and later mobs share it. Because it does not use
  Godot physics, the same code can run on a dedicated server for authoritative
  movement in Phase 6.
* `VoxelRaycast` is an Amanatides-Woo grid traversal returning block + face.
* `Player` separates `gather_input()` from `simulate(dt, input)` so touch
  controls, network replay and tests drive the same movement code.
* `MiningRules` holds break time and harvest rules. Tool tiers are defined on
  every block already; enforcement switches on in Phase 4 when tools exist.

## 7. Save format

```
user://worlds/<folder>/level.json        name, seed (string, 64-bit safe), mode,
                                         world type, time, player, block palette
user://worlds/<folder>/level.json.bak    previous level.json, used if the main file is unreadable
user://worlds/<folder>/chunks/r_X_Z.dwr  region of 32x32 columns (Phase 24):
                                         "DWR1", count, then per column its index
                                         (u16), length (u32) and its record:
                                         "DWC1" + sizes + zstd-compressed column
user://worlds/<folder>/dim_<name>/chunks/  the same for Emberdeep, Skylands, Hollow Reach
user://worlds/<folder>/players/<name>.json  players who joined over the network
```

Only modified columns are written (unmodified ones regenerate from the seed).
Region files are rewritten whole, to `.tmp` and then renamed over the old file.
Columns saved while unloading are written on a worker every 2 s; a save,
quit or window close writes the rest. A damaged region (bad magic or sizes)
is renamed to `.corrupt` and its columns regenerate; a damaged column record
inside a good region is dropped alone. Saves from before Phase 24 kept one
file per column (`X_Z.dwc`); those are still read and move into their region
at the next write. Autosave runs every 60 s, on pause-menu save, on quit and
on window close.

## 8. Planned evolution (later phases)

* Phase 3: climate/biome pipeline replaces `surface_height`; 3D-noise caves and
  ore distribution by biome; a `Dimension` object per world (overworld,
  underworld, sky, end) each with its own generator and environment.
* Phase 5: skylight + block-light flood fill stored in the high bits or a
  parallel array, fed to the shader; water/sky shaders; graphics presets.
* Phase 6: dedicated headless server build owning `VoxelWorld`; clients receive
  compressed columns and block deltas; `Player.simulate` reused for server-side
  movement validation.
* Phase 7: rolling backups, touch UI, exports (region files came in Phase 24).
