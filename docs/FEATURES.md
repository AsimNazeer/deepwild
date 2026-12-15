# Deepwild feature tracker

Status key: **Done** = built and verified by a test or the automated play-through ·
**Partial** = some of it built, gaps listed · **Not started**.
Last updated: Phase 5 (2026-12-07).

## Phase 1: Architecture
| Feature | Status | Notes |
|---|---|---|
| Engine choice + rationale | Done | Godot 4.7, see ARCHITECTURE.md |
| Project structure, modular systems | Done | |
| Block data structures (data-driven, palette-safe ids) | Done | 116 blocks in data/blocks.json |
| Chunk / section data structures | Done | 16x256x16 columns, 16^3 sections |

## Phase 2: Playable foundation
| Feature | Status | Notes |
|---|---|---|
| First-person controller: walk, sprint, sneak, jump | Done | Sneak stops you walking off ledges |
| Swimming | Done | Basic buoyancy; also slow movement in lava |
| Flowing water and lava | Done | Levels, falling columns, drying up, infinite water, lava+water -> obsidian/cobblestone/stone; tested |
| Buckets (empty, water, lava) | Done | Scoop sources, pour sources; tested |
| Creative flight (double-tap Space) | Done | |
| Keyboard/mouse + gamepad bindings | Done | Gamepad mapped, not tested on a physical pad |
| Touchscreen controls | Done (untested on a real phone) | Joystick, drag-to-look, Jump/Mine/Use/Sneak/Bag/Drop/Pause buttons, hotbar tap; tested by script and Xvfb touch demo |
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
| Day/night cycle with sun, sky colours, shadows | Done | Phase 5 adds real darkness and light |
| Ores by depth | Done | Coal, copper, iron, gold, lapis, glowdust, diamond + deep variants |
| Trees | Done | Oak, birch, spruce, across chunk borders |

## Phase 3: World generation
| Feature | Status | Notes |
|---|---|---|
| Climate/biome system | Done | 6 climate noises; 37 surface biomes + 5 cave biomes in data/biomes.json; biome borders are smooth (no cliffs) |
| Biome terrain, surface blocks, grass/foliage colours | Done | Per-biome tint baked into the mesh |
| Mountains, peaks with snow, oceans, deep oceans, rivers, lakes, beaches, mushroom islands, mesas | Done | Height from continentalness/erosion/peaks splines |
| Trees and plants per biome | Done | 17 tree/vegetation types incl. 2x2 dark oak, giant oak, giant mushrooms, cactus, bamboo, ice spikes, boulders; cross-shaped plants |
| Caves | Done | Cheese caverns + spaghetti tunnels (3D noise, trilinear), lava below y 10, water-filled aquifer pockets |
| Underground biomes | Done | Crystal caves, mossy caves, magma caves, cobwebbed tunnels |
| Biome-dependent ores | Done | ore_bonus per biome (e.g. emerald in mountains, gold in badlands) |
| Structures | Partial | Desert wells, ruins, mineshaft corridors, buried vaults. No villages yet (need NPCs, Phase 4) and structures stay inside one chunk |
| Dimensions | Done | Emberdeep (lava sea, cinderstone caverns, ember ores), Skylands (floating islands, cloud sea), Hollow Reach (void, pale island, crystal pillars). Own chunk folders. Travel from the pause menu until portals arrive (Phase 4) |
| World creation options | Done | Seed, mode, type, biome size (4), terrain (gentle/normal/amplified), caves on/off, structures on/off. Disabled-biome list supported in data, no UI yet |
| Old worlds keep their terrain | Done | gen_version: Phase 2 worlds keep generator v1 |
| World editor / templates | Not started | Later |

## Phase 4: Gameplay
Rifts (portals): frame of Obsidian -> Emberdeep, Glow Lamps -> Skylands, Dark Bricks -> Hollow Reach; light the inside with a Rift Striker (iron ingot + coal); stand in it 2.5 s; a return rift is built where you land; breaking the frame closes it. Pause-menu travel is now creative-only. Tested + play-through.

Sprint: Ctrl or double-tap W latches until you stop; wider view; not possible at 3 food icons or fewer.

| Feature | Status | Notes |
|---|---|---|
| Crafting (table, recipes), furnace/smelting | Done | 2x2 in inventory, 3x3 Crafting Table, click-to-craft recipe list, ~90 recipes; Furnace with fuel, smelts ores/sand/cobble/clay/logs, cooks food, keeps burning when closed, saved with the world, lights up; tested + screenshots |
| Tools wood to top tier, durability, tool-gated drops | Done | Wooden/Stone/Copper/Iron/Gold/Diamond/Emerald pickaxe, axe, shovel, sword; tiers gate drops (stone needs a pickaxe); durability bar; swords set damage; tested |
| Health: 10 hearts, fall/lava/fire/drowning/void damage, regen, death screen, respawn | Done (added early on request) | Tested; inventory drops on death |
| Hunger | Done | 10 food icons; 3 min per icon at rest, ~20 min per bar in normal play (sprint/swim/jump/mine/fight use more); eat by holding Use; healing only when 9+ icons; starving kills; paused on Peaceful; tested |
| Creative mode | Partial | Fly, instant break, infinite blocks, palette, invulnerable |
| Hostile mobs: Rotwalker, Bonecaster (archer), Fusebloom (explodes), Skitterling (climber) | Done (added early on request) | Original designs; night/cave spawning, sun burning, AI, drops; tested |
| Passive animals | Done (Phase 8) | Mossback, Woolhorn, Bristleboar, Hopkit, Pebblehen; all breed |
| Melee combat, arrows, explosions | Done | Swords and tools set damage |
| Mob saving with the world | Done | Saved per dimension in level.json; grazers in unloaded areas are stored and return when the area loads; far hostiles still despawn; tested |
| Difficulty (Normal/Peaceful) | Done | Pause menu |
| Farming, fishing, breeding | Done (Phase 8) | See the Phase 8 table |
| Emeralds (top tier, 2026-12-07) | Done | Emerald ore only in mountain biomes, single blocks or pairs, far rarer than diamond (test area: 36 emerald vs 4818 diamond blocks), needs a diamond pickaxe. Emerald tools beat diamond (tier 5, faster, 2400 uses, sword 8). Emerald armour: same points as diamond plus toughness (+2.5% per piece, full set blocks 90% instead of 80%) and lasts longer; tested |
| Armour, off-hand, chests and storage | Partial | Armour done (copper/iron/gold/diamond/emerald, 4 slots, 4% per point up to 80%, wears down); Chests done (27 slots, 8 planks, saved, spill when broken); off-hand not started |

## Phase 5: Graphics
| Feature | Status | Notes |
|---|---|---|
| Sky light and block light (dark caves, sunlight through openings) | Done | 0-15 light per block, computed per column on worker threads from the 3x3 neighbourhood; smooth per-corner lighting; re-lights after edits; Emberdeep has no sky (rock ceiling) and a light floor; tested (unit + world + play-through) |
| Torches and glowing blocks | Done | Torch block (light 14; coal or charcoal over a stick = 4); glow lamps, lava, lit furnaces, crystals and rifts light their surroundings and glow themselves |
| Night | Done | Night darkness comes from the sky; torch light stays warm and strong at night and fades out in sunlight |
| Water shader | Done | Gentle waves (moving surface + wave normals), sky reflection with fresnel, sun glints, darker deep tint; currents and waterfalls kept. No screen-space refraction (would not work on the phone renderer) |
| Wind on leaves and grass | Done | Plants bend at the top, leaves shiver; strength set by the preset |
| Particles | Done | Block-break crumbs in the block's colour, mining chips, explosion smoke and sparks, lava sparks, torch smoke; tinted by the light where they are |
| Graphics presets | Done | Low / Medium / High / Ultra in the pause menu: render distance, shadows, wind, waves, particles, anti-aliasing, glow, shadow quality. No "Custom" screen yet (render distance slider still works on its own) |
| Creature lighting in caves | Done (Phase 7) | Creatures, dropped items and other players darken to the light where they stand (EntityLight, 4 checks a second, eased); torches and lamps light them up; tested |

## Phase 6: Multiplayer (parts 1 and 2 done 2026-12-07)
How to play together: one player opens a world and presses **Open to others** in the pause menu (or **Host** on the main menu). The others type the host's address (shown in the pause menu, e.g. 192.168.1.20) on the main menu and press **Join**. Port 24680 (UDP), same Wi-Fi/LAN or a forwarded port.

| Feature | Status | Notes |
|---|---|---|
| Host from a world, join by address | Done | Up to 8 joiners; ENet over UDP port 24680; name + address fields on the main menu; host address shown in the pause menu; tested with two game copies on one PC |
| Dedicated server | Done | `Deepwild --headless -- --dw-server=<world> [--dw-port=24680]`; no local player; logs chat |
| Terrain sync | Done | Host is the authority: joiners get compressed columns from the host (same terrain checked), block edits go both ways in batches; tested |
| Player avatars | Done | Boxy figure with eyes and a name tag, walking/sneak/dead poses, smooth movement; tested + screenshots |
| Chat | Done | T or Enter; join/leave messages |
| Moderation | Done | Host commands /list, /kick name, /ban name, /unban name; bans saved with the world |
| Anti-cheat (basic) | Done | Host checks reach, edit rate, unbreakable blocks and unloaded areas (refused edits are undone on the joiner) and pulls back too-fast moves; tested |
| Joiner saves | Done | Each joiner's position, inventory, health saved in the host's world (players/<name>.json); rejoining puts you back where you left; tested |
| Creatures in shared worlds | Done (part 2) | The host runs every creature (spawned around all players); joiners see them move, swing, burn, flash when hit and die; joiners' hits are checked by the host (reach, rate, damage cap); creatures chase, shoot and blow up joiners; arrows and blasts are shown on joiners' screens; tested |
| Dropped items in shared worlds | Done (part 2) | Items live on the host; everyone sees them; the host gives each item to the one player who touches it; joiners' mined blocks, thrown items and death drops are made by the host; tested |
| Chests and furnaces for joiners | Done (part 2) | Contents stay on the host; a joiner who opens one gets live updates while it is open (furnace fire and progress too) and their changes are sent back; tested |
| Rifts in multiplayer | Done (part 2) | The group travels together: when the host or any joiner goes through a rift, everyone moves to that dimension and lands beside the host. Players cannot be in different dimensions at the same time; tested |
| Accounts, friends list, internet matchmaking | Not started | Needs an online service; current play is LAN / direct address |
| Phones | Partial | Android build has the network permission; not tested on a real phone |

## Phase 7: Polish and release (done 2026-12-07)
| Feature | Status | Notes |
|---|---|---|
| Sound effects | Done | All sounds are made by the game itself (SoundSynth, no sound files): footsteps and mining per material (stone, grass, wood, sand, gravel, snow, cloth, glass), breaking, placing, hurt, creature sounds, eating, splash, explosion, fuse, bow, arrow hits, pickup, rift, menu clicks; 3D positioned; tested |
| Music | Done | Calm generated music per dimension and for night and the menu, made in the background, with pauses between pieces |
| Ambience | Done | Wind, breeze, water, birds by day, night insects, cave drone, lava; picked by dimension, depth and light; crossfades |
| Settings screen | Done | Main menu and pause menu. Graphics (preset, render distance, field of view, shadows, FPS display, touch controls), Sound (master, music, sounds, ambience + test), Controls (mouse sensitivity, invert Y, rebind any key or mouse button, reset). Saved in settings.json; tested. No language choice yet (English only) |
| Icon and splash | Done | Original crystal-stone cube icon (Windows exe icon embedded, Android launcher icons incl. adaptive), dark splash screen with the Deepwild logo |
| Rolling backups | Done | A zip of the world when it is opened (at most every 20 min), newest 3 kept in user://backups; "Restore backup" on the main menu makes a new world "<name> (backup)"; tested |
| Crash log | Done | Godot file logging on: user://logs/godot.log (last 5 kept) |
| Region-file saves | Done (Phase 24) | Columns are kept 32x32 to a region file (r_X_Z.dwr) instead of one file each; older per-column saves still load and move into regions on the next save |
| Privacy policy and terms | Done | docs/PRIVACY.md and docs/TERMS.md: the game collects nothing, no accounts, no analytics |
| Analytics / online crash reporting | Not done (on purpose) | Nothing is sent anywhere |
| iOS export, store listings | Not done | Needs an Apple developer account and a Mac; store material needs Asim's choices |
| Windows / Android builds | Done | Deepwild.exe (single file, icon) and debug APK (arm64). Not yet confirmed on a real phone |

## Phase 8: Survival life (done 2026-12-07)
| Feature | Status | Notes |
|---|---|---|
| Weather | Done | Clear spells (10-25 min), rain (4-10 min), thunderstorms (30% of rain). Rain in most biomes, snow in cold ones, none in deserts; greyer, darker sky and nearer fog; rain/snow falls only where the sky is open; lightning bolts and flashes with thunder that arrives later the farther away it is; rain puts out creatures burning in daylight; storms are dark enough for night creatures; saved with the world and shared with joiners. `/weather clear|rain|thunder` and `/time day|noon|sunset|night|midnight` in chat (creative or host) |
| Farming | Done | Hoes (6 materials) turn grass/dirt into Tilled Soil; Sungrain (4 stages, seeds from tall grass) and Sweetroot (3 stages); growth needs light 9+, is twice as fast with water within 4 blocks and a bit faster in rain (ripe in about 5-10 min); crops grow while their area is loaded and are saved per dimension; the host grows crops in multiplayer |
| Food | Done | Sungrain Loaf (3 Sungrain), Sweetroot raw or roasted, cooked meats of every animal, Cooked Egg, Cooked Silverfin / Ember Carp |
| Animals | Done | Woolhorn (wool, meat; eats Sungrain), Bristleboar (meat; Sweetroot), Hopkit (shy, runs from players; Sweetroot), Pebblehen (feathers, meat, lays Speckled Eggs every 5-10 min; Sungrain Seeds), plus Mossback (Sungrain). All original designs |
| Breeding | Done | Holding an animal's food makes it follow you; feed two adults and they make a baby (small, grows up in 10 min, faster if fed); parents rest 5 min; babies saved; joiners can feed animals (checked by the host) |
| Fishing | Done | Fishing Rod (3 sticks + 2 silk thread); cast into water, wait for the float to dip (5-18 s, sooner in rain), reel in within about a second; mostly Silverfin, some Ember Carp, rare Glowgill, a little junk, very rarely an emerald; the rod wears |
| Beds | Done | Bed (3 wool + 3 planks). Right-click sets your respawn point (kept if you die elsewhere; lost if the bed is broken). At night or in a storm you can sleep (not with hostile creatures within 8 blocks) and wake at morning with the storm gone; in multiplayer everyone must be in bed |
| Snow cover, ice forming | Done (Phase 13) | Snow layers settle in snowy biomes and still water freezes (see Phase 13) |

## Phase 9: Equipment and building (done 2026-12-07)
| Feature | Status | Notes |
|---|---|---|
| Stairs and slabs | Done | 8 woods + cobblestone, stone, stone bricks, bricks, sandstone, dark bricks, mossy cobblestone. Stairs face away from you, upside down when placed on a ceiling or the top half of a side; slabs go low or high; two matching slabs make the full block. You walk up stairs and slabs without jumping |
| Fences | Done | 8 woods; join to each other and to solid blocks; 1.5 blocks high so they can't be jumped |
| Doors | Done | 8 woods; two blocks tall, right-click opens and closes, breaking either half removes both |
| Abyssite tier | Done | Abyssal Debris (Emberdeep, diamond pickaxe) smelts to Abyssite Scrap; 4 scrap + 4 gold ingots = Abyssite Ingot. Diamond gear + an ingot at the Anvil becomes Abyssite gear (keeps wear and enchantments): tier 6, faster, 3200 uses, sword 9; armour = diamond points + 4% toughness per piece |
| Anvil | Done | 7 iron ingots. Mend with the item's material (a quarter per unit), join two of the same item (wear adds up +12%, enchantments merge, equal levels go up one), upgrade diamond to Abyssite |
| Enchanting | Done | Enchanting Table (diamond x2, obsidian x4, lapis). Three offers paid with 1, 2 or 3 Lapis, new offers after each enchant. Swiftcut (mine faster), Steadfast (wears slower), Bounty (extra gems/dust from ore), Keen (+1.5 damage per level), Flame Edge (sets on fire), Warding (4% less damage per level, armour), Featherfall (boots), Lure (rod). Enchanted items have a violet frame; tooltips list enchantments and durability |
| Potions | Done | Glass Bottle (3 glass = 3), fill at water. Brewing Stand (ember quartz + 3 cobblestone): up to 3 water bottles + 1 ingredient, 5 seconds while the stand is open. Healing (Glimmer Crystal), Regeneration (Speckled Egg), Swiftness (Skyshard), Strength (Blast Spores), Fire Guard (Ember Quartz), Night Sight (Glowgill), Water Breathing (Silverfin). Effects show top right with time left and are saved |
| Brewing while away | Done (Phase 13) | Brewing Stands keep brewing with their screen closed (see Phase 13) |

## Phase 10: Endgame (done 2026-12-07)
| Feature | Status | Notes |
|---|---|---|
| Emberdeep creatures | Done | Slagbrute (lava-rock hulk, 20 hearts, hits for 3 hearts, drops Ember Quartz and coal) and Cinderwisp (floating flame spirit, fire bolts that set you burning, drops Glowdust). Both fire immune; Emberdeep now spawns only its own creatures |
| Frostling | Done | Hooded ice spirit of cold biomes at night (half of the night spawns there); ice shards slow you for 5 s (Slowness shows top right); burns in daylight |
| Gloomstalker | Done | Tall fast shadow of the Hollow Reach (which had no creatures before); drops Gloom Shards |
| Villages | Done | In plains, forests, birch forests, savanna, snowy plains, taiga and cherry groves (about one per 400x400 blocks, only in newly explored land). 3x3 chunks: gravel roads, wooden houses (oak/birch/spruce/acacia by biome) with doors, windows, beds and torches, farms with water and crops, a smithy (furnace, anvil), a scholar's hut (brewing stand), a well and lamp posts. No trees inside |
| Wayfolk villagers and trading | Done | 5 villagers per village, once (saved like animals; they stroll back home). Trim colour = trade: Farmer (green), Smith (grey), Scholar (purple). Right-click to trade; emeralds are their coin (they buy coal, iron, crops, thread, bones; sell bread, iron tools and armour, diamonds, lapis, bottles, potions). Joiners can trade too |
| The Hollow King (boss) | Done | Umbral Beacon (4 Gloom Shards, 4 obsidian, glow lamp) used in the Hollow Reach summons it. 200 hearts, health bar on screen (joiners too). Ground slam (hurts and throws back everyone close), shadow bolts, at half health faster, triple bolts and calls Gloomstalkers every 25 s. Drops the Hollow Crown, Abyssite Scrap, emeralds and Gloom Shards |
| Hollow Crown | Done | Helmet (4 armour, 5% toughness) that gives Night Sight while worn |
| Villager breeding, raids, more professions | Mostly done (Phase 13) | Wayfolk families and raids were added in Phase 13; there are still three professions |

## Phase 11: Creative tools and platforms (done 2026-12-07)
| Feature | Status | Notes |
|---|---|---|
| Chat commands | Done | Press T, type a command. /help, /seed, /kill, /clear; creative only: /give <item> [count] (key or display name, e.g. /give builder's_wand), /heal, /tp x y z, /tp <player>, /summon <creature>, /effect <name> [seconds] or /effect clear, /time, /weather. Host only: /gamemode survival or creative, /list, /kick, /ban, /unban. Joiners can use the personal commands; world edits are host only |
| World editor | Done | Builder's Wand (creative item list or /give): left-click a block for corner 1, right-click for corner 2, a cyan box shows the selection with its size. /pos1 and /pos2 do the same with the block you look at. /fill <block> (air clears), /replace <old> <new>, /copy, /paste (same place relative to you), /undo (last 10 edits). Up to 65,536 blocks per edit. Edits reach joiners like normal block changes |
| Controller | Done | Play: left stick move, right stick look, triggers mine/place, A jump, B drop, X pick block, Y inventory, bumpers hotbar, sticks sprint/sneak, d-pad down eat, Back shows FPS, Start pause. Menus and inventory: the left stick (or d-pad) moves an on-screen pointer, A clicks, X right-clicks, right stick scrolls, B goes back. Tested with simulated controller input only (no real controller here) |
| Language | Done | Settings > Language: English, اردو (Urdu) or Español. About 120 menu, settings, pause, inventory and station texts. Menus use right-to-left layout in Urdu; the play screen and inventory keep left-to-right so the hotbar matches keys 1-9. Urdu uses the bundled Noto Naskh Arabic font (SIL Open Font License) |
| Item, creature and message translations | Not done (on purpose) | Asim chose English only (Phase 14); the name lists are kept, switched off |
| Performance | Done | Frame profiler (F3 shows ms per system; --dw-perf run). Creatures more than 40 blocks from every player and not chasing think every third frame. Inventory and pause menu shrink to fit small screens. Measured in this test machine (software graphics, so frame rates are not real): game code ~1-4 ms per frame (creatures 5.3 -> 2.4 ms after the change), the rest is drawing |
| Real phone and controller check | Needs Asim | Only a person with the phone or controller can do this |

## Phase 12: Release pass (done 2026-12-07, version 1.0.0)
| Feature | Status | Notes |
|---|---|---|
| Phone performance | Done | Low draws the 3D world at 75% resolution (Medium 90%), menus stay sharp. Frame limit setting (none, 60, 30 battery saver); phones default to Low, 60 FPS and at most 16 monsters. Not measured on a real phone (none here) |
| Store listing | Done | docs/store/LISTING.md (name, short and full description, category, tags), icon_512.png, feature_graphic.png, screenshots/ (1920x1080 from the play-throughs) |
| Age rating | Done | docs/store/AGE_RATING.md: questionnaire answers; expected PEGI 7 / ESRB E10+ (fantasy violence), "Users Interact" for chat |
| Release builds | Done | Windows exe 1.0.0; Android APK 1.0.0 signed with a new release key (tools/android/build_release_apk.sh) |
| Google Play upload (AAB) | Partly (Phase 24) | tools/android/build_aab.sh turns the release APK into a signed .aab with aapt2 and Google's bundletool (no Android SDK needed). The upload to Play is Asim's |
| Hosted privacy policy | Done (Phase 24) | docs/privacy.html, also published as a page Asim can share publicly and give to Play |

## Phase 13: World content update (done 2026-12-08, version 1.1.0)
| Feature | Status | Notes |
|---|---|---|
| Snow cover and ice | Done | While it snows, open ground in snowy biomes (snowy plains, snowy forest, ice spikes, frozen ocean/river, snowy beach, snowy mountains, jagged peaks) gets a thin Snow Cover that thickens up to 3/8 of a block, and still water open to the sky freezes into ice. Within 28 blocks of each player; host only, joiners see the edits. Snow Cover is dug quickly with a shovel |
| Melting | Done (Phase 15) | Snow and ice melt near light and outside snowy biomes (see Phase 15) |
| Dungeons | Done | About one chunk in 25 (where the land is high enough) has a mossy cobblestone room 12-40 deep with cobwebs, openings to caves and 1-2 chests. Each chest is filled the first time it is opened (bread, bones, coal, iron, gold, lapis, glowdust, diamonds, emeralds, seeds, iron tools/armour, a Rift Striker, rarely Abyssite Scrap) and never refills. Only in newly explored land |
| Brewing while away | Done | Each Brewing Stand keeps its bottles and keeps brewing with its screen closed; saved with the world; breaking it drops the contents. (Joiners still brew only while the screen is open) |
| Villager families | Done | Give two adult Wayfolk bread (right-click with bread) and a child is born, with the same home and a random trade. Up to 10 villagers per village. Children don't trade |
| Village raids | Done | Some nights (35% per village per night) when you are in a village, a war horn sounds and 4 Rotwalkers and 2 Bonecasters march in from outside, attacking villagers and players. Beat them all and the Wayfolk give you 5 emeralds |
| Fix: villagers arriving late | Done | Villages were filled with Wayfolk about a minute after arriving instead of 2 seconds (timer counted frames, not checks) |

## Phase 14: Languages and accessibility (done 2026-12-08, version 1.2.0)
| Feature | Status | Notes |
|---|---|---|
| Bigger text | Done | Settings > Accessibility > Text and screen size: Normal, Large (115%), Larger (130%), Largest (150%). Scales every menu, the HUD and the game screen; saved |
| Colour-blind help | Done | Settings > Accessibility > Colour-blind help: red-weak (protanopia), green-weak (deuteranopia), blue-weak (tritanopia). A full-screen colour filter (daltonize) moves colour differences the player can't see into ones they can; greys stay the same; clicks pass through |
| English only | Done | Asim asked for English only (2026-12-08). The Language page is hidden and every player gets English |
| Urdu and Spanish names and messages | Ready, switched off | All 319 item, block, creature and place names, effects, enchantments, death messages and in-game messages have Urdu and Spanish text (data/lang/*_names.json, made by tools/lang/make_names.py). Switch on with Lang.CHOICE_ENABLED = true |

## Phase 15: Exploration (done 2026-12-08, version 1.3.0)
| Feature | Status | Notes |
|---|---|---|
| Paper, Compass, Map | Done | Paper = 3 Bamboo (makes 3). Compass = 4 Iron Ingots around Glowdust. Map = 8 Paper around a Compass |
| Minimap | Done | While a Map is in your bag (always in creative), a small north-up map in the top-right shows the land around you (about 96 blocks), you as an arrow, home and your waypoints. Can be turned off with the "minimap" setting |
| Big map (M) | Done | Shows everything loaded around you at three zoom levels, waypoints and home, X/Y/Z. Mark the spot you stand on with a name; the list shows each waypoint with its distance and a Remove button. Phone: Map button at the top |
| Compass | Done | Held in your hand, a dial beside the hotbar points to your bed (or the world spawn) and shows the distance. It spins in other places without a bed |
| Waypoints | Done | Up to 50, saved with you, per place. Floating signs with name and distance in view (within 2 km). Also /waypoint add/remove/list |
| Boats | Done | Wooden Boat = 5 planks (U shape). Right-click water to put it down, right-click it to sit in, forward/back where you look (8 blocks/s on water, slow on land), Sneak to get out onto the bank, two hits break it back into the item. Saved with the world |
| Boats in multiplayer | Done (Phase 19) | The host keeps every boat; joiners see them glide, and can put one down, sit in it, row it and break it; tested with two game copies |
| Creative: go to villages | Done (Asim asked) | Creative mode: the map's "Go to nearest village" button or /village teleports you to the nearest village (not the one you are in); you land on the ground once it loads |
| Melting | Done | Snow cover and ice melt outside snowy biomes and next to lights (block light 11+, about 3 blocks from a torch), slowly, around each player |

## Phase 16: Bows and arrows (done 2026-12-08, version 1.4.0, Asim asked)
| Feature | Status | Notes |
|---|---|---|
| Four bows | Done | Overworld Bow (3 sticks + 3 Silk Thread), Skylands Bow (Overworld Bow + 4 Skyshard), Diamond Bow (Skylands Bow + 4 Diamonds), Emerald Bow (Diamond Bow + 4 Emeralds). Full-draw damage x1.0 / x1.3 / x1.6 / x2.0, draw time 1.0 / 0.85 / 0.75 / 0.6 s, durability 240 / 420 / 700 / 1100. Emerald is the strongest |
| Shooting | Done | Hold Use to draw (bar under the crosshair, view zooms a little, you walk slower), let go to shoot. A longer draw flies faster and hits harder; a full draw adds a bonus. Uses one arrow and wears the bow; creative needs no arrows |
| Arrows | Done | 4 Arrows = Cobblestone over a Stick over a Feather. 8 Ember Arrows = 8 arrows around Ember Quartz (set targets on fire). 8 Frost Arrows = 8 arrows around Ice (slow targets). Bonecasters still drop arrows; dungeons can hold bows and arrows |
| Picking arrows up | Done | In survival, your arrows stuck in the ground or walls stay for a minute; walk over them to get them back |
| Bow enchantments | Done | Farshot (+20% arrow damage per level, up to IV), Quickdraw (15% faster draw per level, up to III), Steadfast also works on bows |
| Multiplayer | Done | A joiner's shot is fired by the host (checked: starts at the joiner, sane speed and damage, at most 4 a second) and everyone sees it |

## Phase 17: Companions (done 2026-12-08, version 1.5.0)
| Feature | Status | Notes |
|---|---|---|
| Duskpaw (pet) | Done | A lean slate-blue hunter with amber eyes and a violet tail tip, found now and then on grassland. Right-click it with a Bone: about one bone in three wins it over (hearts, and it gets a red collar). Tamed, it follows you, jumps to your side if left more than 24 blocks behind, and bites what hurts you or what you hit (never your other pets). Right-click with an empty hand: sit / follow. Meat heals it. It does not run away when hurt |
| Galloper (mount) | Done | A tall sand-coloured strider with dark back stripes, found on grassland in small herds. Apples win it over (about one in three), Sungrain makes tamed or wild pairs breed, Apples / Sungrain / Bread heal it |
| Saddle and riding | Done | Saddle = 5 wool + 2 Iron Ingots (`WWW / WIW / I I`). Right-click a tamed Galloper with it, then right-click to ride: forward/back where you look, about 9 blocks/s, Jump leaps about 1.6 blocks, Sneak gets off. A Galloper that dies drops its saddle |
| Saving | Done | Owner, sitting and saddle are saved with the creature. Pets know their owner by player name; in single player you look after every tamed creature in the world |
| Multiplayer | Done (Phase 19) | Joiners tame, heal, saddle and ride too (the host checks each right-click); pets and Gallopers know their owner by player name, so other players can't order them around; tested with two game copies |

## Phase 18: Glowdust circuits (done 2026-12-08, version 1.6.0)
| Feature | Status | Notes |
|---|---|---|
| Glowdust Trail | Done | Right-click the top of a block with Glowdust to lay it. Carries power up to 15 blocks (one less each block), climbs or drops one block, glows red while powered, links up to the circuit parts beside it. Breaking it gives the Glowdust back |
| Power sources | Done | Lever (Stick over Cobblestone; on a floor or wall, right-click to flip), Stone Button (1 Stone; on for 1 second), Stone Pressure Plate (2 Stone; on while a player or creature stands on it), Glowdust Block (9 Glowdust, always on; turns back into 9) |
| Signal Lamp | Done | 4 Glowdust around Glass. Lights up (full light) while powered |
| Powered doors | Done | Any door next to power opens, and closes when the power goes. You can still open it by hand |
| Pusher | Done | Planks, Cobblestone, an Iron Ingot and Glowdust. Faces where you look when placed (also up or down). When powered it pushes up to 12 blocks one step (and players or creatures standing in the way); when the power goes the head pulls back. Chests, furnaces, beds, doors, rifts and unbreakable blocks can't be pushed |
| Multiplayer | Done | The host runs the circuits; joiners' levers, buttons and plates work through it, and everyone sees the changes |
| Power through blocks, delays, inverters, sticky pushers | Done (Phase 21) | See the Phase 21 table |

## Phase 19: multiplayer catch-up (done 2026-12-08, version 1.7.0)
| Feature | Status | Notes |
|---|---|---|
| Pets for joiners | Done | A joiner's right-click on a Duskpaw or Galloper goes to the host, which uses the same rules as single player: tame (bones / apples), heal, sit / follow, saddle. Someone else's pet says who it belongs to. A joiner's pet uses the same follow and defend code as the host's, but the network test checks taming and ownership only, not a pet following a joiner around |
| Riding for joiners | Done | A joiner on a Galloper steers it; the host moves the creature, so everyone sees the joiner ride. Sneak gets off; if the joiner stops sending (lag, leaving) they are put down after 0.6 s |
| Boats for joiners | Done | Joiners put boats down, sit in them, row, get out and break them (two hits, the boat item drops). Everyone sees every boat move |
| Two riders on one Galloper or boat | Done (Phase 23) | See the Phase 23 table |

## Phase 20: oceans and underwater life (done 2026-12-09, version 1.8.0)
| Feature | Status | Notes |
|---|---|---|
| Sea plants | Done | Brinegrass (short, on sandy and muddy sea, river and lake floors), Tidewrack (tall swaying columns in open and deep ocean, up to 12 high, always under the surface), Glowpolyp (glowing reef plant, light 9, warm seas and reefs). They stand in the water: you swim and breathe through them as water, and breaking one leaves water. Cutting Tidewrack low frees every piece above. They can be planted only in still water on the floor (Tidewrack also on Tidewrack). Flowing water does not wash them away |
| Underwater view | Done | With your head under water the view turns blue-green with near fog (about 14 blocks; darker at night). Night Sight adds 16 blocks, a Tide Helm clears it to 40 |
| Silverfin | Done | Small silver-blue fish with a teal tail, in schools of 3-6 in water at least 3 deep. Swims about, darts away from nearby swimmers and when hit. Drops a Silverfin. Chokes on land |
| Driftbell | Done | A pale violet, softly glowing bell with trailing tentacles. Drifts slowly; whoever bumps into it is stung (1 heart, 3 s slowness). Drops 1-2 Drift Gel |
| Murkfang | Done | A long dark eel with glowing yellow eyes, in water at least 12 deep, day and night. Hunts people who are swimming (bites for 2 hearts), leaves people on land alone, never leaves the water. Drops 1-2 Murk Scales |
| Sea gear and blocks | Done | Tide Helm (5 Murk Scales around Glass): air lasts three times as long, clear underwater view. Swimfins (2 Murk Scales over 2 Drift Gel): swim 1.6x as fast. Driftlamp (4 Drift Gel around Glass): full light, works under water. Roasted Tidewrack (smelt Tidewrack): small snack |
| Sea creatures spawning | Done | Their own limit of 10 around the players, apart from land animals; they despawn when far away like monsters |
| Multiplayer | Done | The host runs the sea creatures; joiners see them swim and tilt. Sea plant edits work both ways (breaking one leaves water for everyone); tested with two game copies |
| Shipwrecks, sunken treasure | Done (Phase 22) | See the Phase 22 table |

## Phase 21: more Glowdust circuit parts (done 2026-12-09, version 1.9.0)
| Feature | Status | Notes |
|---|---|---|
| Glowdust Relay | Done | Glowdust, Stick, Glowdust over 3 Stone. Sits on a block, facing where you look. Takes power from behind only and sends full power (15) out of its front after a delay: 0.1 s, right-click for 0.2, 0.3, 0.4 s (the pin on top moves back). Works one way, so it also stops power running backwards, and it renews a weak signal for another 15 blocks |
| Glowdust Inverter | Done | Stick, Glowdust, Stick over 3 Stone. On (sending full power forward) while nothing powers it from behind, off while something does; switches in 0.1 s. Wired back into itself it makes a blinking clock |
| Power through blocks | Done | Solid full blocks (stone, planks, bricks...) carry power to the lamps, doors, Pushers and Relays touching them: a Lever, Button or Plate on the block, a Relay or Inverter pointing into it, a live trail lying on it, or a trail that ends against it. Blocks powered by a source or a Relay also power trails beside them at full strength. Glass, leaves and circuit parts do not carry power |
| Clinging Pusher | Done | A Pusher and a Drift Gel (shapeless). Pushes like a Pusher and pulls the block in front back when the power goes (not chests, furnaces and other unmovable blocks) |
| Multiplayer | Done | The host runs the new parts too; joiners see the results and can change a Relay's delay |
| Saving | Done (Phase 23) | Parts keep their state in the world, and Relays or Inverters waiting to switch carry on after loading |

## Phase 22: ruins and treasure hunts (done 2026-12-09, version 1.10.0)
| Feature | Status | Notes |
|---|---|---|
| Shipwrecks | Done | About one in 20 deep-sea chunks (sea floor at least 5 below the surface): a flooded oak or spruce hull lying on the floor, with broken planks, bits of deck, a snapped mast and one or two chests. Chests hold ship supplies (food, iron, gold, emeralds, paper, Drift Gel...) and always a Treasure Map |
| Treasure Map | Done | Found in shipwrecks (sometimes in ruins), bought from Scholars for 8 emeralds, or made from a Map, an Emerald and a Compass. Right-click it: the nearest buried treasure gets a "Treasure" waypoint (on the map, minimap and compass signs) and a message says how far and which way. The map is kept |
| Buried treasure | Done | At most one per 8x8-chunk area (about 6 in 10 areas), two blocks under the ground or the sea floor, never inside a village. A chest of riches: always 6-12 emeralds, plus more emeralds, diamonds, gold, iron, lapis, sometimes a Tide Helm, Swimfins, a Saddle, an Emerald Sword or a Diamond Pickaxe |
| Ruins | Done | The old mossy ruins now also appear in hot lands and are a little more common; 6 in 10 hide a chest of old gear (gold, lapis, Glowdust, a bow and arrows, a saddle, sometimes a Treasure Map or a diamond) |
| Loot by place | Done | Each generated chest remembers what kind it is (dungeon, shipwreck, ruin, treasure) and fills from its own list the first time it is opened, the same for everyone |
| Multiplayer | Done | Joiners can read Treasure Maps too (they know the world seed); chests are filled by the host |

## Phase 23: sunken temples and riding together (done 2026-12-09, version 1.11.0)
| Feature | Status | Notes |
|---|---|---|
| Tide Temples | Done | At most one per 10x10-chunk area, only where the sea is at least 12 deep (37 within 1500 blocks of spawn on seed 4242). A stepped temple of Tidestone and Tidestone Bricks on the sea floor: a flooded hall with a doorway on each side, Tide Lanterns in the corners and on the roof, and a lit vault with one way in that holds a chest of riches (the buried-treasure list: always 6-12 emeralds) |
| Temple guards | Done | The first time a player comes within 48 blocks of a temple, three Murkfangs appear in its hall (not in Peaceful) |
| Sunken ruins | Done | About one in 25 sea chunks (floor at least 3 deep): broken Tidestone walls on the floor, half of them with a ruin chest, some with a Tide Lantern |
| Tidestone blocks | Done | Tidestone and Tidestone Bricks (pickaxe; 4 Tidestone make 4 Bricks), Tide Lantern (full light, works under water; 4 Tidestone Bricks around a Glowpolyp) |
| Two riders | Done | A boat or a saddled Galloper takes a second person behind the one in front. Right-click a boat or Galloper that someone is already steering to sit behind them (anyone may sit behind; only the owner rides a Galloper in front). The person behind cannot steer; Sneak gets them out, and they get out when the one in front does or the Galloper dies. Works for joiners and the host (tested with two game copies) |
| Circuit timers saved | Done | A Relay or Inverter that is waiting to switch, and a pressed Button, are saved with the world and carry on after loading |
| Android themed icon | Done | A monochrome launcher icon for Android 13+ themed icons |

## Phase 24: saves and release tools (done 2026-12-09, version 1.12.0)
| Feature | Status | Notes |
|---|---|---|
| Region-file saves | Done | Each dimension keeps its columns 32x32 to a region file (chunks/r_X_Z.dwr) instead of one file per column: far fewer files, faster backups. Columns saved while unloading are written every 2 seconds on a worker, and on save and quit. Each region is written in one safe step (temp file, then rename). A damaged region is set aside (.corrupt) and its columns are made again |
| Older saves | Done | Worlds saved with one file per column still load; each column moves into its region at the next save and the old file is removed |
| Google Play bundle | Partly | tools/android/build_aab.sh turns the signed release APK into a signed .aab (aapt2 + Google's bundletool + jarsigner; no Android SDK). Running bundletool was not allowed in this build machine, so the .aab is not made yet |
| Privacy policy page | Done | docs/privacy.html, also published as a page that can be shared publicly for the Play listing |
| Outdated notes | Done | Rows that still said "Not done" for things finished in later phases (snow cover, brewing while away, raids, melting) now point to those phases |

## Phase 25: final release pass (done 2026-12-09, version 2.0.0)
| Feature | Status | Notes |
|---|---|---|
| README | Done | Rewritten for the finished game: how to play on Windows and Android, what is in it, all controls, tests, builds, where saves go |
| Store listing | Done | docs/store/LISTING.md describes everything up to Phase 24 (oceans, temples, treasure, companions, circuits, bows), English only; two new 1920x1080 screenshots (sea life, Tide Temple) |
| Owner's release checklist | Done | docs/RELEASE_CHECKLIST.md: the signing key, a real phone and controller check, Google Play (bundle, listing, rating, privacy link, data safety), name search, iPhone |
| Final builds | Done | Windows exe and signed release APK, version 2.0.0 (code 22) |
| iPhone / iPad | Not done | Needs a Mac with Xcode and an Apple Developer account |
| Google Play upload, real-device check | Needs Asim | See docs/RELEASE_CHECKLIST.md |

## Phase 26: player fights, internet play, bag close button, TV (done 2026-12-10, version 2.1.0)
| Feature | Status | Notes |
|---|---|---|
| Players hit each other | Done | In multiplayer, hitting another player with a hand, sword or axe hurts them (same damage, enchantments and strength as against creatures); arrows hit players too. The host checks every hit (reach, cooldown, damage cap). Death message "You were beaten by another player". Tested with two game copies |
| Player fights switch | Done | Pause menu button "Players can hurt each other: On/Off" (host only) and the /pvp on|off command; saved with the world, on by default. When off, the attacker is told why |
| Internet hosting | Done | Hosting asks the home router to open the game port (UPnP). If it works, the pause menu shows the address friends type to join over the internet (address:port). If the router refuses, or the internet provider shares one address between homes (CGNAT), the menu says so. docs/INTERNET_PLAY.md explains port forwarding and a free VPN (Tailscale) as other ways. Not tested on a real router: this build machine has none |
| Join by internet address | Done | The Join box takes an internet address or a name, with an optional :port |
| Bag close button | Done | An X button at the top right of the bag (and of chests, furnaces and other stations) closes it, for phones |
| Android TV / Google TV (Sony Bravia) | Done | The same APK installs on a TV and appears on the TV home screen (TV launcher entry added to the APK). On a TV the touch buttons are hidden; play with a Bluetooth game controller. Not tried on a real TV |

## Phase 27: join codes through a relay server (version 2.2.0)
| Feature | Status | Notes |
|---|---|---|
| Relay server | Done | relay/deepwild_relay.py: one Python file, no extra packages. Host and joiners both connect out to it, so home routers, CGNAT and mobile data don't block play. 16 players per room, rooms close 30 s after the host leaves, wrong-code guessing is limited. relay/install.sh installs it as an always-on service in one paste; relay/README.md explains hosting (free Oracle Cloud in Dubai or Mumbai) |
| Join codes in the game | Done | "Open to others" also gets a 6-letter code ("Friends anywhere join with code: K7Q2MX"); the same world keeps its code. The title screen box takes a code or an address. Packets pass on their own thread every millisecond, so the relay adds no frame delay |
| Multiplayer settings tab | Done | Join-code server address, "Get a join code" and "Ask the router to open a port (UPnP)" switches |

## Update 2026-12-06 (after Phase 3)
- Springs: hillside water springs and cave water/lava springs in overworld gen; generated liquids with open space are woken on load (FluidSim.find_unsettled), so they pour into streams and waterfalls. Tested (284 checks; soak run showed ~16.8k liquid updates near spawn).
- Water shader animates moving water: sides of falls scroll down with foam, flowing tops ripple faster; lava creeps. Visual only, checked by eye in-engine.
- Soak mode for the demo driver (--dw-soak): logs creatures and liquid activity at day and night. A fresh world showed ~30 creatures within 10 s.
