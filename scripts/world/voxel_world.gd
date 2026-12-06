class_name VoxelWorld
extends Node3D
## Chunk manager: streams columns around a focus point, generates/loads them
## on WorkerThreadPool threads, meshes sections in the background, uploads
## meshes on the main thread under a time budget, and owns block edits.
##
## Threading model: worker tasks only touch packed arrays and pure functions
## (generator, mesher, storage). All Nodes, the `columns` dictionary and
## edits stay on the main thread. Results come back through mutex-guarded
## queues. Each section mesh job carries a version number so a slow, stale
## job can never overwrite a newer mesh.

signal block_changed(pos: Vector3i, old_id: int, new_id: int)
signal column_loaded(coord: Vector2i)

const MAX_GEN_TASKS := 4
const MAX_MESH_TASKS := 4
const APPLY_BUDGET_USEC := 5000
const UNLOAD_MARGIN := 2

var world_seed := 0
var world_type := TerrainGenerator.WorldType.DEFAULT
var gen_version := 1
var dimension := "overworld"
var gen_settings := GenSettings.new()
var storage: WorldStorage
var render_distance := 6
var columns: Dictionary = {}
var center := Vector2i(1 << 30, 1 << 30)
var focus_position := Vector3.ZERO

var mat_opaque: ShaderMaterial
var mat_cutout: ShaderMaterial
var mat_water: ShaderMaterial
var mat_lava: ShaderMaterial
var fluids: FluidSim

var _mutex := Mutex.new()
var _gen_results: Array = []
var _mesh_results: Array = []
var _gen_queue: Array[Vector2i] = []
var _mesh_queue: Array[Vector3i] = []
var _mesh_pending: Dictionary = {}
var _mesh_urgent: Array[Vector3i] = []
var _urgent_pending: Dictionary = {}
var _mesh_queue_dirty := false
var _gen_inflight := 0
var _mesh_inflight := 0
var _tasks: Array[int] = []
var _below_id := 0
var _shutting_down := false


func setup(p_seed: int, p_type: int, p_storage: WorldStorage, p_render_distance: int,
		p_gen_version: int = 1, p_dimension: String = "overworld", p_settings: GenSettings = null) -> void:
	gen_version = p_gen_version
	dimension = p_dimension
	if p_settings != null:
		gen_settings = p_settings
	world_seed = p_seed
	world_type = p_type
	storage = p_storage
	render_distance = clampi(p_render_distance, 2, 32)
	_below_id = BlockRegistry.id_of("bedrock")
	mat_opaque = _make_material("res://shaders/voxel_opaque.gdshader")
	mat_cutout = _make_material("res://shaders/voxel_cutout.gdshader")
	mat_water = _make_material("res://shaders/voxel_water.gdshader")
	mat_lava = _make_material("res://shaders/voxel_lava.gdshader")
	fluids = FluidSim.new(self)


func _make_material(shader_path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(shader_path)
	m.set_shader_parameter("block_tex", BlockRegistry.texture_array)
	return m


## Pushes fog settings to every terrain material.
func set_fog(color: Color, begin: float, end: float) -> void:
	for m in [mat_opaque, mat_cutout, mat_water, mat_lava]:
		m.set_shader_parameter("fog_color", color)
		m.set_shader_parameter("fog_begin", begin)
		m.set_shader_parameter("fog_end", end)


func set_render_distance(rd: int) -> void:
	render_distance = clampi(rd, 2, 32)
	center = Vector2i(1 << 30, 1 << 30)


func _process(delta: float) -> void:
	if fluids != null and not _shutting_down:
		fluids.update(delta)
	tick()


## One streaming step. Public so tests can drive the world without a viewport.
func tick() -> void:
	if _shutting_down:
		return
	update_streaming(focus_position)
	_collect_finished_tasks()
	_dispatch_gen()
	_apply_gen_results()
	_dispatch_mesh()
	_apply_mesh_results()


# ---------------------------------------------------------------- streaming

func update_streaming(pos: Vector3) -> void:
	var c := VC.chunk_of_pos(pos)
	if c == center:
		return
	center = c
	var load_r := render_distance + 1
	var lim := (load_r + 0.5) * (load_r + 0.5)
	var wanted: Array[Vector2i] = []
	for dz in range(-load_r, load_r + 1):
		for dx in range(-load_r, load_r + 1):
			if dx * dx + dz * dz > lim:
				continue
			var cc := c + Vector2i(dx, dz)
			if not columns.has(cc):
				wanted.append(cc)
	wanted.sort_custom(func(a: Vector2i, b: Vector2i): return (a - c).length_squared() < (b - c).length_squared())
	_gen_queue = wanted
	var unload_r := load_r + UNLOAD_MARGIN
	var unload_lim := (unload_r + 0.5) * (unload_r + 0.5)
	for cc in columns.keys():
		if (cc - c).length_squared() > unload_lim:
			_unload(cc)
	for cc in columns.keys():
		_try_request_mesh(cc)
	_mesh_queue_dirty = true


func _in_render_range(cc: Vector2i) -> bool:
	var r := render_distance + 0.5
	return (cc - center).length_squared() <= r * r


func _unload(cc: Vector2i) -> void:
	var col: ChunkColumn = columns[cc]
	if col.state != ChunkColumn.State.READY:
		return
	if col.modified and storage != null:
		storage.save_column(cc, col.blocks)
		col.modified = false
	col.free_nodes()
	columns.erase(cc)


func _dispatch_gen() -> void:
	while _gen_inflight < MAX_GEN_TASKS and not _gen_queue.is_empty():
		var cc: Vector2i = _gen_queue.pop_front()
		if columns.has(cc):
			continue
		var col := ChunkColumn.new(cc)
		columns[cc] = col
		_gen_inflight += 1
		_tasks.append(WorkerThreadPool.add_task(_gen_task.bind(cc), false, "chunk gen"))


func _gen_task(cc: Vector2i) -> void:
	var blocks := PackedInt32Array()
	var bios := PackedByteArray()
	var gen = WorldGen.make(world_seed, world_type, gen_version, dimension, gen_settings)
	if storage != null:
		blocks = storage.load_column(cc)
		if not blocks.is_empty():
			bios = gen.biome_map(cc.x, cc.y)
	if blocks.is_empty():
		var res: Array = gen.generate_column(cc.x, cc.y)
		blocks = res[0]
		bios = res[1]
	var stats := ChunkColumn.compute_stats(blocks)
	var unsettled := FluidSim.find_unsettled(blocks)
	_mutex.lock()
	_gen_results.append([cc, blocks, stats, bios, unsettled])
	_mutex.unlock()


func _apply_gen_results() -> void:
	_mutex.lock()
	var results := _gen_results
	_gen_results = []
	_mutex.unlock()
	for r in results:
		_gen_inflight -= 1
		var cc: Vector2i = r[0]
		var col: ChunkColumn = columns.get(cc)
		if col == null:
			continue
		col.set_data(r[1], r[2], r[3])
		var unload_r := render_distance + 1 + UNLOAD_MARGIN + 0.5
		if (cc - center).length_squared() > unload_r * unload_r:
			columns.erase(cc)
			continue
		column_loaded.emit(cc)
		if fluids != null and r.size() > 4:
			# Wake generated liquids that have somewhere to go (springs, cave
			# openings) so they pour like placed liquids do.
			var bx := cc.x * 16
			var bz := cc.y * 16
			for i: int in r[4]:
				var raw: int = col.blocks[i]
				var lp := Vector3i(bx + (i & 15), i >> 8, bz + ((i >> 4) & 15))
				fluids.schedule(lp, FluidSim.delay_for(raw & 0xFFFF) + (i % 7))
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				_try_request_mesh(cc + Vector2i(dx, dz))


func _neighbours_ready(cc: Vector2i) -> bool:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n: ChunkColumn = columns.get(cc + Vector2i(dx, dz))
			if n == null or n.state != ChunkColumn.State.READY:
				return false
	return true


func _try_request_mesh(cc: Vector2i) -> void:
	var col: ChunkColumn = columns.get(cc)
	if col == null or col.mesh_requested or col.state != ChunkColumn.State.READY:
		return
	if not _in_render_range(cc) or not _neighbours_ready(cc):
		return
	col.mesh_requested = true
	for s in VC.SECTION_COUNT:
		if col.sec_nonair[s] == 0:
			continue
		var key := Vector3i(cc.x, s, cc.y)
		if not _mesh_pending.has(key):
			_mesh_pending[key] = true
			_mesh_queue.append(key)
	_mesh_queue_dirty = true


func _dispatch_mesh() -> void:
	# Player edits jump the queue and ignore the concurrency cap.
	while not _mesh_urgent.is_empty():
		var k: Vector3i = _mesh_urgent.pop_front()
		_urgent_pending.erase(k)
		_start_mesh(k)
	if _mesh_queue_dirty:
		_mesh_queue_dirty = false
		var ps := clampi(int(focus_position.y) >> 4, 0, VC.SECTION_COUNT - 1)
		var cc := center
		_mesh_queue.sort_custom(func(a: Vector3i, b: Vector3i):
			var da := (a.x - cc.x) * (a.x - cc.x) + (a.z - cc.y) * (a.z - cc.y) + (a.y - ps) * (a.y - ps) / 4
			var db := (b.x - cc.x) * (b.x - cc.x) + (b.z - cc.y) * (b.z - cc.y) + (b.y - ps) * (b.y - ps) / 4
			return da < db)
	while _mesh_inflight < MAX_MESH_TASKS and not _mesh_queue.is_empty():
		var key: Vector3i = _mesh_queue.pop_front()
		_mesh_pending.erase(key)
		_start_mesh(key)


func _clear_section(col: ChunkColumn, s: int) -> void:
	col.sec_version[s] += 1
	var n: Node = col.sec_nodes[s]
	if n != null and is_instance_valid(n):
		n.queue_free()
	col.sec_nodes[s] = null


func _is_buried(cc: Vector2i, s: int) -> bool:
	var col: ChunkColumn = columns[cc]
	if col.sec_opaque[s] != VC.SECTION_VOLUME:
		return false
	if s + 1 >= VC.SECTION_COUNT or col.sec_opaque[s + 1] != VC.SECTION_VOLUME:
		return false
	if s > 0 and col.sec_opaque[s - 1] != VC.SECTION_VOLUME:
		return false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: ChunkColumn = columns.get(cc + d)
		if n == null or n.sec_opaque[s] != VC.SECTION_VOLUME:
			return false
	return true


func _start_mesh(key: Vector3i) -> void:
	var cc := Vector2i(key.x, key.z)
	var col: ChunkColumn = columns.get(cc)
	if col == null or col.state != ChunkColumn.State.READY or not col.mesh_requested:
		return
	var s := key.y
	if col.sec_nonair[s] == 0 or _is_buried(cc, s):
		_clear_section(col, s)
		return
	var cols := []
	var bios := []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n: ChunkColumn = columns.get(cc + Vector2i(dx, dz))
			if n == null or n.state != ChunkColumn.State.READY:
				# Neighbour went away; retried when it is loaded again.
				col.mesh_requested = false
				return
			cols.append(n.blocks)
			bios.append(n.biomes)
	if col.biomes.is_empty():
		bios = []
	col.sec_version[s] += 1
	_mesh_inflight += 1
	_tasks.append(WorkerThreadPool.add_task(_mesh_task.bind(key, col.sec_version[s], cols, bios), false, "chunk mesh"))


func _mesh_task(key: Vector3i, version: int, cols: Array, bios: Array) -> void:
	var padded := ChunkMesher.build_padded(cols, key.y, _below_id)
	var pbio := PackedByteArray()
	if bios.size() == 9:
		pbio = ChunkMesher.build_padded_biomes(bios)
	var arrays := ChunkMesher.build(padded[0], padded[1], pbio)
	_mutex.lock()
	_mesh_results.append([key, version, arrays])
	_mutex.unlock()


func _apply_mesh_results() -> void:
	var start := Time.get_ticks_usec()
	while true:
		_mutex.lock()
		var r = _mesh_results.pop_front() if not _mesh_results.is_empty() else null
		_mutex.unlock()
		if r == null:
			break
		_mesh_inflight -= 1
		_apply_mesh(r[0], r[1], r[2])
		if Time.get_ticks_usec() - start > APPLY_BUDGET_USEC:
			break


func _apply_mesh(key: Vector3i, version: int, arrays: Array) -> void:
	var col: ChunkColumn = columns.get(Vector2i(key.x, key.z))
	var s := key.y
	if col == null or col.sec_version[s] != version:
		return
	var mats := [mat_opaque, mat_cutout, mat_water, mat_lava]
	var mesh := ArrayMesh.new()
	for i in arrays.size():
		var a: Array = arrays[i]
		if a.is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats[i])
	var mi: MeshInstance3D = col.sec_nodes[s]
	if mesh.get_surface_count() == 0:
		if mi != null and is_instance_valid(mi):
			mi.queue_free()
		col.sec_nodes[s] = null
		return
	if mi == null or not is_instance_valid(mi):
		mi = MeshInstance3D.new()
		mi.name = "S_%d_%d_%d" % [key.x, s, key.z]
		add_child(mi)
		mi.position = Vector3(key.x * 16, s * 16, key.z * 16)
		col.sec_nodes[s] = mi
	mi.mesh = mesh


func _collect_finished_tasks() -> void:
	var i := 0
	while i < _tasks.size():
		var t := _tasks[i]
		if WorkerThreadPool.is_task_completed(t):
			WorkerThreadPool.wait_for_task_completion(t)
			_tasks.remove_at(i)
		else:
			i += 1


## Blocks until every background job has finished (used on quit and in tests).
func wait_all_tasks() -> void:
	for t in _tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	_tasks.clear()


func _exit_tree() -> void:
	_shutting_down = true
	wait_all_tasks()


# ---------------------------------------------------------------- queries & edits

func get_column(cc: Vector2i) -> ChunkColumn:
	var col: ChunkColumn = columns.get(cc)
	if col == null or col.state != ChunkColumn.State.READY:
		return null
	return col


func is_loaded_at(x: int, z: int) -> bool:
	return get_column(Vector2i(x >> 4, z >> 4)) != null


func is_meshed_at(x: int, z: int) -> bool:
	var col := get_column(Vector2i(x >> 4, z >> 4))
	return col != null and col.mesh_requested


## Block id at world coordinates; -1 if the column is not loaded.
func get_block(x: int, y: int, z: int) -> int:
	if y < 0 or y >= VC.WORLD_HEIGHT:
		return 0
	var col: ChunkColumn = columns.get(Vector2i(x >> 4, z >> 4))
	if col == null or col.state != ChunkColumn.State.READY:
		return -1
	return col.blocks[(x & 15) | ((z & 15) << 4) | (y << 8)] & 0xFFFF


## Collision query. Unloaded space counts as solid so nothing falls into it.
func is_solid(x: int, y: int, z: int) -> bool:
	if y < 0:
		return true
	if y >= VC.WORLD_HEIGHT:
		return false
	var id := get_block(x, y, z)
	if id < 0:
		return true
	return BlockRegistry.solid_tbl[id] == 1


## Raw voxel value (id | state << 16); -1 if unloaded or below the world.
func get_raw(x: int, y: int, z: int) -> int:
	if y < 0:
		return -1
	if y >= VC.WORLD_HEIGHT:
		return 0
	var col: ChunkColumn = columns.get(Vector2i(x >> 4, z >> 4))
	if col == null or col.state != ChunkColumn.State.READY:
		return -1
	return col.blocks[(x & 15) | ((z & 15) << 4) | (y << 8)]


func set_block(x: int, y: int, z: int, id: int) -> bool:
	return set_raw(x, y, z, id)


## Sets a voxel including its state bits; wakes nearby liquids and remeshes.
func set_raw(x: int, y: int, z: int, raw: int) -> bool:
	if y < 0 or y >= VC.WORLD_HEIGHT:
		return false
	var col := get_column(Vector2i(x >> 4, z >> 4))
	if col == null:
		return false
	var old_raw := col.set_raw_local(x & 15, y, z & 15, raw)
	if old_raw == raw:
		return false
	_mark_dirty_around(x, y, z)
	var p := Vector3i(x, y, z)
	if fluids != null:
		fluids.notify_changed(p)
	var old := old_raw & 0xFFFF
	var id := raw & 0xFFFF
	if old != id:
		block_changed.emit(p, old, id)
	return true


func _mark_dirty_around(x: int, y: int, z: int) -> void:
	var lx := x & 15
	var ly := y & 15
	var lz := z & 15
	var s := y >> 4
	var cx := x >> 4
	var cz := z >> 4
	for dy in range(-1, 2):
		if (dy == -1 and ly != 0) or (dy == 1 and ly != 15):
			continue
		var ss := s + dy
		if ss < 0 or ss >= VC.SECTION_COUNT:
			continue
		for dz in range(-1, 2):
			if (dz == -1 and lz != 0) or (dz == 1 and lz != 15):
				continue
			for dx in range(-1, 2):
				if (dx == -1 and lx != 0) or (dx == 1 and lx != 15):
					continue
				var key := Vector3i(cx + dx, ss, cz + dz)
				var col: ChunkColumn = columns.get(Vector2i(key.x, key.z))
				if col == null or not col.mesh_requested:
					continue
				if not _urgent_pending.has(key):
					_urgent_pending[key] = true
					_mesh_urgent.append(key)


## Highest solid block y in a loaded column, or -1.
func surface_y(x: int, z: int) -> int:
	var col := get_column(Vector2i(x >> 4, z >> 4))
	if col == null:
		return -1
	for y in range(VC.WORLD_HEIGHT - 1, -1, -1):
		if BlockRegistry.solid_tbl[col.get_local(x & 15, y, z & 15)] == 1:
			return y
	return -1


func save_modified() -> int:
	var n := 0
	if storage == null:
		return 0
	for col in columns.values():
		if col.state == ChunkColumn.State.READY and col.modified:
			if storage.save_column(col.coord, col.blocks):
				col.modified = false
				n += 1
	return n


func debug_stats() -> Dictionary:
	var meshes := 0
	for col in columns.values():
		for n in col.sec_nodes:
			if n != null:
				meshes += 1
	return {
		"columns": columns.size(),
		"meshes": meshes,
		"gen_queue": _gen_queue.size(),
		"mesh_queue": _mesh_queue.size(),
		"tasks": _tasks.size(),
	}


## True when everything within render distance is generated and meshed.
func is_idle() -> bool:
	return _gen_queue.is_empty() and _mesh_queue.is_empty() and _mesh_urgent.is_empty() \
			and _gen_inflight == 0 and _mesh_inflight == 0
