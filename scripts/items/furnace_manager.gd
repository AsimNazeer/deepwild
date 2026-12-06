class_name FurnaceManager
extends Node
## Keeps every furnace in the current dimension burning, even with its
## screen closed, swaps the block between Furnace and Lit Furnace, drops the
## contents when the block is broken, and saves furnaces with the world.

var world  # VoxelWorld (or anything with get_block/set_block)
var drops_root: Node3D
## Vector3i -> Furnace
var furnaces: Dictionary = {}
var _furnace_id := -1
var _lit_id := -1


func setup(p_world, p_drops: Node3D) -> void:
	world = p_world
	drops_root = p_drops
	_furnace_id = BlockRegistry.id_of("furnace")
	_lit_id = BlockRegistry.id_of("lit_furnace")


## The furnace at `pos`, created empty the first time it is opened.
func get_furnace(pos: Vector3i) -> Furnace:
	if not furnaces.has(pos):
		furnaces[pos] = Furnace.new()
	return furnaces[pos]


func _process(dt: float) -> void:
	tick(dt)


func tick(dt: float) -> void:
	if world == null:
		return
	for pos: Vector3i in furnaces.keys():
		var f: Furnace = furnaces[pos]
		var id: int = world.get_block(pos.x, pos.y, pos.z)
		if id >= 0 and id != _furnace_id and id != _lit_id:
			# The block is gone (mined or blown up): spill the contents.
			_spill(pos, f)
			furnaces.erase(pos)
			continue
		if f.tick(dt) and id >= 0:
			world.set_block(pos.x, pos.y, pos.z, _lit_id if f.is_lit() else _furnace_id)
		elif id == _lit_id and not f.is_lit():
			world.set_block(pos.x, pos.y, pos.z, _furnace_id)


func _spill(pos: Vector3i, f: Furnace) -> void:
	if drops_root == null:
		return
	for s in f.slots:
		if s != null:
			DroppedItem.spawn(drops_root, world, Vector3(pos) + Vector3(0.5, 0.5, 0.5), s)


func to_data() -> Dictionary:
	var out := {}
	for pos: Vector3i in furnaces:
		var f: Furnace = furnaces[pos]
		if f.is_empty() and not f.is_lit():
			continue
		out["%d,%d,%d" % [pos.x, pos.y, pos.z]] = f.to_data()
	return out


func from_data(d: Dictionary) -> void:
	furnaces.clear()
	for k in d:
		var parts: PackedStringArray = String(k).split(",")
		if parts.size() != 3:
			continue
		furnaces[Vector3i(int(parts[0]), int(parts[1]), int(parts[2]))] = Furnace.from_data(d[k])
