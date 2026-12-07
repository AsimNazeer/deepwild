class_name VoxelRaycast
extends RefCounted
## Amanatides & Woo grid traversal. Returns the first targetable block hit.


class Hit:
	var block := Vector3i.ZERO
	var normal := Vector3i.ZERO
	var id := 0
	var distance := 0.0


## With `hit_liquids`, liquid source blocks are returned too (bucket filling);
## flowing liquid is passed through. Needs world.get_raw().
static func cast(world, origin: Vector3, dir: Vector3, max_dist: float, hit_liquids: bool = false) -> Hit:
	dir = dir.normalized()
	if dir == Vector3.ZERO:
		return null
	var pos := Vector3i(floori(origin.x), floori(origin.y), floori(origin.z))
	var step := Vector3i(int(signf(dir.x)), int(signf(dir.y)), int(signf(dir.z)))
	var t_delta := Vector3(
		absf(1.0 / dir.x) if dir.x != 0.0 else INF,
		absf(1.0 / dir.y) if dir.y != 0.0 else INF,
		absf(1.0 / dir.z) if dir.z != 0.0 else INF)
	var t_max := Vector3(
		_first(origin.x, dir.x, pos.x),
		_first(origin.y, dir.y, pos.y),
		_first(origin.z, dir.z, pos.z))
	var normal := Vector3i.ZERO
	var t := 0.0
	while t <= max_dist:
		var id: int = world.get_block(pos.x, pos.y, pos.z)
		if id > 0:
			var d := BlockRegistry.get_def(id)
			if d.render == BlockDef.Render.SHAPE:
				# Only the shape's boxes count; the rest of the cell is open.
				var hit := BlockShapes.ray_boxes(origin, dir, BlockShapes.world_boxes(world, pos.x, pos.y, pos.z, id))
				if not hit.is_empty() and float(hit[0]) <= max_dist:
					var hs := Hit.new()
					hs.block = pos
					hs.normal = hit[1]
					hs.id = id
					hs.distance = hit[0]
					return hs
			elif d.targetable or (hit_liquids and d.render == BlockDef.Render.LIQUID \
					and FluidSim.is_source(world.get_raw(pos.x, pos.y, pos.z))):
				var h := Hit.new()
				h.block = pos
				h.normal = normal
				h.id = id
				h.distance = t
				return h
		if t_max.x < t_max.y and t_max.x < t_max.z:
			pos.x += step.x
			t = t_max.x
			t_max.x += t_delta.x
			normal = Vector3i(-step.x, 0, 0)
		elif t_max.y < t_max.z:
			pos.y += step.y
			t = t_max.y
			t_max.y += t_delta.y
			normal = Vector3i(0, -step.y, 0)
		else:
			pos.z += step.z
			t = t_max.z
			t_max.z += t_delta.z
			normal = Vector3i(0, 0, -step.z)
	return null


static func _first(o: float, d: float, cell: int) -> float:
	if d > 0.0:
		return (cell + 1.0 - o) / d
	if d < 0.0:
		return (o - cell) / -d
	return INF
