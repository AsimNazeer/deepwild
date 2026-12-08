class_name BlockRegistry
extends RefCounted
## Central block database.
##
## Blocks are data-driven (data/blocks.json; later also mod packs). Numeric ids
## are assigned in load order and are only valid for the running session:
## every save stores a palette (id -> key) and is remapped on load, so adding
## or reordering blocks in future updates never corrupts old worlds.
##
## The flat lookup tables below are plain packed arrays so worker threads
## (generator, mesher) can read them without touching Objects.

const DEFAULT_PATH := "res://data/blocks.json"

static var defs: Array[BlockDef] = []
static var by_key: Dictionary = {}
static var texture_names: PackedStringArray = PackedStringArray()
static var texture_images: Array[Image] = []
static var texture_array: Texture2DArray
static var initialized := false

# --- thread-safe lookup tables, indexed by block id ---
static var render_tbl := PackedByteArray()
static var opaque_tbl := PackedByteArray()
static var solid_tbl := PackedByteArray()
static var cull_self_tbl := PackedByteArray()
## face_tex[id * 6 + face] = texture array layer
static var face_tex := PackedInt32Array()
static var tint_tbl := PackedByteArray()
static var surface_tbl := PackedByteArray()
static var replace_tbl := PackedByteArray()
## 1 for sea plants that sit in water (BlockDef.wet).
static var wet_tbl := PackedByteArray()

# Frequently used ids (filled after load).
static var AIR := 0
static var WATER := 0
static var LAVA := 0
## Default tints used for item icons and dropped items (plains colours).
const ICON_TINT := [Color(1, 1, 1), Color("79c05a"), Color("59ae30")]


static func init(path: String = DEFAULT_PATH) -> void:
	if initialized:
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("BlockRegistry: cannot open %s" % path)
		return
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("BlockRegistry: invalid JSON in %s" % path)
		return
	var tex_specs: Dictionary = data.get("textures", {})
	for b in data.get("blocks", []):
		_register(b)
	_build_textures(tex_specs)
	_build_tables()
	AIR = id_of("air")
	WATER = id_of("water")
	LAVA = id_of("lava")
	initialized = true


static func _register(b: Dictionary) -> void:
	var d := BlockDef.new()
	d.id = defs.size()
	d.key = String(b["key"])
	d.display_name = String(b.get("name", d.key.capitalize()))
	match String(b.get("render", "cube")):
		"none": d.render = BlockDef.Render.NONE
		"cutout": d.render = BlockDef.Render.CUTOUT
		"liquid": d.render = BlockDef.Render.LIQUID
		"cross": d.render = BlockDef.Render.CROSS
		"shape": d.render = BlockDef.Render.SHAPE
		_: d.render = BlockDef.Render.CUBE
	if d.render == BlockDef.Render.SHAPE:
		d.shape = BlockShapes.parse(String(b.get("shape", "slab")))
	var is_cube := d.render == BlockDef.Render.CUBE
	d.solid = bool(b.get("solid", is_cube or d.render == BlockDef.Render.CUTOUT or d.render == BlockDef.Render.SHAPE))
	d.opaque = bool(b.get("opaque", is_cube))
	d.cull_self = bool(b.get("cull_self", not is_cube))
	d.targetable = bool(b.get("targetable", d.render != BlockDef.Render.NONE and d.render != BlockDef.Render.LIQUID))
	d.replaceable = bool(b.get("replaceable", d.render == BlockDef.Render.NONE or d.render == BlockDef.Render.LIQUID))
	d.hardness = float(b.get("hardness", 1.0))
	d.tool = String(b.get("tool", ""))
	d.min_tier = int(b.get("min_tier", 0))
	d.drop = String(b.get("drop", ""))
	d.drop_count = int(b.get("drop_count", 1))
	d.light = int(b.get("light", 0))
	d.sound = String(b.get("sound", "stone"))
	d.wet = bool(b.get("wet", false))
	d.has_item = bool(b.get("item", d.render != BlockDef.Render.NONE and d.render != BlockDef.Render.LIQUID))
	match String(b.get("tint", "")):
		"grass": d.tint = BlockDef.Tint.GRASS
		"foliage": d.tint = BlockDef.Tint.FOLIAGE
	match d.render:
		BlockDef.Render.CUTOUT, BlockDef.Render.CROSS: d.surface = 1
		BlockDef.Render.LIQUID: d.surface = 3 if String(b.get("surface", "")) == "lava" else 2
	var all_tex := String(b.get("tex", d.key))
	var side := String(b.get("tex_side", all_tex))
	var top := String(b.get("tex_top", all_tex))
	var bottom := String(b.get("tex_bottom", all_tex))
	if d.render == BlockDef.Render.NONE:
		side = ""; top = ""; bottom = ""
	d.tex_names = PackedStringArray([side, side, top, bottom, side, side])
	defs.append(d)
	by_key[d.key] = d


static func _build_textures(specs: Dictionary) -> void:
	texture_names.clear()
	texture_images.clear()
	var layer_of := {}
	for d in defs:
		for face in 6:
			var tn: String = d.tex_names[face]
			if tn == "":
				d.tex_layers[face] = 0
				continue
			if not layer_of.has(tn):
				var spec: Dictionary = specs.get(tn, {})
				if spec.is_empty():
					push_warning("BlockRegistry: no texture spec for '%s'" % tn)
				var img := TextureFactory.make(tn, spec)
				img.generate_mipmaps()
				layer_of[tn] = texture_images.size()
				texture_images.append(img)
				texture_names.append(tn)
			d.tex_layers[face] = layer_of[tn]
	if texture_images.is_empty():
		var img := Image.create(TextureFactory.SIZE, TextureFactory.SIZE, false, Image.FORMAT_RGBA8)
		img.generate_mipmaps()
		texture_images.append(img)
	texture_array = Texture2DArray.new()
	var err := texture_array.create_from_images(texture_images)
	if err != OK:
		push_error("BlockRegistry: Texture2DArray creation failed (%d)" % err)


static func _build_tables() -> void:
	var n := defs.size()
	render_tbl.resize(n)
	opaque_tbl.resize(n)
	solid_tbl.resize(n)
	cull_self_tbl.resize(n)
	face_tex.resize(n * 6)
	tint_tbl.resize(n)
	surface_tbl.resize(n)
	replace_tbl.resize(n)
	wet_tbl.resize(n)
	BlockShapes.shape_tbl.resize(n)
	for d in defs:
		BlockShapes.shape_tbl[d.id] = d.shape
		render_tbl[d.id] = d.render
		opaque_tbl[d.id] = 1 if d.opaque else 0
		solid_tbl[d.id] = 1 if d.solid else 0
		cull_self_tbl[d.id] = 1 if d.cull_self else 0
		tint_tbl[d.id] = d.tint
		surface_tbl[d.id] = d.surface
		replace_tbl[d.id] = 1 if d.replaceable else 0
		wet_tbl[d.id] = 1 if d.wet else 0
		for face in 6:
			face_tex[d.id * 6 + face] = d.tex_layers[face]


## Water, or a sea plant standing in water.
static func is_watery(id: int) -> bool:
	return id == WATER or wet_tbl[id] == 1


static func is_liquid(id: int) -> bool:
	return render_tbl[id] == BlockDef.Render.LIQUID


static func id_of(key: String) -> int:
	var d: BlockDef = by_key.get(key)
	if d == null:
		push_error("BlockRegistry: unknown block '%s'" % key)
		return 0
	return d.id


static func get_def(id: int) -> BlockDef:
	if id < 0 or id >= defs.size():
		return defs[0]
	return defs[id]


static func get_by_key(key: String) -> BlockDef:
	return by_key.get(key)


static func count() -> int:
	return defs.size()


## Key list in id order; stored in every save file.
static func palette() -> PackedStringArray:
	var p := PackedStringArray()
	for d in defs:
		p.append(d.key)
	return p


## Builds an old-id -> current-id table for a saved palette, or an empty array
## when no remapping is needed.
static func remap_table(saved_palette: PackedStringArray) -> PackedInt32Array:
	var identical := saved_palette.size() <= defs.size()
	if identical:
		for i in saved_palette.size():
			if saved_palette[i] != defs[i].key:
				identical = false
				break
	if identical:
		return PackedInt32Array()
	var tbl := PackedInt32Array()
	tbl.resize(maxi(saved_palette.size(), 1))
	for i in saved_palette.size():
		var d: BlockDef = by_key.get(saved_palette[i])
		if d == null:
			push_warning("BlockRegistry: saved block '%s' no longer exists, replaced by air" % saved_palette[i])
			tbl[i] = 0
		else:
			tbl[i] = d.id
	return tbl
