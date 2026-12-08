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
		"furnace_front":
			# Cobbled stone with a dark (or glowing) firebox mouth.
			_cobble(img, rng, base, second, v)
			var mouth := Color(spec.get("third", "#1c1c20"))
			for y in range(8, 14):
				for x in range(4, 12):
					var c := mouth
					if mouth.r > 0.5:
						c = mouth.lerp(Color("ffe27a"), rng.randf() * 0.5 if y > 10 else 0.0)
					img.set_pixel(x, y, c)
			for x in range(3, 13):
				img.set_pixel(x, 7, second)
				img.set_pixel(x, 14, second)
		"door":
			# Planks with a dark frame, two sunk panels and a metal handle.
			_planks(img, rng, base, v)
			_frame(img, second)
			for r in [Rect2i(3, 2, 10, 5), Rect2i(3, 9, 10, 5)]:
				for y in range(r.position.y, r.end.y):
					for x in range(r.position.x, r.end.x):
						var edge: bool = y == r.position.y or x == r.position.x
						img.set_pixel(x, y, _shade(img.get_pixel(x, y), 0.7 if edge else 0.88))
			img.set_pixel(12, 8, Color("c8c8d0"))
			img.set_pixel(12, 7, Color("8a8a90"))
		"chest":
			# Plank box with a dark lid seam and a metal latch.
			_planks(img, rng, base, v)
			_frame(img, second)
			for x in range(1, 15):
				img.set_pixel(x, 5, second)
			var latch := Color(spec.get("third", "#c8c8d0"))
			for y in range(4, 8):
				for x in range(7, 9):
					img.set_pixel(x, y, latch)
		"rift":
			# Swirling energy with see-through gaps (cutout render).
			var hi := second
			for y in SIZE:
				for x in SIZE:
					var cx := x - 7.5
					var cy := y - 7.5
					var a := atan2(cy, cx)
					var r := sqrt(cx * cx + cy * cy)
					var w := sin(a * 3.0 + r * 0.9 + rng.randf() * 0.6)
					if w < -0.55:
						img.set_pixel(x, y, Color(0, 0, 0, 0))
					else:
						var c := base.lerp(hi, clampf((w + 0.2) * 0.8, 0.0, 1.0))
						img.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0))
		"table_top":
			_planks(img, rng, base, v)
			_frame(img, second)
		"table_side":
			_planks(img, rng, base, v)
			_frame(img, second)
			for x in range(3, 13):
				img.set_pixel(x, 5, second)
		"tuft":
			_clear(img)
			_tuft(img, rng, base, v)
		"flower":
			_clear(img)
			_flower(img, rng, base, second)
		"torch":
			# A short stick with a bright flame on top (cross render).
			_clear(img)
			for y in range(7, SIZE):
				img.set_pixel(7, y, _shade(base, 1.0 + rng.randf_range(-v, v)))
				img.set_pixel(8, y, _shade(base, 0.8))
			var flame := [[7, 2, "fff4c0"], [8, 2, "ffe08a"], [6, 3, "ffb347"], [7, 3, "fff4c0"], [8, 3, "fff4c0"], [9, 3, "ffb347"],
					[6, 4, "ff9a2e"], [7, 4, "ffe08a"], [8, 4, "ffe08a"], [9, 4, "ff9a2e"], [7, 5, "ff9a2e"], [8, 5, "ffb347"], [7, 6, "4a3018"], [8, 6, "4a3018"]]
			for f in flame:
				img.set_pixel(f[0], f[1], Color(f[2]))
		"mushroom_plant":
			_clear(img)
			_mushroom_plant(img, base, second)
		"bamboo":
			_clear(img)
			_bamboo(img, rng, base, second)
		"spots":
			_noise(img, rng, base, v)
			_spots(img, rng, second)
		"bands":
			_bands(img, rng, base, second, v)
		"crystal":
			_crystal(img, rng, base, second)
		"snowy_side":
			_noise(img, rng, base, v)
			_grass_top_band(img, rng, second)
		"cactus_side":
			_noise(img, rng, base, v)
			for y in SIZE:
				for x in [1, 5, 10, 14]:
					img.set_pixel(x, y, _shade(base, 0.7))
				if y % 4 == 1:
					img.set_pixel(3 + (y % 8), y, second)
		"bed_top":
			# Blanket with a pillow at one end.
			_noise(img, rng, base, v)
			for y in range(0, 5):
				for x in range(2, 14):
					img.set_pixel(x, y, _shade(second, 1.0 + rng.randf_range(-v, v)))
			for x in SIZE:
				img.set_pixel(x, 5, _shade(base, 0.7))
		"bed_side":
			_clear(img)
			for y in range(4, 10):
				for x in SIZE:
					img.set_pixel(x, y, _shade(base, 1.0 + rng.randf_range(-v, v)))
			for y in range(10, SIZE):
				for x in SIZE:
					var leg := x < 3 or x > 12
					img.set_pixel(x, y, _shade(second, 1.0 + rng.randf_range(-v, v)) if (leg or y < 12) else _shade(second, 0.45))
		"tilled":
			# Dark soil in furrows.
			_noise(img, rng, base, v)
			for y in SIZE:
				if y % 4 == 0:
					for x in SIZE:
						img.set_pixel(x, y, _shade(second, 1.0 + rng.randf_range(-v, v)))
				elif y % 4 == 1:
					for x in SIZE:
						img.set_pixel(x, y, _shade(base, 1.18))
		"crop":
			# Stalks that grow taller with the stage; heads on the last one.
			_clear(img)
			var stage := int(spec.get("stage", 0))
			var stages := int(spec.get("stages", 4))
			var h := 4 + int(float(stage + 1) / stages * 11.0)
			for x in [2, 5, 8, 11, 14]:
				var xx: int = x + rng.randi_range(-1, 0)
				var hh := h - rng.randi_range(0, 2)
				for y in range(SIZE - hh, SIZE):
					img.set_pixel(xx, y, _shade(base, 1.0 + rng.randf_range(-v, v)))
				if stage == stages - 1:
					for y in range(SIZE - hh, SIZE - hh + 4):
						img.set_pixel(xx, y, _shade(second, 1.0 + rng.randf_range(-v, v)))
						if xx + 1 < SIZE and y % 2 == 0:
							img.set_pixel(xx + 1, y, _shade(second, 0.85))
		"root_crop":
			# Leafy tufts; the ripe stage shows the root tops.
			_clear(img)
			var rs := int(spec.get("stage", 0))
			var rstages := int(spec.get("stages", 3))
			var lh := 3 + int(float(rs + 1) / rstages * 8.0)
			for x in [3, 6, 9, 12]:
				for y in range(SIZE - lh - 2, SIZE - 2):
					img.set_pixel(x + (y % 3) - 1, y, _shade(base, 1.0 + rng.randf_range(-v, v)))
				if rs == rstages - 1:
					for y in range(SIZE - 3, SIZE):
						for dx in range(-1, 2):
							img.set_pixel(clampi(x + dx, 0, SIZE - 1), y, _shade(second, 1.0 + rng.randf_range(-v, v)))
		"kelp":
			_clear(img)
			_kelp(img, rng, base, second, v)
		"vines":
			_noise(img, rng, base, v)
			_holes(img, rng, float(spec.get("density", 0.55)))
		_:
			_noise(img, rng, base, v)
	return img


static func _clear(img: Image) -> void:
	img.fill(Color(0, 0, 0, 0))


## Phase 20 Tidewrack: a wavy stalk with blades, seamless top to bottom.
static func _kelp(img: Image, rng: RandomNumberGenerator, base: Color, bulb: Color, v: float) -> void:
	for y in SIZE:
		var x := 7 + roundi(1.4 * sin(y * TAU / SIZE))
		for dx in 2:
			var c := _shade(base, 0.85 + rng.randf_range(-v, v) + 0.1 * dx)
			c.a = 1.0
			img.set_pixel(clampi(x + dx, 0, SIZE - 1), y, c)
		if y % 4 == 1:
			var side := 1 if (y / 4) % 2 == 0 else -1
			for i in 4:
				var bx := x + (2 if side > 0 else -1) + side * i
				var by := y - i / 2
				if bx >= 0 and bx < SIZE and by >= 0:
					var c2 := _shade(base, 1.05 + rng.randf_range(-v, v) - 0.05 * i)
					c2.a = 1.0
					img.set_pixel(bx, by, c2)
					if by + 1 < SIZE:
						img.set_pixel(bx, by + 1, c2.darkened(0.15))
			var bb := x + (1 if side < 0 else 0) - side * 2
			if bb >= 0 and bb < SIZE:
				var c3 := bulb
				c3.a = 1.0
				img.set_pixel(bb, y, c3)


static func _tuft(img: Image, rng: RandomNumberGenerator, base: Color, v: float) -> void:
	for blade in 9:
		var x := rng.randi_range(1, 14)
		var h := rng.randi_range(5, 13)
		var lean := rng.randf_range(-0.25, 0.25)
		for i in h:
			var px := clampi(int(x + lean * i), 0, SIZE - 1)
			var c := _shade(base, 0.75 + 0.4 * float(i) / h + rng.randf_range(-v, v))
			c.a = 1.0
			img.set_pixel(px, SIZE - 1 - i, c)


static func _flower(img: Image, rng: RandomNumberGenerator, petal: Color, stem: Color) -> void:
	for y in range(7, SIZE):
		img.set_pixel(7, y, stem)
	img.set_pixel(6, 11, stem)
	img.set_pixel(8, 12, stem)
	img.set_pixel(5, 10, stem)
	var center := Vector2i(7, 5)
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if absi(dx) + absi(dy) <= 3 and not (absi(dx) == 2 and absi(dy) == 2):
				img.set_pixel(center.x + dx, center.y + dy, _shade(petal, rng.randf_range(0.85, 1.1)))
	img.set_pixel(center.x, center.y, Color(0.95, 0.85, 0.3))


static func _mushroom_plant(img: Image, cap: Color, stem: Color) -> void:
	for y in range(9, 15):
		img.set_pixel(7, y, stem)
		img.set_pixel(8, y, stem)
	for y in range(5, 9):
		var w := 2 + (y - 5)
		for x in range(8 - w, 8 + w):
			img.set_pixel(x, y, _shade(cap, 1.0 - (y - 5) * 0.06))


static func _bamboo(img: Image, rng: RandomNumberGenerator, base: Color, node: Color) -> void:
	for y in SIZE:
		for x in range(6, 10):
			var c := _shade(base, (1.1 if x == 6 else 0.9) + rng.randf_range(-0.05, 0.05))
			if y % 8 == 0:
				c = node
			c.a = 1.0
			img.set_pixel(x, y, c)
	for i in 3:
		img.set_pixel(10 + i, 3 + i, base)
		img.set_pixel(5 - i, 11 - i, base)


static func _spots(img: Image, rng: RandomNumberGenerator, col: Color) -> void:
	for i in 5:
		var cx := rng.randi_range(1, 13)
		var cy := rng.randi_range(1, 13)
		for dy in 2:
			for dx in 2:
				img.set_pixel(cx + dx, cy + dy, col)


static func _bands(img: Image, rng: RandomNumberGenerator, base: Color, second: Color, v: float) -> void:
	for y in SIZE:
		var f := 1.0 + (0.08 if (y / 3) % 2 == 0 else -0.05)
		for x in SIZE:
			var c := _shade(base, f + rng.randf_range(-v, v))
			if y == 0 or y == SIZE - 1:
				c = second
			c.a = 1.0
			img.set_pixel(x, y, c)


static func _crystal(img: Image, rng: RandomNumberGenerator, base: Color, light: Color) -> void:
	for y in SIZE:
		for x in SIZE:
			var d := absf(x - 7.5) + absf(y - 7.5)
			var c := _shade(base, 0.7 + 0.5 * (1.0 - d / 15.0) + rng.randf_range(-0.08, 0.08))
			if (x + y) % 7 == 0 or (x - y + 16) % 9 == 0:
				c = light
			c.a = 1.0
			img.set_pixel(x, y, c)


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
