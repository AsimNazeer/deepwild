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
	initialized = true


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
	else:
		img = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var tex := ImageTexture.create_from_image(img)
	_icons[key] = tex
	return tex


static func render_block_icon(block_id: int) -> Image:
	var d := BlockRegistry.get_def(block_id)
	var top: Image = _layer_image(d.tex_layers[VC.Face.POS_Y])
	var side: Image = _layer_image(d.tex_layers[VC.Face.POS_X])
	var out := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	# Cube corners (pixels): top face spans T0 + a*A + b*B, a,b in [0,16].
	var A := Vector2(15.0, 7.5) / 16.0
	var B := Vector2(-15.0, 7.5) / 16.0
	var D := Vector2(0.0, 15.0) / 16.0
	var A2 := Vector2(15.0, -7.5) / 16.0
	var faces := [
		[Vector2(16, 1), A, B, top, 1.0],
		[Vector2(1, 8.5), A, D, side, 0.78],
		[Vector2(16, 16), A2, D, side, 0.6],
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
					out.set_pixel(px, py, Color(c.r * s, c.g * s, c.b * s, 1.0))
					break
	return out


static func _layer_image(layer: int) -> Image:
	var src: Image = BlockRegistry.texture_images[layer].duplicate()
	src.clear_mipmaps()
	return src
