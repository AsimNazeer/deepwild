class_name TerrainGenerator
extends RefCounted
## Deterministic chunk generator. One instance is created per worker task so
## noise objects are never shared between threads.
##
## Phase 2 scope: rolling hills, mountains, oceans/beaches, deepstone layer,
## depth-based ore veins and three tree species. Phase 3 replaces the height
## function with the climate/biome pipeline and adds caves; the public API
## (generate / surface_height) stays the same.

enum WorldType { DEFAULT, FLAT, EMPTY }

var world_seed: int
var world_type: int = WorldType.DEFAULT

var _n_cont := FastNoiseLite.new()
var _n_hill := FastNoiseLite.new()
var _n_mount := FastNoiseLite.new()
var _n_forest := FastNoiseLite.new()
var _n_temp := FastNoiseLite.new()

# Cached ids (looked up once per generator).
var AIR: int
var STONE: int
var DEEPSTONE: int
var DIRT: int
var GRASS: int
var SAND: int
var GRAVEL: int
var CLAY: int
var BEDROCK: int
var WATER: int
var SNOW: int
var trees: Array = []
var ores: Array = []


func _init(p_seed: int, p_type: int = WorldType.DEFAULT) -> void:
	world_seed = p_seed
	world_type = p_type
	_setup_noise(_n_cont, 1, 0.0022, 4)
	_setup_noise(_n_hill, 2, 0.011, 4)
	_setup_noise(_n_mount, 3, 0.0045, 3)
	_n_mount.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_setup_noise(_n_forest, 4, 0.008, 2)
	_setup_noise(_n_temp, 5, 0.0015, 2)
	AIR = BlockRegistry.id_of("air")
	STONE = BlockRegistry.id_of("stone")
	DEEPSTONE = BlockRegistry.id_of("deepstone")
	DIRT = BlockRegistry.id_of("dirt")
	GRASS = BlockRegistry.id_of("grass")
	SAND = BlockRegistry.id_of("sand")
	GRAVEL = BlockRegistry.id_of("gravel")
	CLAY = BlockRegistry.id_of("clay")
	BEDROCK = BlockRegistry.id_of("bedrock")
	WATER = BlockRegistry.id_of("water")
	SNOW = BlockRegistry.id_of("snow")
	trees = [
		[BlockRegistry.id_of("oak_log"), BlockRegistry.id_of("oak_leaves")],
		[BlockRegistry.id_of("birch_log"), BlockRegistry.id_of("birch_leaves")],
		[BlockRegistry.id_of("spruce_log"), BlockRegistry.id_of("spruce_leaves")],
	]
	# [stone_id, deep_id, attempts per chunk, min_y, max_y, vein size]
	ores = [
		_ore("coal_ore", "coal_ore", 20, 5, 128, 12),
		_ore("copper_ore", "copper_ore", 10, 20, 96, 9),
		_ore("iron_ore", "deep_iron_ore", 16, 3, 72, 8),
		_ore("gold_ore", "deep_gold_ore", 4, 3, 32, 7),
		_ore("lapis_ore", "lapis_ore", 3, 3, 32, 6),
		_ore("glowdust_ore", "glowdust_ore", 6, 3, 16, 7),
		_ore("diamond_ore", "deep_diamond_ore", 2, 2, 16, 6),
	]


func _ore(k: String, deep: String, attempts: int, y0: int, y1: int, size: int) -> Array:
	return [BlockRegistry.id_of(k), BlockRegistry.id_of(deep), attempts, y0, y1, size]


func _setup_noise(n: FastNoiseLite, salt: int, freq: float, octaves: int) -> void:
	n.seed = hash(str(world_seed) + ":" + str(salt))
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves


## Terrain surface height (highest solid y) at a world column.
func surface_height(wx: int, wz: int) -> int:
	if world_type == WorldType.FLAT:
		return 4
	if world_type == WorldType.EMPTY:
		return -1
	var c := _n_cont.get_noise_2d(wx, wz)
	var h := _n_hill.get_noise_2d(wx, wz)
	var m := _n_mount.get_noise_2d(wx, wz)
	var base := VC.SEA_LEVEL + 5.0 + c * 30.0
	var hills := h * (7.0 + maxf(c, 0.0) * 12.0)
	var mount := maxf(0.0, m - 0.3) * 95.0 * clampf(c + 0.6, 0.0, 1.0)
	return clampi(int(base + hills + mount), 6, VC.WORLD_HEIGHT - 40)


func _chunk_rng(cx: int, cz: int, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, cx, cz, salt])
	return rng


## Common generator API: [blocks, biomes]. Legacy worlds have no biome map.
func generate_column(cx: int, cz: int) -> Array:
	return [generate(cx, cz), PackedByteArray()]


func biome_map(_cx: int, _cz: int) -> PackedByteArray:
	return PackedByteArray()


func generate(cx: int, cz: int) -> PackedInt32Array:
	var blocks := PackedInt32Array()
	blocks.resize(VC.COLUMN_VOLUME)
	match world_type:
		WorldType.EMPTY:
			if cx == 0 and cz == 0:
				# A single platform so the player has somewhere to stand.
				for z in range(6, 10):
					for x in range(6, 10):
						blocks[VC.index(x, 63, z)] = STONE
			return blocks
		WorldType.FLAT:
			for z in 16:
				for x in 16:
					blocks[VC.index(x, 0, z)] = BEDROCK
					blocks[VC.index(x, 1, z)] = DIRT
					blocks[VC.index(x, 2, z)] = DIRT
					blocks[VC.index(x, 3, z)] = DIRT
					blocks[VC.index(x, 4, z)] = GRASS
			return blocks
	var bx := cx * 16
	var bz := cz * 16
	var rng := _chunk_rng(cx, cz, 0)
	for z in 16:
		for x in 16:
			var wx := bx + x
			var wz := bz + z
			var h := surface_height(wx, wz)
			var deep_line := 14 + int(_n_hill.get_noise_2d(wx * 3.0, wz * 3.0) * 4.0)
			var col := x | (z << 4)
			blocks[col] = BEDROCK
			for y in range(1, 4):
				blocks[col | (y << 8)] = BEDROCK if rng.randf() < 0.6 - y * 0.15 else DEEPSTONE
			var stone_top := h - 4
			for y in range(4, mini(stone_top + 1, deep_line)):
				blocks[col | (y << 8)] = DEEPSTONE
			for y in range(maxi(4, deep_line), stone_top + 1):
				blocks[col | (y << 8)] = STONE
			var top_block := GRASS
			var filler := DIRT
			if h < VC.SEA_LEVEL - 1:
				filler = SAND if h > VC.SEA_LEVEL - 6 else GRAVEL
				top_block = filler
				if h < VC.SEA_LEVEL - 8 and rng.randf() < 0.05:
					top_block = CLAY
			elif h <= VC.SEA_LEVEL + 1:
				filler = SAND
				top_block = SAND
			elif h > 150:
				filler = STONE
				top_block = SNOW
			elif h > 125:
				filler = STONE
				top_block = STONE
			for y in range(maxi(stone_top + 1, 4), h):
				blocks[col | (y << 8)] = filler
			if h >= 4:
				blocks[col | (h << 8)] = top_block
			for y in range(h + 1, VC.SEA_LEVEL + 1):
				blocks[col | (y << 8)] = WATER
	_place_ores(blocks, cx, cz)
	_place_trees(blocks, cx, cz)
	return blocks


func _place_ores(blocks: PackedInt32Array, cx: int, cz: int) -> void:
	var rng := _chunk_rng(cx, cz, 1)
	for o in ores:
		var stone_id: int = o[0]
		var deep_id: int = o[1]
		for a in int(o[2]):
			var x := rng.randi_range(0, 15)
			var z := rng.randi_range(0, 15)
			var y := rng.randi_range(int(o[3]), int(o[4]))
			for k in int(o[5]):
				if x >= 0 and x < 16 and z >= 0 and z < 16 and y > 0 and y < VC.WORLD_HEIGHT:
					var i := VC.index(x, y, z)
					var cur := blocks[i]
					if cur == STONE:
						blocks[i] = stone_id
					elif cur == DEEPSTONE:
						blocks[i] = deep_id
				match rng.randi_range(0, 5):
					0: x += 1
					1: x -= 1
					2: y += 1
					3: y -= 1
					4: z += 1
					_: z -= 1


## Trees may straddle chunk borders: every chunk re-derives the trees of its
## 8 neighbours (deterministically) and writes only the blocks inside itself.
func _place_trees(blocks: PackedInt32Array, cx: int, cz: int) -> void:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var ncx := cx + dx
			var ncz := cz + dz
			var rng := _chunk_rng(ncx, ncz, 2)
			var density := _n_forest.get_noise_2d(ncx * 16 + 8, ncz * 16 + 8)
			var count := 0
			if density > 0.25:
				count = 5
			elif density > 0.0:
				count = 2
			elif density > -0.3:
				count = 1 if rng.randf() < 0.5 else 0
			for t in count:
				var lx := rng.randi_range(2, 13)
				var lz := rng.randi_range(2, 13)
				var trunk_h := rng.randi_range(4, 6)
				var wx := ncx * 16 + lx
				var wz := ncz * 16 + lz
				var h := surface_height(wx, wz)
				if h <= VC.SEA_LEVEL + 1 or h > 125:
					continue
				var temp := _n_temp.get_noise_2d(wx, wz)
				var species := 0
				if temp < -0.2:
					species = 2
				elif rng.randf() < 0.3:
					species = 1
				_write_tree(blocks, wx - cx * 16, h + 1, wz - cz * 16, trunk_h, species)


func _write_tree(blocks: PackedInt32Array, x: int, y0: int, z: int, trunk_h: int, species: int) -> void:
	var log_id: int = trees[species][0]
	var leaf_id: int = trees[species][1]
	var top := y0 + trunk_h
	if top + 2 >= VC.WORLD_HEIGHT:
		return
	if species == 2:
		# Conical spruce.
		top += 2
		for y in range(y0 + 2, top + 2):
			var r := clampi(int((top + 1 - y) / 2.0), 0, 3)
			if y == top + 1:
				r = 0
			_leaf_disc(blocks, x, y, z, r, leaf_id, false)
	else:
		for y in range(top - 3, top - 1):
			_leaf_disc(blocks, x, y, z, 2, leaf_id, true)
		for y in range(top - 1, top + 1):
			_leaf_disc(blocks, x, y, z, 1, leaf_id, y == top)
	for y in range(y0, top):
		_set_local(blocks, x, y, z, log_id, true)
	# Dirt under the trunk so trees never float on grass-less ground.
	_set_local(blocks, x, y0 - 1, z, DIRT, true)


func _leaf_disc(blocks: PackedInt32Array, cx: int, y: int, cz: int, r: int, leaf_id: int, trim_corners: bool) -> void:
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if trim_corners and r > 0 and absi(dx) == r and absi(dz) == r:
				continue
			_set_local(blocks, cx + dx, y, cz + dz, leaf_id, false)


func _set_local(blocks: PackedInt32Array, x: int, y: int, z: int, id: int, force: bool) -> void:
	if x < 0 or x > 15 or z < 0 or z > 15 or y < 0 or y >= VC.WORLD_HEIGHT:
		return
	var i := VC.index(x, y, z)
	if force or blocks[i] == AIR:
		blocks[i] = id
