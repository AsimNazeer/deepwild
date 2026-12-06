# Deepwild feature tracker

Status key: **Done** = built and verified by a test or the automated play-through ·
**Partial** = some of it built, gaps listed · **Not started**.
Last updated: Phase 2 (2026-12-06).

## Phase 1: Architecture
| Feature | Status | Notes |
|---|---|---|
| Engine choice + rationale | Done | Godot 4.7, see ARCHITECTURE.md |
| Project structure, modular systems | Done | |
| Block data structures (data-driven, palette-safe ids) | Done | 46 blocks in data/blocks.json |
| Chunk / section data structures | Done | 16x256x16 columns, 16^3 sections |

## Phase 2: Playable foundation
| Feature | Status | Notes |
|---|---|---|
| First-person controller: walk, sprint, sneak, jump | Done | Sneak stops you walking off ledges |
| Swimming | Done | Basic buoyancy; no water flow yet |
| Creative flight (double-tap Space) | Done | |
| Keyboard/mouse + gamepad bindings | Done | Gamepad mapped, not tested on a physical pad |
| Touchscreen controls | Not started | Phase 7 |
| Chunked voxel terrain, greedy meshing, AO | Done | |
| Background chunk generation, meshing, loading/unloading | Done | WorkerThreadPool |
| Configurable render distance | Done | Pause menu, 2-16 |
| Block targeting + outline | Done | |
| Mining with progress indicator and break time | Done | Hardness-based; tool speed hooks in place |
| Block drops as world items + pickup | Done | Magnet pickup; drops are not saved yet |
| Block placement with validation | Done | Cannot place inside yourself; replaces air/water |
| Hotbar + 36-slot inventory with stacking | Done | |
| Inventory screen: pick, place, swap, split, quick-move | Partial | Built; click logic not covered by an automated test |
| Creative item palette with search | Partial | Built; not covered by an automated test |
| World save/load (terrain edits, player, inventory, time) | Done | Verified by tests and quit-and-reload play-through |
| Save corruption protection (atomic writes, .bak, corrupt-chunk quarantine) | Done | |
| Main menu: list, create (name/seed/mode/type), play, duplicate, delete | Done | Flat and empty world types included |
| Pause menu: resume, save, mode toggle, render distance, quit | Done | |
| Day/night cycle with sun, sky colours, shadows | Done | Basic; Phase 5 improves |
| Ores by depth | Done | Coal, copper, iron, gold, lapis, glowdust, diamond + deep variants |
| Trees | Done | Oak, birch, spruce, across chunk borders |

## Phase 3: World generation
| Feature | Status |
|---|---|
| Climate/biome system, 38 listed biomes with own terrain, vegetation, colours | Not started |
| Mountains, oceans | Partial (noise mountains, oceans, beaches; no biome rules) |
| Caves, caverns, underground lakes/rivers, lava caves | Not started |
| Structures (mines, ruins, villages) | Not started |
| Biome-dependent ores (emerald in mountains etc.) | Not started |
| Dimensions: underworld, sky, end | Not started |
| World creation options (biome size/frequency, toggles, templates) | Partial (seed, mode, default/flat/empty) |
| World editor | Not started |

## Phase 4: Gameplay
| Feature | Status |
|---|---|
| Crafting (table, recipes), furnace/smelting | Not started |
| Tools wood to top tier, durability, tool-gated drops | Not started (tier data on blocks; `MiningRules.enforce_tool_tiers` off) |
| Health, hunger, damage, death/respawn | Not started |
| Creative mode | Partial (fly, instant break, infinite blocks, palette; no time/weather/teleport commands) |
| Animals and hostile mobs, AI, combat | Not started |
| Farming, fishing, breeding | Not started |
| Armour, off-hand, chests and storage | Not started |

## Phase 5: Graphics
| Feature | Status |
|---|---|
| Skylight / block light (dark caves, torches) | Not started (caves are lit like the surface today) |
| Water shader (reflection, refraction, waves) | Not started (simple translucent water) |
| Wind on leaves/grass, particles, lava | Not started |
| Graphics presets Low/Medium/High/Ultra/Custom | Not started |

## Phase 6: Multiplayer
Accounts, friends, dedicated server, sync, anti-cheat, moderation: **Not started**.
Architecture prepared (engine-independent physics, string item keys, data-only world).

## Phase 7: Polish and release
| Feature | Status |
|---|---|
| Audio (music, ambience, footsteps, mining) | Not started |
| Settings screen (graphics, audio, controls, language) | Partial (render distance only) |
| Region-file saves, rolling backups | Not started |
| Android / Windows / iOS export presets, icons, store material | Not started |
| Privacy policy, ToS, crash reporting, analytics | Not started |
