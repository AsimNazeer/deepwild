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
## Multiplayer (Phase 6). On a client: an edit made by local gameplay (sent
## to the server). On the server: any voxel change (sent to the clients).
signal local_edit(x: int, y: int, z: int, raw: int)
signal raw_changed(x: int, y: int, z: int, raw: int)

const MAX_GEN_TASKS := 4
const MAX_MESH_TASKS := 4
const MAX_LIGHT_TASKS := 3
## Multiplayer client: columns asked from the server at once.
const MAX_REMOTE_REQUESTS := 24
## A column is re-lit at most this often (flowing lava changes light a lot).
const RELIGHT_INTERVAL_MS := 250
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
## Glowdust circuits (Phase 18); null on joiners (the host runs them).
var circuits: Circuits
## False in dimensions under a rock ceiling (Emberdeep): no sky light at all.
var has_sky := true
## Multiplayer client: columns come from the server instead of the generator.
## The object needs request_column(cc: Vector2i). Liquids are simulated by
## the server only.
var remote_source: Object = null
## Multiplayer server: emit raw_changed for every voxel change.
var broadcast_edits := false
## Multiplayer server: other places that must stay loaded (remote players).
var extra_foci: Array[Vector3] = []
var _applying_remote := false
var _remote_edits: Dictionary = {}
var _foci_key: Array = []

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
var _light_results: Array = []
var _light_queue: Array[Vector2i] = []
var _light_pending: Dictionary = {}
var _relight: Dictionary = {}
var _light_inflight := 0
var _light_seq := 0
## Debug counters.
var lights_done := 0
var relights_done := 0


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
	has_sky = dimension != "emberdeep"
	LightEngine.init_tables()
	mat_opaque = _make_material("res://shaders/voxel_opaque.gdshader")
	mat_cutout = _make_material("res://shaders/voxel_cutout.gdshader")
	mat_water = _make_material("res://shaders/voxel_water.gdshader")
	mat_lava = _make_material("res://shaders/voxel_lava.gdshader")
	fluids = FluidSim.new(self)
	circuits = Circuits.new(self)


## Turns this world into a multiplayer client view of a server's world.
func make_remote(source: Object) -> void:
	remote_source = source
	fluids = null
	circuits = null
	storage = null


func _make_material(shader_path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(shader_path)
	m.set_shader_parameter("block_tex", BlockRegistry.texture_array)
	return m


## Daylight 0 (night) .. 1 (noon) and the darkest the world may get; the
## terrain shaders mix sky light, block light and these.
func set_daylight(daylight: float, min_light: float) -> void:
	for m in [mat_opaque, mat_cutout, mat_water, mat_lava]:
		m.set_shader_parameter("daylight", daylight)
		m.set_shader_parameter("min_light", min_light)


## Night Sight potion (0..1): an even glow on all terrain.
func set_night_vision(v: float) -> void:
	for m in [mat_opaque, mat_cutout, mat_water]:
		m.set_shader_parameter("night_vision", v)


## Sky colours mirrored by the water.
func set_sky_colors(top: Color, horizon: Color) -> void:
	mat_water.set_shader_parameter("sky_top", top)
	mat_water.set_shader_parameter("sky_horizon", horizon)


## Graphics preset knobs for the terrain shaders.
func set_shader_quality(wind: float, waves: float) -> void:
	for m in [mat_opaque, mat_cutout, mat_water, mat_lava]:
		m.set_shader_parameter("wind_strength", wind)
	mat_water.set_shader_parameter("wave_quality", waves)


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
	var _perf_t := Time.get_ticks_usec()
	_process_body(delta)
	Perf.add("world", _perf_t)


func _process_body(delta: float) -> void:
	if fluids != null and not _shutting_down:
		fluids.update(delta)
	if circuits != null and not _shutting_down:
		circuits.update(delta)
	tick()


## Phase 24: columns saved while unloading sit in their region until it is
## written; that happens on a worker every couple of seconds.
var _flush_task := -1
var _flush_at := 0


func _flush_unloaded() -> void:
	if storage == null:
		return
	if _flush_task != -1:
		if not WorkerThreadPool.is_task_completed(_flush_task):
			return
		WorkerThreadPool.wait_for_task_completion(_flush_task)
		_flush_task = -1
	var now := Time.get_ticks_msec()
	if now < _flush_at or not storage.has_unsaved():
		return
	_flush_at = now + 2000
	_flush_task = WorkerThreadPool.add_task(storage.flush)


## One streaming step. Public so tests can drive the world without a viewport.
func tick() -> void:
	if _shutting_down:
		return
	_flush_unloaded()
	update_streaming(focus_position)
	_collect_finished_tasks()
	_dispatch_gen()
	_apply_gen_results()
	_dispatch_light()
	_apply_light_results()
	_dispatch_mesh()
	_apply_mesh_results()


# ---------------------------------------------------------------- streaming

func update_streaming(pos: Vector3) -> void:
	var c := VC.chunk_of_pos(pos)
	var others: Array = []
	for f in extra_foci:
		var fc := VC.chunk_of_pos(f)
		if fc != c and not others.has(fc):
			others.append(fc)
	var key: Array = [c] + others
	if c == center and key == _foci_key:
		return
	center = c
	_foci_key = key
	# Meshing needs the 3x3 neighbours lit, and lighting needs their 3x3
	# neighbours generated: load two columns past the render distance.
	var load_r := render_distance + 2
	var lim := (load_r + 0.5) * (load_r + 0.5)
	var wanted: Array[Vector2i] = []
	var seen := {}
	for fc: Vector2i in key:
		for dz in range(-load_r, load_r + 1):
			for dx in range(-load_r, load_r + 1):
				if dx * dx + dz * dz > lim:
					continue
				var cc := fc + Vector2i(dx, dz)
				if not columns.has(cc) and not seen.has(cc):
					seen[cc] = true
					wanted.append(cc)
	wanted.sort_custom(func(a: Vector2i, b: Vector2i): return (a - c).length_squared() < (b - c).length_squared())
	_gen_queue = wanted
	var unload_r := load_r + UNLOAD_MARGIN
	var unload_lim := (unload_r + 0.5) * (unload_r + 0.5)
	for cc: Vector2i in columns.keys():
		var near := false
		for fc: Vector2i in key:
			if (cc - fc).length_squared() <= unload_lim:
				near = true
				break
		if not near:
			_unload(cc)
	for cc in columns.keys():
		_try_request_light(cc)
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
	var cap := MAX_REMOTE_REQUESTS if remote_source != null else MAX_GEN_TASKS
	while _gen_inflight < cap and not _gen_queue.is_empty():
		var cc: Vector2i = _gen_queue.pop_front()
		if columns.has(cc):
			continue
		var col := ChunkColumn.new(cc)
		columns[cc] = col
		_gen_inflight += 1
		if remote_source != null:
			remote_source.request_column(cc)
		else:
			_tasks.append(WorkerThreadPool.add_task(_gen_task.bind(cc), false, "chunk gen"))


## Multiplayer client: a column the server sent. Ignored unless requested.
func receive_column(cc: Vector2i, blocks: PackedInt32Array, bios: PackedByteArray) -> void:
	var col: ChunkColumn = columns.get(cc)
	if col == null or col.state != ChunkColumn.State.GENERATING or blocks.size() != VC.COLUMN_VOLUME:
		return
	_tasks.append(WorkerThreadPool.add_task(_remote_task.bind(cc, blocks, bios), false, "chunk receive"))


func _remote_task(cc: Vector2i, blocks: PackedInt32Array, bios: PackedByteArray) -> void:
	var stats := ChunkColumn.compute_stats(blocks)
	var hm := LightEngine.heightmap_fast(blocks, stats.slice(0, VC.SECTION_COUNT), has_sky)
	var emits := LightEngine.find_emitters(blocks, stats.slice(0, VC.SECTION_COUNT))
	_mutex.lock()
	_gen_results.append([cc, blocks, stats, bios, PackedInt32Array(), hm, emits])
	_mutex.unlock()


## Multiplayer client: a voxel change from the server.
func apply_remote(x: int, y: int, z: int, raw: int) -> void:
	var cc := Vector2i(x >> 4, z >> 4)
	var col: ChunkColumn = columns.get(cc)
	if col == null:
		return
	if col.state != ChunkColumn.State.READY:
		# Arrived while the column is still being unpacked: apply afterwards.
		var list: Array = _remote_edits.get(cc, [])
		list.append(Vector4i(x, y, z, raw))
		_remote_edits[cc] = list
		return
	_applying_remote = true
	set_raw(x, y, z, raw)
	_applying_remote = false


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
	var hm := LightEngine.heightmap_fast(blocks, stats.slice(0, VC.SECTION_COUNT), has_sky)
	var emits := LightEngine.find_emitters(blocks, stats.slice(0, VC.SECTION_COUNT))
	_mutex.lock()
	_gen_results.append([cc, blocks, stats, bios, unsettled, hm, emits])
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
		col.heightmap = r[5]
		col.emitters = r[6]
		if _remote_edits.has(cc):
			var edits: Array = _remote_edits[cc]
			_remote_edits.erase(cc)
			_applying_remote = true
			for e: Vector4i in edits:
				col.set_raw_local(e.x & 15, e.y, e.z & 15, e.w)
				LightEngine.update_height(col.heightmap, col.blocks, e.x & 15, e.z & 15, e.y)
			_applying_remote = false
		var unload_r := render_distance + 2 + UNLOAD_MARGIN + 0.5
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
				_try_request_light(cc + Vector2i(dx, dz))


# ---------------------------------------------------------------- lighting

func _try_request_light(cc: Vector2i) -> void:
	var col: ChunkColumn = columns.get(cc)
	if col == null or col.lit or col.state != ChunkColumn.State.READY or _light_pending.has(cc):
		return
	var r := render_distance + 1.5
	if (cc - center).length_squared() > r * r or not _neighbours_ready(cc):
		return
	_light_pending[cc] = true
	_light_queue.append(cc)


## Re-lights the columns an edit at (x, y, z) can reach (light spreads 15).
func _queue_relight(x: int, z: int) -> void:
	var cx := x >> 4
	var cz := z >> 4
	var lx := x & 15
	var lz := z & 15
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var ex := 0 if dx == 0 else (lx + 1 if dx < 0 else 16 - lx)
			var ez := 0 if dz == 0 else (lz + 1 if dz < 0 else 16 - lz)
			if ex + ez > 15:
				continue
			var cc := Vector2i(cx + dx, cz + dz)
			var col: ChunkColumn = columns.get(cc)
			if col == null:
				continue
			if col.lit and not col.light_inflight and not col.mesh_requested:
				# Not drawn yet: just light it again later with everything
				# else (many edits while an area loads cost one job).
				col.lit = false
				_try_request_light(cc)
			elif col.lit or col.light_inflight:
				_relight[cc] = true


func _dispatch_light() -> void:
	# Edits first: they re-light already visible columns.
	if not _relight.is_empty():
		var now := Time.get_ticks_msec()
		for cc: Vector2i in _relight.keys():
			var col: ChunkColumn = columns.get(cc)
			if col == null or (not col.lit and not col.light_inflight):
				_relight.erase(cc)
				continue
			if col.light_inflight or now < col.next_relight:
				continue  # picked up again when the running job finishes
			if _light_inflight >= MAX_LIGHT_TASKS + 1:
				break
			col.next_relight = now + RELIGHT_INTERVAL_MS
			if _start_light(cc):
				_relight.erase(cc)
				relights_done += 1
	if _light_queue.is_empty():
		return
	if _light_queue.size() > 1:
		var c := center
		_light_queue.sort_custom(func(a: Vector2i, b: Vector2i): return (a - c).length_squared() < (b - c).length_squared())
	while _light_inflight < MAX_LIGHT_TASKS and not _light_queue.is_empty():
		var cc: Vector2i = _light_queue.pop_front()
		_light_pending.erase(cc)
		var col: ChunkColumn = columns.get(cc)
		if col == null or col.lit or col.light_inflight:
			continue
		_start_light(cc)


func _start_light(cc: Vector2i) -> bool:
	var col: ChunkColumn = columns.get(cc)
	var cols := []
	var hms := []
	var emits := []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n: ChunkColumn = columns.get(cc + Vector2i(dx, dz))
			if n == null or n.state != ChunkColumn.State.READY:
				return false
			cols.append(n.blocks)
			hms.append(n.heightmap.duplicate())
			emits.append(n.emitters.duplicate())
	_light_seq += 1
	col.light_version = _light_seq
	col.light_inflight = true
	_light_inflight += 1
	_tasks.append(WorkerThreadPool.add_task(_light_task.bind(cc, _light_seq, cols, hms, emits), false, "chunk light"))
	return true


func _light_task(cc: Vector2i, version: int, cols: Array, hms: Array, emits: Array) -> void:
	var res := LightEngine.compute(cols, hms, emits)
	_mutex.lock()
	_light_results.append([cc, version, res[0], res[1], hms[4]])
	_mutex.unlock()


func _apply_light_results() -> void:
	_mutex.lock()
	var results := _light_results
	_light_results = []
	_mutex.unlock()
	for r in results:
		_light_inflight -= 1
		var cc: Vector2i = r[0]
		lights_done += 1
		var col: ChunkColumn = columns.get(cc)
		if col == null or col.light_version != r[1]:
			continue
		col.light_inflight = false
		var was_lit := col.lit
		var old_sky := col.sky_light
		var old_blk := col.block_light
		var old_hm := col.light_hm
		col.light_hm = r[4]
		col.sky_light = r[2]
		col.block_light = r[3]
		col.lit = true
		if not was_lit:
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					_try_request_mesh(cc + Vector2i(dx, dz))
		else:
			_remesh_light_changes(col, old_sky, old_blk, old_hm)


## Remeshes the sections whose light changed after a re-light.
func _remesh_light_changes(col: ChunkColumn, old_sky: PackedByteArray, old_blk: PackedByteArray, old_hm: PackedInt32Array) -> void:
	if not col.mesh_requested:
		return
	var changed := PackedByteArray()
	changed.resize(VC.SECTION_COUNT)
	if old_hm != col.light_hm:
		for i in 256:
			var a := old_hm[i] if i < old_hm.size() else -1
			var b := col.light_hm[i]
			if a != b:
				for s in range(clampi(mini(a, b) - 1, 0, 255) >> 4, (clampi(maxi(a, b) + 1, 0, 255) >> 4) + 1):
					changed[s] = 1
	for s in VC.SECTION_COUNT:
		if changed[s] == 1:
			continue
		var a0 := s * VC.SECTION_VOLUME
		var a1 := a0 + VC.SECTION_VOLUME
		if old_sky.size() != col.sky_light.size() or old_sky.slice(a0, a1) != col.sky_light.slice(a0, a1) \
				or old_blk.slice(a0, a1) != col.block_light.slice(a0, a1):
			changed[s] = 1
	for s in VC.SECTION_COUNT:
		if changed[s] == 0:
			continue
		for ss in range(maxi(s - 1, 0), mini(s + 2, VC.SECTION_COUNT)):
			var key := Vector3i(col.coord.x, ss, col.coord.y)
			if not _urgent_pending.has(key):
				_urgent_pending[key] = true
				_mesh_urgent.append(key)


## Light at a world cell: Vector2i(sky, block), each 0..15. Unloaded or
## unlit cells report full sky light.
func light_at(x: int, y: int, z: int) -> Vector2i:
	var col: ChunkColumn = columns.get(Vector2i(x >> 4, z >> 4))
	if col == null or not col.lit:
		return Vector2i(15, 0)
	return LightEngine.sample(col.sky_light, col.block_light, col.light_hm, x & 15, y, z & 15)


func _neighbours_lit(cc: Vector2i) -> bool:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n: ChunkColumn = columns.get(cc + Vector2i(dx, dz))
			if n == null or n.state != ChunkColumn.State.READY or not n.lit:
				return false
	return true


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
	if not _in_render_range(cc) or not _neighbours_lit(cc):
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
	var skies := []
	var blks := []
	var hms := []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n: ChunkColumn = columns.get(cc + Vector2i(dx, dz))
			if n == null or n.state != ChunkColumn.State.READY or not n.lit:
				# Neighbour went away; retried when it is loaded again.
				col.mesh_requested = false
				return
			cols.append(n.blocks)
			bios.append(n.biomes)
			skies.append(n.sky_light)
			blks.append(n.block_light)
			hms.append(n.light_hm)
	if col.biomes.is_empty():
		bios = []
	col.sec_version[s] += 1
	_mesh_inflight += 1
	_tasks.append(WorkerThreadPool.add_task(_mesh_task.bind(key, col.sec_version[s], cols, bios, [skies, blks, hms]), false, "chunk mesh"))


func _mesh_task(key: Vector3i, version: int, cols: Array, bios: Array, light: Array = []) -> void:
	var padded := ChunkMesher.build_padded(cols, key.y, _below_id, light)
	var pbio := PackedByteArray()
	if bios.size() == 9:
		pbio = ChunkMesher.build_padded_biomes(bios)
	var arrays := ChunkMesher.build(padded[0], padded[1], pbio, padded[2])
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
	if _flush_task != -1:
		WorkerThreadPool.wait_for_task_completion(_flush_task)
		_flush_task = -1


func _exit_tree() -> void:
	_shutting_down = true
	if _flush_task != -1:
		WorkerThreadPool.wait_for_task_completion(_flush_task)
		_flush_task = -1
	if storage != null:
		storage.flush()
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
	if raw == 0 and BlockRegistry.wet_tbl[col.get_raw_local(x & 15, y, z & 15) & 0xFFFF] == 1:
		raw = BlockRegistry.WATER  # a sea plant leaves its water behind
	var old_raw := col.set_raw_local(x & 15, y, z & 15, raw)
	if old_raw == raw:
		return false
	_mark_dirty_around(x, y, z)
	_update_light_sources(col, x, y, z, old_raw & 0xFFFF, raw & 0xFFFF)
	var p := Vector3i(x, y, z)
	if fluids != null:
		fluids.notify_changed(p)
	if circuits != null:
		circuits.notify(p, old_raw, raw)
	var old := old_raw & 0xFFFF
	var id := raw & 0xFFFF
	if old != id:
		block_changed.emit(p, old, id)
	if broadcast_edits:
		raw_changed.emit(x, y, z, raw)
	elif remote_source != null and not _applying_remote:
		local_edit.emit(x, y, z, raw)
	return true


## Keeps the height map and emitter list in step with an edit and queues a
## re-light when the edit can change light (opacity or glow changed).
func _update_light_sources(col: ChunkColumn, x: int, y: int, z: int, old: int, id: int) -> void:
	if old == id:
		return
	var pt := LightEngine.pass_tbl
	var et := LightEngine.emit_tbl
	var opaque := BlockRegistry.opaque_tbl
	if pt[old] == pt[id] and et[old] == et[id] and opaque[old] == opaque[id]:
		return
	var lx := x & 15
	var lz := z & 15
	if col.heightmap.size() == 256:
		LightEngine.update_height(col.heightmap, col.blocks, lx, lz, y)
	var i := lx | (lz << 4) | (y << 8)
	if et[old] > 0:
		var at := col.emitters.find(i)
		if at >= 0:
			col.emitters.remove_at(at)
	if et[id] > 0 and col.emitters.find(i) < 0:
		col.emitters.append(i)
	if pt[id] == 1:
		# A hole next to lava exposes it: count it as a light source.
		for d: Vector3i in VC.FACE_NORMALS:
			var nx := x + d.x
			var ny := y + d.y
			var nz := z + d.z
			var nid := get_block(nx, ny, nz)
			if nid > 0 and et[nid] > 0 and pt[nid] == 0 and BlockRegistry.render_tbl[nid] == BlockDef.Render.LIQUID:
				var ncol := get_column(Vector2i(nx >> 4, nz >> 4))
				var ni := (nx & 15) | ((nz & 15) << 4) | (ny << 8)
				if ncol != null and ncol.emitters.find(ni) < 0:
					ncol.emitters.append(ni)
	_queue_relight(x, z)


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
	if _flush_task != -1:
		WorkerThreadPool.wait_for_task_completion(_flush_task)
		_flush_task = -1
	storage.flush()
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
		"light_queue": _light_queue.size(),
		"lights": lights_done,
		"relights": relights_done,
		"tasks": _tasks.size(),
	}


## True when everything within render distance is generated and meshed.
func is_idle() -> bool:
	return _gen_queue.is_empty() and _mesh_queue.is_empty() and _mesh_urgent.is_empty() \
			and _gen_inflight == 0 and _mesh_inflight == 0 \
			and _light_queue.is_empty() and _relight.is_empty() and _light_inflight == 0
