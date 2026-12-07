class_name LightEngine
extends RefCounted
## Voxel lighting (Phase 5). Pure functions over packed arrays, safe to run on
## worker threads.
##
## Two light channels, 0..15 each:
## * Sky light: 15 in every cell above a column's height map (the highest
##   opaque block), then spreads sideways and down into overhangs and caves,
##   losing 1 per block.
## * Block light: from emitting blocks (glow lamps, torches, lava...), losing
##   1 per block.
##
## A column is lit using its 3x3 neighbourhood (light travels at most 14
## blocks, so every source that can reach the centre column is inside it).
## Region coordinates: x, z in 0..47, column ci = (z >> 4) * 3 + (x >> 4),
## cell index (ci << 16) | (x & 15) | ((z & 15) << 4) | (y << 8). That is the
## same layout as the column block arrays, so the centre column's light is a
## single slice of the region array.

const MAX := 15
## Height map value for "no sky at all" (dimensions with a rock ceiling).
const NO_SKY := 256

## Light passes through this block id (1) or is stopped (0). Lava stops light
## so a lava sea is lit from its surface instead of flooding the whole pool.
static var pass_tbl := PackedByteArray()
## Light level emitted by each block id.
static var emit_tbl := PackedByteArray()
## 1 for leaves: the mesher marks them so the shader sways them in the wind.
static var sway_tbl := PackedByteArray()


static func init_tables() -> void:
	var n := BlockRegistry.count()
	pass_tbl.resize(n)
	emit_tbl.resize(n)
	sway_tbl.resize(n)
	for i in n:
		var d := BlockRegistry.get_def(i)
		sway_tbl[i] = 1 if d.key.ends_with("leaves") else 0
		pass_tbl[i] = 0 if (d.opaque or (d.render == BlockDef.Render.LIQUID and d.light > 0)) else 1
		emit_tbl[i] = clampi(d.light, 0, MAX)


## Highest opaque y for each (x, z) (index x | z << 4); -1 when the column is
## open to the void. `has_sky` false gives NO_SKY everywhere.
static func heightmap(blocks: PackedInt32Array, has_sky: bool = true) -> PackedInt32Array:
	var hm := PackedInt32Array()
	hm.resize(256)
	if not has_sky:
		hm.fill(NO_SKY)
		return hm
	var opaque := BlockRegistry.opaque_tbl
	for i in 256:
		var y := VC.WORLD_HEIGHT - 1
		var h := -1
		while y >= 0:
			if opaque[blocks[i | (y << 8)] & 0xFFFF] == 1:
				h = y
				break
			y -= 1
		hm[i] = h
	return hm


## Faster height map that starts each scan at the top of the highest
## non-empty section (`sec_nonair` from ChunkColumn).
static func heightmap_fast(blocks: PackedInt32Array, sec_nonair: PackedInt32Array, has_sky: bool = true) -> PackedInt32Array:
	var hm := PackedInt32Array()
	hm.resize(256)
	if not has_sky:
		hm.fill(NO_SKY)
		return hm
	var top := -1
	for s in range(VC.SECTION_COUNT - 1, -1, -1):
		if sec_nonair[s] > 0:
			top = s * 16 + 15
			break
	var opaque := BlockRegistry.opaque_tbl
	for i in 256:
		var y := top
		var h := -1
		while y >= 0:
			if opaque[blocks[i | (y << 8)] & 0xFFFF] == 1:
				h = y
				break
			y -= 1
		hm[i] = h
	return hm


## Recomputes one (x, z) entry after an edit at height y.
static func update_height(hm: PackedInt32Array, blocks: PackedInt32Array, lx: int, lz: int, y: int) -> void:
	var i := lx | (lz << 4)
	if hm[i] == NO_SKY:
		return
	var opaque := BlockRegistry.opaque_tbl
	if opaque[blocks[i | (y << 8)] & 0xFFFF] == 1:
		if y > hm[i]:
			hm[i] = y
		return
	if y != hm[i]:
		return
	var yy := y - 1
	while yy >= 0 and opaque[blocks[i | (yy << 8)] & 0xFFFF] == 0:
		yy -= 1
	hm[i] = yy


## Indices of light-emitting cells. Liquid emitters (lava) only count at the
## surface or where they touch open space, which keeps lava seas cheap.
static func find_emitters(blocks: PackedInt32Array, sec_nonair: PackedInt32Array = PackedInt32Array()) -> PackedInt32Array:
	var out := PackedInt32Array()
	if emit_tbl.is_empty():
		init_tables()
	var render := BlockRegistry.render_tbl
	for s in VC.SECTION_COUNT:
		if sec_nonair.size() == VC.SECTION_COUNT and sec_nonair[s] == 0:
			continue
		var start := s * VC.SECTION_VOLUME
		for i in range(start, start + VC.SECTION_VOLUME):
			var id := blocks[i] & 0xFFFF
			if emit_tbl[id] == 0:
				continue
			if render[id] == BlockDef.Render.LIQUID and not _liquid_exposed(blocks, i, id):
				continue
			out.append(i)
	return out


static func _liquid_exposed(blocks: PackedInt32Array, i: int, id: int) -> bool:
	var y := i >> 8
	if y >= VC.WORLD_HEIGHT - 1:
		return true
	var up := blocks[i + 256] & 0xFFFF
	if up != id and pass_tbl[up] == 1:
		return true
	var x := i & 15
	var z := (i >> 4) & 15
	if x == 0 or x == 15 or z == 0 or z == 15:
		return true
	for o in [1, -1, 16, -16]:
		var nb := blocks[i + o] & 0xFFFF
		if nb != id and pass_tbl[nb] == 1:
			return true
	return false


## Lights the centre column of a 3x3 neighbourhood.
## `cols`, `hms`, `emits` are indexed (dz + 1) * 3 + (dx + 1).
## Returns [sky: PackedByteArray(65536), block: PackedByteArray(65536)]; sky
## cells above the height map are not stored (they are always 15).
static func compute(cols: Array, hms: Array, emits: Array) -> Array:
	if pass_tbl.is_empty():
		init_tables()
	var sky := PackedByteArray()
	sky.resize(9 << 16)
	var blk := PackedByteArray()
	blk.resize(9 << 16)
	# Region height map, 48 x 48.
	var rhm := PackedInt32Array()
	rhm.resize(2304)
	for ci in 9:
		var hm: PackedInt32Array = hms[ci]
		var ox := (ci % 3) * 16
		var oz := (ci / 3) * 16
		for lz in 16:
			for lx in 16:
				rhm[(oz + lz) * 48 + ox + lx] = hm[lx | (lz << 4)]
	_sky_pass(cols, rhm, sky)
	_block_pass(cols, rhm, emits, blk)
	return [sky.slice(4 << 16, 5 << 16), blk.slice(4 << 16, 5 << 16)]


static func _sky_pass(cols: Array, rhm: PackedInt32Array, sky: PackedByteArray) -> void:
	var queue := PackedInt32Array()
	var pass_ := pass_tbl
	# Seeds: open cells below their own height map that sit beside a column
	# whose height map is lower (overhang edges, cave mouths, cliff gaps).
	# Only columns near the centre can matter (15 blocks).
	for z in range(1, 47):
		for x in range(1, 47):
			var h := rhm[z * 48 + x]
			if h <= 0 or h == NO_SKY:
				continue
			var mn := mini(mini(rhm[z * 48 + x - 1], rhm[z * 48 + x + 1]), mini(rhm[(z - 1) * 48 + x], rhm[(z + 1) * 48 + x]))
			if mn + 1 >= h:
				continue
			var ci := (z >> 4) * 3 + (x >> 4)
			var col: PackedInt32Array = cols[ci]
			var base := (x & 15) | ((z & 15) << 4)
			for y in range(maxi(mn + 1, 0), h):
				if pass_[col[base | (y << 8)] & 0xFFFF] == 1:
					var idx := (ci << 16) | base | (y << 8)
					sky[idx] = 14
					queue.append(x | (z << 6) | (y << 12))
	_spread(cols, rhm, sky, queue, true)


static func _block_pass(cols: Array, rhm: PackedInt32Array, emits: Array, blk: PackedByteArray) -> void:
	var queue := PackedInt32Array()
	for ci in 9:
		var list: PackedInt32Array = emits[ci]
		if list.is_empty():
			continue
		var col: PackedInt32Array = cols[ci]
		var ox := (ci % 3) * 16
		var oz := (ci / 3) * 16
		for i: int in list:
			var l := emit_tbl[col[i] & 0xFFFF]
			if l <= 1:
				continue
			var x := ox + (i & 15)
			var z := oz + ((i >> 4) & 15)
			# Too far away to reach the centre column (16..31).
			if x < 16 - l or x > 31 + l or z < 16 - l or z > 31 + l:
				continue
			var idx := (ci << 16) | i
			if blk[idx] < l:
				blk[idx] = l
				queue.append(x | (z << 6) | ((i >> 8) << 12))
	_spread(cols, rhm, blk, queue, false)


## Breadth-first flood fill. Each queue entry is x | z << 6 | y << 12.
static func _spread(cols: Array, rhm: PackedInt32Array, light: PackedByteArray, queue: PackedInt32Array, is_sky: bool) -> void:
	var pass_ := pass_tbl
	var head := 0
	while head < queue.size():
		var e := queue[head]
		head += 1
		var x := e & 63
		var z := (e >> 6) & 63
		var y := e >> 12
		var l := light[((z >> 4) * 3 + (x >> 4)) << 16 | (x & 15) | ((z & 15) << 4) | (y << 8)]
		if l <= 1:
			continue
		var nl := l - 1
		for d in 6:
			var nx := x
			var ny := y
			var nz := z
			match d:
				0: nx += 1
				1: nx -= 1
				2: ny += 1
				3: ny -= 1
				4: nz += 1
				_: nz -= 1
			if nx < 0 or nx > 47 or nz < 0 or nz > 47 or ny < 0 or ny >= VC.WORLD_HEIGHT:
				continue
			if is_sky and ny > rhm[nz * 48 + nx]:
				continue  # open sky: already 15
			var ci := (nz >> 4) * 3 + (nx >> 4)
			var li := (nx & 15) | ((nz & 15) << 4) | (ny << 8)
			var col: PackedInt32Array = cols[ci]
			if pass_[col[li] & 0xFFFF] == 0:
				continue
			var idx := (ci << 16) | li
			if light[idx] < nl:
				light[idx] = nl
				queue.append(nx | (nz << 6) | (ny << 12))


## Light at one cell of a lit column: [sky, block].
static func sample(sky: PackedByteArray, blk: PackedByteArray, hm: PackedInt32Array, lx: int, y: int, lz: int) -> Vector2i:
	if y >= VC.WORLD_HEIGHT:
		return Vector2i(MAX, 0)
	if y < 0:
		return Vector2i.ZERO
	var i := lx | (lz << 4)
	var s := MAX if y > hm[i] else (sky[i | (y << 8)] if sky.size() == VC.COLUMN_VOLUME else 0)
	var b := blk[i | (y << 8)] if blk.size() == VC.COLUMN_VOLUME else 0
	return Vector2i(s, b)
