class_name Rifts
extends RefCounted
## Portals between dimensions ("rifts").
##
## Build an upright ring of the frame block, then use a Rift Striker on the
## inside of the frame. The opening fills with rift blocks; stand in it for a
## moment to travel. Frame material picks the destination:
##   Obsidian       -> Emberdeep
##   Glow Lamp      -> Skylands
##   Dark Bricks    -> Hollow Reach
## Any rift outside the Overworld leads back to the Overworld.

const FRAMES := {"obsidian": "emberdeep", "glowstone_lamp": "skylands", "dark_bricks": "hollow_reach"}
const RIFT_OF := {"emberdeep": "ember_rift", "skylands": "sky_rift", "hollow_reach": "hollow_rift"}
const FRAME_OF := {"emberdeep": "obsidian", "skylands": "glowstone_lamp", "hollow_reach": "dark_bricks"}
## Largest opening (inside the frame).
const MAX_SIDE := 21
## Seconds to stand in a rift before travelling.
const TRAVEL_TIME := 2.5
const TRAVEL_TIME_CREATIVE := 0.6


static func is_rift(id: int) -> bool:
	if id <= 0:
		return false
	var k := BlockRegistry.get_def(id).key
	return k == "ember_rift" or k == "sky_rift" or k == "hollow_rift"


## Where a rift of `rift_key` leads when entered from `current_dim`.
static func destination(rift_key: String, current_dim: String) -> String:
	if current_dim != "overworld":
		return "overworld"
	for dim in RIFT_OF:
		if RIFT_OF[dim] == rift_key:
			return dim
	return "overworld"


## Tries to light a frame: `clicked` is the frame block that was used and
## `normal` the face that was clicked. Returns the destination dimension, or
## "" if this is not a closed frame of a portal material.
static func try_light(world, clicked: Vector3i, normal: Vector3i) -> String:
	var fid: int = world.get_block(clicked.x, clicked.y, clicked.z)
	if fid <= 0:
		return ""
	var fkey := BlockRegistry.get_def(fid).key
	if not FRAMES.has(fkey):
		return ""
	var start := clicked + normal
	if not _is_open(world.get_block(start.x, start.y, start.z)):
		return ""
	# Try the two upright planes through the start cell.
	for axis in [0, 2]:
		var cells := _fill_plane(world, start, axis, fid)
		if cells.is_empty():
			continue
		var rid := BlockRegistry.id_of(RIFT_OF[FRAMES[fkey]])
		for c: Vector3i in cells:
			world.set_block(c.x, c.y, c.z, rid)
		return FRAMES[fkey]
	return ""


static func _is_open(id: int) -> bool:
	if id == 0:
		return true
	if id < 0:
		return false
	var d := BlockRegistry.get_def(id)
	return d.replaceable and not d.solid and not BlockRegistry.is_liquid(id)


## Flood fill of open cells in the plane that keeps coordinate `axis` fixed
## (0 = x varies with y and z fixed... see below). Every neighbour that is
## not open must be the frame block. Returns [] when the shape is not closed.
static func _fill_plane(world, start: Vector3i, axis: int, frame_id: int) -> Array:
	# axis 0: plane spans x and y (z fixed); axis 2: spans z and y (x fixed).
	var dirs: Array[Vector3i] = [Vector3i.UP, Vector3i.DOWN]
	if axis == 0:
		dirs.append_array([Vector3i(1, 0, 0), Vector3i(-1, 0, 0)])
	else:
		dirs.append_array([Vector3i(0, 0, 1), Vector3i(0, 0, -1)])
	var seen := {start: true}
	var todo: Array[Vector3i] = [start]
	var out: Array = []
	var lo := start
	var hi := start
	while not todo.is_empty():
		var c: Vector3i = todo.pop_back()
		out.append(c)
		lo = Vector3i(mini(lo.x, c.x), mini(lo.y, c.y), mini(lo.z, c.z))
		hi = Vector3i(maxi(hi.x, c.x), maxi(hi.y, c.y), maxi(hi.z, c.z))
		if hi.x - lo.x >= MAX_SIDE or hi.y - lo.y >= MAX_SIDE or hi.z - lo.z >= MAX_SIDE:
			return []
		for d in dirs:
			var n := c + d
			if seen.has(n):
				continue
			var id: int = world.get_block(n.x, n.y, n.z)
			if _is_open(id):
				seen[n] = true
				todo.append(n)
			elif id != frame_id:
				return []
	# Needs room for a player: at least 2 tall.
	if hi.y - lo.y < 1:
		return []
	return out


## The rift block key the body is standing in, or "".
static func rift_at(world, body: VoxelBody) -> String:
	var mn := body.aabb_min()
	var mx := body.aabb_max()
	for y in range(floori(mn.y + 0.01), floori(mx.y - 0.01) + 1):
		for z in range(floori(mn.z + 0.01), floori(mx.z - 0.01) + 1):
			for x in range(floori(mn.x + 0.01), floori(mx.x - 0.01) + 1):
				var id: int = world.get_block(x, y, z)
				if is_rift(id):
					return BlockRegistry.get_def(id).key
	return ""


## Removes rift blocks connected to `p` (or next to it), e.g. when a frame
## block is broken.
static func collapse_near(world, p: Vector3i) -> int:
	var todo: Array[Vector3i] = []
	for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i.ZERO]:
		var q: Vector3i = p + d
		if is_rift(world.get_block(q.x, q.y, q.z)):
			todo.append(q)
	var n := 0
	var seen := {}
	while not todo.is_empty() and n < 2000:
		var c: Vector3i = todo.pop_back()
		if seen.has(c):
			continue
		seen[c] = true
		if not is_rift(world.get_block(c.x, c.y, c.z)):
			continue
		world.set_block(c.x, c.y, c.z, 0)
		n += 1
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			todo.append(c + d)
	return n


## Builds a lit return portal (frame 4 wide x 5 tall, opening 2 x 3) with its
## opening starting at `base` (the block the player stands in), along x.
static func build_portal(world, base: Vector3i, dim: String) -> void:
	var frame := BlockRegistry.id_of(FRAME_OF[dim])
	var rift := BlockRegistry.id_of(RIFT_OF[dim])
	var floor_id := BlockRegistry.id_of("stone")
	# Clear a pocket around the portal and give it a floor.
	for x in range(-2, 4):
		for z in range(-2, 3):
			for y in range(0, 5):
				world.set_block(base.x + x, base.y + y, base.z + z, 0)
			var below: int = world.get_block(base.x + x, base.y - 1, base.z + z)
			if below <= 0 or not BlockRegistry.get_def(below).solid:
				world.set_block(base.x + x, base.y - 1, base.z + z, floor_id)
	for x in range(-1, 3):
		for y in range(-1, 4):
			var edge := x == -1 or x == 2 or y == -1 or y == 3
			world.set_block(base.x + x, base.y + y, base.z, frame if edge else rift)
