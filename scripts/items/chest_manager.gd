class_name ChestManager
extends Node
## Chest contents for the current dimension: created when a chest is first
## opened, spilled on the ground when the block is broken, saved with the
## world (level.json "chests" per dimension).

var world  # VoxelWorld (or anything with get_block)
var drops_root: Node3D
## Vector3i -> Chest
var chests: Dictionary = {}
var _chest_id := -1
var _check_timer := 0.0


func setup(p_world, p_drops: Node3D) -> void:
	world = p_world
	drops_root = p_drops
	_chest_id = BlockRegistry.id_of("chest")


func get_chest(pos: Vector3i) -> Chest:
	if not chests.has(pos):
		var c := Chest.new()
		chests[pos] = c
		# A dungeon chest gets its loot the first time it is opened.
		if world != null and world.has_method("get_raw"):
			var raw: int = world.get_raw(pos.x, pos.y, pos.z)
			if Loot.has_loot(raw) and (raw & 0xFFFF) == _chest_id:
				Loot.fill(c, Loot.seed_for(int(world.get("world_seed")), pos), OverworldGen.loot_kind(raw))
				world.set_raw(pos.x, pos.y, pos.z, _chest_id)
	return chests[pos]


func _process(dt: float) -> void:
	_check_timer += dt
	if _check_timer >= 0.25:
		_check_timer = 0.0
		check()


## Drops the contents of chests whose block is gone.
func check() -> void:
	if world == null:
		return
	for pos: Vector3i in chests.keys():
		var id: int = world.get_block(pos.x, pos.y, pos.z)
		if id >= 0 and id != _chest_id:
			var c: Chest = chests[pos]
			if drops_root != null:
				for s in c.slots:
					if s != null:
						DroppedItem.spawn(drops_root, world, Vector3(pos) + Vector3(0.5, 0.5, 0.5), s)
			chests.erase(pos)


func to_data() -> Dictionary:
	var out := {}
	for pos: Vector3i in chests:
		var c: Chest = chests[pos]
		if not c.is_empty():
			out["%d,%d,%d" % [pos.x, pos.y, pos.z]] = c.to_data()
	return out


func from_data(d: Dictionary) -> void:
	chests.clear()
	for k in d:
		var parts: PackedStringArray = String(k).split(",")
		if parts.size() == 3:
			chests[Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))] = Chest.from_data(d[k])
