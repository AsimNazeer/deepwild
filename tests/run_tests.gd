extends SceneTree
## Headless test suite. Usage:
##   godot --headless --path . -s res://tests/run_tests.gd
## Exits with code 0 when every test passes.

var _fail := 0
var _pass := 0
var _current := ""


func _initialize() -> void:
	InputSetup.ensure_actions()
	ItemRegistry.init()
	var tests := [
		"test_registry", "test_generator", "test_mesher_single_block", "test_mesher_greedy",
		"test_mesher_winding", "test_raycast", "test_body_physics", "test_inventory",
		"test_storage_roundtrip", "test_palette_remap", "test_corrupt_chunk", "test_level_backup",
		"test_world_streaming_and_edits", "test_player_gameplay", "test_world_reload",
		"test_performance",
	]
	for t in tests:
		_current = t
		var before := _fail
		call(t)
		print(("PASS  " if _fail == before else "FAIL  ") + t)
	print("\n%d checks passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func check(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("   x [%s] %s" % [_current, msg])


# ----------------------------------------------------------------- helpers

class FakeWorld:
	## Minimal world for physics/raycast tests: a dictionary of solid blocks.
	var blocks := {}
	var floor_y := -1000

	func get_block(x: int, y: int, z: int) -> int:
		if blocks.has(Vector3i(x, y, z)):
			return blocks[Vector3i(x, y, z)]
		if y <= floor_y:
			return BlockRegistry.id_of("stone")
		return 0

	func is_solid(x: int, y: int, z: int) -> bool:
		return BlockRegistry.solid_tbl[get_block(x, y, z)] == 1


func _empty_pd() -> PackedInt32Array:
	var pd := PackedInt32Array()
	pd.resize(ChunkMesher.P * ChunkMesher.P2)
	return pd


func _pidx(x: int, y: int, z: int) -> int:
	return (x + 1) + (z + 1) * ChunkMesher.P + (y + 1) * ChunkMesher.P2


func _quads(arrays: Array) -> int:
	if arrays.is_empty():
		return 0
	return (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 6


func _make_world(seed_v: int, rd: int, storage: WorldStorage = null) -> VoxelWorld:
	var w := VoxelWorld.new()
	w.setup(seed_v, TerrainGenerator.WorldType.DEFAULT, storage, rd)
	root.add_child(w)
	return w


func _pump(w: VoxelWorld, max_ms: int = 60000) -> bool:
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < max_ms:
		w.tick()
		if w.is_idle() and w.columns.size() > 0:
			return true
		OS.delay_msec(2)
	return false


func _test_storage(folder: String) -> WorldStorage:
	WorldStorage.delete_world(folder)
	var st := WorldStorage.new(folder)
	DirAccess.make_dir_recursive_absolute(st.path.path_join("chunks"))
	return st


# ----------------------------------------------------------------- tests

func test_registry() -> void:
	check(BlockRegistry.count() >= 40, "at least 40 blocks registered (got %d)" % BlockRegistry.count())
	check(BlockRegistry.id_of("air") == 0, "air is id 0")
	check(BlockRegistry.texture_array != null and BlockRegistry.texture_array.get_layers() == BlockRegistry.texture_images.size(), "texture array built")
	var g := BlockRegistry.get_by_key("grass")
	check(g.tex_layers[VC.Face.POS_Y] != g.tex_layers[VC.Face.POS_X], "grass top differs from side")
	check(g.tex_layers[VC.Face.NEG_Y] == BlockRegistry.get_by_key("dirt").tex_layers[0], "grass bottom is dirt")
	check(BlockRegistry.opaque_tbl[BlockRegistry.WATER] == 0 and BlockRegistry.solid_tbl[BlockRegistry.WATER] == 0, "water not solid/opaque")
	check(BlockRegistry.render_tbl[BlockRegistry.id_of("oak_leaves")] == BlockDef.Render.CUTOUT, "leaves are cutout")
	check(ItemRegistry.exists("stone") and not ItemRegistry.exists("air") and not ItemRegistry.exists("water"), "item registry built from blocks")
	var icon := ItemRegistry.render_block_icon(BlockRegistry.id_of("grass"))
	check(icon.get_width() == 32 and icon.get_pixel(16, 4).a > 0.5 and icon.get_pixel(0, 0).a < 0.5, "isometric icon rendered")


func test_generator() -> void:
	var g1 := TerrainGenerator.new(1234)
	var g2 := TerrainGenerator.new(1234)
	var g3 := TerrainGenerator.new(999)
	var a := g1.generate(3, -2)
	var b := g2.generate(3, -2)
	var c := g3.generate(3, -2)
	check(a.size() == VC.COLUMN_VOLUME, "column size")
	check(a == b, "same seed -> identical chunk")
	check(a != c, "different seed -> different chunk")
	var bedrock := BlockRegistry.id_of("bedrock")
	var all_bedrock := true
	for z in 16:
		for x in 16:
			if a[VC.index(x, 0, z)] != bedrock:
				all_bedrock = false
	check(all_bedrock, "bedrock floor at y=0")
	# Scan a 6x6 chunk area for ores, water and trees.
	var counts := {}
	for cz in range(0, 6):
		for cx in range(0, 6):
			var d := g1.generate(cx, cz)
			for i in d.size():
				var k := BlockRegistry.get_def(d[i]).key
				counts[k] = counts.get(k, 0) + 1
	for k in ["coal_ore", "iron_ore", "copper_ore", "stone", "dirt", "grass", "deepstone"]:
		check(counts.get(k, 0) > 0, "generator produced %s" % k)
	var ore_total := 0
	for k in counts:
		if String(k).ends_with("_ore"):
			ore_total += counts[k]
	check(ore_total > 200, "plenty of ore in 36 chunks (%d)" % ore_total)
	# Find at least one tree and one water body across a wider area.
	var logs := 0
	var water := 0
	for cz in range(-8, 8, 3):
		for cx in range(-8, 8, 3):
			var d := g1.generate(cx, cz)
			for i in range(VC.SEA_LEVEL * 256, mini(d.size(), 200 * 256)):
				var k := d[i]
				if k == BlockRegistry.WATER:
					water += 1
				elif BlockRegistry.get_def(k).key.ends_with("_log"):
					logs += 1
	check(logs > 0, "trees generated (%d log blocks)" % logs)
	print("      sample: ores=%d logs=%d water=%d" % [ore_total, logs, water])
	var flat := TerrainGenerator.new(1, TerrainGenerator.WorldType.FLAT).generate(5, 5)
	check(flat[VC.index(3, 4, 3)] == BlockRegistry.id_of("grass") and flat[VC.index(3, 5, 3)] == 0, "flat world layers")


func test_mesher_single_block() -> void:
	var pd := _empty_pd()
	pd[_pidx(5, 5, 5)] = BlockRegistry.id_of("stone")
	var res := ChunkMesher.build(pd)
	check(_quads(res[0]) == 6, "isolated cube -> 6 quads (got %d)" % _quads(res[0]))
	check(res[1].is_empty() and res[2].is_empty(), "no cutout/liquid surfaces")
	# Fully enclosed block emits nothing.
	var pd2 := _empty_pd()
	var stone := BlockRegistry.id_of("stone")
	for y in range(4, 7):
		for z in range(4, 7):
			for x in range(4, 7):
				pd2[_pidx(x, y, z)] = stone
	var res2 := ChunkMesher.build(pd2)
	check(_quads(res2[0]) == 6, "3x3x3 cube greedy-merges to 6 quads (got %d)" % _quads(res2[0]))
	# Leaves and water go to their own surfaces.
	var pd3 := _empty_pd()
	pd3[_pidx(1, 1, 1)] = BlockRegistry.id_of("oak_leaves")
	pd3[_pidx(8, 1, 8)] = BlockRegistry.WATER
	var res3 := ChunkMesher.build(pd3)
	check(_quads(res3[1]) == 6 and _quads(res3[2]) == 6 and res3[0].is_empty(), "leaves->cutout, water->liquid")


func test_mesher_greedy() -> void:
	# A full 16x16 floor: AO is uniform on top, so it merges to one quad.
	var pd := _empty_pd()
	var stone := BlockRegistry.id_of("stone")
	for z in 16:
		for x in 16:
			pd[_pidx(x, 0, z)] = stone
	var res := ChunkMesher.build(pd)
	var verts: PackedVector3Array = res[0][Mesh.ARRAY_VERTEX]
	var tops := 0
	var normals: PackedVector3Array = res[0][Mesh.ARRAY_NORMAL]
	for i in range(0, normals.size(), 4):
		if normals[i] == Vector3.UP:
			tops += 1
	check(tops == 1, "16x16 floor top -> 1 quad (got %d)" % tops)
	check(_quads(res[0]) == 6, "16x16x1 slab -> 6 quads total (got %d)" % _quads(res[0]))
	check(verts.size() == 24, "24 vertices")
	# A checkerboard of two textures cannot merge.
	var pd2 := _empty_pd()
	var dirt := BlockRegistry.id_of("dirt")
	for z in 4:
		for x in 4:
			pd2[_pidx(x, 0, z)] = stone if (x + z) % 2 == 0 else dirt
	var res2 := ChunkMesher.build(pd2)
	var tops2 := 0
	var n2: PackedVector3Array = res2[0][Mesh.ARRAY_NORMAL]
	for i in range(0, n2.size(), 4):
		if n2[i] == Vector3.UP:
			tops2 += 1
	check(tops2 == 16, "checkerboard top stays 16 quads (got %d)" % tops2)
	# AO: a block next to a wall gets darker corners on its top face.
	var pd3 := _empty_pd()
	pd3[_pidx(5, 0, 5)] = stone
	pd3[_pidx(6, 1, 5)] = stone
	var res3 := ChunkMesher.build(pd3)
	var cols: PackedColorArray = res3[0][Mesh.ARRAY_COLOR]
	var min_c := 1.0
	for cc in cols:
		min_c = minf(min_c, cc.r)
	check(min_c < 0.9, "ambient occlusion darkens corners (min %.2f)" % min_c)


func test_mesher_winding() -> void:
	# Godot front faces are clockwise as seen from the camera, i.e.
	# cross(b - a, c - a) points AWAY from the viewer (against the normal).
	var pd := _empty_pd()
	pd[_pidx(7, 7, 7)] = BlockRegistry.id_of("stone")
	pd[_pidx(2, 2, 2)] = BlockRegistry.id_of("oak_leaves")
	var res := ChunkMesher.build(pd)
	var bad := 0
	var total := 0
	for s in [0, 1]:
		var arr: Array = res[s]
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for t in range(0, idx.size(), 3):
			var a := v[idx[t]]
			var b := v[idx[t + 1]]
			var c := v[idx[t + 2]]
			total += 1
			if (b - a).cross(c - a).dot(n[idx[t]]) >= 0.0:
				bad += 1
	check(total == 24 and bad == 0, "all %d triangles wound clockwise-front (%d wrong)" % [total, bad])
	# Same convention for the shared unit cube.
	var cube := MeshUtil.unit_cube().surface_get_arrays(0)
	var cv: PackedVector3Array = cube[Mesh.ARRAY_VERTEX]
	var cn: PackedVector3Array = cube[Mesh.ARRAY_NORMAL]
	var ci: PackedInt32Array = cube[Mesh.ARRAY_INDEX]
	var cbad := 0
	for t in range(0, ci.size(), 3):
		if (cv[ci[t + 1]] - cv[ci[t]]).cross(cv[ci[t + 2]] - cv[ci[t]]).dot(cn[ci[t]]) >= 0.0:
			cbad += 1
	check(cbad == 0, "unit cube winding")


func test_raycast() -> void:
	var w := FakeWorld.new()
	var stone := BlockRegistry.id_of("stone")
	w.blocks[Vector3i(2, 0, 3)] = stone
	var hit := VoxelRaycast.cast(w, Vector3(2.5, 4.0, 3.5), Vector3.DOWN, 6.0)
	check(hit != null and hit.block == Vector3i(2, 0, 3) and hit.normal == Vector3i(0, 1, 0), "downward ray hits top face")
	var hit2 := VoxelRaycast.cast(w, Vector3(-1.0, 0.5, 3.5), Vector3.RIGHT, 6.0)
	check(hit2 != null and hit2.block == Vector3i(2, 0, 3) and hit2.normal == Vector3i(-1, 0, 0), "sideways ray hits -X face")
	var miss := VoxelRaycast.cast(w, Vector3(-1.0, 0.5, 3.5), Vector3.RIGHT, 2.0)
	check(miss == null, "ray respects max distance")
	w.blocks[Vector3i(0, 0, 3)] = BlockRegistry.WATER
	var hit3 := VoxelRaycast.cast(w, Vector3(-1.0, 0.5, 3.5), Vector3.RIGHT, 6.0)
	check(hit3 != null and hit3.block == Vector3i(2, 0, 3), "ray passes through water")
	var diag := VoxelRaycast.cast(w, Vector3(0.2, 3.0, 1.1), (Vector3(2.5, 0.5, 3.5) - Vector3(0.2, 3.0, 1.1)), 8.0)
	check(diag != null and diag.block == Vector3i(2, 0, 3), "diagonal ray")


func test_body_physics() -> void:
	var w := FakeWorld.new()
	w.floor_y = 9   # solid at y <= 9, surface at 10
	var b := VoxelBody.new(w, 0.3, 1.8)
	b.position = Vector3(0.5, 15.0, 0.5)
	for i in 120:
		b.velocity.y -= 28.0 / 60.0
		b.move(1.0 / 60.0)
	check(b.on_ground and absf(b.position.y - 10.0) < 0.01, "falls and lands on y=10 (y=%.3f)" % b.position.y)
	# Wall at x=3 blocks walking.
	for y in range(10, 13):
		w.blocks[Vector3i(3, y, 0)] = BlockRegistry.id_of("stone")
	for i in 120:
		b.velocity = Vector3(5.0, -1.0, 0.0)
		b.move(1.0 / 60.0)
	check(b.position.x < 3.0 - 0.29 and b.position.x > 2.6, "stopped by wall (x=%.3f)" % b.position.x)
	# Jump over a 1-block step.
	var w2 := FakeWorld.new()
	w2.floor_y = 9
	for sx in range(2, 12):
		w2.blocks[Vector3i(sx, 10, 0)] = BlockRegistry.id_of("stone")
	var b2 := VoxelBody.new(w2, 0.3, 1.8)
	b2.position = Vector3(0.5, 10.0, 0.5)
	b2.velocity.y = 8.7
	for i in 90:
		b2.velocity.x = 4.3
		b2.velocity.y -= 28.0 / 60.0
		b2.move(1.0 / 60.0)
	check(b2.position.x > 3.0 and b2.position.y >= 10.99, "jump clears a 1-block step (x=%.2f y=%.2f)" % [b2.position.x, b2.position.y])
	# Fast fall never tunnels through a 1-block floor.
	var w3 := FakeWorld.new()
	w3.blocks[Vector3i(0, 0, 0)] = BlockRegistry.id_of("stone")
	var b3 := VoxelBody.new(w3, 0.3, 1.8)
	b3.position = Vector3(0.5, 30.0, 0.5)
	b3.velocity.y = -60.0
	for i in 60:
		b3.move(1.0 / 60.0)
		b3.velocity.y = -60.0
	check(absf(b3.position.y - 1.0) < 0.01, "no tunnelling at terminal velocity (y=%.3f)" % b3.position.y)
	check(b3.intersects_block(Vector3i(0, 1, 0)) and not b3.intersects_block(Vector3i(0, 0, 0)), "intersects_block")


func test_inventory() -> void:
	var inv := Inventory.new()
	check(inv.add_item("stone", 100) == 0, "add 100 stone")
	check(inv.get_slot(0).count == 64 and inv.get_slot(1).count == 36, "stacks to 64")
	check(inv.add_item("dirt", 5) == 0 and inv.get_slot(2).key == "dirt", "new item uses next slot")
	check(inv.add_item("stone", 10) == 0 and inv.get_slot(1).count == 46, "merges into existing stack")
	check(inv.add_item("not_an_item", 3) == 3, "unknown items rejected")
	check(inv.count_of("stone") == 110, "count_of")
	var left := inv.add_item("cobblestone", 64 * 40)
	check(left == 64 * 40 - 64 * 33, "full inventory returns leftover (%d)" % left)
	inv.selected = 1
	inv.remove_from_slot(1, 46)
	check(inv.get_slot(1) == null, "slot emptied")
	var data := inv.to_data()
	var inv2 := Inventory.new()
	inv2.from_data(JSON.parse_string(JSON.stringify(data)))
	check(inv2.count_of("stone") == 64 and inv2.count_of("dirt") == 5 and inv2.selected == 1, "inventory JSON round-trip")
	inv.selected = 10
	check(inv.selected == 1, "selected wraps 0..8")


func test_storage_roundtrip() -> void:
	var st := _test_storage("__test_rt")
	var g := TerrainGenerator.new(77)
	var col := g.generate(1, 2)
	col[VC.index(4, 100, 4)] = BlockRegistry.id_of("glass") | (3 << 16)
	check(st.save_column(Vector2i(1, 2), col), "save_column")
	var back := st.load_column(Vector2i(1, 2))
	check(back == col, "column round-trip incl. state bits")
	check(st.load_column(Vector2i(9, 9)).is_empty(), "missing column -> empty")
	var size := FileAccess.get_file_as_bytes(st._chunk_path(Vector2i(1, 2))).size()
	check(size < 30000, "chunk compressed (%d bytes vs %d raw)" % [size, VC.COLUMN_VOLUME * 4])
	WorldStorage.delete_world("__test_rt")


func test_palette_remap() -> void:
	var st := _test_storage("__test_pal")
	# Pretend the save was written by a build whose ids 1 and 2 were swapped
	# and which had a block that no longer exists.
	var pal := BlockRegistry.palette()
	var old_pal := pal.duplicate()
	old_pal[1] = pal[2]
	old_pal[2] = pal[1]
	old_pal.append("removed_block")
	var col := PackedInt32Array()
	col.resize(VC.COLUMN_VOLUME)
	col[0] = 1
	col[1] = 2
	col[2] = old_pal.size() - 1
	st.save_column(Vector2i(0, 0), col)
	st.prepare_palette({"palette": Array(old_pal)})
	var back := st.load_column(Vector2i(0, 0))
	check(back[0] == 2 and back[1] == 1, "ids remapped by key")
	check(back[2] == 0, "unknown block -> air")
	st.prepare_palette({"palette": Array(pal)})
	check(st.remap.is_empty(), "identical palette -> no remap")
	WorldStorage.delete_world("__test_pal")


func test_corrupt_chunk() -> void:
	var st := _test_storage("__test_bad")
	var f := FileAccess.open(st._chunk_path(Vector2i(0, 0)), FileAccess.WRITE)
	f.store_string("DWC1 garbage garbage garbage")
	f.close()
	check(st.load_column(Vector2i(0, 0)).is_empty(), "corrupt chunk rejected")
	check(FileAccess.file_exists(st._chunk_path(Vector2i(0, 0)) + ".corrupt"), "corrupt file quarantined")
	WorldStorage.delete_world("__test_bad")


func test_level_backup() -> void:
	var folder := WorldStorage.create_world("Backup Test", 42, "survival")
	var st := WorldStorage.new(folder)
	var lvl := st.load_level()
	check(WorldStorage.seed_of(lvl) == 42, "level.json written")
	var big := 9007199254740993  # 2^53 + 1, not representable as a double
	var bf := WorldStorage.create_world("Big Seed", big, "creative")
	check(WorldStorage.seed_of(WorldStorage.new(bf).load_level()) == big, "64-bit seed survives JSON round-trip")
	WorldStorage.delete_world(bf)
	lvl["marker"] = "second"
	st.save_level(lvl)
	var f := FileAccess.open(st.path.path_join("level.json"), FileAccess.WRITE)
	f.store_string("{ broken json")
	f.close()
	var rec := st.load_level()
	check(WorldStorage.seed_of(rec) == 42, "recovered from level.json.bak")
	var found := false
	for w in WorldStorage.list_worlds():
		if w.folder == folder:
			found = true
	check(found, "world appears in list")
	var dup := WorldStorage.duplicate_world(folder, "Backup Copy")
	check(dup != "" and WorldStorage.new(dup).load_level().get("name") == "Backup Copy", "duplicate world")
	check(WorldStorage.delete_world(folder) and not DirAccess.dir_exists_absolute(st.path), "delete world")
	WorldStorage.delete_world(dup)


func test_world_streaming_and_edits() -> void:
	var w := _make_world(2024, 3)
	w.focus_position = Vector3(8, 80, 8)
	var t0 := Time.get_ticks_msec()
	var ok := _pump(w)
	var dt := Time.get_ticks_msec() - t0
	var st := w.debug_stats()
	check(ok, "streaming finished")
	print("      rd=3: %d columns, %d section meshes in %d ms" % [st.columns, st.meshes, dt])
	check(st.columns >= 37, "columns loaded (%d)" % st.columns)
	check(st.meshes > 20, "section meshes created (%d)" % st.meshes)
	var y := w.surface_y(8, 8)
	check(y > 10, "surface found (%d)" % y)
	# Edit: dig a hole and place a block, the affected sections get remeshed.
	var key_col := w.get_column(Vector2i(0, 0))
	var s := y >> 4
	var v_before: int = key_col.sec_version[s]
	check(w.set_block(8, y, 8, 0), "set_block air")
	check(w.get_block(8, y, 8) == 0, "block removed")
	check(key_col.modified, "column marked modified")
	_pump(w, 5000)
	check(key_col.sec_version[s] > v_before, "edited section remeshed")
	check(w.set_block(8, y + 5, 8, BlockRegistry.id_of("bricks")), "place bricks")
	check(not w.set_block(8, 300, 8, 1), "out-of-range y rejected")
	check(w.get_block(10000, 50, 10000) == -1, "unloaded -> -1")
	check(w.is_solid(10000, 50, 10000), "unloaded space is solid for collision")
	# Boundary edit marks the neighbour column's section dirty too.
	var nb := w.get_column(Vector2i(-1, 0))
	var y2 := w.surface_y(0, 4)
	s = y2 >> 4
	var nv: int = nb.sec_version[s]
	check(w.set_block(0, y2, 4, 0), "border block removed")
	_pump(w, 5000)
	check(nb.sec_version[s] > nv, "neighbour column remeshed on border edit")
	# Moving away unloads far columns.
	w.focus_position = Vector3(16 * 20, 80, 0)
	_pump(w)
	check(w.get_column(Vector2i(-3, 0)) == null, "far columns unloaded")
	w.queue_free()
	w.wait_all_tasks()


func test_player_gameplay() -> void:
	var w := _make_world(555, 2)
	w.focus_position = Vector3(8, 80, 8)
	_pump(w)
	var p := Player.new()
	p.setup(w, null, "survival")
	root.add_child(p)
	var sy := w.surface_y(8, 8)
	# Make sure the test area is dry, flat-topped and clear above.
	for x in range(4, 13):
		for z in range(4, 13):
			for yy in range(sy + 1, sy + 8):
				w.set_block(x, yy, z, 0)
			w.set_block(x, sy, z, BlockRegistry.id_of("grass"))
	p.spawn_at(Vector3(8.5, sy + 3.0, 8.5))
	var idle := {"move": Vector2.ZERO, "jump": false, "sneak": false, "sprint": false}
	for i in 120:
		p.simulate(1.0 / 60.0, idle)
	check(p.body.on_ground and absf(p.body.position.y - (sy + 1)) < 0.01, "player lands on surface")
	# Walk north (-Z, yaw 0) for one second.
	p.yaw = 0.0
	var z0 := p.body.position.z
	for i in 60:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "jump": false, "sneak": false, "sprint": false})
	var walked := z0 - p.body.position.z
	check(walked > 3.0 and walked < 4.6, "walks ~4.3 m/s (moved %.2f)" % walked)
	# Look straight down and break the block under the player.
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	p.pitch = -1.5
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	check(p.target != null and p.target.block == Vector3i(8, sy, 8), "targets block below feet")
	var key := BlockRegistry.get_def(p.target.id).key
	check(p.break_block(p.target.block), "break block")
	check(w.get_block(8, sy, 8) == 0, "block gone")
	check(p.inventory.count_of("dirt") == 1 or p.inventory.count_of(key) == 1, "drop collected into inventory")
	# Mining takes time: hold attack for less than the break time.
	p.spawn_at(Vector3(6.5, sy + 1.0, 6.5))
	p.pitch = -1.5
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	var tb := p.target.block
	var bt := MiningRules.break_time(BlockRegistry.get_def(p.target.id), null)
	for i in int(bt * 60.0 * 0.5):
		p._mine(1.0 / 60.0)
	check(w.get_block(tb.x, tb.y, tb.z) != 0 and p.mine_progress > 0.3, "half-mined block still present (%.2f)" % p.mine_progress)
	for i in int(bt * 60.0 * 0.6) + 2:
		if p.target == null or w.get_block(tb.x, tb.y, tb.z) == 0:
			break
		p._mine(1.0 / 60.0)
	check(w.get_block(tb.x, tb.y, tb.z) == 0, "block breaks after full break time (%.2fs)" % bt)
	# Place a block against a wall face; cannot place inside the player.
	p.inventory.clear()
	p.inventory.add_item("cobblestone", 3)
	p.inventory.selected = 0
	p.spawn_at(Vector3(10.5, sy + 1.0, 10.5))
	p.pitch = -1.5
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	check(not p.place_block_at_target(), "placement inside player rejected")
	p.pitch = -0.6
	p.yaw = 0.0
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	var placed := p.place_block_at_target()
	check(placed, "placed block on ground in front")
	if placed:
		var pp := p.target.block + p.target.normal
		check(w.get_block(pp.x, pp.y, pp.z) == BlockRegistry.id_of("cobblestone"), "cobblestone in world")
		check(p.inventory.count_of("cobblestone") == 2, "survival placement consumes item")
	# Bedrock can't be broken.
	w.set_block(12, sy, 12, BlockRegistry.id_of("bedrock"))
	check(not p.break_block(Vector3i(12, sy, 12)), "bedrock unbreakable")
	# Creative: instant break, no drops, no consumption.
	p.set_game_mode("creative")
	p.inventory.clear()
	p.inventory.set_slot(0, ItemStack.new("stone", 1))
	p.spawn_at(Vector3(5.5, sy + 1.0, 10.5))
	p.pitch = -0.6
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 6.5)
	check(p.place_block_at_target() and p.inventory.count_of("stone") == 1, "creative placement keeps item")
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 6.5)
	p._break_timer = 0.0
	p._mine(0.0)
	check(p.inventory.count_of("stone") == 1, "creative break gives no drop")
	# Fly
	p.flying = true
	var y0 := p.body.position.y
	for i in 30:
		p.simulate(1.0 / 60.0, {"move": Vector2.ZERO, "jump": true, "sneak": false, "sprint": false})
	check(p.body.position.y > y0 + 1.5, "creative flight ascends")
	# Swimming: drop the player into a pool.
	p.set_game_mode("survival")
	for x in range(4, 8):
		for z in range(4, 8):
			for yy in range(sy - 3, sy + 1):
				w.set_block(x, yy, z, BlockRegistry.WATER)
	p.spawn_at(Vector3(5.5, sy - 1.5, 5.5))
	p.body.move(0.0)
	check(p.body.in_water, "in_water detected")
	var ys := p.body.position.y
	for i in 60:
		p.simulate(1.0 / 60.0, {"move": Vector2.ZERO, "jump": true, "sneak": false, "sprint": false})
	check(p.body.position.y > ys + 0.5, "swim up with jump")
	var pd := p.to_data()
	var p2 := Player.new()
	p2.setup(w, null, "survival")
	check(p2.from_data(JSON.parse_string(JSON.stringify(pd))) and p2.body.position.distance_to(p.body.position) < 0.001, "player state round-trip")
	p2.free()
	p.queue_free()
	w.queue_free()
	w.wait_all_tasks()


func test_world_reload() -> void:
	var folder := WorldStorage.create_world("Reload Test", 31337, "survival")
	var st := WorldStorage.new(folder)
	st.prepare_palette(st.load_level())
	var w := _make_world(31337, 2, st)
	w.focus_position = Vector3(8, 80, 8)
	_pump(w)
	var y := w.surface_y(3, 3)
	w.set_block(3, y, 3, 0)
	w.set_block(3, y + 4, 3, BlockRegistry.id_of("diamond_ore"))
	check(not w.set_block(-2000, 10, -2000, 0), "edit in unloaded column ignored")
	check(w.save_modified() == 1, "one modified column saved")
	w.queue_free()
	w.wait_all_tasks()
	var st2 := WorldStorage.new(folder)
	st2.prepare_palette(st2.load_level())
	var w2 := _make_world(31337, 2, st2)
	w2.focus_position = Vector3(8, 80, 8)
	_pump(w2)
	check(w2.get_block(3, y, 3) == 0, "dug block persists after reload")
	check(w2.get_block(3, y + 4, 3) == BlockRegistry.id_of("diamond_ore"), "placed block persists after reload")
	check(w2.get_block(4, y + 4, 3) != BlockRegistry.id_of("diamond_ore"), "neighbouring blocks untouched")
	# Unload path also saves.
	w2.set_block(5, y + 6, 5, BlockRegistry.id_of("bricks"))
	w2.focus_position = Vector3(16 * 30, 80, 0)
	_pump(w2)
	check(st2.has_column(Vector2i(0, 0)) and st2.load_column(Vector2i(0, 0))[VC.index(5, y + 6, 5)] == BlockRegistry.id_of("bricks"), "column saved on unload")
	w2.queue_free()
	w2.wait_all_tasks()
	WorldStorage.delete_world(folder)


func test_performance() -> void:
	var g := TerrainGenerator.new(4242)
	var t0 := Time.get_ticks_usec()
	var cols := []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			cols.append(g.generate(dx, dz))
	var gen_ms := (Time.get_ticks_usec() - t0) / 9000.0
	var surface_s := g.surface_height(8, 8) >> 4
	t0 = Time.get_ticks_usec()
	var quads := 0
	var meshed := 0
	for s in range(maxi(0, surface_s - 2), mini(16, surface_s + 2)):
		var pd := ChunkMesher.build_padded(cols, s, 1)
		var res := ChunkMesher.build(pd)
		quads += _quads(res[0]) + _quads(res[1]) + _quads(res[2])
		meshed += 1
	var mesh_ms := (Time.get_ticks_usec() - t0) / 1000.0 / meshed
	var stats := ChunkColumn.compute_stats(cols[4])
	print("      generate: %.1f ms/column   mesh: %.1f ms/section (%d quads in %d surface sections)" % [gen_ms, mesh_ms, quads, meshed])
	check(gen_ms < 400.0, "generation under 400 ms/column")
	check(mesh_ms < 200.0, "meshing under 200 ms/section")
	check(stats[0] == VC.SECTION_VOLUME, "bottom section full")
