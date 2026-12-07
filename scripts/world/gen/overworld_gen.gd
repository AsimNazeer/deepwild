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
			"tall_grass", "fern", "dead_bush", "red_mushroom", "brown_mushroom"]:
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
	var flat := absi(hts[5 * 18 + 5] - hts[13 * 18 + 13]) <= 2 and absi(hts[5 * 18 + 13] - hts[13 * 18 + 5]) <= 2
	if b.has_feature("desert_wells") and h > SEA and flat and rng.randf() < 0.03:
		_desert_well(blocks, 8, h, 8)
	elif b.category in ["temperate", "cold"] and h > SEA and flat and rng.randf() < 0.015:
		_ruin(blocks, 8, h, 8, rng)
	if rng.randf() < 0.07:
		_mineshaft(blocks, rng.randi_range(18, 42), rng)
	if rng.randf() < 0.008:
		_vault(blocks, 8, rng.randi_range(14, 28), 8, rng)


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
