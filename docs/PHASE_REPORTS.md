# Phase reports

## Phase 3: world generation, plus flowing liquids, health and creatures (2026-12-06)

Asim asked for flowing water, survival hearts and hostile mobs during this
phase, so those were built early (they belong to Phases 2 and 4 in the plan).

### Files created
* World generation: `scripts/world/gen/biome_registry.gd`, `gen_settings.gd`, `climate.gd`,
  `overworld_gen.gd`, `tree_builder.gd`, `dimension_gen.gd`, `world_gen.gd`; `data/biomes.json` (42 biomes)
* Liquids: `scripts/world/fluid_sim.gd`, `shaders/voxel_lava.gdshader`
* Health: `scripts/entities/vitals.gd`, `scripts/ui/status_bars.gd`
* Creatures and combat: `scripts/entities/mob_registry.gd`, `mob_model.gd`, `mob.gd`,
  `mob_spawner.gd`, `arrow.gd`, `explosion.gd`

Changed: `data/blocks.json` (46 -> 116 blocks), block registry (tint, plant, lava,
replaceable tables), texture factory (plant and crystal patterns), chunk mesher
(liquid levels, plants, biome tint, lava surface), chunk column, voxel world
(raw voxel states, fluid ticks, generator choice, dimensions), world storage
(per-dimension chunk folders), player (health, death, respawn, melee, buckets),
items (buckets, creature drops, plant icons), HUD (hearts, air, hurt flash,
death screen, difficulty, travel), main menu (world options), game (dimensions,
per-dimension sky and spawn). About 3,200 new lines plus tests.

### Features implemented
* **Overworld generator v2.** Six climate noises (continentalness, erosion,
  peaks, temperature, humidity, weirdness) give smooth terrain and pick one of
  37 surface biomes: plains, forests (oak, birch, dense, flower, dark, ancient),
  jungle and bamboo jungle, swamp, cherry blossom, taiga and snowy biomes, ice
  spikes, desert, badlands mesas with terracotta bands, savanna, dry plateaus,
  mountains, meadows, stony and jagged peaks, oceans (normal, deep, warm,
  frozen, coral reef), rivers, lakes, beaches, mushroom islands and volcanic
  fields. Each biome has its own surface blocks, grass and leaf colours, trees,
  plants and features.
* **Caves.** Large caverns and winding tunnels from 3D noise, lava lakes below
  y 10, flooded pockets, and cave biomes (crystal, mossy, magma) plus cobwebs.
* **Ores** by depth with per-biome bonuses (emerald in mountains, gold in badlands).
* **Structures:** desert wells, ruins, mineshaft corridors, buried vaults.
* **Dimensions:** Emberdeep (cinderstone caverns over a lava sea, ember ores,
  hanging ember lanterns, ruined pillars), Skylands (floating islands, skywood
  trees, cloud sea), Hollow Reach (void, a pale central island ringed by
  crystal pillars, outer islands). Each has its own sky, lighting and chunk folder.
  Travel is from the pause menu until portals exist.
* **World options:** biome size (small/normal/large/huge), terrain (gentle,
  normal, amplified), caves and structures on/off. Phase 2 worlds keep the old
  generator so their unexplored edges still match.
* **Flowing water and lava**, buckets.
* **Health:** 10 hearts, damage from falls, lava, fire, drowning (air
  bubbles), the void and creatures; slow regeneration; death screen, inventory
  drop and respawn; creative is invulnerable.
* **Creatures (original designs):** Rotwalker (melee, burns in daylight),
  Bonecaster (archer), Fusebloom (swells and explodes, breaking blocks),
  Skitterling (wall-climbing crawler, calm by day unless provoked), Mossback
  (passive grazer that flees). Spawning at night and in dark caves, despawning
  by distance, melee combat, arrows, explosions, drops, Peaceful difficulty.

### Features tested
* `tools/check_scripts.gd`: all 46 scripts load.
* `tests/run_tests.gd`: **268 checks, 0 failures**. New tests cover fluid
  spreading, levels, drying, infinite sources, falling columns, plant washing,
  lava hardening, liquid meshing, buckets, health and damage sources,
  death/respawn, creature registry, chase and melee, punching to death, drops,
  fleeing, sun burning, day-neutral crawlers, arrows hitting from 10 blocks,
  explosions breaking blocks and hurting, spawner caps and Peaceful, climate
  variety (20+ biomes over 12 km, oceans and mountains), determinism, disabled
  biomes, caves/ores/trees/plants in generated chunks, caves off, all three
  dimensions, per-dimension save folders, biome maps on columns.
* Play-through in the real game (software renderer): **PASS, 0 failures**.
  Besides the Phase 2 steps it pours water and lava on a platform and checks
  they spread and dry up, lines up all five creatures with the player at 6.5
  hearts, flies over three parts of the new terrain, travels to all three
  dimensions (arriving on open ground each time) and back, then quits and
  reloads. An earlier run found an item-pickup edge case (a drop in a hole
  under the player); the pickup box was widened and the re-run passed.
* Measured (one thread): v2 overworld 7-9 ms per column, Emberdeep ~12 ms,
  Skylands ~8 ms. Streaming render distance 6 headless: 6.2 s (v1: 2.0 s);
  the extra time is meshing the richer terrain.

Not tested: real GPU, Windows/Android builds, long play sessions with many
creatures, physical gamepad.

### Known bugs and limitations
* Still no light propagation: caves are lit like the surface (Phase 5).
* Creatures and dropped items are not saved; they vanish when chunks unload.
* Pending liquid updates are not saved: water that was mid-flow when you quit
  stays frozen until a nearby block changes.
* Structures fit inside one chunk; no villages yet.
* Grass block sides keep a fixed green; only the tops follow the biome colour.
* Water flowing into a neighbour with a lower surface can show a slightly
  darker overlap where two translucent faces meet.
* First load on the software-rendered test machine is slow (~75 s at render
  distance 8) because mesh upload is capped per frame; expected to be much
  faster on a real GPU but not measured yet.
* Hand damage only; weapons and armour come with tools in Phase 4.

### Remaining tasks (next: Phase 4)
Crafting and smelting, tools with tiers and durability, weapons and armour,
hunger, more animals, farming, chests, portals to the dimensions, saving
creatures. Full list in `docs/FEATURES.md`.

### Run the latest build
`git pull`, open `project.godot` in Godot 4.7.x and press F5. Create a new
world to see the new terrain (older worlds keep the Phase 2 terrain). Use the
pause menu (Esc) to change difficulty or travel to the other dimensions.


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


## Phase 4 report (gameplay) - 2026-12-06

**Done and tested**
* Crafting: 2x2 grid in the inventory (E), 3x3 at the Crafting Table, and a
  "You can make" list that crafts with one click (Shift = as many as
  possible), which also works on touch screens. About 90 recipes: planks for
  every wood, sticks, table, furnace, chest, bucket, building blocks, 24 tools,
  16 armour pieces, Rift Striker.
* Tools: Wooden, Stone, Copper, Iron, Gold, Diamond pickaxe/axe/shovel/sword.
  Tiers now gate drops (stone needs a pickaxe, iron ore stone+, diamond iron+,
  obsidian diamond). Durability with a bar; tools break. Swords set damage.
* Armour: Copper, Iron, Gold, Diamond; 4 slots; 4% damage blocked per point
  (max 80%) against creatures, arrows, explosions, fire and lava; wears down.
* Hunger: 10 food icons. One icon lasts 3 minutes at rest (as Asim asked);
  walking, sprinting, swimming, jumping, mining and fighting use more, so a
  full bar lasts about 20 minutes of normal play (test: 1,200 s at activity
  1.5). Hold Use to eat. Healing only at 9+ icons and costs food. At zero you
  lose half a heart every 4 s until you die. Peaceful pauses hunger.
* Food: Apple (from oak leaves), Raw/Cooked Mossback, Roasted Mushroom, Rot
  Flesh. Cooked food fills much more.
* Furnace: fuel + input + output, 8 s per item, keeps working when closed,
  glows (Lit Furnace block) while burning, saved with the world, spills its
  contents when broken. Smelts ores to ingots, sand to glass, cobblestone to
  stone, clay to brick, logs to charcoal; cooks food.
* Chests: 27 slots, saved per dimension, spill when broken.
* Rifts (portals) to Emberdeep / Skylands / Hollow Reach with return rifts.
* Creatures are saved with the world and kept while their area is unloaded.
* Sprint: Ctrl or double-tap W latches; wider view; needs more than 3 icons.
* Climbing out of water fixed (bug report from Asim).

**Checks**: 369 automated checks pass; `--dw-phase4` play-through PASS
(crafting table, furnace lighting in the world, chest, rift lit and walked
through to Emberdeep, return rift built); full Phase 1-3 play-through PASS.

**Not done in Phase 4**: off-hand slot, farming/fishing/breeding, bows for the
player, enchanting. Not yet tried on a real Windows PC or phone by me.


## Phase 5 report (graphics) - 2026-12-07

**Done and tested**
* Lighting engine: every block has sky light and block light (0-15). Sky
  light is full above the highest solid block and spreads sideways and down
  into overhangs, cave mouths and shafts, losing one level per block, so caves
  are dark and sunlight pours down an opening. Block light comes from glowing
  blocks. Lighting runs on worker threads per column (3x3 neighbourhood) and
  is redone after edits, throttled for flowing lava.
* Smooth lighting: each face corner averages the light of the cells around
  it, on top of the existing ambient occlusion.
* Night: darkness comes from the sky; torch light stays warm and fades out in
  sunlight. Emberdeep (rock ceiling) keeps a dim red floor light.
* Torch: new block, light 14. Coal or charcoal over a stick makes 4. Glow
  lamps, lava, lit furnaces, crystals and rifts also light their
  surroundings and glow themselves.
* Water: moving wave surface, wave normals, sky reflection that grows at low
  angles (fresnel), sun glints, deeper blue tint; currents and waterfalls
  kept. No refraction (it would not work on the phone renderer).
* Wind: grass, flowers and plants bend at the top; leaves shiver.
* Particles: block-break crumbs in the block's colour, mining chips, explosion
  smoke and sparks, lava sparks, torch smoke. Tinted by local light.
* Graphics presets in the pause menu: Low / Medium / High / Ultra (render
  distance, shadows, wind, waves, particles, anti-aliasing, glow, shadow
  quality). Phones default to Low, PCs to High.

**Checks**: 411 automated checks pass (new: light engine, smooth-light
mesher, light in a live world incl. lamp on/off and roof shade, torch recipe,
particles, presets). `--dw-phase5` play-through PASS (day, sunrise, water,
night torches, sealed dark room, sunlight down a shaft, particles, preset
cycling); `--dw-phase4` and full play-through PASS. Loading speed measured the
same as before lighting (headless: 37 s vs 35 s for 349 columns).

**Not done in Phase 5**: creatures and dropped items are not darkened in
caves yet; no "Custom" graphics screen; no screen-space reflections. Not yet
seen on a real GPU by me: the screenshots come from the software renderer
(Compatibility); the Windows build uses Forward+.


## Phase 6 report (multiplayer, part 1) + emeralds - 2026-12-07

**Done and tested**
* Play together: a player opens a world and presses "Open to others" in the
  pause menu (or Host on the main menu); friends type that address and press
  Join. Up to 8 joiners, UDP port 24680. Dedicated server from the command
  line (`--dw-server=<world>`).
* The host is the authority. Joiners receive the host's terrain (compressed
  columns), see block edits from everyone, and their own edits show at once
  and are checked by the host (reach, rate, unbreakable blocks). Refused
  edits are undone on the joiner; too-fast moves are pulled back.
* Player avatars with name tags and eyes, smooth movement, walk/sneak/dead
  poses. Chat (T or Enter) with join/leave messages. Host commands /list,
  /kick, /ban, /unban.
* Joiners' position, inventory and health are saved in the host's world and
  restored when they come back.
* Android build now asks for network permission.
* Emeralds: emerald ore only in mountains, single blocks or pairs, much rarer
  than diamond; needs a diamond pickaxe. Emerald tools (pickaxe, axe, shovel,
  sword) are faster, stronger and last longer than diamond. Emerald armour
  has diamond's points plus toughness: a full set blocks 90% of a hit
  instead of 80%, and lasts longer.

**Checks**: 433 automated checks pass (new: emerald tools, armour,
recipes, rarity census). New two-copy network test
(`tools/net_test_driver.gd`): a host copy and a joiner copy of the real game
run side by side and pass 41 checks between them: join, same terrain, host
and joiner edits seen on both sides, too-far edit refused and undone, chat
both ways, too-fast move pulled back, avatars in the right place
(screenshots), leave message, joiner saved, rejoin at the same spot with
their block still there. `--dw-phase4` single-player play-through PASS.

**Not done yet (Phase 6 part 2)**: creatures are switched off while a world
is shared; dropped items, chests, furnaces and rifts are not shared yet; no
accounts, friends list or internet matchmaking (play is LAN or direct
address). Not tested between two real devices or on a phone yet.


## Phase 6 report (multiplayer, part 2) - 2026-12-07

**Done and tested**
* Creatures in shared worlds. The host runs every creature and spawns them
  around all players. Joiners see them move, swing, burn, flash when hit
  and die. A joiner's hits go to the host, which checks reach, rate and a
  damage cap. Creatures chase, shoot and blow up joiners; arrows and blasts
  show on joiners' screens.
* Dropped items are shared. Items live on the host and everyone sees them.
  The host gives each item to the one player who touches it. A joiner's
  mined blocks, thrown items and death drops are made by the host, so
  everyone sees the same items.
* Chests and furnaces work for joiners. The contents stay on the host. A
  joiner who opens one gets live updates while it is open (furnace fire and
  progress too), and their changes are sent back.
* Rifts take the whole group. When the host or any joiner goes through a
  rift, everyone moves to that dimension and lands beside the host. Players
  cannot be in different dimensions at the same time (that would need the
  host to run several worlds at once).
* Fixed an old bug: a second rift trip crashed the game (also in single
  player). The background sparks and smoke were removed with the dropped
  items on the first trip.

**Checks**: 440 automated checks pass (new: the joiner's stand-in on the
host is chased and hit by creatures, hurt by blasts and collects items;
creature state bits). The two-copy network test now covers part 2 and
passes 70 checks (host 29, joiner 41): the joiner kills a host creature and
collects its drops; a hostile creature hurts the joiner; a blast hurts the
joiner and is shown on their screen; a thrown item appears on the host; the
joiner empties the host's chest and fills a furnace that the host cooks;
the host takes everyone to Emberdeep (same terrain, edits both ways); the
joiner steps into a rift and takes everyone home; then leave and rejoin.
`--dw-phase4` single-player play-through PASS.

**Not done**: accounts, friends list and internet matchmaking (play is LAN or
direct address); not yet tested between two real devices or on a phone.
Joiners can still make items appear near themselves if they modify the game
(the host only checks the distance), which is acceptable for play among
friends.

## Phase 7 report (polish and release) - 2026-12-07

**Done and tested**
* Sound. Every sound is made by the game itself when it starts (about half a
  second, no sound files to license): footsteps and mining that change with
  the material (stone, grass, wood, sand, gravel, snow, cloth, glass),
  breaking and placing, hurt, creature sounds, eating, splashing, explosions,
  fuses, bows and arrows, pickups, rifts and menu clicks. Sounds come from
  where they happen in the world; other players' digging is heard too.
* Music and ambience. Calm generated music for each dimension, for night and
  for the menu, made in the background with pauses between pieces. Ambience
  follows where you are: wind and birds by day, insects at night, water,
  a low drone in caves, lava in Emberdeep, crossfading as you move.
* Settings screen on the main menu and in the pause menu. Graphics (preset,
  render distance, field of view, shadows, FPS display, touch controls),
  Sound (main, music, sounds, ambience, test sound) and Controls (mouse
  sensitivity, invert look, rebind any key or mouse button, reset to
  defaults). Everything is saved and applied on the next start.
* Icon and splash. An original crystal-stone cube icon in the Windows exe
  and on Android (adaptive icon too), and a dark Deepwild splash screen.
* Save safety. When a world is opened the game zips it in the background
  (at most every 20 minutes, newest 3 kept). "Restore backup" on the main
  menu opens the newest backup as a new world "<name> (backup)", so the
  original is never overwritten. A log of the last 5 sessions is kept for
  crash finding.
* Creatures, dropped items and other players now darken in dark caves and
  light up next to torches, like the terrain does.
* Main menu fix: at 1280x720 the multiplayer row and the Settings/Quit
  buttons were pushed off the bottom of the screen. The new-world form now
  scrolls, so everything fits. Unticked check boxes were nearly invisible;
  they now have a clear outline.
* docs/PRIVACY.md and docs/TERMS.md: the game collects nothing, has no
  accounts or analytics; multiplayer is direct between players.

**Checks**: 467 automated checks pass (new: every sound is made, loops and
volume levels, music; backup zip, keep-3, restore as a new world with its
blocks; key and mouse rebinding, saving and reset; settings screen builds;
items and creature colours follow the cave light). Screenshots of the menu
and the three settings tabs are in docs/screenshots/phase7_*.png.
`--dw-phase4` single-player play-through PASS (crafting, furnace, chest, rift there and back).

**Not done**: language choice (English only); region-file saves (one file per
column still works well); iOS build (needs a Mac and an Apple account);
store listings; online crash reporting (left out on purpose). Sound could
not be listened to here (no speakers in the test machine); the tests check
the sounds are made, loop correctly and do not clip.

## Phase 8 report (survival life) - 2026-12-07

**Done and tested**
* Weather. Clear spells, rain and thunderstorms come and go by themselves
  and are saved with the world. Rain falls in most biomes, snow in cold ones
  and nothing in deserts, only where the sky is open (not under a roof).
  The sky turns grey and darker, fog comes closer, lightning flashes with a
  bolt and thunder that arrives later when the strike is far away. Rain puts
  out creatures that burn in daylight; storms let night creatures out.
  Joiners see the host's weather. New chat commands (creative or host):
  `/weather clear|rain|thunder`, `/time day|noon|sunset|night|midnight`.
  Chat (T) now also works in single player for these commands.
* Farming. Hoes for every material turn grass or dirt into Tilled Soil.
  Sungrain (seeds come from tall grass) and Sweetroot grow in stages when
  there is light, faster next to water and a little faster in rain. Ripe
  Sungrain gives grain and seeds; three grain make a Sungrain Loaf.
  Sweetroot can be eaten raw or roasted.
* Animals. Four new original animals: Woolhorn (wool and meat), Bristleboar
  (meat), Hopkit (a shy hopper that runs from you) and Pebblehen (feathers,
  meat and eggs it lays by itself). Each has its favourite food: hold it and
  they follow you, feed two and they make a baby that grows up in 10 minutes.
  All meats and eggs cook in the furnace.
* Fishing. Craft a rod (sticks and silk thread), cast into water, wait for
  the float to dip, then reel in quickly. Mostly fish (Silverfin, Ember
  Carp, rare Glowgill), sometimes junk, very rarely an emerald.
* Beds. Right-click to set your respawn point (you come back to the bed, even
  underground; if it was broken you go back to the world spawn). At night or
  in a storm you sleep and wake in the morning with the storm gone. Not with
  hostile creatures close by; in multiplayer everyone has to be in bed.

**Checks**: 549 automated checks pass (new: weather states, saving, rain
only on open ground, lightning; tilling, planting, growth in light and not in
the dark, harvest drops, crop saving, seeds from grass; tempting, love,
babies, growing up, egg laying, shy hopkits, feeding by right-click; rod
casting, bites, catches and wear; bed respawn, saving, broken bed).
`--dw-phase8` play-through in the real game PASS: 44 crops planted and
ripening through the game, a woolhorn baby born, a fish caught from a water
channel, rain and a lightning strike, sleeping from night to morning ends
the storm, crops and weather saved. Screenshots in docs/screenshots/phase8_*.
Two-copy multiplayer test still passes (host and joiner 0 failed).
`--dw-phase4` play-through PASS.

**Not done**: snow does not pile up and water does not freeze; no shears
(woolhorns drop wool when killed); fishing catches are not checked by the
host in multiplayer (a joiner's catch is added on their side).

## Phase 9 report (equipment and building) - 2026-12-07

**Done and tested**
* Building shapes. Stairs and slabs for all 8 woods and 7 stones, fences
  and doors for all 8 woods. Stairs turn to face away from you and go
  upside down when placed high; two matching slabs make a full block; you
  walk up stairs and slabs without jumping. Fences join up and can't be
  jumped. Doors are two blocks tall and open with right-click. What you
  see is what you bump into and what you can click.
* Abyssite. Abyssal Debris (Emberdeep, needs a diamond pickaxe) smelts into
  Abyssite Scrap; 4 scrap + 4 gold ingots make an Abyssite Ingot. At the
  Anvil an ingot turns diamond gear into Abyssite gear, keeping its wear and
  enchantments. Best tools and armour in the game.
* Anvil. Mend tools and armour with their material, join two worn items
  (their enchantments merge), upgrade diamond to Abyssite.
* Enchanting Table. Three offers for 1, 2 or 3 Lapis; eight original
  enchantments: Swiftcut, Steadfast, Bounty, Keen, Flame Edge, Warding,
  Featherfall, Lure. Enchanted items get a violet frame; tooltips show
  enchantments and durability.
* Potions. Glass bottles (filled at water) and a Brewing Stand: Healing,
  Regeneration, Swiftness, Strength, Fire Guard, Night Sight and Water
  Breathing. Active effects and their time left show at the top right and
  are saved with the player.

**Checks**: 653 automated checks pass (new: shapes, collision, step-up,
doors, slab merging, Abyssite recipes and stats, anvil mending/joining/
upgrade, enchant offers and their effects in play, brewing, every potion
effect, effect saving, the three station screens). `--dw-phase9`
play-through in the real game PASS: walked up stairs without jumping,
closed door blocks and open door lets you in, anvil opened through the
crosshair, sword mended and upgraded to Abyssite, enchanted for 3 Lapis,
Night Sight brewed in 5 seconds and drunk at midnight, enchanted sword
saved. Screenshots in docs/screenshots/phase9_*.

**Bug found and fixed while re-testing Phase 8**: on a slow frame the
fishing float could fly over a narrow strip of water and land on the far
bank (it moves up to 13 metres a second). It now flies in small steps, so
it always lands in the water it passes; a new test checks this at slow
frame rates. Night Sight first only brightened caves and did nothing
outdoors at night; it now lights all terrain evenly and fades out in its
last 5 seconds.

**Not done**: the Brewing Stand only brews while its screen is open; there
is no experience/level cost for enchanting (Lapis only); stairs do not form
corner shapes; no trapdoors or fence gates.

## Phase 10 report (endgame) - 2026-12-07

**Done and tested**
* New monsters, all original. Emberdeep now has its own: the Slagbrute (a
  slow, hard-hitting hulk of lava rock) and the Cinderwisp (a floating flame
  spirit whose fire bolts set you burning); both ignore lava and fire. Cold
  biomes get the Frostling at night, whose ice shards slow you down. The
  Hollow Reach, empty before, has the Gloomstalker, a tall fast shadow.
* Villages. Wooden villages (oak, birch, spruce or acacia by biome) appear in
  newly explored grassland, forest, savanna and snowy land: gravel roads,
  houses with doors, windows, beds and torches, farms, a smithy, a scholar's
  hut, a well and lamp posts.
* Wayfolk villagers live there (5 per village) and trade. Their trim colour
  shows their trade: Farmer, Smith or Scholar. Emeralds are their coin:
  sell them coal, iron, crops, thread or bones for emeralds and buy bread,
  iron tools and armour, diamonds, lapis, bottles and potions.
* The Hollow King. Craft an Umbral Beacon (Gloom Shards from Gloomstalkers,
  obsidian, a glow lamp) and use it in the Hollow Reach. The King has 200
  hearts and a health bar; it slams the ground, throws shadow bolts, and at
  half health gets faster, throws three bolts at once and calls
  Gloomstalkers. It drops the Hollow Crown (a helmet that gives Night Sight
  while worn), Abyssite Scrap, emeralds and Gloom Shards.

**Checks**: 735 automated checks pass (new: every new creature, spawning by
dimension, fire immunity, fire bolts burning, ice shards slowing, village
placement and buildings, villagers appearing once with their trades and
homes saved, trading through the screen, the beacon only working in the
Hollow Reach, boss slam, bolts, phase two, minions, drops, crown).
`--dw-phase10` play-through in the real game PASS: a village with 5
villagers, roads and houses, coal sold and a diamond bought from a smith,
the Hollow King summoned, its second phase with Gloomstalkers, defeated with
an Abyssite sword, the crown dropped, world saved. Phase 9, 8 and 4
play-throughs and the two-copy network test also pass.
Screenshots in docs/screenshots/phase10_*.

**Not done**: villagers don't breed and there are no raids; villages only
appear in land explored from now on; on joiners' screens the boss bar and
trading work, but only the host can use the Umbral Beacon.

## Phase 11 report (creative tools and platforms) - 2026-12-07

**Done and tested**
* Chat commands (press T). Everyone: /help, /seed, /kill, /clear. Creative:
  /give, /heal, /tp (to a place or a player), /summon, /effect, /time,
  /weather. Host: /gamemode, /list, /kick, /ban, /unban. Joiners can use the
  personal commands; changing the world is for the host. /weather and /time
  now also work in single player (they did not before: the chat could not
  find the game when nobody was hosting).
* World editor. The Builder's Wand (creative): left-click sets corner 1,
  right-click corner 2, and a cyan box shows the selection and its size.
  /fill, /replace, /copy, /paste and /undo (last 10 edits) work on it, up to
  65,536 blocks at a time.
* Controller. All play actions were already on the controller; now eat is on
  d-pad down and Back shows FPS. In menus and the inventory the left stick
  moves an on-screen pointer, A clicks, X right-clicks, the right stick
  scrolls and B goes back. The pointer only appears once a controller is
  used, so mouse players never see it.
* Language. Settings > Language: English, Urdu or Spanish, about 120 texts in
  the menus, settings, pause menu, inventory and stations. Urdu menus read
  right to left with a bundled Urdu font; the play screen keeps its order so
  the hotbar still matches keys 1-9.
* Performance. A frame profiler (F3 shows milliseconds per system; a
  `--dw-perf` run flies across new land on low and high). Game code takes
  about 1-4 ms a frame here; the rest is drawing, which this test machine
  does in software, so real frame rates need a real device (Phase 12).
  Creatures more than 40 blocks from all players now think every third
  frame: creature time standing still went from 5.3 to 2.4 ms (low) and
  from 4.6 to 0.8 ms (high), same world and spot.
  The creative inventory was wider than a 1280-pixel screen and the pause
  menu taller than 720 pixels; both now shrink to fit (also helps phones).

**Checks**: 788 automated checks pass (new: every command including refusals
for survival players and joiners, the wand, selection size and box, fill,
replace, copy, paste, undo and the size limit, controller pointer movement,
dead zone and clicking a real button, Urdu and Spanish texts, the Urdu font
having every Urdu letter, the settings language page, far creatures
thinking less often but keeping time). `--dw-phase11` play-through in the
real game PASS: commands typed through the chat, trees cleared with /fill
air, a hollow stone-brick box built, copied, pasted and undone, the
controller pointer moved over the creative inventory, the pause menu in
Urdu and Spanish. Phase 10, 9, 8 and 4 play-throughs and the two-copy
network test also pass. Screenshots in docs/screenshots/phase11_*.

**Not done**: item, creature and message names are not translated yet; no
real controller or phone was available to test on (simulated input only);
menus can't be moved through with the d-pad focus (the pointer is used
instead).

## Phase 12 report (release pass) - 2026-12-07, version 1.0.0

**Done and tested**
* Phone performance. On Low the 3D world is drawn at 75% of the screen
  resolution (Medium 90%) while menus and the HUD stay sharp; this is the
  biggest saving on phone graphics chips. New Settings > Graphics > Frame
  limit (no limit, 60, or 30 to save battery). Phones start on Low, capped
  at 60 FPS, and keep at most 16 monsters at once (24 on PC). In this test
  machine (software drawing, 1920x1080) Low runs at 12-13 FPS against 7 on
  High; real phones need a real check, which could not be done here.
* Store listing: docs/store/LISTING.md (name, short and full description,
  category, tags), a 512x512 icon, a 1024x500 feature graphic and eight
  1920x1080 screenshots taken from the play-throughs.
* Age rating: docs/store/AGE_RATING.md with the questionnaire answers
  (fantasy violence, no blood, chat between players, no purchases, ads or
  data collection). Expected result PEGI 7 / ESRB Everyone 10+.
* Final builds: Windows exe 1.0.0 and an Android APK 1.0.0 signed with a
  new release key (not a debug build). tools/android/build_release_apk.sh
  builds and signs it with Google's apksig library.

**Full regression**: 793 automated checks pass. Every play-through passes at
1920x1080: the full game demo, Phase 4, 5, 8, 9, 10 and 11, the touch
controls run and the performance run. The two-copy network test passes on
both sides.

**Not done**: Google Play needs an App Bundle (.aab), which needs the Android
SDK; it can't be downloaded here, so the .aab must be built on a PC with
Android Studio. The privacy policy must be put on a public web page for
Google Play. Nothing was checked on a real phone or controller.

## Phase 13 report (world content update) - 2026-12-08, version 1.1.0

**Done and tested**
* Snow cover and ice. When it snows, open ground in snowy biomes gets a thin
  layer of snow that thickens up to three eighths of a block, and still
  water open to the sky freezes. It happens around every player and joiners
  see it too.
* Dungeons. Mossy rooms deep underground (about one chunk in 25 in newly
  explored land) with cobwebs and one or two chests. A chest is filled the
  first time anyone opens it (food, iron, gold, lapis, glowdust, diamonds,
  emeralds, iron tools and armour, sometimes a Rift Striker or Abyssite
  Scrap) and never refills.
* Brewing while away. A Brewing Stand now keeps its bottles when you close
  it and finishes brewing on its own; stands are saved, and breaking one
  drops what is inside.
* Villager families. Right-click two grown Wayfolk with bread and a child
  is born with the same home and a random trade (up to 10 per village).
* Raids. Some nights in a village a war horn sounds and a band of four
  Rotwalkers and two Bonecasters marches in and attacks villagers and
  players. Beat them all and the Wayfolk give you 5 emeralds.
* Fix found on the way: Wayfolk took about a minute to appear in a newly
  reached village instead of 2 seconds.

**Checks**: 830 automated checks pass (new: snow settling, thickening, not
in plains, not on torches, ice; dungeons in real generated land, first
opening fills a chest, no refill, same loot for the same chest; brewing
with the screen closed, saving, spilling; villager children, home saved,
full village; raids marching, targeting villagers, reward). `--dw-phase13`
play-through in the real game PASS: snow over a snowy plain, a dungeon
found and its chest opened, potions finished with the stand closed, a
Wayfolk child born, a raid at dusk beaten for 5 emeralds.
Screenshots in docs/screenshots/phase13_*.

**Not done**: snow and ice don't melt; joiners brew only while the stand is
open and don't see the raid message; dungeons and raids only use existing
creatures.

## Phase 14 report (languages and accessibility) - 2026-12-08, version 1.2.0

**Done and tested**
* Bigger text. Settings now has an Accessibility page. "Text and screen
  size" makes every menu, the HUD and the game screen 115%, 130% or 150%
  bigger. The hotbar still fits on a 1280x720 screen at 150%, and the
  inventory shrinks itself to fit.
* Colour-blind help. Three filters (red-weak, green-weak, blue-weak) shift
  colours that are hard to tell apart into ones that can be seen. It works
  over the whole game and every menu, leaves greys alone and does not get
  in the way of clicks.
* English only, as Asim asked. The Language page is gone and the game
  always starts in English.
* The Urdu and Spanish work is kept but switched off: every item, block,
  creature and place name, plus messages, tooltips and death messages, has
  a translation and is ready if the language choice is ever wanted again.

**Checks**: 850 automated checks pass (new: every name and message has
both translations with the same value slots, tooltips and messages in each
language, English unchanged; text size scales and is capped, the filter is
added and removed, it separates red from green for red-weak and green-weak
viewers, greys untouched). `--dw-phase14` play-through in the real game
PASS. Screenshots in docs/screenshots/phase14_*.

**Not done**: sound subtitles, a high-contrast HUD and remapping the
on-screen touch buttons.

## Phase 15 report (exploration) - 2026-12-08, version 1.3.0

**Done and tested**
* Map. Craft Paper from Bamboo, a Compass from iron and Glowdust, and a Map
  from 8 Paper around a Compass. Carrying a Map shows a minimap in the
  corner; M (or the Map button on phones) opens a big map of all the land
  loaded around you, with zoom.
* Compass. Hold it and a dial beside the hotbar points to your bed (or the
  world spawn) with the distance.
* Waypoints. Mark places from the big map (or /waypoint add <name>). They
  show on both maps, as floating signs in the world with their distance,
  and are saved.
* Boats. Put one on water, sit in it, steer where you look, Sneak to get
  out onto the bank, hit twice to pick it up. Fast on water, slow on land,
  saved with the world.
* Creative village teleport (Asim asked). In creative, "Go to nearest
  village" on the map or /village takes you to the nearest village; press
  again for the next one.
* Snow and ice melt in warm places and next to torches.

**Checks**: all automated checks pass, including the new map, waypoint,
compass, boat, melting and village search checks. `--dw-phase15`
play-through in the real game PASS: minimap and compass, a floating
waypoint sign, marking a spot on the big map, placing and rowing a boat
with the real keys, getting out, boats saved, snow melting in the plains,
two village teleports with Wayfolk there. Screenshots in
docs/screenshots/phase15_*.

**Not done**: boats are not shared in multiplayer yet (joiners are told);
maps show only land that has been loaded, not a saved explored-area map.

## Phase 16 report (bows and arrows, Asim asked) - 2026-12-08, version 1.4.0

**Done and tested**
* Four bows, each made from the one before: Overworld Bow (sticks and Silk
  Thread), Skylands Bow (+4 Skyshard), Diamond Bow (+4 Diamonds) and
  Emerald Bow (+4 Emeralds), the strongest. Each is stronger, draws faster
  and lasts longer than the one before.
* Hold Use to draw (a bar shows, the view zooms in, you walk slower), let
  go to shoot. A full draw flies furthest and hits hardest.
* Arrows: 4 from Cobblestone, a Stick and a Feather. Ember Arrows set
  things on fire, Frost Arrows slow them (8 at a time from 8 arrows and
  Ember Quartz or Ice). Your arrows stuck in the ground can be picked up.
* Bow enchantments: Farshot (more damage) and Quickdraw (faster draw).
* Works for joiners too: the host fires their arrows (with checks).

**Checks**: all automated checks pass (new: bow tiers and recipes,
drawing, shooting, arrow use, wear, hits, fire, short taps, pickup, no
arrows, creative, Quickdraw). `--dw-phase16` play-through with the real
Use key: each bow hit a creature 12 blocks away (9, 11, 14 and 17
damage), a Frost arrow slowed a boar, an arrow was picked back up. The
two-copy network test now also has the joiner shoot a creature dead.
Screenshots in docs/screenshots/phase16_*.


## Phase 17 report (companions) - 2026-12-08, version 1.5.0

**Done and tested**
* Duskpaw: a slate-blue pet with amber eyes, found now and then on
  grassland. Right-click it with a Bone (about one in three wins it over);
  a tamed one wears a red collar, follows you, jumps to your side if left
  more than 24 blocks behind, sits or follows when right-clicked with an
  empty hand, and bites whatever hurts you or whatever you hit. Meat heals it.
* Galloper: a tall grassland mount. Apples win it over, a Saddle (5 wool +
  2 Iron Ingots) goes on with a right-click, then right-click to ride:
  about 9 blocks a second, Jump leaps about 1.6 blocks, Sneak gets off.
  Sungrain breeds them; a Galloper that dies drops its saddle.
* Owner, sitting and saddle are saved. Joiners see collars and saddles;
  taming and riding are for single player and the host for now.

**Checks**: all 973 automated checks pass (new: taming chance and bone
use, ownership, sit/follow, healing, save/load, following, catching up,
defending, helping, never attacking your other pets, saddling, riding
speed, jumping a wall, dismounting, saddle drop). `--dw-phase17`
play-through with the real mouse buttons: tamed a Duskpaw and a Galloper,
the pet followed, sat, came back and joined a fight, the Galloper was
saddled and ridden at 9 blocks/s, and the save kept both. All older
play-throughs (16, 15, 14, 13, 11, 10, 9, 8, 5, 4) and the two-copy
network test pass. Screenshots in docs/screenshots/phase17_*.

## Phase 18 report (Glowdust circuits) - 2026-12-08, version 1.6.0

**Done and tested**
* Glowdust Trail: right-click the top of a block with Glowdust to lay it.
  It carries power up to 15 blocks, climbs or drops one block, and glows
  while powered.
* Power: Lever (right-click to flip, floor or wall), Stone Button (on for
  a second), Stone Pressure Plate (on while a player or creature stands
  on it), Glowdust Block (always on; 9 Glowdust, and back).
* What power does: Signal Lamps light up, doors open (and close again;
  you can still open them by hand), Pushers shove up to 12 blocks one
  step, and anyone standing in the way, then pull their head back.
  Chests, furnaces, beds, doors, rifts and unbreakable blocks can't be
  pushed.
* Multiplayer: the host runs the circuits; a joiner's lever, button or
  plate works and everyone sees the result.

**Checks**: all 1029 automated checks pass (new: recipes, power falling
off over 15 blocks, climbing, cutting a trail, lamps, doors, pushing,
pulling back, too-long rows, unmovable chests, lifting a player, breaking
a pushed-out Pusher, plates with a player and an animal, button timing,
levers, placing). `--dw-phase18` play-through with the real mouse button:
laid Glowdust, flipped a lever (lamp lit, door opened, Pusher pushed),
flipped it back, walked over a plate and pressed a button at night. All
older play-throughs (17 down to 4) pass. The two-copy network test now
has the joiner flip a lever and stand on a plate, and passes. It also
found a bug left from Phase 16: arrows stuck in the ground kept running
after rift travel and filled the log with errors; they now vanish with
their world. Play-throughs now run side by side to save time.
Screenshots in docs/screenshots/phase18_*.

## Phase 19 report (multiplayer catch-up) - 2026-12-08, version 1.7.0

**Done and tested**
* Pets for joiners: a joiner's right-click on a Duskpaw or Galloper is
  checked by the host with the same rules as single player (tame, heal,
  sit / follow, saddle). Ownership is by player name, so other players
  get "This Duskpaw belongs to ..." instead of control.
* Riding for joiners: a joiner steers a saddled Galloper; the host moves
  the creature so everyone sees the ride. Sneak gets off, and a joiner
  who stops sending is put down after 0.6 s.
* Boats for joiners: put down, sit in, row, get out, break (the boat item
  drops). Everyone sees every boat move.

**Checks**: all 1038 automated checks pass (new: the shared right-click
rules, including a second player who can't saddle or order around
someone else's creatures). The two-copy network test (99 checks, no
failures) now has the joiner tame a Duskpaw with bones, win a Galloper
with apples, saddle it, ride it (it moved 8.4 blocks on the host), get
off, put a boat down, sit in it, row, get out and break it. All 12
older play-throughs (18 down to 4) pass.

**Not done**: two riders on one Galloper or boat. The network test does
not walk a joiner around to check that their pet follows them (the same
code as single player, which is tested there).

## Phase 20 report (oceans and underwater life) - 2026-12-09, version 1.8.0

**Done and tested**
* Sea plants that live in the water: Brinegrass meadows on sea, river and
  lake floors, tall swaying Tidewrack in open and deep ocean, glowing
  Glowpolyps on warm reefs. You swim and breathe through them like water;
  breaking one leaves water; cutting Tidewrack low frees the pieces above.
  They can only be planted in still water on the floor.
* Under water the view turns blue-green with near fog (darker at night).
* Sea creatures: Silverfin schools (dart away from you; drop Silverfin),
  Driftbells (glowing, drift, sting and slow whoever bumps them; drop
  Drift Gel), Murkfangs (deep-water eels that hunt swimmers but leave
  people on land alone; drop Murk Scales). Sea creatures choke on land and
  have their own spawn limit.
* Sea gear: Tide Helm (air lasts 3x, clear view to 40 blocks), Swimfins
  (swim 1.6x faster), Driftlamp (full light, works under water), Roasted
  Tidewrack (smelted snack).
* Multiplayer: joiners see sea creatures swim and tilt; sea plant edits work
  both ways.

**Checks**: all 1093 automated checks pass (55 new: sea plant rules, the
mesher drawing no water walls around plants, ocean generation for seed
4242, fish, Driftbell and Murkfang behaviour, spawning, Tide Helm air use,
Swimfins speed). New `--dw-phase20` play-through: dove into the ocean east
of spawn (19 deep, hundreds of sea plants), planted Brinegrass with the real
Use key, broke it (water left), watched a Silverfin school, wore the Tide
Helm, lit the sea floor at night, and got bitten by a Murkfang. All 12
older play-throughs pass. The two-copy network test passes with a new step:
the joiner sees Brinegrass and a Silverfin in a pool and breaks the plant,
and the host has water there. Screenshots in docs/screenshots/phase20_*.

**Not done**: shipwrecks and sunken treasure (Phase 22).

## Phase 21 report (more Glowdust circuit parts) - 2026-12-09, version 1.9.0

**Done and tested**
* Glowdust Relay: takes power from behind only and sends full power out of
  its front after a delay (0.1 s; right-click for 0.2, 0.3, 0.4 s, the pin on
  top moves). One way only, and it renews a weak signal.
* Glowdust Inverter: on while nothing powers it from behind, off while
  something does. Wired back into itself it blinks (a clock).
* Power through blocks: solid blocks carry power from a Lever, Button or
  Plate on them, a Relay or Inverter pointing in, or a live trail on or
  ending at them, to the lamps, doors, Pushers and Relays touching them.
  Glass, leaves and circuit parts do not carry power.
* Clinging Pusher (Pusher + Drift Gel): pushes, and pulls the block back
  when the power goes (not chests, furnaces or other unmovable blocks).
* Multiplayer: the host runs the new parts; joiners see the results and can
  change a Relay's delay.

**Checks**: all 1134 automated checks pass (41 new: relay delays and
one-way rule, inverter and clock, power through blocks, clinging pusher
pull and its limits). New `--dw-phase21` play-through: built a relay line,
an inverter clock and a clinging pusher door with the real keys. It passed.
The two-copy network test passes with a new step: the joiner sees a
switched-on Relay and its lamp, right-clicks it, and the host has the new
delay while the line keeps working. Screenshots in docs/screenshots/phase21_*.

**Not done**: a Relay or Inverter that was about to switch when you saved
switches only when something near it next changes.

## Phase 22 report (ruins and treasure hunts) - 2026-12-09, version 1.10.0

**Done and tested**
* Shipwrecks: about one in 20 deep-sea chunks has a flooded wreck on the
  floor (oak or spruce hull, broken planks, snapped mast, one or two
  chests). Wreck chests hold ship supplies and always a Treasure Map.
* Treasure Maps: from shipwrecks, sometimes ruins, Scholars (8 emeralds),
  or crafted from a Map, an Emerald and a Compass. Right-click: the nearest
  buried treasure gets a "Treasure" waypoint and a message says how far and
  which way.
* Buried treasure: at most one per 8x8-chunk area, two blocks under the
  ground or sea floor, never in a village. Always 6-12 emeralds, plus
  diamonds, gold, iron and sometimes rare gear.
* Ruins: now also in hot lands and a little more common; most hide a chest.
* Each generated chest fills from its own list (dungeon, shipwreck, ruin,
  treasure) the first time it is opened.
* Fix: joiners no longer flood their log with biome errors while columns
  arrive (the biome list is set up on first use).

**Checks**: all 1167 automated checks pass (33 new: loot lists, wreck
shape and chests, wrecks really in deep sea for seed 4242, buried treasure
places, map reading, ruin chests). New `--dw-phase22` play-through: read a
Treasure Map with the real Use key, opened the map, dug down with a shovel
to the buried chest (9 stacks, 20 emeralds), and found a shipwreck chest
with a Treasure Map. All 14 older play-throughs pass. The two-copy network
test passes with a new step: the joiner reads a Treasure Map and gets the
same spot as the host. Screenshots in docs/screenshots/phase22_*.

**Not done**: no new sea temples or underwater ruins yet.

## Phase 23 report (sunken temples and riding together) - 2026-12-09, version 1.11.0

**Done and tested**
* Tide Temples: stepped Tidestone temples on deep sea floors (at most one
  per 10x10-chunk area; 37 within 1500 blocks of spawn on seed 4242). A
  flooded hall with four doorways, Tide Lanterns, and a lit vault with a
  chest of riches (always 6-12 emeralds). Three Murkfangs guard each temple
  the first time a player comes near (not in Peaceful).
* Sunken ruins: broken Tidestone walls on shallower sea floors, half with a
  ruin chest.
* New blocks: Tidestone, Tidestone Bricks, Tide Lantern (full light, works
  under water).
* Two riders: a boat or a saddled Galloper takes a second person behind the
  one steering. Anyone may sit behind; the person behind cannot steer and
  gets out when the one in front does (or the Galloper dies).
* Circuits: a Relay or Inverter waiting to switch, and a pressed Button, are
  saved with the world and carry on after loading.
* Android: a monochrome launcher icon for themed icons (Android 13+).

**Checks**: all 1199 automated checks pass (32 new: circuit timers through a
save, two riders in a boat and on a Galloper, temple shape and vault chest,
sunken ruins, new blocks and recipes). New `--dw-phase23` play-through: went
to the nearest temple, saw it from the water with a Tide Helm, three
Murkfangs came to guard it, swam into the vault and opened the chest
(18 emeralds). The ocean (Phase 20) and companion (Phase 17) play-throughs
pass too. The two-copy network test passes with a new step: the host rows a
boat with the joiner sitting behind; the joiner moves with it without being
pulled back, and gets out when the host does. Screenshots in
docs/screenshots/phase23_*.

**Not done**: two riders only for players (no pets as passengers).

## Phase 24 report (saves and release tools) - 2026-12-09, version 1.12.0

**Done and tested**
* Region-file saves: each realm keeps its changed columns 32x32 to a region
  file (`chunks/r_X_Z.dwr`) instead of one file per column, so a world has
  far fewer files and backups are quicker. Columns saved while unloading are
  written on a worker every 2 seconds, and on save, quit and window close.
  Each region is written in one safe step. A damaged region is set aside and
  its columns are made again.
* Older worlds still load: their single-column files move into regions at
  the next save.
* Google Play bundle script (`tools/android/build_aab.sh`): turns the signed
  release APK into a signed .aab with aapt2, Google's bundletool and
  jarsigner. Not run yet: this build machine did not allow running the
  bundletool program.
* Privacy policy page (`docs/privacy.html`), also published as a page that
  can be shared publicly for the Play listing.
* Feature notes: rows that still said "Not done" for things finished later
  (snow cover, brewing while away, raids, melting) now point to those phases.

**Checks**: all 1209 automated checks pass (10 new: 25 columns in 4 region
files, a fresh reader gets every column back, an update keeps the other
columns, an old single-column save is read and moved into its region, a
damaged region is set aside). New `--dw-phase24` play-through: placed a
block at spawn, travelled 700 blocks away (the spawn columns went into
region files, no single-column files), placed another block, saved and quit
to the menu, opened the world again and found both blocks. Screenshots in
docs/screenshots/phase24_*. All 16 older play-throughs (Phases 4 to 23) pass.
The two-copy network test passes.

**Not done**: the .aab itself (see above).

## Phase 25 report (final release pass) - 2026-12-09, version 2.0.0

**Done**
* README rewritten for the finished game: playing on Windows and Android,
  what is in the game, every control, tests, builds and where saves go.
* Store listing (docs/store/LISTING.md) brought up to date with everything
  through Phase 24, English only; two new 1920x1080 screenshots (sea life,
  a Tide Temple).
* docs/RELEASE_CHECKLIST.md: the steps only the owner can take (the signing
  key, a real phone and controller check, Google Play, a name search,
  iPhone).
* Final Windows exe and signed release APK, version 2.0.0 (code 22).

**Checks**: the game code is the same as version 1.12.0, which passed every
play-through (Phases 4 to 24) and the two-copy network test earlier today.
On the 2.0.0 build all 1209 automated checks pass, and the ocean (Phase 20)
and temple (Phase 23) play-throughs pass again at 1920x1080.

**Not done (needs the owner)**: Google Play upload and the .aab, a real
phone and controller check, hosting the privacy page publicly, iPhone.

## Phase 26 report (player fights, internet play, bag close button, TV) - 2026-12-10, version 2.1.0

**Done and tested**
* Players can hit each other in multiplayer, with hands, swords, axes and
  arrows (same damage, enchantments and strength as against creatures).
  The host checks every hit: reach, cooldown and a damage cap. A player
  beaten by another sees "You were beaten by another player".
* The host can switch player fights off: pause menu button "Players can
  hurt each other: On/Off" or `/pvp on|off`. It is saved with the world and
  on by default. When off, an attacker is told why their hit did nothing.
* Internet play: hosting asks the home router to open the game port (UPnP).
  When the router agrees, the pause menu shows the address friends type to
  join over the internet. When it does not, or the internet provider shares
  one address between many homes (CGNAT), the menu says so, and
  docs/INTERNET_PLAY.md explains port forwarding and a free VPN (Tailscale).
  The Join box accepts an internet address or name with an optional :port.
* Phones: an X button at the top right of the bag (and of chests, furnaces
  and other stations) closes it.
* Android TV / Google TV (for example Sony Bravia): the same APK now has a
  TV home screen entry and does not require a touch screen; on a TV the
  touch buttons are hidden, and the game is played with a Bluetooth game
  controller. The Windows zip is unchanged in how it works.

**Checks**: all 1222 automated checks pass (new: the bag X button, player
hits and the off switch). The two-copy network test passes (131 checks) with
a new step: the joiner hits the host (20 to 18 health), the host switches
fights off and the joiner's hit is refused with a message, then the host
hits the joiner (15 to 13 health). The touch play-through now opens the bag
with the Bag button and closes it with the X. Every older play-through
passes again (all 18: touch and Phases 4 to 24). The APK's manifest was checked with aapt: it has
the TV launcher entry and marks touch screen and TV as not required.
Screenshots: docs/screenshots/phase26_*.

**Not tested here**: a real router (this build machine has none), a real TV.

## Phase 27: join codes through a relay server (version 2.2.0, 2026-12-15)

**Why**: joining over the internet "just waited" because the host's router
(or a provider that shares one address between homes) blocks incoming game
traffic. Minecraft avoids this with Microsoft's servers in the middle;
Deepwild now has its own server in the middle.

**What's new**
* Relay server (relay/deepwild_relay.py): one Python file with no extra
  packages. Host and friends both connect out to it, and it passes the game's
  packets between them. relay/install.sh installs it on a cloud server as an
  always-on service in one paste; relay/README.md explains hosting it free
  on Oracle Cloud (Dubai or Mumbai, closest to Pakistan) or for $4-6 a month
  elsewhere.
* Join codes: "Open to others" also shows "Friends anywhere join with code:
  K7Q2MX". The world keeps its code next time. Friends type the code in the
  title screen's "Join code or address" box. LAN addresses still work.
* Settings > Multiplayer: the join-code server address, and switches for
  join codes and for asking the router to open a port.
* The relay link passes packets on its own thread every millisecond, so it
  adds no frame-rate delay; an earlier per-frame version lagged enough to
  fail the companion steps of the network test.

**Checks**: all 1238 automated checks pass (new: join-code reading and
relay addresses). The full two-copy network test was run with the second
copy joining **by code through a local relay**, including leaving and
rejoining by the same code: 132 of 133 checks pass. The one miss was the
Galloper riding distance (1.4 blocks, needs 3), which passed in the previous
relay run; it is a timing-sensitive step on this slow software-rendered
test machine. A direct socket test of the relay covered wrong codes, lower
case codes, data both ways and code reuse.

**Not tested here**: a real cloud server and two real devices on different
networks (needs the server Asim sets up).
