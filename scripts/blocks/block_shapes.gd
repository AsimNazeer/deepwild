class_name BlockShapes
extends RefCounted
## Non-cube building blocks: slabs, stairs, fences and doors. Each is a few
## boxes inside its cell, chosen by the block's state bits (raw >> 16):
##
##   slab:   bit 0 = top half
##   stairs: bits 0-1 = facing (the tall side), bit 2 = upside down
##   fence:  no state; arms reach out to fences and solid blocks next to it
##   door:   bits 0-1 = facing, bit 2 = open, bit 3 = upper half
##
## Facing: 0 = north (-Z), 1 = east (+X), 2 = south (+Z), 3 = west (-X).
## The mesher, collision and block targeting all use these boxes, so what
## you see is what you bump into and what you can click.

enum Shape { NONE, SLAB, STAIRS, FENCE, DOOR, ANVIL, TABLE, STAND, LAYER }

const DIRS := [Vector3i(0, 0, -1), Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(-1, 0, 0)]
const DOOR_T := 0.1875

static var shape_tbl := PackedByteArray()
## Cache: (shape << 16 | state << 4 | conn) -> Array[AABB]
static var _cache: Dictionary = {}


static func shape_of(id: int) -> int:
	if id < 0 or id >= shape_tbl.size():
		return Shape.NONE
	return shape_tbl[id]


static func parse(name: String) -> int:
	match name:
		"slab": return Shape.SLAB
		"stairs": return Shape.STAIRS
		"fence": return Shape.FENCE
		"door": return Shape.DOOR
		"anvil": return Shape.ANVIL
		"table": return Shape.TABLE
		"stand": return Shape.STAND
		"layer": return Shape.LAYER
	return Shape.NONE


## Boxes (0..1 cell space) of a shape. `conn`: fence arms bit per facing.
static func boxes(shape: int, state: int, conn: int = 0) -> Array:
	var key := (shape << 16) | ((state & 0xFF) << 4) | (conn & 15)
	if _cache.has(key):
		return _cache[key]
	var out: Array = []
	match shape:
		Shape.LAYER:
			# Snow cover: (state + 1) eighths of a block, state 0-7.
			out.append(AABB(Vector3.ZERO, Vector3(1, float((state & 7) + 1) / 8.0, 1)))
		Shape.SLAB:
			if state & 1:
				out.append(AABB(Vector3(0, 0.5, 0), Vector3(1, 0.5, 1)))
			else:
				out.append(AABB(Vector3(0, 0, 0), Vector3(1, 0.5, 1)))
		Shape.STAIRS:
			var up := (state & 4) != 0
			out.append(AABB(Vector3(0, 0.5 if up else 0.0, 0), Vector3(1, 0.5, 1)))
			var y := 0.0 if up else 0.5
			match state & 3:
				0: out.append(AABB(Vector3(0, y, 0), Vector3(1, 0.5, 0.5)))
				1: out.append(AABB(Vector3(0.5, y, 0), Vector3(0.5, 0.5, 1)))
				2: out.append(AABB(Vector3(0, y, 0.5), Vector3(1, 0.5, 0.5)))
				3: out.append(AABB(Vector3(0, y, 0), Vector3(0.5, 0.5, 1)))
		Shape.FENCE:
			out.append(AABB(Vector3(0.375, 0, 0.375), Vector3(0.25, 1, 0.25)))
			for f in 4:
				if conn & (1 << f) == 0:
					continue
				for rail_y in [0.375, 0.75]:
					match f:
						0: out.append(AABB(Vector3(0.4375, rail_y, 0), Vector3(0.125, 0.1875, 0.375)))
						1: out.append(AABB(Vector3(0.625, rail_y, 0.4375), Vector3(0.375, 0.1875, 0.125)))
						2: out.append(AABB(Vector3(0.4375, rail_y, 0.625), Vector3(0.125, 0.1875, 0.375)))
						3: out.append(AABB(Vector3(0, rail_y, 0.4375), Vector3(0.375, 0.1875, 0.125)))
		Shape.DOOR:
			# Closed: a panel on the side the placer stood. Open: swung onto
			# the side to its left.
			var f2 := (state + 2) & 3
			if state & 4:
				f2 = (state + 3) & 3
			match f2:
				0: out.append(AABB(Vector3(0, 0, 0), Vector3(1, 1, DOOR_T)))
				1: out.append(AABB(Vector3(1 - DOOR_T, 0, 0), Vector3(DOOR_T, 1, 1)))
				2: out.append(AABB(Vector3(0, 0, 1 - DOOR_T), Vector3(1, 1, DOOR_T)))
				3: out.append(AABB(Vector3(0, 0, 0), Vector3(DOOR_T, 1, 1)))
		Shape.ANVIL:
			out.append(AABB(Vector3(0.125, 0, 0.125), Vector3(0.75, 0.25, 0.75)))
			out.append(AABB(Vector3(0.3125, 0.25, 0.3125), Vector3(0.375, 0.3125, 0.375)))
			out.append(AABB(Vector3(0, 0.5625, 0.1875), Vector3(1, 0.4375, 0.625)))
		Shape.TABLE:
			out.append(AABB(Vector3(0, 0, 0), Vector3(1, 0.75, 1)))
		Shape.STAND:
			out.append(AABB(Vector3(0.0625, 0, 0.0625), Vector3(0.875, 0.125, 0.875)))
			out.append(AABB(Vector3(0.4375, 0.125, 0.4375), Vector3(0.125, 0.75, 0.125)))
			out.append(AABB(Vector3(0.1875, 0.125, 0.1875), Vector3(0.1875, 0.25, 0.1875)))
			out.append(AABB(Vector3(0.625, 0.125, 0.625), Vector3(0.1875, 0.25, 0.1875)))
	_cache[key] = out
	return out


## Fences connect to fences and to full solid cubes beside them.
static func connects_to(id: int) -> bool:
	if id <= 0:
		return false
	if shape_of(id) == Shape.FENCE:
		return true
	return shape_of(id) == Shape.NONE and BlockRegistry.opaque_tbl[id] == 1 and BlockRegistry.solid_tbl[id] == 1


static func fence_conn(world, x: int, y: int, z: int) -> int:
	var c := 0
	for f in 4:
		var d: Vector3i = DIRS[f]
		if connects_to(world.get_block(x + d.x, y, z + d.z)):
			c |= 1 << f
	return c


## World-space boxes of the block at a cell ([] for non-shape blocks).
static func world_boxes(world, x: int, y: int, z: int, id: int) -> Array:
	var sh := shape_of(id)
	if sh == Shape.NONE:
		return []
	var raw: int = world.get_raw(x, y, z) if world.has_method("get_raw") else id
	var st := (raw >> 16) & 0xFF if raw > 0 else 0
	var conn := fence_conn(world, x, y, z) if sh == Shape.FENCE else 0
	var out := []
	var o := Vector3(x, y, z)
	for b: AABB in boxes(sh, st, conn):
		out.append(AABB(b.position + o, b.size))
	return out


## Collision boxes: fences are 1.5 high so they can't be jumped.
static func collision_boxes(world, x: int, y: int, z: int, id: int) -> Array:
	var out := world_boxes(world, x, y, z, id)
	if shape_of(id) == Shape.FENCE:
		for i in out.size():
			var b: AABB = out[i]
			out[i] = AABB(b.position, Vector3(b.size.x, maxf(b.size.y, 1.5 - (b.position.y - y)), b.size.z))
	return out


# ------------------------------------------------------------------ placing

## Facing (0..3) of a horizontal look direction.
static func facing_of(dir: Vector3) -> int:
	if absf(dir.x) > absf(dir.z):
		return 1 if dir.x > 0.0 else 3
	return 2 if dir.z > 0.0 else 0


## State for a newly placed block: from where the player looks and which
## face (and how high on it) they clicked.
static func place_state(shape: int, look: Vector3, normal: Vector3i, hit_y_frac: float) -> int:
	var upper := normal == Vector3i(0, -1, 0) or (normal.y == 0 and hit_y_frac > 0.5)
	match shape:
		Shape.SLAB:
			return 1 if upper else 0
		Shape.STAIRS:
			return facing_of(look) | (4 if upper else 0)
		Shape.DOOR:
			return facing_of(look)
	return 0


## Ray against a list of boxes; returns [t, normal] of the nearest hit or [].
static func ray_boxes(o: Vector3, d: Vector3, list: Array) -> Array:
	var best := INF
	var best_n := Vector3i.ZERO
	for b: AABB in list:
		var t0 := -INF
		var t1 := INF
		var n := Vector3i.ZERO
		var miss := false
		for i in 3:
			var mn := b.position[i]
			var mx := b.position[i] + b.size[i]
			if absf(d[i]) < 1e-9:
				if o[i] < mn or o[i] > mx:
					miss = true
					break
				continue
			var ta := (mn - o[i]) / d[i]
			var tb := (mx - o[i]) / d[i]
			var sgn := -1
			if ta > tb:
				var tmp := ta
				ta = tb
				tb = tmp
				sgn = 1
			if ta > t0:
				t0 = ta
				n = Vector3i.ZERO
				n[i] = sgn
			t1 = minf(t1, tb)
		if miss or t0 > t1 or t1 < 0.0:
			continue
		var t := maxf(t0, 0.0)
		if t < best:
			best = t
			best_n = n
	if best == INF:
		return []
	return [best, best_n]
