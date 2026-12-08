class_name ItemIcons
extends RefCounted
## Procedural 32x32 pixel icons for Phase 4 items (tools, armour, materials,
## food). Returns false for shapes it does not know so ItemRegistry can fall
## back to its own shapes.

const OUTLINE := Color(0.1, 0.08, 0.07)


static func draw(img: Image, shape: String, c: Color, c2: Color) -> bool:
	var dark := c.darkened(0.4)
	var hi := c.lightened(0.35)
	match shape:
		"stick":
			_line(img, Vector2(7, 26), Vector2(24, 7), 2, c, dark)
		"coal":
			_blob(img, Vector2(16, 17), 9.0, c, c.lightened(0.25), 11)
		"ingot":
			for y in range(11, 22):
				var inset := (y - 11) / 3
				for x in range(5 + (3 - inset), 27 - (3 - inset)):
					var col := hi if y < 13 else (dark if y > 19 else c)
					img.set_pixel(x, y, col)
			_rect_outline(img, Rect2i(5, 11, 22, 11), dark)
		"gem":
			for y in range(5, 28):
				var half := 11 - absi(y - 13) if y <= 13 else int((27 - y) * 0.8)
				for x in range(16 - half, 16 + half + 1):
					var col := hi if (x < 16 and y < 14) else (dark if x > 18 else c)
					img.set_pixel(x, y, col)
		"brick":
			for y in range(11, 21):
				for x in range(4, 28):
					img.set_pixel(x, y, dark if (y == 11 or y == 20 or x == 4 or x == 27) else c)
			for x in range(6, 26):
				img.set_pixel(x, 13, hi)
		"apple":
			_disc(img, Vector2(16, 18), 10.0, c, dark)
			_disc(img, Vector2(12, 14), 3.0, hi, hi)
			_line(img, Vector2(16, 9), Vector2(18, 4), 1, Color("5a3a1e"), Color("5a3a1e"))
			_disc(img, Vector2(21, 6), 2.5, Color("3c9a3a"), Color("2a6a28"))
		"mushroom":
			for y in range(6, 17):
				for x in range(5, 27):
					if Vector2(x - 16, (y - 16) * 1.6).length() < 11.0:
						img.set_pixel(x, y, dark if y > 14 else c)
			for y in range(16, 27):
				for x in range(13, 19):
					img.set_pixel(x, y, Color("e8dcc4") if x < 18 else Color("b8ac94"))
		"pickaxe":
			_line(img, Vector2(7, 27), Vector2(21, 11), 2, c2, c2.darkened(0.4))
			_arc(img, Vector2(20, 12), 11.0, 3, c, dark)
		"axe":
			_line(img, Vector2(7, 27), Vector2(22, 8), 2, c2, c2.darkened(0.4))
			for y in range(5, 17):
				for x in range(17, 28):
					if Vector2(x - 20, y - 11).length() < 7.0 and x - 17 > (y - 5) / 3:
						img.set_pixel(x, y, hi if x > 24 else c)
			_line(img, Vector2(17, 7), Vector2(22, 12), 1, dark, dark)
		"shovel":
			_line(img, Vector2(6, 28), Vector2(19, 13), 2, c2, c2.darkened(0.4))
			_disc(img, Vector2(22, 10), 6.0, c, dark)
			_disc(img, Vector2(21, 9), 2.0, hi, hi)
		"sword":
			_line(img, Vector2(11, 21), Vector2(26, 6), 2, c, dark)
			_line(img, Vector2(13, 19), Vector2(25, 7), 0, hi, hi)
			_line(img, Vector2(7, 19), Vector2(13, 25), 1, Color("4a3622"), Color("2a1e12"))
			_line(img, Vector2(5, 27), Vector2(10, 22), 1, c2, c2.darkened(0.4))
		"striker":
			# Iron ring with a coal spark stone.
			for i in 40:
				var a := lerpf(PI * 0.3, PI * 1.9, float(i) / 39.0)
				var p := Vector2(13, 17) + Vector2(cos(a), sin(a)) * 8.0
				_put(img, int(p.x), int(p.y), c)
				_put(img, int(p.x) + 1, int(p.y), dark)
			_blob(img, Vector2(23, 10), 4.5, Color("2c2c30"), Color("5a5a60"), 3)
			_put(img, 18, 13, Color("ffd27a"))
			_put(img, 19, 12, Color("ffb040"))
			_put(img, 17, 12, Color("ffe8a0"))
		"helmet":
			for y in range(7, 22):
				for x in range(6, 26):
					var inside := Vector2(x - 16, (y - 17) * 1.2).length() < 11.0
					var visor := y > 15 and x > 9 and x < 22
					if inside and not visor:
						img.set_pixel(x, y, hi if y < 11 else c)
			_outline_pass(img, dark)
		"chestplate":
			for y in range(5, 28):
				for x in range(4, 28):
					var arm := y < 14 and (x < 9 or x > 22)
					var body := x >= 9 and x <= 22
					var neck := y < 9 and x > 12 and x < 19
					if (arm or body) and not neck:
						img.set_pixel(x, y, hi if x < 13 else c)
			_outline_pass(img, dark)
		"leggings":
			for y in range(5, 28):
				for x in range(7, 25):
					var waist := y < 11
					var leg := (x < 15 or x > 16)
					if waist or leg:
						img.set_pixel(x, y, hi if y < 8 else c)
			_outline_pass(img, dark)
		"boots":
			for y in range(12, 26):
				for x in range(3, 29):
					var left := x < 14 and (y > 19 or x > 7)
					var right := x > 17 and (y > 19 or x < 24)
					if left or right:
						img.set_pixel(x, y, hi if y < 15 else c)
			_outline_pass(img, dark)
		"feather":
			_line(img, Vector2(8, 27), Vector2(24, 5), 0, dark, dark)
			for i in 16:
				var p := Vector2(8, 27).lerp(Vector2(24, 5), float(i + 3) / 19.0)
				_line(img, p, p + Vector2(-5, -2), 0, c, c)
				_line(img, p, p + Vector2(3, 4), 0, hi, hi)
		"egg":
			for y in range(6, 28):
				for x in range(6, 27):
					var e := Vector2((x - 16) / 9.0, (y - 18) / (11.0 if y < 18 else 9.0))
					if e.length() < 1.0:
						img.set_pixel(x, y, hi if x < 13 and y < 15 else c)
			_outline_pass(img, dark)
			for k in 6:
				_put(img, 11 + (k * 7) % 11, 10 + (k * 5) % 14, Color("8a6a4a"))
		"hoe":
			_line(img, Vector2(7, 27), Vector2(21, 9), 2, c2, c2.darkened(0.4))
			for y in range(6, 10):
				for x in range(16, 27):
					img.set_pixel(x, y, hi if y == 6 else c)
			_line(img, Vector2(25, 9), Vector2(26, 13), 1, c, dark)
		"seeds":
			for p in [Vector2(10, 12), Vector2(18, 9), Vector2(22, 17), Vector2(13, 20), Vector2(19, 24), Vector2(8, 25)]:
				for y in range(int(p.y) - 2, int(p.y) + 3):
					for x in range(int(p.x) - 1, int(p.x) + 2):
						_put(img, x, y, hi if y < p.y else c)
				_put(img, int(p.x), int(p.y) + 2, dark)
		"grain":
			_line(img, Vector2(16, 28), Vector2(16, 12), 0, Color("8a7a30"), Color("8a7a30"))
			for k in 5:
				var y0 := 5 + k * 3
				_disc(img, Vector2(13, y0 + 1), 2.2, c, dark)
				_disc(img, Vector2(19, y0 + 2), 2.2, c, dark)
		"bread":
			for y in range(10, 24):
				for x in range(4, 28):
					if Vector2((x - 16) / 12.0, (y - 18) / 7.0).length() < 1.0 and y < 23:
						img.set_pixel(x, y, hi if y < 14 else (dark if y > 20 else c))
			for k in 3:
				_line(img, Vector2(9 + k * 6, 12), Vector2(12 + k * 6, 16), 0, dark, dark)
		"root":
			for y in range(10, 29):
				var half := int((29 - y) * 0.28)
				for x in range(16 - half, 17 + half):
					img.set_pixel(x, y, hi if x < 16 else c)
			_outline_pass(img, dark)
			for k in 3:
				_line(img, Vector2(16, 10), Vector2(10 + k * 6, 3), 1, Color("4f9a34"), Color("2f6a1e"))
		"fish":
			for y in range(9, 24):
				for x in range(4, 25):
					if Vector2((x - 14) / 10.0, (y - 16) / 6.0).length() < 1.0:
						img.set_pixel(x, y, hi if y < 14 else c)
			for y in range(10, 23):
				var w := absi(y - 16)
				for x in range(24, 24 + 6 - w / 2):
					_put(img, x, y, c)
			_outline_pass(img, dark)
			_put(img, 8, 14, Color(0.05, 0.05, 0.05))
		"rod":
			_line(img, Vector2(5, 28), Vector2(25, 4), 1, c2, c2.darkened(0.4))
			for i in 20:
				_put(img, 26, 5 + i, Color(0.85, 0.85, 0.85, 0.9))
			_disc(img, Vector2(26, 26), 2.0, Color("d83030"), Color("f0f0f0"))
		"bed":
			for y in range(14, 24):
				for x in range(3, 29):
					img.set_pixel(x, y, c if x > 10 else Color("eeeeee"))
			for y in range(24, 28):
				for x in [4, 5, 26, 27]:
					img.set_pixel(x, y, Color("6e4e2c"))
			_outline_pass(img, dark)
		"bottle":
			# Glass outline; c = liquid colour (alpha 0 = empty).
			var glass := Color(0.85, 0.92, 1.0, 0.55)
			for y in range(14, 29):
				for x in range(8, 25):
					if Vector2((x - 16) / 8.5, (y - 21) / 7.5).length() < 1.0:
						var liquid := c.a > 0.0 and y > 16
						img.set_pixel(x, y, (hi if (x < 13 and y < 22) else c) if liquid else glass)
			for y in range(6, 15):
				for x in range(14, 19):
					img.set_pixel(x, y, glass)
			for x in range(13, 20):
				img.set_pixel(x, 5, Color("8a6a44"))
				img.set_pixel(x, 6, Color("8a6a44"))
			_outline_pass(img, Color(0.25, 0.3, 0.4))
		"crown":
			for y in range(14, 24):
				for x in range(5, 27):
					img.set_pixel(x, y, hi if y < 16 else c)
			for k in 4:
				var cx := 7 + k * 6
				for y in range(6, 14):
					var w := (y - 6) / 3
					for x in range(cx - w, cx + w + 1):
						_put(img, x, y, c)
				_put(img, cx, 5, Color("e070ff"))
			for k in 3:
				_put(img, 10 + k * 6, 19, Color("e070ff"))
				_put(img, 11 + k * 6, 19, Color("e070ff"))
			_outline_pass(img, dark)
		"beacon":
			_disc(img, Vector2(16, 14), 8.0, c, dark)
			_disc(img, Vector2(13, 11), 2.5, hi, hi)
			for y in range(22, 28):
				for x in range(8, 25):
					img.set_pixel(x, y, Color("1c1628") if y > 23 else Color("3a3050"))
			_outline_pass(img, Color(0.1, 0.05, 0.15))
		"wand":
			_line(img, Vector2(6, 27), Vector2(21, 12), 2, Color("8a6a44"), Color("4a3a24"))
			_disc(img, Vector2(23, 9), 5.0, c, dark)
			_disc(img, Vector2(21.5, 7.5), 1.5, hi, hi)
		"bow":
			# Limb: an arc from top-right to bottom-left; string: straight line.
			for i in 23:
				var t := float(i) / 22.0
				var a := lerpf(-PI * 0.25, PI * 0.75, t)
				var p := Vector2(12, 12) + Vector2(cos(a - PI * 0.25), sin(a - PI * 0.25)) * 14.0
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						_put(img, int(p.x) + dx, int(p.y) + dy, dark if (absi(dx) + absi(dy)) == 2 else c)
			_line(img, Vector2(25, 3), Vector2(3, 25), 0, c2, c2)
			_disc(img, Vector2(17, 17), 2.0, Color("5a3a1e"), Color("3a2410"))
		"arrow_tip":
			for i in range(5, 26):
				_put(img, i, 31 - i, Color("8a6a44"))
				_put(img, i, 30 - i, Color("6a4a2c"))
			for k in range(0, 6):
				_put(img, 21 + k, 5, c)
				_put(img, 26, 5 + k, c)
				_put(img, 22 + k, 6, c)
				_put(img, 25, 4 + k, c)
			for k in range(0, 5):
				_put(img, 4 + k, 24, Color("f0ece0"))
				_put(img, 7, 23 + k, Color("f0ece0"))
		"paper":
			for y in range(6, 27):
				for x in range(8, 25):
					img.set_pixel(x, y, c if (y - 6) % 4 != 3 or x < 11 or x > 21 else c.darkened(0.25))
			_rect_outline(img, Rect2i(8, 6, 17, 21), dark)
		"compass":
			_disc(img, Vector2(16, 16), 11.0, c, dark)
			_disc(img, Vector2(16, 16), 8.0, Color("f4f0e4"), Color("8a8a90"))
			_line(img, Vector2(16, 16), Vector2(16, 9), 0, Color("d83030"), Color("d83030"))
			_line(img, Vector2(15, 16), Vector2(15, 10), 0, Color("d83030"), Color("d83030"))
			_line(img, Vector2(16, 17), Vector2(16, 23), 0, Color("40404a"), Color("40404a"))
			_put(img, 16, 16, Color("202020"))
		"map":
			for y in range(5, 28):
				for x in range(5, 28):
					var land := sin(x * 0.45) + cos(y * 0.38) > 0.2
					img.set_pixel(x, y, Color("7cb860") if land else Color("6a9ad8"))
			for y in range(5, 28):
				for x in [5, 6, 26, 27]:
					img.set_pixel(x, y, c)
			for x in range(5, 28):
				for y in [5, 6, 26, 27]:
					img.set_pixel(x, y, c)
			_put(img, 18, 14, Color("d83030"))
			_put(img, 17, 13, Color("d83030"))
			_put(img, 19, 15, Color("d83030"))
			_rect_outline(img, Rect2i(4, 4, 25, 25), dark)
		"boat":
			for y in range(14, 23):
				var inset := maxi(0, y - 18)
				for x in range(3 + inset * 2, 29 - inset * 2):
					img.set_pixel(x, y, hi if y < 16 else c)
			for y in range(10, 15):
				img.set_pixel(4, y, c)
				img.set_pixel(27, y, c)
			_outline_pass(img, dark)
		"saddle":
			# Seat with a raised back, a flap hanging down and a steel stirrup.
			for y in range(11, 17):
				for x in range(5, 27):
					var arch := absi(x - 16) * absi(x - 16) / 24
					if y >= 11 + arch:
						img.set_pixel(x, y, hi if y < 13 + arch else c)
			for y in range(7, 12):
				for x in range(21, 26):
					img.set_pixel(x, y, c)
			for y in range(16, 24):
				for x in range(10, 20):
					img.set_pixel(x, y, c.darkened(0.15))
			for k in range(22, 28):
				_put(img, 13, k, Color("c8c8d0"))
			for x in range(11, 16):
				_put(img, x, 28, Color("c8c8d0"))
			_outline_pass(img, dark)
		"gel":
			# A soft see-through drop with a bright core.
			for y in range(6, 28):
				for x in range(5, 28):
					var e := Vector2((x - 16) / 10.5, (y - 18) / (12.0 if y < 18 else 9.5))
					if e.length() < 1.0:
						var col := c
						col.a = 0.75
						img.set_pixel(x, y, hi if e.length() < 0.35 else col)
			_outline_pass(img, dark)
		"scale":
			# Overlapping dark scales.
			for row in 3:
				for k in 3:
					var cx := 9 + k * 7 + (row % 2) * 3
					var cy := 9 + row * 7
					for y in range(cy, cy + 8):
						for x in range(cx - 4, cx + 4):
							if Vector2(x - cx, (y - cy) * 0.8).length() < 4.2:
								img.set_pixel(x, y, hi if y < cy + 2 else c)
			_outline_pass(img, dark)
		"scrap":
			_blob(img, Vector2(16, 17), 9.0, c, c.lightened(0.25), 5)
			for i in 6:
				_put(img, 11 + i * 2, 13 + (i % 3) * 3, Color("d8a040"))
		_:
			return false
	return true


static func _put(img: Image, x: int, y: int, col: Color) -> void:
	if x >= 0 and y >= 0 and x < 32 and y < 32:
		img.set_pixel(x, y, col)


static func _line(img: Image, a: Vector2, b: Vector2, r: int, col: Color, edge: Color) -> void:
	var n := int(a.distance_to(b)) + 1
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var e := absi(dx) == r or absi(dy) == r
				_put(img, int(p.x) + dx, int(p.y) + dy, edge if (e and r > 0) else col)


static func _disc(img: Image, c: Vector2, r: float, fill: Color, edge: Color) -> void:
	for y in range(int(c.y - r) - 1, int(c.y + r) + 2):
		for x in range(int(c.x - r) - 1, int(c.x + r) + 2):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d <= r:
				_put(img, x, y, edge if d > r - 1.3 else fill)


static func _blob(img: Image, c: Vector2, r: float, fill: Color, spot: Color, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	_disc(img, c, r, fill, fill.darkened(0.3))
	for i in 8:
		_put(img, int(c.x + rng.randf_range(-r * 0.6, r * 0.6)), int(c.y + rng.randf_range(-r * 0.6, r * 0.6)), spot)


static func _arc(img: Image, c: Vector2, r: float, w: int, fill: Color, edge: Color) -> void:
	# Pick head: an arc over the end of the handle, tips pointing down-left
	# and down-right of the handle end.
	for i in 25:
		var a := lerpf(-PI * 0.95, -PI * 0.05, float(i) / 24.0) + PI * 0.25
		var p := c + Vector2(cos(a), sin(a)) * r * 0.75
		for dy in range(-w / 2, w / 2 + 1):
			for dx in range(-w / 2, w / 2 + 1):
				_put(img, int(p.x) + dx, int(p.y) + dy, fill if dy == 0 else edge)


static func _rect_outline(img: Image, r: Rect2i, col: Color) -> void:
	for x in range(r.position.x, r.end.x):
		_put(img, x, r.position.y, col)
		_put(img, x, r.end.y - 1, col)
	for y in range(r.position.y, r.end.y):
		_put(img, r.position.x, y, col)
		_put(img, r.end.x - 1, y, col)


## Darkens every filled pixel that touches transparency (simple outline).
static func _outline_pass(img: Image, col: Color) -> void:
	var src := img.duplicate()
	for y in 32:
		for x in 32:
			if src.get_pixel(x, y).a < 0.5:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x < 0 or q.y < 0 or q.x > 31 or q.y > 31 or src.get_pixel(q.x, q.y).a < 0.5:
					img.set_pixel(x, y, col)
					break
