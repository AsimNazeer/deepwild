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


## True if the body's box overlaps any solid voxel.
func collides() -> bool:
	var mn := aabb_min()
	var mx := aabb_max()
	for y in range(floori(mn.y + EPS), floori(mx.y - EPS) + 1):
		for z in range(floori(mn.z + EPS), floori(mx.z - EPS) + 1):
			for x in range(floori(mn.x + EPS), floori(mx.x - EPS) + 1):
				if world.is_solid(x, y, z):
					return true
	return false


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


func _move_axis(axis: int, amount: float) -> void:
	if amount == 0.0:
		return
	var steps := maxi(1, ceili(absf(amount) / MAX_STEP))
	var step := amount / steps
	for i in steps:
		position[axis] += step
		if collides():
			if step > 0.0:
				var edge := aabb_max()[axis]
				var extent := height if axis == 1 else half_width
				position[axis] = floorf(edge - EPS) - extent - EPS
				if axis == 1:
					hit_ceiling = true
			else:
				var edge := aabb_min()[axis]
				var extent := 0.0 if axis == 1 else half_width
				position[axis] = floorf(edge + EPS) + 1.0 + extent + EPS
				if axis == 1:
					on_ground = true
			velocity[axis] = 0.0
			return


func _update_water() -> void:
	var p := position + Vector3(0, minf(0.4, height * 0.5), 0)
	var id: int = world.get_block(floori(p.x), floori(p.y), floori(p.z))
	in_water = id == BlockRegistry.WATER
	var feet: int = world.get_block(floori(position.x), floori(position.y + 0.05), floori(position.z))
	in_lava = id == BlockRegistry.LAVA or feet == BlockRegistry.LAVA


func eye_in_water(eye_height: float) -> bool:
	var p := position + Vector3(0, eye_height, 0)
	return world.get_block(floori(p.x), floori(p.y), floori(p.z)) == BlockRegistry.WATER
