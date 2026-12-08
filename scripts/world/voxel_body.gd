class_name VoxelBody
extends RefCounted
## Axis-aligned box that moves through the voxel grid with swept, per-axis
## collision. Used by the player, dropped items and (Phase 4) mobs.
## It is deterministic and engine-physics-free so the same code can run on a
## dedicated server for authoritative movement (Phase 6).

const EPS := 0.001
const MAX_STEP := 0.45

var world  # VoxelWorld or anything with is_solid(x, y, z) and get_block(x, y, z)
var position := Vector3.ZERO   # centre of the bottom face
var velocity := Vector3.ZERO
var half_width := 0.3
var height := 1.8
var on_ground := false
var in_water := false
var in_lava := false
## Ladders/vines (Phase 4); stops fall tracking.
var on_climbable := false
var hit_ceiling := false


func _init(p_world = null, hw: float = 0.3, h: float = 1.8) -> void:
	world = p_world
	half_width = hw
	height = h


func aabb_min() -> Vector3:
	return position - Vector3(half_width, 0.0, half_width)


func aabb_max() -> Vector3:
	return position + Vector3(half_width, height, half_width)


## True if the body's box overlaps any solid voxel (or shaped block box).
func collides() -> bool:
	return _limit(-1, 0) != INF


## Scans the cells the body overlaps. With axis < 0: returns 0 on the first
## overlap, INF if none. With an axis and dir: returns the nearest blocking
## edge along that axis (lowest box min for dir > 0, highest box max for
## dir < 0), or INF when nothing overlaps.
func _limit(axis: int, dir: int) -> float:
	var mn := aabb_min()
	var mx := aabb_max()
	var best := INF
	var shapes := BlockShapes.shape_tbl
	for y in range(floori(mn.y + EPS), floori(mx.y - EPS) + 1):
		for z in range(floori(mn.z + EPS), floori(mx.z - EPS) + 1):
			for x in range(floori(mn.x + EPS), floori(mx.x - EPS) + 1):
				if not world.is_solid(x, y, z):
					# Fences reach 1.5 high: check the cell below too.
					if y > 0 and not shapes.is_empty():
						var below: int = world.get_block(x, y - 1, z)
						if below > 0 and below < shapes.size() and shapes[below] == BlockShapes.Shape.FENCE:
							var e := _shape_limit(x, y - 1, z, below, mn, mx, axis, dir)
							if e != INF:
								if axis < 0:
									return 0.0
								best = e if best == INF else (minf(best, e) if dir > 0 else maxf(best, e))
					continue
				var id: int = world.get_block(x, y, z)
				if id > 0 and id < shapes.size() and shapes[id] != 0:
					var e2 := _shape_limit(x, y, z, id, mn, mx, axis, dir)
					if e2 == INF:
						continue
					if axis < 0:
						return 0.0
					best = e2 if best == INF else (minf(best, e2) if dir > 0 else maxf(best, e2))
					continue
				if axis < 0:
					return 0.0
				var cell := float(x if axis == 0 else (y if axis == 1 else z))
				var edge := cell if dir > 0 else cell + 1.0
				best = edge if best == INF else (minf(best, edge) if dir > 0 else maxf(best, edge))
	return best


func _shape_limit(x: int, y: int, z: int, id: int, mn: Vector3, mx: Vector3, axis: int, dir: int) -> float:
	var best := INF
	for b: AABB in BlockShapes.collision_boxes(world, x, y, z, id):
		var bmn := b.position
		var bmx := b.position + b.size
		if mx.x > bmn.x + EPS and mn.x < bmx.x - EPS and mx.y > bmn.y + EPS and mn.y < bmx.y - EPS \
				and mx.z > bmn.z + EPS and mn.z < bmx.z - EPS:
			if axis < 0:
				return 0.0
			var edge := bmn[axis] if dir > 0 else bmx[axis]
			best = edge if best == INF else (minf(best, edge) if dir > 0 else maxf(best, edge))
	return best


## True if the given block cell intersects the body.
func intersects_block(b: Vector3i) -> bool:
	var mn := aabb_min()
	var mx := aabb_max()
	return mx.x > b.x + EPS and mn.x < b.x + 1 - EPS \
		and mx.y > b.y + EPS and mn.y < b.y + 1 - EPS \
		and mx.z > b.z + EPS and mn.z < b.z + 1 - EPS


## Moves by velocity * dt, resolving collisions axis by axis (Y first).
func move(dt: float) -> void:
	on_ground = false
	hit_ceiling = false
	var d := velocity * dt
	_move_axis(1, d.y)
	_move_axis(0, d.x)
	_move_axis(2, d.z)
	_update_water()


## How high the body climbs onto slabs and stairs without jumping.
var step_height := 0.0


func _move_axis(axis: int, amount: float) -> void:
	if amount == 0.0:
		return
	var steps := maxi(1, ceili(absf(amount) / MAX_STEP))
	var step := amount / steps
	var was_ground := on_ground or (axis != 1 and _standing())
	for i in steps:
		position[axis] += step
		var dir := 1 if step > 0.0 else -1
		var edge := _limit(axis, dir)
		if edge == INF:
			continue
		if axis != 1 and step_height > 0.0 and was_ground and _try_step_up(axis):
			continue
		if dir > 0:
			var extent := height if axis == 1 else half_width
			position[axis] = edge - extent - EPS
			if axis == 1:
				hit_ceiling = true
		else:
			var extent2 := 0.0 if axis == 1 else half_width
			position[axis] = edge + extent2 + EPS
			if axis == 1:
				on_ground = true
		velocity[axis] = 0.0
		return


func _standing() -> bool:
	position.y -= 0.05
	var hit := collides()
	position.y += 0.05
	return hit


## Blocked sideways while on the ground: lift onto a low step if it fits.
func _try_step_up(_axis: int) -> bool:
	var y0 := position.y
	position.y += step_height
	if collides():
		position.y = y0
		return false
	# Settle back down onto the step.
	var lowest := y0
	while position.y > y0 + EPS:
		position.y -= 0.05
		if collides():
			position.y += 0.05
			break
	position.y = maxf(position.y, lowest)
	if collides():
		position.y = y0
		return false
	return true


func _update_water() -> void:
	var p := position + Vector3(0, minf(0.4, height * 0.5), 0)
	var id: int = world.get_block(floori(p.x), floori(p.y), floori(p.z))
	in_water = BlockRegistry.is_watery(id)
	var feet: int = world.get_block(floori(position.x), floori(position.y + 0.05), floori(position.z))
	in_lava = id == BlockRegistry.LAVA or feet == BlockRegistry.LAVA


func eye_in_water(eye_height: float) -> bool:
	var p := position + Vector3(0, eye_height, 0)
	return BlockRegistry.is_watery(world.get_block(floori(p.x), floori(p.y), floori(p.z)))
