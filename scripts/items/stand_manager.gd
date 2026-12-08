class_name StandManager
extends Node
## Keeps every Brewing Stand in the current dimension brewing, even with
## its screen closed; drops the contents when the block is broken and saves
## stands with the world (level.json "stands" per dimension). Phase 13.

var world
var drops_root: Node3D
## Vector3i -> BrewStand
var stands: Dictionary = {}
var _stand_id := -1


func setup(p_world, p_drops: Node3D) -> void:
	world = p_world
	drops_root = p_drops
	_stand_id = BlockRegistry.id_of("brewing_stand")


func get_stand(pos: Vector3i) -> BrewStand:
	if not stands.has(pos):
		stands[pos] = BrewStand.new()
	return stands[pos]


func _process(dt: float) -> void:
	tick(dt)


func tick(dt: float) -> void:
	if world == null:
		return
	for pos: Vector3i in stands.keys():
		var b: BrewStand = stands[pos]
		var id: int = world.get_block(pos.x, pos.y, pos.z)
		if id >= 0 and id != _stand_id:
			if drops_root != null:
				for s in b.slots:
					if s != null:
						DroppedItem.spawn(drops_root, world, Vector3(pos) + Vector3(0.5, 0.5, 0.5), s)
			stands.erase(pos)
			continue
		if id >= 0 and b.tick(dt):
			Sfx.play("pickup", Vector3(pos) + Vector3(0.5, 0.5, 0.5), -6.0)


func to_data() -> Dictionary:
	var out := {}
	for pos: Vector3i in stands:
		var b: BrewStand = stands[pos]
		if not b.is_empty():
			out["%d,%d,%d" % [pos.x, pos.y, pos.z]] = b.to_data()
	return out


func from_data(d: Dictionary) -> void:
	stands.clear()
	for k in d:
		var parts: PackedStringArray = String(k).split(",")
		if parts.size() == 3:
			stands[Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))] = BrewStand.from_data(d[k])
