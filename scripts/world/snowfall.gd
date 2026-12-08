class_name Snowfall
extends RefCounted
## Snow cover and ice (Phase 13). While it snows, random open spots in
## snowy biomes near players get a thin layer of snow, which slowly thickens
## (up to 3 eighths), and still water open to the sky freezes into ice.
## Runs on the world's owner only; edits reach joiners like any block edit.

const RADIUS := 28
const MAX_LAYER_STATE := 2


static func _ids() -> Dictionary:
	return {
		"layer": BlockRegistry.get_by_key("snow_layer").id,
		"water": BlockRegistry.get_by_key("water").id,
		"ice": BlockRegistry.get_by_key("ice").id,
	}


static func is_snowy(world: VoxelWorld, x: int, z: int) -> bool:
	var col = world.get_column(Vector2i(x >> 4, z >> 4))
	if col == null or col.biomes.size() < 256:
		return false
	var b := BiomeRegistry.get_biome(col.biomes[(z & 15) * 16 + (x & 15)])
	return b != null and b.weather == "snow"


## Tries `tries` random spots around `center`; returns how many changed.
static func step(world: VoxelWorld, rng: RandomNumberGenerator, center: Vector3, tries: int) -> int:
	var ids := _ids()
	var changed := 0
	for i in tries:
		var x := floori(center.x) + rng.randi_range(-RADIUS, RADIUS)
		var z := floori(center.z) + rng.randi_range(-RADIUS, RADIUS)
		if settle_at(world, x, z, ids):
			changed += 1
	return changed


## Snow or ice at the top of column (x, z), if the spot is snowy and open.
static func settle_at(world: VoxelWorld, x: int, z: int, ids: Dictionary = {}) -> bool:
	if ids.is_empty():
		ids = _ids()
	if not is_snowy(world, x, z):
		return false
	# Highest non-air block.
	var y := VC.WORLD_HEIGHT - 1
	while y > 0 and world.get_block(x, y, z) == 0:
		y -= 1
	if y <= 0 or world.get_block(x, y, z) < 0:
		return false
	var raw := world.get_raw(x, y, z)
	var id := raw & 0xFFFF
	if id == ids["layer"]:
		var st := raw >> 16
		if st >= MAX_LAYER_STATE:
			return false
		return world.set_raw(x, y, z, id | ((st + 1) << 16))
	if id == ids["water"]:
		return FluidSim.is_source(raw) and world.set_raw(x, y, z, ids["ice"])
	# Snow only rests on full solid blocks (and leaves).
	var d := BlockRegistry.get_def(id)
	if d == null or not d.solid or d.render == BlockDef.Render.SHAPE or (not d.opaque and d.render != BlockDef.Render.CUTOUT):
		return false
	if y + 1 >= VC.WORLD_HEIGHT:
		return false
	return world.set_block(x, y + 1, z, ids["layer"])


# ------------------------------------------------------------------ melting (Phase 15)

## Block light that melts snow and ice (a torch within about 3 blocks).
const MELT_LIGHT := 11


## Melts snow and ice near `center`: snow cover outside snowy biomes or by
## a light thins away, ice there turns back into water. Returns how many
## blocks changed.
static func melt_step(world: VoxelWorld, rng: RandomNumberGenerator, center: Vector3, tries: int) -> int:
	var ids := _ids()
	var changed := 0
	for i in tries:
		var x := floori(center.x) + rng.randi_range(-RADIUS, RADIUS)
		var z := floori(center.z) + rng.randi_range(-RADIUS, RADIUS)
		var y := floori(center.y) + rng.randi_range(-8, 8)
		if y < 1 or y >= VC.WORLD_HEIGHT - 1:
			continue
		# Search a little up and down for snow or ice at this spot.
		for dy in [0, 1, -1, 2, -2, 3, -3]:
			var yy: int = y + dy
			var id := world.get_block(x, yy, z)
			if id == ids["layer"] or id == ids["ice"]:
				if melt_at(world, x, yy, z, ids):
					changed += 1
				break
	return changed


## Melts the snow cover or ice at (x, y, z) if it is warm there or lit.
static func melt_at(world: VoxelWorld, x: int, y: int, z: int, ids: Dictionary = {}) -> bool:
	if ids.is_empty():
		ids = _ids()
	var raw := world.get_raw(x, y, z)
	var id := raw & 0xFFFF
	if id != ids["layer"] and id != ids["ice"]:
		return false
	var lit := false
	for d in [Vector3i(0, 0, 0), Vector3i(0, 1, 0), Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		if world.light_at(x + d.x, y + d.y, z + d.z).y >= MELT_LIGHT:
			lit = true
			break
	if not lit and is_snowy(world, x, z):
		return false
	if id == ids["layer"]:
		var st := raw >> 16
		if st > 0:
			return world.set_raw(x, y, z, id | ((st - 1) << 16))
		return world.set_block(x, y, z, 0)
	return world.set_block(x, y, z, ids["water"])

