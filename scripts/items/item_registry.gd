class_name ItemRegistry
extends RefCounted
## Item database. Items are referenced by string key everywhere (inventory,
## saves, recipes, network packets) so content can be added without breaking
## existing saves.

static var items: Dictionary = {}
static var order: PackedStringArray = PackedStringArray()
static var _icons: Dictionary = {}
static var initialized := false


static func init() -> void:
	if initialized:
		return
	BlockRegistry.init()
	for d in BlockRegistry.defs:
		if not d.has_item:
			continue
		var it := ItemDef.new()
		it.key = d.key
		it.display_name = d.display_name
		it.kind = ItemDef.Kind.BLOCK
		it.block_id = d.id
		register(it)
	_register_buckets()
	_register_materials()
	ItemContent.register_all()
	initialized = true


## Creature drops. Food values arrive with hunger in Phase 4.
static func _register_materials() -> void:
	for spec in [
			["rot_flesh", "Rot Flesh", "blob", Color("7a8a4a")],
			["bone", "Bone", "bone", Color("e6e0cc")],
			["arrow", "Arrow", "arrow", Color("8a6a44")],
			["blast_spores", "Blast Spores", "dust", Color("e07a32")],
			["silk_thread", "Silk Thread", "thread", Color("e8e8f0")],
			["raw_mossback", "Raw Mossback", "meat", Color("c8645a")],
			["raw_woolhorn", "Raw Woolhorn", "meat", Color("d0706a")],
			["raw_boar", "Raw Bristleboar", "meat", Color("e08a80")],
			["raw_hopkit", "Raw Hopkit", "meat", Color("c87a6a")],
			["raw_pebblehen", "Raw Pebblehen", "meat", Color("e8b0a0")],
			["feather", "Feather", "feather", Color("f0ece0")],
			["speckled_egg", "Speckled Egg", "egg", Color("e8dcc0")],
			["silverfin", "Silverfin", "fish", Color("b8c8d8")],
			["ember_carp", "Ember Carp", "fish", Color("e0703a")],
			["glowgill", "Glowgill", "fish", Color("6ae0c8")]]:
		var it := ItemDef.new()
		it.key = spec[0]
		it.display_name = spec[1]
		it.kind = ItemDef.Kind.MATERIAL
		it.icon_shape = spec[2]
		it.icon_color = spec[3]
		register(it)


static func _register_buckets() -> void:
	for spec in [["bucket", "Bucket", "empty", 16], ["water_bucket", "Water Bucket", "water", 1],
			["lava_bucket", "Lava Bucket", "lava", 1]]:
		var it := ItemDef.new()
		it.key = spec[0]
		it.display_name = spec[1]
		it.kind = ItemDef.Kind.TOOL
		it.bucket = spec[2]
		it.max_stack = spec[3]
		register(it)



static func register(it: ItemDef) -> void:
	if not items.has(it.key):
		order.append(it.key)
	items[it.key] = it


static func get_item(key: String) -> ItemDef:
	return items.get(key)


static func exists(key: String) -> bool:
	return items.has(key)


## Isometric 32x32 icon rendered from the block's own textures.
static func get_icon(key: String) -> Texture2D:
	if _icons.has(key):
		return _icons[key]
	var it: ItemDef = items.get(key)
	if it == null:
		return null
	var img: Image
	if it.block_id >= 0:
		img = render_block_icon(it.block_id)
	elif it.bucket != "":
		img = render_bucket_icon(it.bucket)
	elif it.icon_shape != "":
		img = render_shape_icon(it.icon_shape, it.icon_color, it.icon_color2)
	else:
		img = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var tex := ImageTexture.create_from_image(img)
	_icons[key] = tex
	return tex


## Small procedural pixel icons for material items.
static func render_shape_icon(shape: String, c: Color, c2: Color = Color("6e4e2c")) -> Image:
	var out := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var dark := c.darkened(0.45)
	var hi := c.lightened(0.3)
	if ItemIcons.draw(out, shape, c, c2):
		return out
	match shape:
		"bone":
			for i in range(6, 26):
				for w in range(-1, 2):
					out.set_pixel(i, 31 - i + w, c)
			for k in [Vector2i(5, 24), Vector2i(7, 27), Vector2i(24, 4), Vector2i(27, 7)]:
				_disc(out, k, 3, c, dark)
		"arrow":
			for i in range(5, 26):
				out.set_pixel(i, 31 - i, c)
				out.set_pixel(i, 30 - i, c.darkened(0.2))
			for k in range(0, 5):
				out.set_pixel(24 + k - 2, 5, Color("9aa0a8"))
				out.set_pixel(26, 3 + k, Color("9aa0a8"))
			for k in range(0, 5):
				out.set_pixel(4 + k, 24, Color("f0ece0"))
				out.set_pixel(7, 23 + k, Color("f0ece0"))
		"dust":
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			for i in 70:
				var p := Vector2i(16 + int(rng.randfn(0, 5)), 18 + int(rng.randfn(0, 4)))
				if p.x >= 0 and p.x < 32 and p.y >= 0 and p.y < 32:
					out.set_pixel(p.x, p.y, c if rng.randf() < 0.7 else hi)
		"thread":
			for t in 120:
				var a := t / 120.0 * TAU * 2.0
				var r := 10.0 - t / 24.0
				var p := Vector2i(16 + int(cos(a) * r), 16 + int(sin(a) * r))
				out.set_pixel(clampi(p.x, 0, 31), clampi(p.y, 0, 31), c if t % 7 != 0 else dark)
		"meat":
			_disc(out, Vector2i(16, 16), 10, c, dark)
			_disc(out, Vector2i(13, 13), 3, hi, hi)
			_disc(out, Vector2i(22, 22), 3, Color("f0e6d6"), Color("c8bca8"))
		_:
			_disc(out, Vector2i(16, 16), 10, c, dark)
			_disc(out, Vector2i(12, 12), 3, hi, hi)
			_disc(out, Vector2i(20, 19), 2, dark, dark)
	return out


static func _disc(img: Image, c: Vector2i, r: int, fill: Color, edge: Color) -> void:
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			if x < 0 or y < 0 or x > 31 or y > 31:
				continue
			var d := Vector2(x - c.x, y - c.y).length()
			if d <= r:
				img.set_pixel(x, y, edge if d > r - 1.2 else fill)


## Simple metal pail, optionally filled with liquid.
static func render_bucket_icon(fill: String) -> Image:
	var out := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var metal := Color("b8bcc4")
	var dark := Color("70747c")
	var liquid := Color(0, 0, 0, 0)
	if fill == "water":
		liquid = Color("3a6fd8")
	elif fill == "lava":
		liquid = Color("f07a18")
	for y in range(8, 29):
		var t := float(y - 8) / 20.0
		var half := int(round(lerpf(11.0, 7.0, t)))
		for x in range(16 - half, 16 + half):
			var edge := x == 16 - half or x == 16 + half - 1 or y == 28
			var c := dark if edge else metal.darkened(0.12 * float(x - (16 - half)) / float(half * 2))
			out.set_pixel(x, y, c)
	# Rim and opening.
	for x in range(4, 28):
		out.set_pixel(x, 7, dark)
		out.set_pixel(x, 8, dark)
	for x in range(6, 26):
		for y in range(9, 11):
			out.set_pixel(x, y, liquid if liquid.a > 0.0 else Color("2c2e33"))
	# Handle.
	for i in range(0, 13):
		var a := PI * float(i) / 12.0
		var px := 16 + int(round(cos(a) * 11.0))
		var py := 7 - int(round(sin(a) * 5.0))
		out.set_pixel(clampi(px, 0, 31), clampi(py, 0, 31), dark)
	return out


static func render_block_icon(block_id: int) -> Image:
	var d := BlockRegistry.get_def(block_id)
	if d.render == BlockDef.Render.CROSS:
		return _flat_icon(d)
	var top: Image = _layer_image(d.tex_layers[VC.Face.POS_Y])
	var side: Image = _layer_image(d.tex_layers[VC.Face.POS_X])
	var out := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	# Cube corners (pixels): top face spans T0 + a*A + b*B, a,b in [0,16].
	var A := Vector2(15.0, 7.5) / 16.0
	var B := Vector2(-15.0, 7.5) / 16.0
	var D := Vector2(0.0, 15.0) / 16.0
	var A2 := Vector2(15.0, -7.5) / 16.0
	var tint: Color = BlockRegistry.ICON_TINT[d.tint]
	var white := Color(1, 1, 1)
	var side_tint := tint if d.tint == BlockDef.Tint.FOLIAGE else white
	var faces := [
		[Vector2(16, 1), A, B, top, 1.0, tint],
		[Vector2(1, 8.5), A, D, side, 0.78, side_tint],
		[Vector2(16, 16), A2, D, side, 0.6, side_tint],
	]
	for py in 32:
		for px in 32:
			var p := Vector2(px + 0.5, py + 0.5)
			for f in faces:
				var o: Vector2 = f[0]
				var e1: Vector2 = f[1]
				var e2: Vector2 = f[2]
				var det := e1.x * e2.y - e1.y * e2.x
				var r := p - o
				var a := (r.x * e2.y - r.y * e2.x) / det
				var b := (e1.x * r.y - e1.y * r.x) / det
				if a >= 0.0 and a < 16.0 and b >= 0.0 and b < 16.0:
					var src: Image = f[3]
					var c := src.get_pixel(int(a), int(b))
					if c.a < 0.5:
						continue
					var s: float = f[4]
					var tc: Color = f[5]
					out.set_pixel(px, py, Color(c.r * s * tc.r, c.g * s * tc.g, c.b * s * tc.b, 1.0))
					break
	return out


## Plants: the sprite itself, tinted with the default biome colour.
static func _flat_icon(d: BlockDef) -> Image:
	var src := _layer_image(d.tex_layers[VC.Face.POS_X])
	var tint: Color = BlockRegistry.ICON_TINT[d.tint]
	var out := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var sw := src.get_width()
	for py in 32:
		for px in 32:
			var c := src.get_pixel(px * sw / 32, py * sw / 32)
			if c.a < 0.5:
				continue
			out.set_pixel(px, py, Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, 1.0))
	return out


static func _layer_image(layer: int) -> Image:
	var src: Image = BlockRegistry.texture_images[layer].duplicate()
	src.clear_mipmaps()
	return src
