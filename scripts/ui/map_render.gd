class_name MapRender
extends RefCounted
## Top-down map pictures of the loaded world (Phase 15): one 16x16 tile per
## chunk column, coloured by the top block (its texture's average colour,
## tinted by the biome for grass and leaves), shaded by slope, water darker
## where deep. Tiles are cached and redrawn only when their column changes,
## and only a few new tiles are drawn per call so the game never stalls.

## Pixel for ground nobody has seen (not loaded).
const UNKNOWN := Color(0.07, 0.08, 0.1, 1.0)

static var _colors := PackedColorArray()

## Column coord -> [Image, stamp].
var _tiles := {}
## Tiles drawn in the last call (tests).
var drawn := 0


static func block_colors() -> PackedColorArray:
	if _colors.size() == BlockRegistry.count():
		return _colors
	_colors.resize(BlockRegistry.count())
	for id in BlockRegistry.count():
		var d := BlockRegistry.get_def(id)
		var c := Color(0, 0, 0, 0)
		if d != null and id != 0 and d.render != BlockDef.Render.NONE:
			var layer := BlockRegistry.face_tex[id * 6 + 2]
			if layer >= 0 and layer < BlockRegistry.texture_images.size():
				c = _average(BlockRegistry.texture_images[layer])
		if id == BlockRegistry.WATER:
			c = Color(0.2, 0.4, 0.85, 1.0)
		elif id == BlockRegistry.LAVA:
			c = Color(0.95, 0.45, 0.1, 1.0)
		_colors[id] = c
	return _colors


static func _average(img: Image) -> Color:
	var sum := Vector3.ZERO
	var n := 0.0
	var step := maxi(1, img.get_width() / 8)
	for y in range(0, img.get_height(), step):
		for x in range(0, img.get_width(), step):
			var p := img.get_pixel(x, y)
			if p.a > 0.5:
				sum += Vector3(p.r, p.g, p.b)
				n += 1.0
	if n == 0.0:
		return Color(0, 0, 0, 0)
	sum /= n
	return Color(sum.x, sum.y, sum.z, 1.0)


static func _stamp(col: ChunkColumn) -> int:
	var s := 0
	for v in col.sec_version:
		s += v
	return s * 4 + (1 if col.lit else 0)


## The 16x16 picture of one column (cached).
func tile(world: VoxelWorld, cc: Vector2i) -> Image:
	var col := world.get_column(cc)
	if col == null or col.blocks.size() < VC.COLUMN_VOLUME:
		return null
	var st := _stamp(col)
	var c: Array = _tiles.get(cc, [])
	if not c.is_empty() and c[1] == st:
		return c[0]
	var img := draw_tile(col)
	drawn += 1
	_tiles[cc] = [img, st]
	return img


static func draw_tile(col: ChunkColumn) -> Image:
	var colors := block_colors()
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var heights := PackedInt32Array()
	heights.resize(256)
	var tops := PackedColorArray()
	tops.resize(256)
	var has_hm := col.heightmap.size() == 256
	for z in 16:
		for x in 16:
			var start := VC.WORLD_HEIGHT - 1
			if has_hm:
				start = mini(VC.WORLD_HEIGHT - 1, col.heightmap[x | (z << 4)] + 24)
			var y := start
			var c := Color(0, 0, 0, 0)
			var depth := 0
			while y > 0:
				var id := col.get_local(x, y, z)
				if id != 0:
					var bc: Color = colors[id]
					if id == BlockRegistry.WATER:
						# Count water depth, then show the bottom through it.
						var wy := y
						while wy > 0 and col.get_local(x, wy, z) == BlockRegistry.WATER:
							wy -= 1
						depth = y - wy
						c = bc.darkened(clampf(depth * 0.05, 0.0, 0.45))
						break
					if bc.a > 0.0:
						c = _tint(col, x, z, id, bc)
						break
				y -= 1
			heights[x | (z << 4)] = y
			tops[x | (z << 4)] = c
	for z in 16:
		for x in 16:
			var i := x | (z << 4)
			var c := tops[i]
			if c.a == 0.0:
				c = UNKNOWN
			else:
				# Light from the north-west: slopes facing it are brighter.
				var hn := heights[x | (maxi(0, z - 1) << 4)]
				var hw := heights[maxi(0, x - 1) | (z << 4)]
				var d := float(heights[i] - hn) + float(heights[i] - hw) * 0.5
				c = c.lightened(clampf(d * 0.06, 0.0, 0.3)) if d > 0.0 else c.darkened(clampf(-d * 0.06, 0.0, 0.3))
			img.set_pixel(x, z, c)
	return img


static func _tint(col: ChunkColumn, x: int, z: int, id: int, c: Color) -> Color:
	var d := BlockRegistry.get_def(id)
	if d.tint == BlockDef.Tint.NONE:
		return c
	# Worlds without biomes (flat, old) use a plain green.
	var t := Color(0.55, 0.78, 0.36) if d.tint == BlockDef.Tint.GRASS else Color(0.42, 0.66, 0.3)
	var b: BiomeRegistry.Biome = null
	if col.biomes.size() >= 256:
		b = BiomeRegistry.get_biome(col.biomes[(z << 4) | x])
	if b != null:
		t = b.grass_color if d.tint == BlockDef.Tint.GRASS else b.foliage_color
	return Color(c.r * t.r, c.g * t.g, c.b * t.b, 1.0)


## A picture `size` x `size` blocks centred on block (cx, cz). At most
## `budget` changed tiles are redrawn per call; the rest keep their old
## picture (or show as unknown) until later calls.
func area(world: VoxelWorld, cx: int, cz: int, size: int, budget: int = 6) -> Image:
	drawn = 0
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(UNKNOWN)
	var x0 := cx - size / 2
	var z0 := cz - size / 2
	var c0 := Vector2i(x0 >> 4, z0 >> 4)
	var c1 := Vector2i((x0 + size - 1) >> 4, (z0 + size - 1) >> 4)
	# Nearest tiles first, so the middle of the map fills in first.
	var order := []
	for tz in range(c0.y, c1.y + 1):
		for tx in range(c0.x, c1.x + 1):
			order.append(Vector2i(tx, tz))
	var mid := Vector2i(cx >> 4, cz >> 4)
	order.sort_custom(func(a, b): return (a - mid).length_squared() < (b - mid).length_squared())
	for cc in order:
		var col := world.get_column(cc)
		var cached: Array = _tiles.get(cc, [])
		var t: Image = null
		if col != null and (drawn < budget or (not cached.is_empty() and cached[1] == _stamp(col))):
			t = tile(world, cc)
		elif not cached.is_empty():
			t = cached[0]
		if t == null:
			continue
		img.blit_rect(t, Rect2i(0, 0, 16, 16), Vector2i(cc.x * 16 - x0, cc.y * 16 - z0))
	return img


## Forgets every tile (after changing dimension).
func clear() -> void:
	_tiles.clear()
