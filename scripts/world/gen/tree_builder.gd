class_name TreeBuilder
extends RefCounted
## Writes trees and other large vegetation into one chunk column. Callers pass
## world coordinates; only blocks that fall inside the target chunk are
## written, so the same tree can be "drawn" from each chunk it overlaps.

var blocks: PackedInt32Array
var ox := 0   # chunk origin (world x)
var oz := 0
var AIR := 0
var DIRT := 0
var ids := {}


func _init() -> void:
	AIR = 0
	DIRT = BlockRegistry.id_of("dirt")
	for k in ["oak_log", "oak_leaves", "birch_log", "birch_leaves", "spruce_log", "spruce_leaves",
			"jungle_log", "jungle_leaves", "acacia_log", "acacia_leaves", "dark_oak_log", "dark_oak_leaves",
			"cherry_log", "cherry_leaves", "mangrove_log", "mangrove_leaves", "red_mushroom_block",
			"brown_mushroom_block", "mushroom_stem", "cactus", "bamboo", "packed_ice", "ice", "mossy_cobblestone",
			"cobblestone", "dead_bush", "skywood_log", "skywood_leaves", "moss_block"]:
		ids[k] = BlockRegistry.id_of(k)


func begin(p_blocks: PackedInt32Array, chunk_x: int, chunk_z: int) -> void:
	blocks = p_blocks
	ox = chunk_x * 16
	oz = chunk_z * 16


func put(wx: int, y: int, wz: int, id: int, force: bool = false) -> void:
	var x := wx - ox
	var z := wz - oz
	if x < 0 or x > 15 or z < 0 or z > 15 or y < 1 or y >= VC.WORLD_HEIGHT:
		return
	var i := x | (z << 4) | (y << 8)
	var cur := blocks[i] & 0xFFFF
	if force or cur == AIR or BlockRegistry.render_tbl[cur] == BlockDef.Render.CROSS:
		blocks[i] = id


func _disc(cx: int, y: int, cz: int, r: float, id: int, rng: RandomNumberGenerator, ragged: float = 0.0) -> void:
	var ri := ceili(r)
	for dz in range(-ri, ri + 1):
		for dx in range(-ri, ri + 1):
			var d := sqrt(dx * dx + dz * dz)
			if d > r + 0.3:
				continue
			if ragged > 0.0 and d > r - 1.0 and rng.randf() < ragged:
				continue
			put(cx + dx, y, cz + dz, id)


func _blob(cx: int, cy: int, cz: int, r: float, id: int, rng: RandomNumberGenerator) -> void:
	var ri := ceili(r)
	for dy in range(-ri, ri + 1):
		for dz in range(-ri, ri + 1):
			for dx in range(-ri, ri + 1):
				var d := sqrt(dx * dx + dy * dy * 1.6 + dz * dz)
				if d <= r and not (d > r - 0.8 and rng.randf() < 0.35):
					put(cx + dx, cy + dy, cz + dz, id)


func _trunk(x: int, y0: int, z: int, h: int, id: int) -> void:
	for y in range(y0, y0 + h):
		put(x, y, z, id, true)


## Places vegetation of `kind` with its base at (x, y0, z) (y0 = first air).
func build(kind: String, x: int, y0: int, z: int, rng: RandomNumberGenerator) -> void:
	match kind:
		"oak", "swamp_oak", "lake_oak":
			var h := rng.randi_range(4, 6)
			var leaf: int = ids["oak_leaves"]
			_trunk(x, y0, z, h, ids["oak_log"])
			var top := y0 + h
			_disc(x, top - 3, z, 2.4, leaf, rng, 0.3)
			_disc(x, top - 2, z, 2.4, leaf, rng, 0.3)
			_disc(x, top - 1, z, 1.4, leaf, rng)
			_disc(x, top, z, 1.0, leaf, rng, 0.5)
			put(x, top, z, leaf)
			if kind == "swamp_oak":
				for i in 6:
					var vx := x + rng.randi_range(-2, 2)
					var vz := z + rng.randi_range(-2, 2)
					for k in rng.randi_range(1, 3):
						put(vx, top - 4 - k, vz, leaf)
			put(x, y0 - 1, z, DIRT, true)
		"birch":
			var h := rng.randi_range(5, 7)
			_trunk(x, y0, z, h, ids["birch_log"])
			var top := y0 + h
			_disc(x, top - 3, z, 2.2, ids["birch_leaves"], rng, 0.3)
			_disc(x, top - 2, z, 2.2, ids["birch_leaves"], rng, 0.3)
			_disc(x, top - 1, z, 1.2, ids["birch_leaves"], rng)
			put(x, top, z, ids["birch_leaves"])
			put(x, y0 - 1, z, DIRT, true)
		"spruce":
			var h := rng.randi_range(6, 10)
			_trunk(x, y0, z, h, ids["spruce_log"])
			var top := y0 + h
			var r := 0.0
			for y in range(top, y0 + 1, -1):
				_disc(x, y, z, r, ids["spruce_leaves"], rng)
				r = r + 0.6 if r < 2.8 else 1.0
				if (top - y) % 3 == 2:
					r = maxf(1.0, r - 1.2)
			put(x, top + 1, z, ids["spruce_leaves"])
			put(x, y0 - 1, z, DIRT, true)
		"jungle":
			var h := rng.randi_range(9, 15)
			_trunk(x, y0, z, h, ids["jungle_log"])
			var top := y0 + h
			_blob(x, top, z, 3.2, ids["jungle_leaves"], rng)
			for i in 3:
				var bx := x + rng.randi_range(-1, 1)
				var bz := z + rng.randi_range(-1, 1)
				_disc(bx, y0 + rng.randi_range(4, h - 3), bz, 1.6, ids["jungle_leaves"], rng, 0.4)
			put(x, y0 - 1, z, DIRT, true)
		"jungle_bush":
			put(x, y0, z, ids["jungle_log"], true)
			_blob(x, y0 + 1, z, 2.0, ids["jungle_leaves"], rng)
		"acacia":
			var h := rng.randi_range(4, 6)
			var dx := rng.randi_range(-1, 1)
			var dz := 0 if dx != 0 else (1 if rng.randf() < 0.5 else -1)
			var cx := x
			var cz := z
			for i in h:
				if i >= 2:
					cx += dx
					cz += dz
				put(cx, y0 + i, cz, ids["acacia_log"], true)
			var top := y0 + h
			_disc(cx, top, cz, 3.0, ids["acacia_leaves"], rng, 0.3)
			_disc(cx, top + 1, cz, 1.8, ids["acacia_leaves"], rng)
			put(x, y0 - 1, z, DIRT, true)
		"dark_oak":
			var h := rng.randi_range(6, 8)
			for ddx in 2:
				for ddz in 2:
					_trunk(x + ddx, y0, z + ddz, h, ids["dark_oak_log"])
					put(x + ddx, y0 - 1, z + ddz, DIRT, true)
			var top := y0 + h
			for y in range(top - 2, top + 2):
				var r := 3.5 if y < top else 2.5
				_disc(x, y, z, r, ids["dark_oak_leaves"], rng, 0.25)
		"cherry":
			var h := rng.randi_range(5, 7)
			_trunk(x, y0, z, h, ids["cherry_log"])
			var top := y0 + h
			_blob(x, top, z, 2.8, ids["cherry_leaves"], rng)
			put(x, y0 - 1, z, DIRT, true)
		"giant_oak":
			var h := rng.randi_range(10, 14)
			for ddx in 2:
				for ddz in 2:
					_trunk(x + ddx, y0, z + ddz, h, ids["oak_log"])
					put(x + ddx, y0 - 1, z + ddz, DIRT, true)
			var top := y0 + h
			_blob(x, top, z, 4.6, ids["oak_leaves"], rng)
			for i in 4:
				var a := rng.randf() * TAU
				var bx := x + int(cos(a) * 4.0)
				var bz := z + int(sin(a) * 4.0)
				var by := top - rng.randi_range(2, 4)
				put(bx, by, bz, ids["oak_log"], true)
				_blob(bx, by + 1, bz, 2.4, ids["oak_leaves"], rng)
		"red_mushroom_giant", "brown_mushroom_giant":
			var h := rng.randi_range(5, 7)
			_trunk(x, y0, z, h, ids["mushroom_stem"])
			var top := y0 + h
			if kind == "red_mushroom_giant":
				for y in range(top - 2, top + 1):
					var r := 2.0 if y < top else 1.4
					for dz in range(-2, 3):
						for dx in range(-2, 3):
							var d := sqrt(dx * dx + dz * dz)
							if (y < top and d > 1.5 and d <= r + 0.3) or (y == top and d <= r):
								put(x + dx, y, z + dz, ids["red_mushroom_block"])
			else:
				_disc(x, top, z, 3.3, ids["brown_mushroom_block"], rng)
		"cactus":
			var h := rng.randi_range(1, 3)
			for i in h:
				put(x, y0 + i, z, ids["cactus"], true)
		"bamboo":
			var h := rng.randi_range(5, 12)
			for i in h:
				put(x, y0 + i, z, ids["bamboo"], true)
		"dead_bush_tree":
			put(x, y0, z, ids["dead_bush"])
		"ice_spike":
			var h := rng.randi_range(6, 16)
			var r := 1.8 if h > 10 else 1.2
			for i in h:
				var rr := r * (1.0 - float(i) / h)
				_disc(x, y0 + i, z, rr, ids["packed_ice"], rng)
				put(x, y0 + i, z, ids["packed_ice"], true)
		"boulder":
			var r := rng.randf_range(1.2, 2.2)
			var ri := ceili(r)
			for dy in range(-1, ri + 1):
				for dz in range(-ri, ri + 1):
					for dx in range(-ri, ri + 1):
						if sqrt(dx * dx + dy * dy + dz * dz) <= r:
							put(x + dx, y0 + dy, z + dz, ids["mossy_cobblestone"] if rng.randf() < 0.6 else ids["cobblestone"], true)
		"skywood":
			var h := rng.randi_range(4, 7)
			_trunk(x, y0, z, h, ids["skywood_log"])
			var top := y0 + h
			_blob(x, top, z, 2.6, ids["skywood_leaves"], rng)
			put(x, top + 2, z, ids["skywood_leaves"])
