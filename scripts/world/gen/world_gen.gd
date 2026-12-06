class_name WorldGen
extends RefCounted
## Picks the generator for a world/dimension. Every generator offers
## generate_column(cx, cz) -> [blocks, biomes], biome_map(cx, cz) and
## surface_height(wx, wz).
##
## gen_version 1 = the Phase 2 generator (kept so old worlds keep their
## terrain at unexplored borders); 2 = the climate/biome generator.

const CURRENT_VERSION := 2
const DIMENSIONS: Array[String] = ["overworld", "emberdeep", "skylands", "hollow_reach"]


static func make(world_seed: int, world_type: int, gen_version: int, dimension: String, settings: GenSettings) -> RefCounted:
	if dimension != "overworld" and dimension != "":
		return DimensionGen.new(world_seed, dimension)
	if world_type != TerrainGenerator.WorldType.DEFAULT or gen_version < 2:
		return TerrainGenerator.new(world_seed, world_type)
	return OverworldGen.new(world_seed, settings)


static func display_name(dimension: String) -> String:
	match dimension:
		"emberdeep": return "Emberdeep"
		"skylands": return "Skylands"
		"hollow_reach": return "Hollow Reach"
	return "Overworld"
