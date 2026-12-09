class_name OverworldGen
extends RefCounted
## Overworld generator v2: climate-driven biomes, surface rules, 3D caves with
## underground biomes, ores with biome bonuses, trees/plants per biome and
## small structures. One instance per worker task (noise is not shared).
##
## generate_column(cx, cz) -> [blocks: PackedInt32Array, biomes: PackedByteArray]

const SEA := 64
const GRID_XZ := 4
const GRID_Y := 8

var world_seed := 0
var settings: GenSettings
var climate: Climate
var tb: TreeBuilder

var _cheese := FastNoiseLite.new()
var _sp1 := FastNoiseLite.new()
var _sp2 := FastNoiseLite.new()
var _region := FastNoiseLite.new()
var _aquifer := FastNoiseLite.new()
var _patch := FastNoiseLite.new()
var _forest := FastNoiseLite.new()

var I := {}   # block ids by key
var _terracottas: Array[int] = []
var _ores: Array = []


func _init(p_seed: int, p_settings: GenSettings = null) -> void:
	world_seed = p_seed
	settings = p_settings if p_settings != null else GenSettings.new()
	climate = Climate.new(p_seed, settings)
	tb = TreeBuilder.new()
	_setup(_cheese, 31, 0.011, 2)
	_setup(_sp1, 32, 0.016, 1)
	_setup(_sp2, 33, 0.016, 1)
	_setup(_region, 34, 0.008, 2)
	_setup(_aquifer, 35, 0.006, 2)
	_setup(_patch, 36, 0.07, 2)
	_setup(_forest, 37, 0.01, 2)
	for k in ["air", "stone", "deepstone", "dirt", "grass", "sand", "red_sand", "gravel", "clay", "bedrock",
			"water", "lava", "snow", "snowy_grass", "ice", "packed_ice", "podzol", "coarse_dirt", "sandstone",
			"red_sandstone", "mycelium", "moss_block", "basalt", "obsidian", "magma", "calcite", "mud",
			"tube_coral_block", "brain_coral_block", "fire_coral_block", "horn_coral_block", "glimmer_crystal",
			"cobweb", "oak_planks", "oak_log", "cobblestone", "mossy_cobblestone", "stone_bricks",
			"glowstone_lamp", "diamond_ore", "gold_ore", "emerald_ore", "terracotta", "orange_terracotta",
			"yellow_terracotta", "white_terracotta", "brown_terracotta", "red_terracotta", "gloom_moss",
			"tall_grass", "fern", "dead_bush", "red_mushroom", "brown_mushroom",
			"oak_door", "oak_fence", "oak_slab", "glass", "torch", "bed", "furnace", "anvil", "brewing_stand",
			"tilled_soil", "sungrain_3", "sungrain_2", "sweetroot_2", "spruce_planks", "spruce_log",
			"birch_planks", "acacia_planks", "acacia_log", "white_wool", "red_wool", "chest",
			"brinegrass", "tidewrack", "glowpolyp", "tidestone", "tidestone_bricks", "tide_lantern"]:
		I[k] = BlockRegistry.id_of(k)
	_terracottas = [I["terracotta"], I["orange_terracotta"], I["terracotta"], I["yellow_terracotta"],
		I["white_terracotta"], I["terracotta"], I["brown_terracotta"], I["red_terracotta"], I["orange_terracotta"]]
	# [key, stone_id, deep_id, attempts, min_y, max_y, size]
	_ores = [
		_ore("coal_ore", "coal_ore", 20, 5, 128, 12),
		_ore("copper_ore", "copper_ore", 10, 20, 96, 9),
		_ore("iron_ore", "deep_iron_ore", 16, 3, 72, 8),
		_ore("gold_ore", "deep_gold_ore", 4, 3, 32, 7),
		_ore("lapis_ore", "lapis_ore", 3, 3, 32, 6),
		_ore("glowdust_ore", "glowdust_ore", 6, 3, 16, 7),
		_ore("diamond_ore", "deep_diamond_ore", 2, 2, 16, 6),
		_ore("emerald_ore", "emerald_ore", 0, 60, 200, 2),
	]


func _ore(k: String, deep: String, attempts: int, y0: int, y1: int, size: int) -> Array:
	return [k, BlockRegistry.id_of(k), BlockRegistry.id_of(deep), attempts, y0, y1, size]


func _setup(n: FastNoiseLite, salt: int, freq: float, octaves: int) -> void:
	n.seed = hash(str(world_seed) + "/" + str(salt))
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	n.fractal_octaves = octaves


func _rng(cx: int, cz: int, salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([world_seed, cx, cz, salt])
	return r


func surface_height(wx: int, wz: int) -> int:
	return climate.column(wx, wz).x


func biome_at(wx: int, wz: int) -> int:
	return climate.column(wx, wz).y


## Biome ids for a column already loaded from disk (for grass tinting).
func biome_map(cx: int, cz: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(256)
	for z in 16:
		for x in 16:
			out[x | (z << 4)] = biome_at(cx * 16 + x, cz * 16 + z)
	return out


# ================================================================== main

func generate_column(cx: int, cz: int) -> Array:
	var blocks := PackedInt32Array()
	blocks.resize(VC.COLUMN_VOLUME)
	var bios := PackedByteArray()
	bios.resize(256)
	var bx := cx * 16
	var bz := cz * 16
	# Climate on an 18x18 area (1-block border for slopes).
	var hts := PackedInt32Array()
	hts.resize(324)
	var bid := PackedInt32Array()
	bid.resize(324)
	for pz in 18:
		for px in 18:
			var v := climate.column(bx + px - 1, bz + pz - 1)
			hts[pz * 18 + px] = v.x
			bid[pz * 18 + px] = v.y
	var rng := _rng(cx, cz, 0)
	for z in 16:
		for x in 16:
			var pi := (z + 1) * 18 + x + 1
			var h := hts[pi]
			var b := BiomeRegistry.get_biome(bid[pi])
			bios[x | (z << 4)] = b.id
			var slope := maxi(maxi(absi(h - hts[pi - 1]), absi(h - hts[pi + 1])), maxi(absi(h - hts[pi - 18]), absi(h - hts[pi + 18])))
			_fill_column(blocks, x, z, bx + x, bz + z, h, b, slope, rng)
	if settings.caves:
		_carve_caves(blocks, bx, bz, hts)
	_place_springs(blocks, cx, cz, hts)
	var center_biome := BiomeRegistry.get_biome(bid[9 * 18 + 9])
	if settings.ores:
		_place_ores(blocks, cx, cz, center_biome)
	_place_trees(blocks, cx, cz)
	_place_plants(blocks, bx, bz, hts, bid, cx, cz)
	if settings.structures:
		_place_structures(blocks, cx, cz, hts, center_biome)
	return [blocks, bios]


# ================================================================== terrain

func _fill_column(blocks: PackedInt32Array, x: int, z: int, wx: int, wz: int, h: int,
		b: BiomeRegistry.Biome, slope: int, rng: RandomNumberGenerator) -> void:
	var col := x | (z << 4)
	blocks[col] = I["bedrock"]
	for y in range(1, 4):
		blocks[col | (y << 8)] = I["bedrock"] if rng.randf() < 0.6 - y * 0.15 else I["deepstone"]
	var deep_line := 16 + int(_patch.get_noise_2d(wx * 0.3, wz * 0.3) * 4.0)
	var depth := 3 + (1 if rng.randf() < 0.5 else 0)
	var top := b.surface
	var filler := b.filler
	var patch := _patch.get_noise_2d(wx, wz)
	var underwater := h < SEA - 1
	if underwater:
		top = b.underwater
		filler = b.underwater if b.underwater != I["clay"] else I["dirt"]
		if h < SEA - 16 and b.category != "water":
			top = I["gravel"]
			filler = I["gravel"]
	elif h <= SEA + 1 and b.category in ["temperate", "hot"] and top == I["grass"]:
		top = I["sand"]
		filler = I["sand"]
	# Bare rock on steep slopes and high peaks; snow higher still.
	if not underwater and slope >= 4 and (b.category == "mountain" or h > 100):
		top = I["stone"]
		filler = I["stone"]
	if not underwater and h > 168 and b.key != "desert_mountains":
		top = I["snow"]
		filler = I["stone"]
	elif not underwater and h > 150 and b.category == "mountain" and top != I["stone"]:
		top = I["snowy_grass"] if top == I["grass"] else top
	# Biome patches.
	if b.has_feature("podzol_patches") and patch > 0.35 and top == I["grass"]:
		top = I["podzol"]
	if b.has_feature("moss_patches") and patch > 0.3 and top == I["grass"]:
		top = I["moss_block"]
	if b.has_feature("packed_ice_caps") and h > 170 and patch > 0.0:
		top = I["packed_ice"]
	if b.has_feature("obsidian_patches") and patch > 0.55:
		top = I["obsidian"]
	elif b.has_feature("magma_vents") and patch < -0.5:
		top = I["magma"]
	if b.key == "mushroom_island" and h <= SEA + 1:
		top = I["mycelium"]
	if b.key == "swamp" and patch > 0.25 and not underwater:
		top = I["mud"]
	var stone_top := h - depth
	for y in range(4, mini(stone_top + 1, deep_line)):
		blocks[col | (y << 8)] = I["deepstone"]
	for y in range(maxi(4, deep_line), stone_top + 1):
		blocks[col | (y << 8)] = I["stone"]
	var banded := b.has_feature("terracotta_bands")
	var off := int(_patch.get_noise_2d(wx * 0.05, wz * 0.05) * 6.0)
	for y in range(maxi(stone_top + 1, 4), h):
		blocks[col | (y << 8)] = filler
	if banded:
		# Coloured clay layers through the whole upper hill.
		for y in range(maxi(SEA - 4, 4), h):
			blocks[col | (y << 8)] = _terracottas[posmod(y + off, _terracottas.size())]
	if b.has_feature("calcite_streaks"):
		for y in range(maxi(4, h - 12), h):
			if _patch.get_noise_3d(wx * 2.0, y * 3.0, wz * 2.0) > 0.55:
				blocks[col | (y << 8)] = I["calcite"]
	if h >= 4:
		blocks[col | (h << 8)] = top
	if b.has_feature("lava_pools") and patch > 0.62 and h > SEA:
		blocks[col | (h << 8)] = I["lava"]
		blocks[col | ((h - 1) << 8)] = I["basalt"]
	# Oceans, rivers and lakes.
	var frozen := b.has_feature("ice_surface") or b.key == "frozen_ocean" or b.key == "frozen_river"
	for y in range(h + 1, SEA + 1):
		blocks[col | (y << 8)] = I["ice"] if (frozen and y == SEA) else I["water"]
	if b.has_feature("coral") and underwater and h > SEA - 14 and rng.randf() < 0.3:
		var corals := [I["tube_coral_block"], I["brain_coral_block"], I["fire_coral_block"], I["horn_coral_block"]]
		var cid: int = corals[rng.randi_range(0, 3)]
		blocks[col | ((h + 1) << 8)] = cid
		if rng.randf() < 0.5:
			blocks[col | ((h + 2) << 8)] = cid
	elif underwater and not frozen and h >= 4:
		_sea_plants(blocks, col, h, top, b, rng)


## Phase 20: Brinegrass meadows, Tidewrack columns in open sea and
## glowing polyps on reefs. They stay at least one block below the surface.
func _sea_plants(blocks: PackedInt32Array, col: int, h: int, top: int, b: BiomeRegistry.Biome, rng: RandomNumberGenerator) -> void:
	if not top in [I["sand"], I["gravel"], I["dirt"], I["clay"], I["mud"]]:
		return
	var room := SEA - 1 - h  # water cells above the floor, keeping one free below the surface
	if room < 1:
		return
	var r := rng.randf()
	if b.has_feature("coral") or b.key == "warm_ocean":
		if r < 0.07:
			blocks[col | ((h + 1) << 8)] = I["glowpolyp"]
		elif r < 0.22:
			blocks[col | ((h + 1) << 8)] = I["brinegrass"]
		return
	if b.key in ["ocean", "deep_ocean"] and r < 0.06 and room >= 3:
		var tall := mini(room - 1, rng.randi_range(3, 12))
		for i in tall:
			blocks[col | ((h + 1 + i) << 8)] = I["tidewrack"]
		return
	if r < 0.22:
		blocks[col | ((h + 1) << 8)] = I["brinegrass"]


# ================================================================== caves

func _carve_caves(blocks: PackedInt32Array, bx: int, bz: int, hts: PackedInt32Array) -> void:
	var nx := 16 / GRID_XZ + 1
	var ny := VC.WORLD_HEIGHT / GRID_Y + 1
	var max_h := 0
	for v in hts:
		max_h = maxi(max_h, v)
	var top_cell := mini(ny - 1, (max_h >> 3) + 1)
	var dens := PackedFloat32Array()
	dens.resize(nx * nx * ny)
	for gy in top_cell + 1:
		var wy := gy * GRID_Y
		for gz in nx:
			for gx in nx:
				var wx := bx + gx * GRID_XZ
				var wz := bz + gz * GRID_XZ
				var ch := _cheese.get_noise_3d(wx, wy * 1.7, wz) - 0.38
				var t := 0.11 - maxf(absf(_sp1.get_noise_3d(wx, wy * 1.2, wz)), absf(_sp2.get_noise_3d(wx, wy * 1.2, wz)))
				dens[(gy * nx + gz) * nx + gx] = maxf(ch, t * 2.0)
	var region_crystal := _region.get_noise_2d(bx + 8, bz + 8)
	var region2 := _region.get_noise_2d(bz * 1.3 + 500, bx * 1.3 - 500)
	var aq := _aquifer.get_noise_2d(bx + 8, bz + 8)
	var air: int = I["air"]
	var lava: int = I["lava"]
	var water: int = I["water"]
	var stone: int = I["stone"]
	var deep: int = I["deepstone"]
	var inv := 1.0 / GRID_XZ
	var invy := 1.0 / GRID_Y
	for z in 16:
		var gz := z >> 2
		var fz := (z & 3) * inv
		for x in 16:
			var gx := x >> 2
			var fx := (x & 3) * inv
			var h := hts[(z + 1) * 18 + x + 1]
			var limit := h - 4 if h >= SEA else h - 7
			var col := x | (z << 4)
			for y in range(5, mini(limit, VC.WORLD_HEIGHT - 1)):
				var gy := y >> 3
				var fy := (y & 7) * invy
				var i000 := (gy * nx + gz) * nx + gx
				var i100 := i000 + 1
				var i010 := i000 + nx
				var i110 := i010 + 1
				var up := nx * nx
				var a := lerpf(lerpf(dens[i000], dens[i100], fx), lerpf(dens[i010], dens[i110], fx), fz)
				var c := lerpf(lerpf(dens[i000 + up], dens[i100 + up], fx), lerpf(dens[i010 + up], dens[i110 + up], fx), fz)
				if lerpf(a, c, fy) <= 0.0:
					continue
				var i := col | (y << 8)
				var cur := blocks[i]
				if cur == I["bedrock"] or cur == water:
					continue
				if y <= 10:
					blocks[i] = lava
				elif aq > 0.5 and y < 34:
					blocks[i] = water
				else:
					blocks[i] = air
	# Underground biome decoration on exposed cave surfaces.
	var crng := RandomNumberGenerator.new()
	crng.seed = hash([world_seed, bx, bz, 77])
	for z in 16:
		for x in 16:
			var col := x | (z << 4)
			var h := hts[(z + 1) * 18 + x + 1]
			for y in range(6, mini(h - 4, VC.WORLD_HEIGHT - 2)):
				var i := col | (y << 8)
				if blocks[i] != air:
					continue
				var below := blocks[i - 256]
				var above := blocks[i + 256]
				var floor_solid: bool = below == stone or below == deep
				var ceil_solid: bool = above == stone or above == deep
				if region_crystal > 0.4 and y < 56:
					if ceil_solid and crng.randf() < 0.12:
						blocks[i + 256] = I["glimmer_crystal"]
					elif floor_solid and crng.randf() < 0.25:
						blocks[i - 256] = I["calcite"]
				elif region_crystal < -0.4 and y > 18:
					if floor_solid:
						blocks[i - 256] = I["moss_block"]
						if crng.randf() < 0.15:
							blocks[i] = I["tall_grass"]
					elif ceil_solid and crng.randf() < 0.3:
						blocks[i + 256] = I["gloom_moss"]
				elif region2 > 0.35 and y < 26:
					if floor_solid and crng.randf() < 0.3:
						blocks[i - 256] = I["magma"]
					elif ceil_solid and crng.randf() < 0.2:
						blocks[i + 256] = I["basalt"]
				elif y > 14 and y < 56 and ceil_solid and crng.randf() < 0.004:
					blocks[i] = I["cobweb"]


# ================================================================== ores

## Springs: a few water (rarely lava) sources set into steep hillsides and
## cave walls with one open face. Generated liquids start still; the world
## wakes these on load (FluidSim.find_unsettled) so they pour into streams
## and waterfalls.
func _place_springs(blocks: PackedInt32Array, cx: int, cz: int, hts: PackedInt32Array) -> void:
	var rng := _rng(cx, cz, 0x5917)
	var water: int = I["water"]
	var lava: int = I["lava"]
	var stone: int = I["stone"]
	var placed := 0
	# Hillside springs: up to 2 per chunk, on cliffs at least 4 blocks tall.
	for attempt in 24:
		if placed >= 2 or rng.randf() > 0.5:
			break
		var x := rng.randi_range(1, 14)
		var z := rng.randi_range(1, 14)
		var pi := (z + 1) * 18 + x + 1
		var h := hts[pi]
		if h <= SEA + 2 or h >= VC.WORLD_HEIGHT - 4:
			continue
		var y := h - rng.randi_range(1, 3)
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nh: int = hts[(z + 1 + d.y) * 18 + x + 1 + d.x]
			if nh > y - 3:
				continue
			var i := x | (z << 4) | (y << 8)
			var open := (x + d.x) | ((z + d.y) << 4) | (y << 8)
			if blocks[i] == 0 or blocks[open] != 0 or blocks[i + 256] == 0:
				continue
			blocks[i] = water
			placed += 1
			break
	# Cave springs: a source in a cave wall or ceiling that drips into the dark.
	if rng.randf() > 0.5:
		return
	for attempt in 60:
		var x := rng.randi_range(1, 14)
		var z := rng.randi_range(1, 14)
		var y := rng.randi_range(12, 56)
		var i := x | (z << 4) | (y << 8)
		if blocks[i] != stone or blocks[i - 256] != 0:
			continue
		blocks[i] = lava if (y < 24 and rng.randf() < 0.35) else water
		return


func _place_ores(blocks: PackedInt32Array, cx: int, cz: int, b: BiomeRegistry.Biome) -> void:
	var rng := _rng(cx, cz, 1)
	var stone: int = I["stone"]
	var deep: int = I["deepstone"]
	for o in _ores:
		var attempts := int(o[3])
		if b.ore_bonus.has(o[0]):
			# Fractional bonuses are chances: 0.4 = one vein in 40% of chunks.
			var want := maxf(attempts, 1) * float(b.ore_bonus[o[0]])
			attempts = int(floor(want))
			if want > float(attempts) and rng.randf() < want - float(attempts):
				attempts += 1
		for a in attempts:
			var x := rng.randi_range(0, 15)
			var z := rng.randi_range(0, 15)
			var y := rng.randi_range(int(o[4]), int(o[5]))
			for k in int(o[6]):
				if x >= 0 and x < 16 and z >= 0 and z < 16 and y > 0 and y < VC.WORLD_HEIGHT:
					var i := x | (z << 4) | (y << 8)
					var cur := blocks[i]
					if cur == stone:
						blocks[i] = o[1]
					elif cur == deep:
						blocks[i] = o[2]
				match rng.randi_range(0, 5):
					0: x += 1
					1: x -= 1
					2: y += 1
					3: y -= 1
					4: z += 1
					_: z -= 1


# ================================================================== vegetation

func _pick_weighted(list: Array, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for e in list:
		total += float(e[1])
	var r := rng.randf() * total
	for e in list:
		r -= float(e[1])
		if r <= 0.0:
			return String(e[0])
	return String(list[-1][0])


## Trees may cross chunk borders: each chunk replays its neighbours' trees and
## writes only the blocks inside itself.
func _place_trees(blocks: PackedInt32Array, cx: int, cz: int) -> void:
	if not village_for_chunk(cx, cz).is_empty():
		return  # villages are cleared land
	tb.begin(blocks, cx, cz)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var ncx := cx + dx
			var ncz := cz + dz
			var rng := _rng(ncx, ncz, 2)
			var cb := BiomeRegistry.get_biome(biome_at(ncx * 16 + 8, ncz * 16 + 8))
			if cb.trees.is_empty() or cb.tree_density <= 0.0:
				continue
			var f := 0.55 + 0.9 * (_forest.get_noise_2d(ncx * 16, ncz * 16) * 0.5 + 0.5)
			var dens := cb.tree_density * f
			var count := int(dens) + (1 if rng.randf() < dens - int(dens) else 0)
			for t in count:
				var wx := ncx * 16 + rng.randi_range(0, 15)
				var wz := ncz * 16 + rng.randi_range(0, 15)
				var kind := _pick_weighted(cb.trees, rng)
				var tree_rng := _rng(wx, wz, 3)
				# Only draw trees whose footprint can reach this chunk.
				if absi(wx - (cx * 16 + 8)) > 16 or absi(wz - (cz * 16 + 8)) > 16:
					continue
				var v := climate.column(wx, wz)
				var h := v.x
				if h < SEA or h > 200:
					continue
				var tbiome := BiomeRegistry.get_biome(v.y)
				if tbiome.trees.is_empty():
					continue
				if kind == "cactus" and tbiome.surface != I["sand"] and tbiome.surface != I["red_sand"]:
					continue
				if dx == 0 and dz == 0:
					var ground := blocks[(wx - cx * 16) | ((wz - cz * 16) << 4) | (h << 8)]
					if not _tree_ground_ok(kind, ground):
						continue
				tb.build(kind, wx, h + 1, wz, tree_rng)


func _tree_ground_ok(kind: String, ground: int) -> bool:
	if kind == "cactus" or kind == "dead_bush_tree":
		return ground == I["sand"] or ground == I["red_sand"] or ground == I["coarse_dirt"]
	if kind == "ice_spike":
		return ground == I["snow"] or ground == I["snowy_grass"]
	if kind == "boulder":
		return BlockRegistry.solid_tbl[ground] == 1
	return ground in [I["grass"], I["dirt"], I["podzol"], I["snowy_grass"], I["mycelium"], I["moss_block"],
		I["coarse_dirt"], I["mud"], I["snow"]]


func _place_plants(blocks: PackedInt32Array, bx: int, bz: int, hts: PackedInt32Array, bid: PackedInt32Array, cx: int, cz: int) -> void:
	var rng := _rng(cx, cz, 4)
	var grassy := [I["grass"], I["podzol"], I["moss_block"], I["snowy_grass"], I["mud"]]
	var sandy := [I["sand"], I["red_sand"], I["coarse_dirt"], I["terracotta"], I["orange_terracotta"]]
	for z in 16:
		for x in 16:
			var pi := (z + 1) * 18 + x + 1
			var h := hts[pi]
			if h < SEA or h >= VC.WORLD_HEIGHT - 2:
				continue
			var b := BiomeRegistry.get_biome(bid[pi])
			if b.plants.is_empty():
				continue
			var col := x | (z << 4)
			var ground := blocks[col | (h << 8)]
			if blocks[col | ((h + 1) << 8)] != I["air"]:
				continue
			for p in b.plants:
				if rng.randf() >= float(p[1]):
					continue
				var pid: int = p[0]
				var ok := false
				if pid == I["dead_bush"]:
					ok = ground in sandy
				elif pid == I["red_mushroom"] or pid == I["brown_mushroom"]:
					ok = BlockRegistry.solid_tbl[ground] == 1
				else:
					ok = ground in grassy
				if ok:
					blocks[col | ((h + 1) << 8)] = pid
					break


# ================================================================== structures

func _place_structures(blocks: PackedInt32Array, cx: int, cz: int, hts: PackedInt32Array, b: BiomeRegistry.Biome) -> void:
	var rng := _rng(cx, cz, 5)
	var h := hts[9 * 18 + 9]
	var v := village_for_chunk(cx, cz)
	if not v.is_empty():
		_village_chunk(blocks, cx, cz, hts, v, rng)
		return
	# Phase 22: buried treasure (found with a Treasure Map) and shipwrecks.
	if settings.structures and is_treasure_chunk(cx, cz):
		_put_block(blocks, 8, h - 2, 8, I["chest"] | loot_raw(LOOT_TREASURE))
	# Phase 23: a sunken Tide Temple takes the whole chunk.
	if settings.structures and is_temple_chunk(cx, cz):
		_tide_temple(blocks, hts, h)
		return
	if b.category == "water" and h < SEA - 5 and rng.randf() < SHIPWRECK_CHANCE:
		_shipwreck(blocks, h, rng)
		return
	if b.category == "water" and h < SEA - 3 and rng.randf() < SUNKEN_RUIN_CHANCE:
		_sunken_ruin(blocks, hts, rng)
		return
	var flat := absi(hts[5 * 18 + 5] - hts[13 * 18 + 13]) <= 2 and absi(hts[5 * 18 + 13] - hts[13 * 18 + 5]) <= 2
	if b.has_feature("desert_wells") and h > SEA and flat and rng.randf() < 0.03:
		_desert_well(blocks, 8, h, 8)
	elif b.category in ["temperate", "cold", "hot"] and h > SEA and flat and rng.randf() < RUIN_CHANCE:
		_ruin(blocks, 8, h, 8, rng)
	if rng.randf() < 0.07:
		_mineshaft(blocks, rng.randi_range(18, 42), rng)
	if rng.randf() < 0.008:
		_vault(blocks, 8, rng.randi_range(14, 28), 8, rng)
	elif rng.randf() < DUNGEON_CHANCE and h > 30:
		_dungeon(blocks, 8, rng.randi_range(12, mini(40, h - 14)), 8, rng)


## Chance per chunk of an underground dungeon (about one per 25 chunks).
const DUNGEON_CHANCE := 0.04
## Chest raw state bit: "loot not handed out yet" (see Loot / ChestManager).
const LOOT_BIT := 1 << 16
## Phase 22: which loot table (state bits 1-2): dungeon, shipwreck, ruin, treasure.
const LOOT_KIND_SHIFT := 17
const LOOT_DUNGEON := 0
const LOOT_SHIPWRECK := 1
const LOOT_RUIN := 2
const LOOT_TREASURE := 3
const SHIPWRECK_CHANCE := 0.05
const RUIN_CHANCE := 0.02
## Buried treasure: at most one per 8x8-chunk cell.
const TREASURE_CELL := 8


static func loot_raw(kind: int) -> int:
	return LOOT_BIT | (kind << LOOT_KIND_SHIFT)


static func loot_kind(raw: int) -> int:
	return (raw >> LOOT_KIND_SHIFT) & 3


## The chunk holding a cell's buried treasure, or Vector2i.MAX for none.
func treasure_in_cell(tx: int, tz: int) -> Vector2i:
	var r := _rng(tx, tz, 91)
	if r.randf() > 0.6:
		return Vector2i.MAX
	var c := Vector2i(tx * TREASURE_CELL + r.randi_range(1, TREASURE_CELL - 2), tz * TREASURE_CELL + r.randi_range(1, TREASURE_CELL - 2))
	if not village_for_chunk(c.x, c.y).is_empty():
		return Vector2i.MAX
	return c


func is_treasure_chunk(cx: int, cz: int) -> bool:
	return treasure_in_cell(floori(float(cx) / TREASURE_CELL), floori(float(cz) / TREASURE_CELL)) == Vector2i(cx, cz)


## Block position of the nearest buried treasure chest, or Vector3i.MAX.
func nearest_treasure(wx: int, wz: int, max_cells: int = 6) -> Vector3i:
	if not settings.structures:
		return Vector3i.MAX
	var tx := floori(float(wx >> 4) / TREASURE_CELL)
	var tz := floori(float(wz >> 4) / TREASURE_CELL)
	var best := Vector3i.MAX
	var best_d := INF
	for r in max_cells + 1:
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := treasure_in_cell(tx + dx, tz + dz)
				if c == Vector2i.MAX:
					continue
				var x := c.x * 16 + 8
				var z := c.y * 16 + 8
				var d := Vector2(x - wx, z - wz).length()
				if d < best_d:
					best_d = d
					best = Vector3i(x, surface_height(x, z) - 2, z)
		# Anything in a later ring is at least r cells away.
		if best != Vector3i.MAX and best_d < r * TREASURE_CELL * 16:
			break
	return best


# ---------------------------------------------------------------- Phase 23

## Tide Temples: at most one per 10x10-chunk area, only where the sea is
## at least 12 deep; never in the same chunk as buried treasure.
const TEMPLE_CELL := 10
const TEMPLE_DEPTH := 12
const TEMPLE_HALF := 6
const SUNKEN_RUIN_CHANCE := 0.04


## The chunk holding a cell's temple, or Vector2i.MAX for none.
func temple_in_cell(tx: int, tz: int) -> Vector2i:
	var r := _rng(tx, tz, 93)
	if r.randf() > 0.7:
		return Vector2i.MAX
	var c := Vector2i(tx * TEMPLE_CELL + r.randi_range(1, TEMPLE_CELL - 2), tz * TEMPLE_CELL + r.randi_range(1, TEMPLE_CELL - 2))
	var wx := c.x * 16 + 8
	var wz := c.y * 16 + 8
	if surface_height(wx, wz) >= SEA - TEMPLE_DEPTH:
		return Vector2i.MAX
	var b := BiomeRegistry.get_biome(biome_at(wx, wz))
	if b == null or b.category != "water":
		return Vector2i.MAX
	if is_treasure_chunk(c.x, c.y) or not village_for_chunk(c.x, c.y).is_empty():
		return Vector2i.MAX
	return c


func is_temple_chunk(cx: int, cz: int) -> bool:
	return temple_in_cell(floori(float(cx) / TEMPLE_CELL), floori(float(cz) / TEMPLE_CELL)) == Vector2i(cx, cz)


## Floor-level centres (x, floor y + 1, z) of temples within `radius` blocks.
func temples_near(wx: int, wz: int, radius: float) -> Array:
	var out := []
	if not settings.structures:
		return out
	var tx := floori(float(wx >> 4) / TEMPLE_CELL)
	var tz := floori(float(wz >> 4) / TEMPLE_CELL)
	var reach := int(ceil(radius / (TEMPLE_CELL * 16.0))) + 1
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var c := temple_in_cell(tx + dx, tz + dz)
			if c == Vector2i.MAX:
				continue
			var x := c.x * 16 + 8
			var z := c.y * 16 + 8
			if Vector2(x - wx, z - wz).length() <= radius:
				out.append(Vector3i(x, surface_height(x, z) + 1, z))
	return out


## A stepped temple of Tidestone on the sea floor: a flooded hall with a
## door on each side, Tide Lanterns, and a small vault in the middle that
## holds a chest of riches. Its guards (Murkfangs) come with the spawner.
func _tide_temple(blocks: PackedInt32Array, hts: PackedInt32Array, h: int) -> void:
	var base := h + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([base, h, 23])
	var brick: int = I["tidestone_bricks"]
	var stone: int = I["tidestone"]
	var lantern: int = I["tide_lantern"]
	for dz in range(-TEMPLE_HALF, TEMPLE_HALF + 1):
		for dx in range(-TEMPLE_HALF, TEMPLE_HALF + 1):
			var x := 8 + dx
			var z := 8 + dz
			var ground := hts[(z + 1) * 18 + (x + 1)]
			# Foundations down to the floor, then a brick floor.
			for y in range(mini(ground, base - 1), base):
				_put_block(blocks, x, y, z, stone)
			_put_block(blocks, x, base, z, brick)
			var ring := maxi(absi(dx), absi(dz))
			# Flooded hall (sweeps away sea plants too).
			for y in range(base + 1, base + 6):
				_put_block(blocks, x, y, z, I["water"])
			if ring == TEMPLE_HALF:
				var door := (dx == 0 or dz == 0)
				for y in range(base + 1, base + 6):
					if door and y <= base + 2:
						continue
					_put_block(blocks, x, y, z, stone if rng.randf() < 0.3 else brick)
			# Stepped roof.
			for k in 4:
				if ring <= TEMPLE_HALF - k * 2:
					_put_block(blocks, x, base + 6 + k, z, brick)
			# Clear water above the roof edge where the sea floor was higher.
			for y in range(base + 6, ground + 1):
				var top := 3 - int(ceil(ring / 2.0)) + base + 6
				if y > top:
					_put_block(blocks, x, y, z, I["water"])
	_put_block(blocks, 8, base + 9, 8, lantern)
	# Lanterns in the hall corners.
	for c in [Vector2i(-5, -5), Vector2i(5, -5), Vector2i(-5, 5), Vector2i(5, 5)]:
		_put_block(blocks, 8 + c.x, base + 1, 8 + c.y, lantern)
		_put_block(blocks, 8 + c.x, base + 5, 8 + c.y, lantern)
	# The vault: a 5x5 room with one opening, the chest in the middle.
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			if maxi(absi(dx), absi(dz)) == 2 and not (dz == 2 and dx == 0):
				for y in range(base + 1, base + 4):
					_put_block(blocks, 8 + dx, y, 8 + dz, brick)
			if maxi(absi(dx), absi(dz)) <= 2:
				_put_block(blocks, 8 + dx, base + 4, 8 + dz, brick)
	_put_block(blocks, 8, base + 4, 8, lantern)  # lights the vault
	_put_block(blocks, 8, base + 1, 8, I["chest"] | loot_raw(LOOT_TREASURE))


## Broken Tidestone walls on a shallow sea floor, sometimes with a chest.
func _sunken_ruin(blocks: PackedInt32Array, hts: PackedInt32Array, rng: RandomNumberGenerator) -> void:
	var cx := rng.randi_range(5, 10)
	var cz := rng.randi_range(5, 10)
	var floor_y := hts[(cz + 1) * 18 + (cx + 1)]
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			var x := cx + dx
			var z := cz + dz
			_put_block(blocks, x, floor_y, z, I["tidestone"] if rng.randf() < 0.6 else I["mossy_cobblestone"])
			var edge := absi(dx) == 3 or absi(dz) == 3
			var top := floor_y + (rng.randi_range(0, 3) if edge else 0)
			for y in range(floor_y + 1, floor_y + 4):
				if y >= SEA:
					break
				if y <= top:
					_put_block(blocks, x, y, z, I["tidestone_bricks"] if rng.randf() < 0.7 else I["tidestone"])
				else:
					_put_block(blocks, x, y, z, I["water"])
	if rng.randf() < 0.5:
		_put_block(blocks, cx - 2, floor_y + 1, cz + 2, I["chest"] | loot_raw(LOOT_RUIN))
	if rng.randf() < 0.5:
		_put_block(blocks, cx + 2, floor_y + 1, cz - 2, I["tide_lantern"])


## A wrecked wooden ship on the sea floor, flooded, with a chest or two
## (one always holds a Treasure Map).
func _shipwreck(blocks: PackedInt32Array, h: int, rng: RandomNumberGenerator) -> void:
	var along_x := rng.randf() < 0.5
	var plank: int = I["oak_planks"] if rng.randf() < 0.6 else I["spruce_planks"]
	var log: int = I["oak_log"] if plank == I["oak_planks"] else I["spruce_log"]
	var base := h + 1
	var tilt := rng.randi_range(0, 1)  # the stern sits a little lower in the mud
	# Sea plants where the hull lies are swept away first.
	for u in range(0, 15):
		for v in range(-3, 4):
			for y in range(base - 1, SEA):
				var x := u + 1 if along_x else 8 + v
				var z := 8 + v if along_x else u + 1
				if x < 0 or x > 15 or z < 0 or z > 15:
					continue
				var i := x | (z << 4) | (y << 8)
				if blocks[i] == I["brinegrass"] or blocks[i] == I["tidewrack"] or blocks[i] == I["glowpolyp"]:
					blocks[i] = I["water"]
	for u in range(1, 14):
		var half := 2 if (u > 2 and u < 12) else 1
		var y0 := base - (tilt if u < 5 else 0)
		for v in range(-half, half + 1):
			var side := absi(v) == half
			var cells := [y0] if not side else [y0, y0 + 1, y0 + 2]
			for y in cells:
				if rng.randf() < 0.18:
					continue  # broken planks
				_ship_put(blocks, along_x, u, v, y, plank)
			if not side:
				# Flooded inside.
				for y in range(y0 + 1, y0 + 3):
					_ship_put(blocks, along_x, u, v, y, I["water"])
				if (u < 4 or u > 10) and rng.randf() < 0.75:
					_ship_put(blocks, along_x, u, v, y0 + 3, plank)  # bits of deck fore and aft
	# Mast (often snapped off).
	var mast_h := rng.randi_range(2, 7)
	for y in range(base, base + mast_h):
		if y < SEA:
			_ship_put(blocks, along_x, 7, 0, y, log)
	# Chests: one at the stern with the map, sometimes one at the bow.
	_ship_put(blocks, along_x, 3, 0, base + 1 - tilt, I["chest"] | loot_raw(LOOT_SHIPWRECK))
	if rng.randf() < 0.5:
		_ship_put(blocks, along_x, 11, 0, base + 1, I["chest"] | loot_raw(LOOT_SHIPWRECK))


func _ship_put(blocks: PackedInt32Array, along_x: bool, u: int, v: int, y: int, id: int) -> void:
	if along_x:
		_put_block(blocks, u + 1, y, 8 + v, id)
	else:
		_put_block(blocks, 8 + v, y, u + 1, id)


## A dark mossy room with one or two loot chests (filled when first opened).
func _dungeon(blocks: PackedInt32Array, cx: int, y: int, cz: int, rng: RandomNumberGenerator) -> void:
	for dy in range(0, 6):
		for dz in range(-4, 5):
			for dx in range(-4, 5):
				var shell := dy == 0 or dy == 5 or absi(dx) == 4 or absi(dz) == 4
				var id: int = I["air"]
				if shell:
					id = I["mossy_cobblestone"] if rng.randf() < 0.45 else I["cobblestone"]
				_put_block(blocks, cx + dx, y + dy, cz + dz, id)
	for c in [Vector2i(-3, -3), Vector2i(3, -3), Vector2i(-3, 3), Vector2i(3, 3)]:
		if rng.randf() < 0.6:
			_put_block(blocks, cx + c.x, y + 4, cz + c.y, I["cobweb"])
	_put_block(blocks, cx, y + 1, cz - 3, I["chest"] | LOOT_BIT)
	if rng.randf() < 0.5:
		_put_block(blocks, cx, y + 1, cz + 3, I["chest"] | LOOT_BIT)
	# Doorways so the room joins caves around it.
	for d in [Vector2i(4, 0), Vector2i(-4, 0)]:
		if rng.randf() < 0.7:
			_put_block(blocks, cx + d.x, y + 1, cz + d.y, I["air"])
			_put_block(blocks, cx + d.x, y + 2, cz + d.y, I["air"])


func _put_block(blocks: PackedInt32Array, x: int, y: int, z: int, id: int) -> void:
	if x < 0 or x > 15 or z < 0 or z > 15 or y < 1 or y >= VC.WORLD_HEIGHT:
		return
	blocks[x | (z << 4) | (y << 8)] = id


func _desert_well(blocks: PackedInt32Array, cx: int, h: int, cz: int) -> void:
	var ss: int = I["sandstone"]
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			_put_block(blocks, cx + dx, h, cz + dz, ss)
			if absi(dx) == 2 or absi(dz) == 2:
				_put_block(blocks, cx + dx, h + 1, cz + dz, ss)
			else:
				_put_block(blocks, cx + dx, h + 1, cz + dz, I["air"])
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			_put_block(blocks, cx + dx, h, cz + dz, ss)
			_put_block(blocks, cx + dx, h - 1, cz + dz, ss)
	_put_block(blocks, cx, h, cz, I["water"])
	_put_block(blocks, cx, h - 1, cz, I["water"])
	for c in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		for y in range(h + 1, h + 4):
			_put_block(blocks, cx + c.x, y, cz + c.y, ss)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			_put_block(blocks, cx + dx, h + 4, cz + dz, ss)


func _ruin(blocks: PackedInt32Array, cx: int, h: int, cz: int, rng: RandomNumberGenerator) -> void:
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			var edge := absi(dx) == 3 or absi(dz) == 3
			_put_block(blocks, cx + dx, h, cz + dz, I["mossy_cobblestone"] if rng.randf() < 0.5 else I["cobblestone"])
			if edge:
				var wall_h := rng.randi_range(0, 3)
				for y in range(h + 1, h + 1 + wall_h):
					_put_block(blocks, cx + dx, y, cz + dz, I["mossy_cobblestone"] if rng.randf() < 0.4 else I["stone_bricks"])
			else:
				for y in range(h + 1, h + 4):
					_put_block(blocks, cx + dx, y, cz + dz, I["air"])
	_put_block(blocks, cx, h + 1, cz, I["glowstone_lamp"])
	# Phase 22: often a forgotten chest in a corner.
	if rng.randf() < 0.6:
		_put_block(blocks, cx + 2, h + 1, cz - 2, I["chest"] | loot_raw(LOOT_RUIN))


func _mineshaft(blocks: PackedInt32Array, y: int, rng: RandomNumberGenerator) -> void:
	var along_x := rng.randf() < 0.5
	var off := rng.randi_range(4, 11)
	for t in 16:
		var x := t if along_x else off
		var z := off if along_x else t
		for w in range(-1, 2):
			for dy in range(0, 3):
				var xx := x + (0 if along_x else w)
				var zz := z + (w if along_x else 0)
				var i := xx | (zz << 4) | ((y + dy) << 8)
				if blocks[i] == I["water"] or blocks[i] == I["lava"]:
					continue
				blocks[i] = I["air"]
			var fx := x + (0 if along_x else w)
			var fz := z + (w if along_x else 0)
			_put_block(blocks, fx, y - 1, fz, I["oak_planks"])
		if t % 4 == 1:
			for dy in range(0, 3):
				_put_block(blocks, x + (0 if along_x else -1), y + dy, z + (-1 if along_x else 0), I["oak_log"] if dy < 2 else I["oak_planks"])
				_put_block(blocks, x + (0 if along_x else 1), y + dy, z + (1 if along_x else 0), I["oak_log"] if dy < 2 else I["oak_planks"])
			_put_block(blocks, x, y + 2, z, I["oak_planks"])
		elif rng.randf() < 0.12:
			_put_block(blocks, x + (0 if along_x else 1), y + 2, z + (1 if along_x else 0), I["cobweb"])


func _vault(blocks: PackedInt32Array, cx: int, y: int, cz: int, rng: RandomNumberGenerator) -> void:
	for dy in range(0, 6):
		for dz in range(-4, 5):
			for dx in range(-4, 5):
				var shell := dy == 0 or dy == 5 or absi(dx) == 4 or absi(dz) == 4
				var id: int = I["air"]
				if shell:
					id = I["mossy_cobblestone"] if rng.randf() < 0.3 else I["stone_bricks"]
				_put_block(blocks, cx + dx, y + dy, cz + dz, id)
	_put_block(blocks, cx, y + 4, cz, I["glowstone_lamp"])
	# The treasure: a small cluster of valuable ore blocks on a plinth.
	_put_block(blocks, cx, y + 1, cz, I["stone_bricks"])
	_put_block(blocks, cx, y + 2, cz, I["diamond_ore"])
	_put_block(blocks, cx + 1, y + 1, cz, I["gold_ore"])
	_put_block(blocks, cx - 1, y + 1, cz, I["emerald_ore"])


# ================================================================== villages
## Villages sit in cells of 6x6 chunks. A village covers 3x3 chunks: gravel
## roads along every chunk's middle lines, and houses, farms, a smithy and a
## scholar's hut in the quarters between the roads, a well in the middle.

const VILLAGE_CELL := 6


## The village in a cell: {"center": Vector2i chunk, "kind": wood} or {}.
func village_in_cell(vx: int, vz: int) -> Dictionary:
	var r := _rng(vx, vz, 77)
	if r.randf() > 0.45:
		return {}
	var c := Vector2i(vx * VILLAGE_CELL + r.randi_range(1, VILLAGE_CELL - 2), vz * VILLAGE_CELL + r.randi_range(1, VILLAGE_CELL - 2))
	var lo := 9999
	var hi := -9999
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var col := climate.column((c.x + dx) * 16 + 8, (c.y + dz) * 16 + 8)
			var bb := BiomeRegistry.get_biome(col.y)
			if bb == null or not (bb.key in ["plains", "flower_forest", "savanna", "birch_forest", "forest", "snowy_plains", "taiga", "cherry_blossom"]):
				return {}
			lo = mini(lo, col.x)
			hi = maxi(hi, col.x)
	if lo <= SEA or hi - lo > 7 or hi > SEA + 40:
		return {}
	var cb := BiomeRegistry.get_biome(climate.column(c.x * 16 + 8, c.y * 16 + 8).y)
	var wood := "oak"
	if cb.key == "savanna":
		wood = "acacia"
	elif cb.category == "cold":
		wood = "spruce"
	elif cb.key == "birch_forest":
		wood = "birch"
	return {"center": c, "wood": wood, "cell": Vector2i(vx, vz)}


func village_for_chunk(cx: int, cz: int) -> Dictionary:
	if not settings.structures:
		return {}
	var v := village_in_cell(floori(float(cx) / VILLAGE_CELL), floori(float(cz) / VILLAGE_CELL))
	if v.is_empty():
		return v
	var c: Vector2i = v["center"]
	if absi(cx - c.x) > 1 or absi(cz - c.y) > 1:
		return {}
	return v


## The nearest village centre (block x/z of its well) at least `min_dist`
## blocks from (wx, wz), searching up to `max_cells` village cells out
## (6 chunks each). Vector2i.MAX when none is found.
func nearest_village(wx: int, wz: int, min_dist: float = 0.0, max_cells: int = 24) -> Vector2i:
	var vx := floori(float(wx >> 4) / VILLAGE_CELL)
	var vz := floori(float(wz >> 4) / VILLAGE_CELL)
	var best := Vector2i.MAX
	var best_d := INF
	for r in range(0, max_cells + 1):
		# A ring r cells out can't hold anything nearer than (r - 1) cells.
		if best != Vector2i.MAX and float(r - 1) * VILLAGE_CELL * 16.0 > best_d:
			break
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var v := village_in_cell(vx + dx, vz + dz)
				if v.is_empty():
					continue
				var c: Vector2i = v["center"]
				var at := Vector2i(c.x * 16 + 8, c.y * 16 + 8)
				var d := Vector2(at.x - wx, at.y - wz).length()
				if d >= min_dist and d < best_d:
					best_d = d
					best = at
	return best


## Villages whose centre is within `radius` blocks of (wx, wz).
func villages_near(wx: int, wz: int, radius: float) -> Array:
	var out := []
	var vx := floori(float(wx >> 4) / VILLAGE_CELL)
	var vz := floori(float(wz >> 4) / VILLAGE_CELL)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var v := village_in_cell(vx + dx, vz + dz)
			if v.is_empty():
				continue
			var c: Vector2i = v["center"]
			if Vector2(c.x * 16 + 8 - wx, c.y * 16 + 8 - wz).length() <= radius:
				out.append(v)
	return out


## What stands in each quarter of a village chunk: [quarter, kind]. Quarters:
## 0 = (-x,-z), 1 = (+x,-z), 2 = (-x,+z), 3 = (+x,+z) of the chunk's roads.
func village_plots(v: Dictionary, cx: int, cz: int) -> Array:
	var c: Vector2i = v["center"]
	var dx := cx - c.x
	var dz := cz - c.y
	if dx == 0 and dz == 0:
		return [[0, "well"], [3, "house"]]
	var r := _rng(cx, cz, 78)
	var kinds := ["house", "house", "farm", "house", "farm", "smithy", "scholar", "house"]
	var idx := (dz + 1) * 3 + (dx + 1)
	if idx > 4:
		idx -= 1
	var k1: String = kinds[idx]
	var out := [[r.randi_range(0, 3), k1]]
	if r.randf() < 0.6:
		var q2: int = 3 - int(out[0][0])
		out.append([q2, "farm" if k1 != "farm" and r.randf() < 0.5 else "house"])
	return out


func _village_chunk(blocks: PackedInt32Array, cx: int, cz: int, hts: PackedInt32Array, v: Dictionary, rng: RandomNumberGenerator) -> void:
	var wood: String = v["wood"]
	var planks: int = BlockRegistry.id_of(wood + "_planks")
	var log_id: int = BlockRegistry.id_of(wood + "_log")
	var door: int = BlockRegistry.id_of(wood + "_door")
	if planks <= 0:
		planks = I["oak_planks"]
	if log_id <= 0:
		log_id = I["oak_log"]
	if door <= 0:
		door = I["oak_door"]
	# Roads on the middle lines, following the ground.
	for t in 16:
		for w in [7, 8]:
			for p in [Vector2i(t, w), Vector2i(w, t)]:
				var hh := hts[(p.y + 1) * 18 + p.x + 1]
				if hh <= SEA:
					continue
				_put_block(blocks, p.x, hh, p.y, I["gravel"])
				for y in range(hh + 1, hh + 4):
					_put_block(blocks, p.x, y, p.y, I["air"])
	for plot in village_plots(v, cx, cz):
		var q: int = plot[0]
		var ox := 1 if (q & 1) == 0 else 10
		var oz := 1 if (q & 2) == 0 else 10
		var gh := hts[(oz + 3) * 18 + ox + 3]
		_flatten(blocks, ox, oz, 6, 6, gh)
		# The side facing the roads (doors and paths go there).
		var face_x := (q & 1) == 0   # road is at +x of this quarter
		match String(plot[1]):
			"well":
				_village_well(blocks, ox + 1, gh, oz + 1)
			"farm":
				_village_farm(blocks, ox, gh, oz, log_id, rng)
			_:
				_village_house(blocks, ox, gh, oz, q, String(plot[1]), planks, log_id, door, rng)
		# Lamp post at the road corner.
		var lx := 6 if (q & 1) == 0 else 9
		var lz := 6 if (q & 2) == 0 else 9
		if rng.randf() < 0.5 or plot[1] == "well":
			for y in range(gh + 1, gh + 3):
				_put_block(blocks, lx, y, lz, I["oak_fence"])
			_put_block(blocks, lx, gh + 3, lz, I["glowstone_lamp"])


func _flatten(blocks: PackedInt32Array, ox: int, oz: int, w: int, d: int, gh: int) -> void:
	for z in range(oz, oz + d):
		for x in range(ox, ox + w):
			for y in range(gh - 4, gh):
				var i := x | (z << 4) | (y << 8)
				if y > 0 and (blocks[i] == I["air"] or blocks[i] == I["water"]):
					blocks[i] = I["dirt"]
			_put_block(blocks, x, gh, z, I["grass"])
			for y in range(gh + 1, gh + 9):
				_put_block(blocks, x, y, z, I["air"])


func _village_well(blocks: PackedInt32Array, ox: int, gh: int, oz: int) -> void:
	for z in range(oz, oz + 4):
		for x in range(ox, ox + 4):
			var edge := x == ox or x == ox + 3 or z == oz or z == oz + 3
			_put_block(blocks, x, gh, z, I["cobblestone"] if edge else I["water"])
			_put_block(blocks, x, gh - 1, z, I["cobblestone"] if edge else I["water"])
			_put_block(blocks, x, gh - 2, z, I["cobblestone"])
			if edge:
				_put_block(blocks, x, gh + 1, z, I["cobblestone"])
	for c in [Vector2i(ox, oz), Vector2i(ox + 3, oz), Vector2i(ox, oz + 3), Vector2i(ox + 3, oz + 3)]:
		for y in range(gh + 2, gh + 4):
			_put_block(blocks, c.x, y, c.y, I["oak_fence"])
	for z in range(oz, oz + 4):
		for x in range(ox, ox + 4):
			_put_block(blocks, x, gh + 4, z, I["oak_slab"])


func _village_farm(blocks: PackedInt32Array, ox: int, gh: int, oz: int, log_id: int, rng: RandomNumberGenerator) -> void:
	var crops := [I["sungrain_3"], I["sungrain_2"], I["sweetroot_2"]]
	var crop: int = crops[rng.randi_range(0, crops.size() - 1)]
	for z in range(oz, oz + 6):
		for x in range(ox, ox + 6):
			var edge := x == ox or x == ox + 5 or z == oz or z == oz + 5
			if edge:
				_put_block(blocks, x, gh, z, log_id)
			elif z == oz + 3 and x > ox and x < ox + 5:
				_put_block(blocks, x, gh, z, I["water"])
			else:
				_put_block(blocks, x, gh, z, I["tilled_soil"])
				_put_block(blocks, x, gh + 1, z, crop if rng.randf() < 0.85 else I["sungrain_2"])


func _village_house(blocks: PackedInt32Array, ox: int, gh: int, oz: int, q: int, kind: String, planks: int, log_id: int, door: int, rng: RandomNumberGenerator) -> void:
	var w := 6
	var d := 6
	var height := 4
	for z in range(oz, oz + d):
		for x in range(ox, ox + w):
			var ex := x == ox or x == ox + w - 1
			var ez := z == oz or z == oz + d - 1
			_put_block(blocks, x, gh, z, I["cobblestone"])
			for y in range(gh + 1, gh + height):
				var id: int = I["air"]
				if ex and ez:
					id = log_id
				elif ex or ez:
					id = planks
					if y == gh + 2 and ((ex and (z == oz + 2 or z == oz + 3)) or (ez and (x == ox + 2 or x == ox + 3))):
						id = I["glass"]
				_put_block(blocks, x, y, z, id)
			_put_block(blocks, x, gh + height, z, planks if not (ex or ez) else log_id)
			_put_block(blocks, x, gh + height + 1, z, I["oak_slab"] if (ex or ez) else planks)
	# Door on the wall facing the nearest road (state: facing | upper bit).
	var dx: int
	var dz: int
	var st: int
	if (q & 1) == 0:
		dx = ox + w - 1
		dz = oz + 2
		st = 3
	else:
		dx = ox
		dz = oz + 3
		st = 1
	_put_block(blocks, dx, gh + 1, dz, door | (st << 16))
	_put_block(blocks, dx, gh + 2, dz, door | ((st | 8) << 16))
	# Inside: a bed, a torch and the trade's work block.
	_put_block(blocks, ox + 1 if (q & 1) == 1 else ox + 4, gh + 3, oz + 1, I["torch"])
	_put_block(blocks, ox + 2, gh + 1, oz + 4, I["bed"])
	match kind:
		"smithy":
			_put_block(blocks, ox + 1, gh + 1, oz + 1, I["furnace"])
			_put_block(blocks, ox + 3, gh + 1, oz + 1, I["anvil"])
		"scholar":
			_put_block(blocks, ox + 1, gh + 1, oz + 1, I["brewing_stand"])
			_put_block(blocks, ox + 3, gh + 1, oz + 1, I["glowstone_lamp"])
