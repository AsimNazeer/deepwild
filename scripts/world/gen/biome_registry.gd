class_name BiomeRegistry
extends RefCounted
## Biome library loaded from data/biomes.json. Every world uses the same
## library; where each biome appears depends on the world seed (Climate).
## Lookup tables are packed arrays so generator/mesher threads can read them.

const PATH := "res://data/biomes.json"

class Biome:
	var id := 0
	var key := ""
	var display_name := ""
	var category := ""
	var grass_color := Color.WHITE
	var foliage_color := Color.WHITE
	var surface := 0
	var filler := 0
	var underwater := 0
	var temperature := 0.5
	var weather := "rain"
	## [[tree_type: String, weight: float], ...]
	var trees: Array = []
	var tree_density := 0.0
	## [[block_id: int, chance per column: float], ...]
	var plants: Array = []
	var features: PackedStringArray = PackedStringArray()
	var ore_bonus: Dictionary = {}
	var ambience := ""
	var mobs: PackedStringArray = PackedStringArray()

	func has_feature(f: String) -> bool:
		return features.has(f)


static var biomes: Array[Biome] = []
static var by_key: Dictionary = {}
static var grass_colors := PackedColorArray()
static var foliage_colors := PackedColorArray()
static var initialized := false


static func init() -> void:
	if initialized:
		return
	BlockRegistry.init()
	var data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("BiomeRegistry: cannot parse %s" % PATH)
		return
	for e in data.get("biomes", []):
		var b := Biome.new()
		b.id = biomes.size()
		b.key = String(e["key"])
		b.display_name = String(e.get("name", b.key.capitalize()))
		b.category = String(e.get("category", ""))
		b.grass_color = Color(e.get("grass_color", "#79c05a"))
		b.foliage_color = Color(e.get("foliage_color", "#59ae30"))
		b.surface = BlockRegistry.id_of(String(e.get("surface", "grass")))
		b.filler = BlockRegistry.id_of(String(e.get("filler", "dirt")))
		b.underwater = BlockRegistry.id_of(String(e.get("underwater", "sand")))
		b.temperature = float(e.get("temperature", 0.5))
		b.weather = String(e.get("weather", "rain"))
		b.trees = e.get("trees", [])
		b.tree_density = float(e.get("tree_density", 0.0))
		for pl in e.get("plants", []):
			b.plants.append([BlockRegistry.id_of(String(pl[0])), float(pl[1])])
		b.features = PackedStringArray(e.get("features", []))
		b.ore_bonus = e.get("ore_bonus", {})
		b.ambience = String(e.get("ambience", ""))
		b.mobs = PackedStringArray(e.get("mobs", []))
		biomes.append(b)
		by_key[b.key] = b
		grass_colors.append(b.grass_color)
		foliage_colors.append(b.foliage_color)
	initialized = true


static func id_of(key: String) -> int:
	var b: Biome = by_key.get(key)
	if b == null:
		push_error("BiomeRegistry: unknown biome '%s'" % key)
		return 0
	return b.id


static func get_biome(id: int) -> Biome:
	if biomes.is_empty():
		init()  # a joiner can ask before any terrain generator has loaded the list
		if biomes.is_empty():
			return null
	return biomes[clampi(id, 0, biomes.size() - 1)]


static func surface_keys() -> PackedStringArray:
	var out := PackedStringArray()
	for b in biomes:
		if b.category != "underground":
			out.append(b.key)
	return out
