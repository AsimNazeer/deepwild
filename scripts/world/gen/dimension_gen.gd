class_name DimensionGen
extends RefCounted
## Generators for the three other dimensions:
##   emberdeep     a scorching underworld of cinderstone caverns over a lava sea
##   skylands      floating islands above a cloud layer
##   hollow_reach  a dark void with a great pale island ringed by crystal pillars
## generate_column(cx, cz) -> [blocks, biomes] (biomes empty: no tinting).

const EMBER_LAVA_Y := 31
const EMBER_CEIL := 124
const SKY_CENTER := 96
const HOLLOW_Y := 64
const HOLLOW_RADIUS := 96.0

var world_seed := 0
var dimension := "emberdeep"
var tb: TreeBuilder
var _n := FastNoiseLite.new()
var _n2 := FastNoiseLite.new()
var _patch := FastNoiseLite.new()
var I := {}


func _init(p_seed: int, p_dimension: String) -> void:
	world_seed = p_seed
	dimension = p_dimension
	tb = TreeBuilder.new()
	_setup(_n, 51, 0.022 if dimension == "emberdeep" else 0.018, 3)
	_setup(_n2, 52, 0.006, 2)
	_setup(_patch, 53, 0.06, 2)
	for k in ["air", "bedrock", "lava", "cinderstone", "ashsand", "basalt", "magma", "ember_quartz_ore",
			"glowdust_ember_ore", "abyssal_debris", "ember_lantern", "dark_bricks", "skystone", "sky_grass", "dirt",
			"cloud", "skyshard_ore", "tall_grass", "pale_stone", "void_crystal", "obsidian", "gravel"]:
		I[k] = BlockRegistry.id_of(k)


func _setup(n: FastNoiseLite, salt: int, freq: float, octaves: int) -> void:
	n.seed = hash(str(world_seed) + "~" + dimension + str(salt))
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves


func _rng(cx: int, cz: int, salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([world_seed, dimension, cx, cz, salt])
	return r


func generate_column(cx: int, cz: int) -> Array:
	var blocks := PackedInt32Array()
	blocks.resize(VC.COLUMN_VOLUME)
	match dimension:
		"emberdeep": _emberdeep(blocks, cx, cz)
		"skylands": _skylands(blocks, cx, cz)
		_: _hollow(blocks, cx, cz)
	return [blocks, PackedByteArray()]


func biome_map(_cx: int, _cz: int) -> PackedByteArray:
	return PackedByteArray()


## Approximate standing height for spawning (-1 when none).
func surface_height(wx: int, wz: int) -> int:
	var cx := wx >> 4
	var cz := wz >> 4
	var blocks: PackedInt32Array = generate_column(cx, cz)[0]
	var x := wx & 15
	var z := wz & 15
	var start := EMBER_CEIL - 8 if dimension == "emberdeep" else VC.WORLD_HEIGHT - 2
	for y in range(start, 0, -1):
		var id := blocks[x | (z << 4) | (y << 8)] & 0xFFFF
		if id != 0 and BlockRegistry.solid_tbl[id] == 1:
			if blocks[x | (z << 4) | ((y + 1) << 8)] == 0 and blocks[x | (z << 4) | ((y + 2) << 8)] == 0:
				return y
	return -1


# ------------------------------------------------------------------ emberdeep

func _emberdeep(blocks: PackedInt32Array, cx: int, cz: int) -> void:
	var rng := _rng(cx, cz, 0)
	var bx := cx * 16
	var bz := cz * 16
	var cs: int = I["cinderstone"]
	for z in 16:
		for x in 16:
			var wx := bx + x
			var wz := bz + z
			var col := x | (z << 4)
			var big := _n2.get_noise_2d(wx, wz)
			for y in range(0, EMBER_CEIL + 4):
				var i := col | (y << 8)
				if y <= 2 or y >= EMBER_CEIL + 1:
					blocks[i] = I["bedrock"] if (y == 0 or y == EMBER_CEIL + 3 or rng.randf() < 0.5) else cs
					continue
				var d := _n.get_noise_3d(wx, y * 1.4, wz) + big * 0.25
				# Solid near the floor and ceiling, open caverns between.
				d += maxf(0.0, (24.0 - y) / 18.0) + maxf(0.0, (y - 100.0) / 22.0)
				if d > 0.3:
					blocks[i] = cs
				elif y <= EMBER_LAVA_Y:
					blocks[i] = I["lava"]
	# Surface dressing: ash on floors, basalt by the lava sea, hanging lanterns.
	for z in 16:
		for x in 16:
			var col := x | (z << 4)
			var p := _patch.get_noise_2d(bx + x, bz + z)
			for y in range(4, EMBER_CEIL - 1):
				var i := col | (y << 8)
				if blocks[i] != cs:
					continue
				var above := blocks[i + 256]
				var below := blocks[i - 256]
				if above == 0:
					if y <= EMBER_LAVA_Y + 3:
						blocks[i] = I["basalt"] if p > -0.2 else I["magma"]
					elif p > 0.25:
						blocks[i] = I["ashsand"]
				elif below == 0 and y > 60 and rng.randf() < 0.006:
					for k in rng.randi_range(2, 5):
						var yy := y - 1 - k / 2
						var xx := clampi(x + rng.randi_range(-1, 1), 0, 15)
						var zz := clampi(z + rng.randi_range(-1, 1), 0, 15)
						var j := xx | (zz << 4) | (yy << 8)
						if blocks[j] == 0:
							blocks[j] = I["ember_lantern"]
	_ores_in(blocks, rng, cs, [[I["ember_quartz_ore"], 16, 10, 118, 8], [I["glowdust_ember_ore"], 8, 10, 118, 6],
		[I["abyssal_debris"], 1, 8, 22, 2]])
	# Rare ruined dark-brick pillars.
	if rng.randf() < 0.04:
		var x := rng.randi_range(3, 12)
		var z := rng.randi_range(3, 12)
		var y := EMBER_LAVA_Y + 1
		while y < 100 and blocks[x | (z << 4) | (y << 8)] != 0:
			y += 1
		for dy in rng.randi_range(4, 9):
			for dz in range(0, 2):
				for dx in range(0, 2):
					var j := (x + dx) | ((z + dz) << 4) | ((y + dy) << 8)
					blocks[j] = I["dark_bricks"]


func _ores_in(blocks: PackedInt32Array, rng: RandomNumberGenerator, host: int, list: Array) -> void:
	for o in list:
		for a in int(o[1]):
			var x := rng.randi_range(0, 15)
			var z := rng.randi_range(0, 15)
			var y := rng.randi_range(int(o[2]), int(o[3]))
			for k in int(o[4]):
				if x >= 0 and x < 16 and z >= 0 and z < 16 and y > 0 and y < VC.WORLD_HEIGHT:
					var i := x | (z << 4) | (y << 8)
					if blocks[i] == host:
						blocks[i] = o[0]
				match rng.randi_range(0, 5):
					0: x += 1
					1: x -= 1
					2: y += 1
					3: y -= 1
					4: z += 1
					_: z -= 1


# ------------------------------------------------------------------ skylands

func _skylands(blocks: PackedInt32Array, cx: int, cz: int) -> void:
	var rng := _rng(cx, cz, 0)
	var bx := cx * 16
	var bz := cz * 16
	var st: int = I["skystone"]
	for z in 16:
		for x in 16:
			var wx := bx + x
			var wz := bz + z
			var col := x | (z << 4)
			var mass := _n2.get_noise_2d(wx, wz)
			var center := SKY_CENTER + mass * 30.0
			for y in range(40, 170):
				var band := 1.0 - absf(y - center) / 26.0
				if band <= 0.0:
					continue
				# Flat tops, tapered undersides.
				var shape := band if y < center else band * 1.8
				var d := _n.get_noise_3d(wx, y * 1.8, wz) * 0.9 + mass * 0.7 + shape * 0.6 - 0.62
				if d > 0.0:
					blocks[col | (y << 8)] = st
			# Cloud sea far below the islands.
			var cl := _patch.get_noise_2d(wx * 0.4, wz * 0.4)
			if cl > 0.35:
				blocks[col | (30 << 8)] = I["cloud"]
				if cl > 0.55:
					blocks[col | (31 << 8)] = I["cloud"]
	# Grass tops with dirt beneath.
	for z in 16:
		for x in 16:
			var col := x | (z << 4)
			for y in range(169, 40, -1):
				var i := col | (y << 8)
				if blocks[i] == st and blocks[i + 256] == 0:
					blocks[i] = I["sky_grass"]
					for k in range(1, 3):
						if blocks[i - 256 * k] == st:
							blocks[i - 256 * k] = I["dirt"]
	_ores_in(blocks, rng, st, [[I["skyshard_ore"], 6, 50, 150, 5]])
	# Skywood trees and grass, kept inside the chunk.
	tb.begin(blocks, cx, cz)
	for t in rng.randi_range(0, 3):
		var x := rng.randi_range(3, 12)
		var z := rng.randi_range(3, 12)
		var top := _top_of(blocks, x, z, I["sky_grass"])
		if top > 0:
			tb.build("skywood", cx * 16 + x, top + 1, cz * 16 + z, rng)
	for z in 16:
		for x in 16:
			var top := _top_of(blocks, x, z, I["sky_grass"])
			if top > 0 and rng.randf() < 0.15 and blocks[x | (z << 4) | ((top + 1) << 8)] == 0:
				blocks[x | (z << 4) | ((top + 1) << 8)] = I["tall_grass"]


func _top_of(blocks: PackedInt32Array, x: int, z: int, want: int) -> int:
	for y in range(VC.WORLD_HEIGHT - 2, 0, -1):
		var id := blocks[x | (z << 4) | (y << 8)]
		if id != 0:
			return y if id == want else -1
	return -1


# ------------------------------------------------------------------ hollow reach

func _hollow(blocks: PackedInt32Array, cx: int, cz: int) -> void:
	var bx := cx * 16
	var bz := cz * 16
	var ps: int = I["pale_stone"]
	for z in 16:
		for x in 16:
			var wx := bx + x
			var wz := bz + z
			var col := x | (z << 4)
			var d := Vector2(wx, wz).length()
			var top := -1
			var bottom := 0
			if d < HOLLOW_RADIUS:
				var f := 1.0 - d / HOLLOW_RADIUS
				top = HOLLOW_Y + int(_n2.get_noise_2d(wx, wz) * 4.0)
				bottom = HOLLOW_Y - int(sqrt(f) * 42.0 + _n.get_noise_2d(wx, wz) * 4.0)
			elif d > 260.0:
				var isl := _n2.get_noise_2d(wx * 1.5, wz * 1.5)
				if isl > 0.45:
					var f2 := (isl - 0.45) / 0.55
					top = HOLLOW_Y + 4 + int(_n.get_noise_2d(wx, wz) * 6.0)
					bottom = top - int(f2 * 26.0)
			if top > 0:
				for y in range(maxi(1, bottom), top + 1):
					blocks[col | (y << 8)] = ps
	# Crystal pillars ring the central island.
	for i in 10:
		var a := TAU * i / 10.0 + float(world_seed % 360) * 0.01
		var px := int(cos(a) * 46.0)
		var pz := int(sin(a) * 46.0)
		var ph := 18 + int(absi(hash([world_seed, i])) % 26)
		var r := 2 + (i % 2)
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if dx * dx + dz * dz > r * r + 1:
					continue
				var lx := px + dx - bx
				var lz := pz + dz - bz
				if lx < 0 or lx > 15 or lz < 0 or lz > 15:
					continue
				for y in range(HOLLOW_Y, HOLLOW_Y + ph):
					blocks[lx | (lz << 4) | (y << 8)] = I["obsidian"]
				blocks[lx | (lz << 4) | ((HOLLOW_Y + ph) << 8)] = I["void_crystal"] if (dx == 0 and dz == 0) else 0
		var lx2 := px - bx
		var lz2 := pz - bz
		if lx2 >= 0 and lx2 < 16 and lz2 >= 0 and lz2 < 16:
			blocks[lx2 | (lz2 << 4) | ((HOLLOW_Y + ph + 1) << 8)] = I["void_crystal"]
