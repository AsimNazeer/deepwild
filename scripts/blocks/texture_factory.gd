class_name TextureFactory
extends RefCounted
## Procedurally paints Deepwild's original 16x16 block textures.
##
## Every texture is described by a small spec in data/blocks.json, so the art
## style is data-driven and fully original (no third-party assets). A PNG in
## user://resourcepacks/active/blocks/<name>.png overrides the generated image,
## which is the hook for custom resource packs.

const SIZE := 16


static func make(tex_name: String, spec: Dictionary) -> Image:
	var override_path := "user://resourcepacks/active/blocks/%s.png" % tex_name
	if FileAccess.file_exists(override_path):
		var loaded := Image.load_from_file(override_path)
		if loaded != null and not loaded.is_empty():
			loaded.convert(Image.FORMAT_RGBA8)
			if loaded.get_width() != SIZE or loaded.get_height() != SIZE:
				loaded.resize(SIZE, SIZE, Image.INTERPOLATE_NEAREST)
			return loaded
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(tex_name)
	var base := Color(spec.get("base", "#808080"))
	var second := Color(spec.get("second", "#404040"))
	var v: float = float(spec.get("var", 0.1))
	match String(spec.get("pattern", "noise")):
		"noise":
			_noise(img, rng, base, v)
		"speckle":
			_noise(img, rng, base, v)
			_speckle(img, rng, second, float(spec.get("density", 0.15)))
		"ore":
			_noise(img, rng, base, v)
			_ore(img, rng, second, Color(spec.get("third", "#ffffff")))
		"grass_side":
			_noise(img, rng, base, v)
			_grass_top_band(img, rng, second)
		"log_side":
			_log_side(img, rng, base, second)
		"log_top":
			_log_top(img, rng, base, second)
		"planks":
			_planks(img, rng, base, v)
		"bricks":
			_bricks(img, rng, base, second, 8, 4, 4)
		"stone_bricks":
			_bricks(img, rng, base, second, 16, 8, 8)
		"cobble":
			_cobble(img, rng, base, second, v)
		"leaves":
			_noise(img, rng, base, v)
			_holes(img, rng, float(spec.get("density", 0.22)))
		"glass":
			_glass(img, rng, base)
		"water":
			_noise(img, rng, base, v)
			for y in SIZE:
				for x in SIZE:
					var c := img.get_pixel(x, y)
					c.a = base.a
					img.set_pixel(x, y, c)
		"table_top":
			_planks(img, rng, base, v)
			_frame(img, second)
		"table_side":
			_planks(img, rng, base, v)
			_frame(img, second)
			for x in range(3, 13):
				img.set_pixel(x, 5, second)
		_:
			_noise(img, rng, base, v)
	return img


static func _shade(c: Color, f: float) -> Color:
	return Color(clampf(c.r * f, 0.0, 1.0), clampf(c.g * f, 0.0, 1.0), clampf(c.b * f, 0.0, 1.0), c.a)


static func _noise(img: Image, rng: RandomNumberGenerator, base: Color, v: float) -> void:
	for y in SIZE:
		for x in SIZE:
			var c := _shade(base, 1.0 + rng.randf_range(-v, v))
			c.a = 1.0
			img.set_pixel(x, y, c)


static func _speckle(img: Image, rng: RandomNumberGenerator, col: Color, density: float) -> void:
	for y in SIZE:
		for x in SIZE:
			if rng.randf() < density:
				var c := _shade(col, 1.0 + rng.randf_range(-0.15, 0.15))
				c.a = 1.0
				img.set_pixel(x, y, c)


static func _ore(img: Image, rng: RandomNumberGenerator, col: Color, highlight: Color) -> void:
	var blobs := rng.randi_range(4, 6)
	for i in blobs:
		var cx := rng.randi_range(2, 13)
		var cy := rng.randi_range(2, 13)
		var n := rng.randi_range(3, 5)
		for j in n:
			var px := clampi(cx + rng.randi_range(-1, 1), 0, SIZE - 1)
			var py := clampi(cy + rng.randi_range(-1, 1), 0, SIZE - 1)
			img.set_pixel(px, py, _shade(col, rng.randf_range(0.8, 1.1)))
		img.set_pixel(cx, cy, highlight)


static func _grass_top_band(img: Image, rng: RandomNumberGenerator, green: Color) -> void:
	for x in SIZE:
		var depth := rng.randi_range(2, 4)
		for y in depth:
			var c := _shade(green, 1.0 + rng.randf_range(-0.12, 0.12))
			c.a = 1.0
			img.set_pixel(x, y, c)


static func _log_side(img: Image, rng: RandomNumberGenerator, base: Color, dark: Color) -> void:
	var col_f := PackedFloat32Array()
	for x in SIZE:
		col_f.append(rng.randf_range(0.82, 1.12))
	for y in SIZE:
		for x in SIZE:
			var c := _shade(base, col_f[x] * (1.0 + rng.randf_range(-0.06, 0.06)))
			if (x + int(y / 5)) % 5 == 0:
				c = _shade(dark, rng.randf_range(0.9, 1.1))
			c.a = 1.0
			img.set_pixel(x, y, c)


static func _log_top(img: Image, rng: RandomNumberGenerator, wood: Color, bark: Color) -> void:
	for y in SIZE:
		for x in SIZE:
			var d := Vector2(x - 7.5, y - 7.5).length()
			var c: Color
			if d > 6.6:
				c = _shade(bark, rng.randf_range(0.9, 1.1))
			elif int(d) % 2 == 0:
				c = _shade(wood, rng.randf_range(0.95, 1.05))
			else:
				c = _shade(wood, rng.randf_range(0.78, 0.86))
			c.a = 1.0
			img.set_pixel(x, y, c)


static func _planks(img: Image, rng: RandomNumberGenerator, base: Color, v: float) -> void:
	var seams := PackedInt32Array()
	for b in 4:
		seams.append(rng.randi_range(0, 15))
	for y in SIZE:
		var board := int(y / 4)
		var board_f := 1.0 + (board % 2) * -0.06
		for x in SIZE:
			var c := _shade(base, board_f * (1.0 + rng.randf_range(-v, v)))
			if y % 4 == 3 or x == seams[board]:
				c = _shade(base, 0.62)
			c.a = 1.0
			img.set_pixel(x, y, c)


static func _bricks(img: Image, rng: RandomNumberGenerator, base: Color, mortar: Color, bw: int, bh: int, offset: int) -> void:
	for y in SIZE:
		var row := int(y / bh)
		var off := offset if row % 2 == 1 else 0
		for x in SIZE:
			var c: Color
			if y % bh == bh - 1 or (x + off) % bw == bw - 1:
				c = _shade(mortar, rng.randf_range(0.92, 1.05))
			else:
				c = _shade(base, 1.0 + rng.randf_range(-0.09, 0.09))
			c.a = 1.0
			img.set_pixel(x, y, c)


static func _cobble(img: Image, rng: RandomNumberGenerator, base: Color, dark: Color, v: float) -> void:
	var pts: Array[Vector2] = []
	var shades := PackedFloat32Array()
	for i in 11:
		pts.append(Vector2(rng.randf_range(0, SIZE), rng.randf_range(0, SIZE)))
		shades.append(rng.randf_range(0.8, 1.15))
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(x + 0.5, y + 0.5)
			var best := 1e9
			var second := 1e9
			var best_i := 0
			for i in pts.size():
				# Wrap distances so the texture tiles seamlessly.
				var d := p - pts[i]
				d.x = d.x - SIZE * roundf(d.x / SIZE)
				d.y = d.y - SIZE * roundf(d.y / SIZE)
				var l := d.length()
				if l < best:
					second = best
					best = l
					best_i = i
				elif l < second:
					second = l
			var c: Color
			if second - best < 0.9:
				c = _shade(dark, rng.randf_range(0.9, 1.1))
			else:
				c = _shade(base, shades[best_i] * (1.0 + rng.randf_range(-v, v)))
			c.a = 1.0
			img.set_pixel(x, y, c)


static func _holes(img: Image, rng: RandomNumberGenerator, density: float) -> void:
	for y in SIZE:
		for x in SIZE:
			if rng.randf() < density:
				img.set_pixel(x, y, Color(0, 0, 0, 0))


static func _glass(img: Image, rng: RandomNumberGenerator, base: Color) -> void:
	for y in SIZE:
		for x in SIZE:
			var edge := x == 0 or y == 0 or x == SIZE - 1 or y == SIZE - 1
			var streak := (x - y == 4) or (x - y == 5) or (x - y == -6)
			if edge:
				img.set_pixel(x, y, Color(base.r, base.g, base.b, 1.0))
			elif streak and x > 2 and x < 13:
				img.set_pixel(x, y, Color(1, 1, 1, 0.9))
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))


static func _frame(img: Image, col: Color) -> void:
	for i in SIZE:
		img.set_pixel(i, 0, col)
		img.set_pixel(i, SIZE - 1, col)
		img.set_pixel(0, i, col)
		img.set_pixel(SIZE - 1, i, col)
