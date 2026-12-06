class_name GenSettings
extends RefCounted
## Player-facing world generation options, stored in level.json under "gen".

var biome_scale := 1.0        # 0.5 small biomes .. 2.0 huge biomes
var terrain_scale := 1.0      # mountain height multiplier (1.6 = amplified)
var caves := true
var structures := true
var ores := true
var disabled_biomes: PackedStringArray = PackedStringArray()


static func from_dict(d: Dictionary) -> GenSettings:
	var g := GenSettings.new()
	g.biome_scale = clampf(float(d.get("biome_scale", 1.0)), 0.25, 4.0)
	g.terrain_scale = clampf(float(d.get("terrain_scale", 1.0)), 0.3, 2.0)
	g.caves = bool(d.get("caves", true))
	g.structures = bool(d.get("structures", true))
	g.ores = bool(d.get("ores", true))
	g.disabled_biomes = PackedStringArray(d.get("disabled_biomes", []))
	return g


func to_dict() -> Dictionary:
	return {
		"biome_scale": biome_scale, "terrain_scale": terrain_scale,
		"caves": caves, "structures": structures, "ores": ores,
		"disabled_biomes": Array(disabled_biomes),
	}
