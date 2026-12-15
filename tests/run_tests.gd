extends SceneTree
## Headless test suite. Usage:
##   godot --headless --path . -s res://tests/run_tests.gd
## Exits with code 0 when every test passes.

var _fail := 0
var _pass := 0
var _current := ""


var _started := false


func _initialize() -> void:
	InputSetup.ensure_actions()
	ItemRegistry.init()


## Tests run on the first frame: nodes added during _initialize are not inside
## the tree yet, and creatures/projectiles need get_tree() for group queries.
func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run_all()
	return false


func _run_all() -> void:
	var tests := [
		"test_registry", "test_generator", "test_mesher_single_block", "test_mesher_greedy",
		"test_mesher_winding", "test_raycast", "test_body_physics", "test_inventory",
		"test_storage_roundtrip", "test_palette_remap", "test_corrupt_chunk", "test_level_backup",
		"test_world_streaming_and_edits", "test_player_gameplay", "test_world_reload",
		"test_performance", "test_fluid_flow", "test_fluid_lava", "test_mesher_liquid_levels",
		"test_fluid_in_world", "test_buckets",
		"test_vitals_unit", "test_health_in_world", "test_mob_registry", "test_mob_combat",
		"test_mob_ranged_and_fuse", "test_mob_spawner", "test_climate_biomes", "test_overworld_gen",
		"test_dimension_gens", "test_dimension_world", "test_touch_controls", "test_springs_and_flow_flag",
		"test_recipes", "test_tools_and_tiers", "test_furnace", "test_hunger", "test_armor", "test_phase4_player", "test_crafting_screen",
		"test_chests", "test_rifts", "test_mob_saving",
		"test_light_engine", "test_light_mesher", "test_light_in_world", "test_torch_and_fx",
		"test_graphics_presets", "test_emeralds", "test_mp_proxy", "test_sounds",
		"test_backups", "test_settings_and_keys",
		"test_weather", "test_farming", "test_animals", "test_fishing", "test_beds",
		"test_shapes", "test_abyssite", "test_anvil", "test_enchanting", "test_brewing_and_effects",
		"test_station_screens", "test_new_monsters", "test_villages", "test_trading", "test_boss",
		"test_commands", "test_world_editor", "test_gamepad", "test_language", "test_performance_bits", "test_phone_settings", "test_snowfall", "test_dungeons", "test_brewing_away", "test_villager_families", "test_raids", "test_translations", "test_accessibility", "test_exploration_items", "test_map_render", "test_waypoints_compass", "test_boats", "test_melting", "test_find_villages", "test_bow_items", "test_bow_shooting", "test_companion_taming", "test_pet_follow_fight", "test_galloper_riding", "test_circuit_items", "test_circuit_power", "test_circuit_outputs", "test_pusher", "test_plates_buttons", "test_circuit_placing", "test_companions_shared", "test_sea_items", "test_sea_plants", "test_sea_gen", "test_sea_creatures", "test_sea_spawning", "test_sea_gear", "test_relay_parts", "test_relay", "test_inverter", "test_power_through_blocks", "test_clinging_pusher", "test_treasure_items", "test_shipwreck_build", "test_shipwrecks_in_world", "test_buried_treasure", "test_treasure_map_use", "test_ruin_chests", "test_circuit_save", "test_two_riders", "test_tide_blocks", "test_tide_temple", "test_sunken_ruins", "test_region_files", "test_region_migration", "test_bag_close_button", "test_player_hits", "test_tv_controller", "test_relay_codes", "test_join_timeout",
	]
	var only := OS.get_environment("DW_ONLY")
	if only != "":
		tests = Array(only.split(","))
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


class FluidWorld:
	## Raw-voxel dictionary with a stone floor at y <= floor_y.
	var raws := {}
	var floor_y := 10
	var sim: FluidSim

	func get_raw(x: int, y: int, z: int) -> int:
		if y < 0:
			return -1
		var p := Vector3i(x, y, z)
		if raws.has(p):
			return raws[p]
		return BlockRegistry.id_of("stone") if y <= floor_y else 0

	func set_raw(x: int, y: int, z: int, raw: int) -> bool:
		var p := Vector3i(x, y, z)
		if get_raw(x, y, z) == raw:
			return false
		raws[p] = raw
		sim.notify_changed(p)
		return true

	func id_at(x: int, y: int, z: int) -> int:
		return get_raw(x, y, z) & 0xFFFF

	func count(id: int) -> int:
		var n := 0
		for v in raws.values():
			if (v & 0xFFFF) == id:
				n += 1
		return n


func _fluid_world() -> FluidWorld:
	var fw := FluidWorld.new()
	fw.sim = FluidSim.new(fw)
	return fw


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
	check(st.flush(), "the region file is written")
	var size := FileAccess.get_file_as_bytes(st._region_path(WorldStorage.region_of(Vector2i(1, 2)))).size()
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
	# Climbing out: a pool whose bank is one block above the water surface.
	for x in range(4, 8):
		for z in range(4, 8):
			w.set_block(x, sy, z, BlockRegistry.AIR)
			for yy in range(sy - 4, sy):
				w.set_block(x, yy, z, BlockRegistry.WATER)
	for z in range(3, 9):
		for yy in range(sy - 4, sy + 1):
			w.set_block(8, yy, z, BlockRegistry.id_of("stone"))
		for yy in range(sy + 1, sy + 4):
			w.set_block(8, yy, z, BlockRegistry.AIR)
			w.set_block(9, yy, z, BlockRegistry.AIR)
	for mode in ["forward only", "forward + jump"]:
		# Forward only: start at the surface right by the bank (without Jump
		# you slowly sink, so you must already be near it). With Jump: start
		# at the bottom of the pool and swim over.
		p.spawn_at(Vector3(7.2, sy - 0.5, 5.5) if mode == "forward only" else Vector3(5.5, sy - 3.5, 5.5))
		p.body.velocity = Vector3.ZERO
		p.yaw = -PI / 2.0  # face +x, toward the bank
		var jumping: bool = mode == "forward + jump"
		var on_bank := false
		for i in 240:
			p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "jump": jumping, "sneak": false, "sprint": false})
			if p.body.position.x > 8.0 and p.body.position.y > sy + 0.5 and p.body.on_ground:
				on_bank = true
				break
		check(on_bank,
				"climbs out of water onto a bank 1 above the surface (%s) at %s" % [mode, str(p.body.position)])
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
		var padded := ChunkMesher.build_padded(cols, s, 1)
		var res := ChunkMesher.build(padded[0], padded[1])
		quads += _quads(res[0]) + _quads(res[1]) + _quads(res[2])
		meshed += 1
	var mesh_ms := (Time.get_ticks_usec() - t0) / 1000.0 / meshed
	var stats := ChunkColumn.compute_stats(cols[4])
	print("      generate: %.1f ms/column   mesh: %.1f ms/section (%d quads in %d surface sections)" % [gen_ms, mesh_ms, quads, meshed])
	check(gen_ms < 400.0, "generation under 400 ms/column")
	check(mesh_ms < 200.0, "meshing under 200 ms/section")
	check(stats[0] == VC.SECTION_VOLUME, "bottom section full")


func test_fluid_flow() -> void:
	var fw := _fluid_world()
	var W := BlockRegistry.WATER
	# Source on flat ground spreads 7 blocks in each direction, then stops.
	fw.set_raw(0, 11, 0, W)
	var ticks := fw.sim.settle()
	check(fw.sim.pending_count() == 0, "water settles (ticks %d)" % ticks)
	check(fw.id_at(7, 11, 0) == W, "water reaches 7 blocks away")
	check(FluidSim.level_of(fw.get_raw(7, 11, 0)) == 7, "level 7 at distance 7")
	check(fw.id_at(8, 11, 0) == 0, "water stops after 7 blocks")
	check(FluidSim.level_of(fw.get_raw(3, 11, 0)) == 3, "level 3 at distance 3")
	check(fw.id_at(3, 11, 3) == W, "diagonal spread (manhattan 6)")
	check(fw.id_at(4, 11, 4) == 0, "no water beyond manhattan 7")
	# Removing the source dries the whole flow up.
	fw.set_raw(0, 11, 0, 0)
	fw.sim.settle()
	check(fw.count(W) == 0, "flow dries up when the source is removed")
	# Water pours down off a ledge as a falling column.
	var stone := BlockRegistry.id_of("stone")
	for y in range(11, 16):
		fw.set_raw(20, y, 0, stone)
	fw.set_raw(20, 16, 0, W)
	fw.sim.settle()
	check(fw.id_at(21, 13, 0) == W, "water falls beside the pillar")
	check((FluidSim.level_of(fw.get_raw(21, 13, 0)) & FluidSim.FALLING) != 0, "falling flag set in the column")
	check(fw.id_at(24, 11, 0) == W, "waterfall spreads at the bottom")
	# Infinite source: a flow between two sources becomes a source.
	var fw2 := _fluid_world()
	for x in range(0, 3):
		fw2.set_raw(x, 11, -1, stone)
		fw2.set_raw(x, 11, 1, stone)
	fw2.set_raw(0, 11, 0, W)
	fw2.set_raw(2, 11, 0, W)
	fw2.sim.settle()
	check(FluidSim.is_source(fw2.get_raw(1, 11, 0)) and fw2.id_at(1, 11, 0) == W, "infinite water source forms")
	# Plants are washed away.
	var fw3 := _fluid_world()
	fw3.set_raw(1, 11, 0, BlockRegistry.id_of("tall_grass"))
	fw3.set_raw(0, 11, 0, W)
	fw3.sim.settle()
	check(fw3.id_at(1, 11, 0) == W, "water replaces tall grass")


func test_fluid_lava() -> void:
	var fw := _fluid_world()
	var L := BlockRegistry.LAVA
	fw.set_raw(0, 11, 0, L)
	fw.sim.settle()
	check(fw.id_at(3, 11, 0) == L, "lava spreads 3 blocks")
	check(fw.id_at(4, 11, 0) == 0, "lava stops after 3 blocks")
	# Water poured on lava: source -> obsidian, flow -> cobblestone.
	fw.set_raw(0, 12, 0, BlockRegistry.WATER)
	fw.sim.settle()
	check(fw.id_at(0, 11, 0) == BlockRegistry.id_of("obsidian"), "lava source + water = obsidian")
	var cobble := 0
	for x in range(-3, 4):
		if fw.id_at(x, 11, 0) == BlockRegistry.id_of("cobblestone"):
			cobble += 1
	check(cobble >= 1 or fw.count(L) == 0, "flowing lava hardens or dries (cobble %d)" % cobble)
	# Lava pouring onto water makes stone.
	var fw2 := _fluid_world()
	fw2.set_raw(0, 11, 0, BlockRegistry.WATER)
	fw2.set_raw(0, 13, 0, L)
	fw2.sim.settle()
	check(fw2.id_at(0, 11, 0) == BlockRegistry.id_of("stone") or fw2.id_at(0, 12, 0) == BlockRegistry.id_of("cobblestone") \
			or fw2.id_at(0, 12, 0) == BlockRegistry.id_of("stone"), "lava falling on water hardens")


func test_mesher_liquid_levels() -> void:
	var pd := _empty_pd()
	var pl := PackedByteArray()
	pl.resize(pd.size())
	var W := BlockRegistry.WATER
	pd[_pidx(4, 4, 4)] = W
	pd[_pidx(5, 4, 4)] = W
	pl[_pidx(5, 4, 4)] = 4
	var res := ChunkMesher.build(pd, pl)
	check(res.size() == 4, "mesher returns 4 surfaces")
	var verts: PackedVector3Array = res[2][Mesh.ARRAY_VERTEX]
	var top_src := -1.0
	var top_flow := -1.0
	var nrm: PackedVector3Array = res[2][Mesh.ARRAY_NORMAL]
	for i in verts.size():
		if nrm[i] == Vector3.UP:
			if verts[i].x <= 5.0 and verts[i].x >= 4.0 and verts[i].x < 5.0 + 0.001 and int(floor(verts[i].x + 0.001)) == 4:
				top_src = maxf(top_src, verts[i].y)
			if verts[i].x > 5.5:
				top_flow = maxf(top_flow, verts[i].y)
	check(absf(top_src - (5.0 - ChunkMesher.liquid_drop(0))) < 0.01, "source surface height (%.3f)" % top_src)
	check(absf(top_flow - (5.0 - ChunkMesher.liquid_drop(4))) < 0.01, "flowing surface lower (%.3f)" % top_flow)
	# Lava goes to surface 3.
	var pd2 := _empty_pd()
	pd2[_pidx(2, 2, 2)] = BlockRegistry.LAVA
	var res2 := ChunkMesher.build(pd2)
	check(_quads(res2[3]) == 6 and _quads(res2[2]) == 0, "lava meshed on the lava surface")
	# Plants are crossed quads in the cutout surface.
	var pd3 := _empty_pd()
	pd3[_pidx(1, 1, 1)] = BlockRegistry.id_of("tall_grass")
	var res3 := ChunkMesher.build(pd3)
	check(_quads(res3[1]) == 2 and _quads(res3[0]) == 0, "plant = 2 cross quads")


func test_fluid_in_world() -> void:
	var w := _make_world(777, 2)
	check(_pump(w), "world loads")
	var sy := w.surface_y(8, 8)
	# Build a sealed basin on top of the terrain and pour water into it.
	var stone := BlockRegistry.id_of("stone")
	var base := sy + 20
	for x in range(0, 12):
		for z in range(0, 12):
			w.set_block(x, base, z, stone)
	w.set_block(5, base + 1, 5, BlockRegistry.WATER)
	var n := w.fluids.settle()
	check(w.get_block(10, base + 1, 5) == BlockRegistry.WATER, "water spreads across the platform (%d ticks)" % n)
	check(w.get_block(5, base, 5) == stone, "platform intact")
	check(w.get_block(12, base + 1, 5) == BlockRegistry.WATER or w.get_block(12, base, 5) == BlockRegistry.WATER \
			or w.get_block(12, base - 1, 5) == BlockRegistry.WATER, "water pours off the edge")
	w.set_block(5, base + 1, 5, 0)
	w.fluids.settle()
	var left := 0
	for x in range(0, 12):
		for z in range(0, 12):
			if w.get_block(x, base + 1, z) == BlockRegistry.WATER:
				left += 1
	check(left == 0, "platform drains after removing the source (%d left)" % left)
	w.queue_free()
	w.wait_all_tasks()


func test_buckets() -> void:
	var w := _make_world(31337, 2)
	w.focus_position = Vector3(8, 80, 8)
	_pump(w)
	var p := Player.new()
	p.setup(w, null, "survival")
	root.add_child(p)
	var sy := w.surface_y(8, 8)
	var stone := BlockRegistry.id_of("stone")
	for x in range(2, 15):
		for z in range(2, 15):
			for yy in range(sy + 1, sy + 8):
				w.set_block(x, yy, z, 0)
			w.set_block(x, sy, z, stone)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	p.inventory.clear()
	p.inventory.set_slot(0, ItemStack.new("water_bucket", 1))
	p.inventory.selected = 0
	p.yaw = 0.0
	p.pitch = -0.7
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	check(p.target != null, "bucket test target found")
	check(p.use_bucket(), "water bucket pours")
	check(p.inventory.get_slot(0).key == "bucket", "bucket emptied")
	var src := p.target.block + p.target.normal
	check(w.get_block(src.x, src.y, src.z) == BlockRegistry.WATER, "water source placed")
	w.fluids.settle()
	check(w.get_block(src.x + 3, src.y, src.z) == BlockRegistry.WATER, "poured water flows")
	check(p.use_bucket(), "empty bucket scoops the source")
	check(p.inventory.get_slot(0).key == "water_bucket", "bucket filled")
	check(w.get_block(src.x, src.y, src.z) != BlockRegistry.WATER or not FluidSim.is_source(w.get_raw(src.x, src.y, src.z)), "source removed")
	w.fluids.settle()
	check(w.get_block(src.x + 3, src.y, src.z) == 0, "flow dries after scooping")
	check(ItemRegistry.get_icon("lava_bucket") != null, "bucket icon renders")
	p.queue_free()
	w.queue_free()
	w.wait_all_tasks()


func test_vitals_unit() -> void:
	var v := Vitals.new()
	var hits := []
	v.damaged.connect(func(a, c, _f): hits.append([a, c]))
	var died := []
	v.died.connect(func(c): died.append(c))
	check(v.health == 20 and v.hearts() == 10.0, "starts with 10 hearts")
	check(v.damage(3, "mob"), "damage taken")
	check(v.health == 17, "health 17 after 3 damage")
	check(not v.damage(3, "mob"), "invulnerable right after a hit")
	v.invuln = 0.0
	v.vulnerable = false
	check(not v.damage(5, "mob"), "creative ignores damage")
	v.vulnerable = true
	v.damage(30, "mob")
	check(v.dead and v.health == 0 and died == ["mob"], "death at 0 health")
	check(not v.damage(1, "mob"), "no damage after death")
	v.reset()
	check(not v.dead and v.health == 20, "reset restores health")
	check(Vitals.death_message("drown") == "You drowned", "death message")
	var d := v.to_data()
	var v2 := Vitals.new()
	v2.from_data({"health": 7, "air": 4.0})
	check(v2.health == 7 and absf(v2.air - 4.0) < 0.01, "vitals save round trip")
	check(int(d["health"]) == 20, "vitals to_data")


func test_health_in_world() -> void:
	var w := _make_world(4040, 2)
	w.focus_position = Vector3(8, 80, 8)
	_pump(w)
	var drops := Node3D.new()
	root.add_child(drops)
	var p := Player.new()
	p.setup(w, drops, "survival")
	root.add_child(p)
	var sy := w.surface_y(8, 8)
	var stone := BlockRegistry.id_of("stone")
	for x in range(0, 16):
		for z in range(0, 16):
			for yy in range(sy + 1, sy + 30):
				w.set_block(x, yy, z, 0)
			w.set_block(x, sy, z, stone)
	var idle := {"move": Vector2.ZERO, "jump": false, "sneak": false, "sprint": false}
	# A 10-block fall costs 7 half hearts.
	p.spawn_at(Vector3(8.5, sy + 11.0, 8.5))
	for i in 240:
		p.simulate(1.0 / 60.0, idle)
		p.vitals.update(1.0 / 60.0, p.body, 1.62)
	check(p.vitals.health == 13, "10-block fall deals 7 damage (health %d)" % p.vitals.health)
	# A 3-block drop is safe.
	p.vitals.reset()
	p.spawn_at(Vector3(8.5, sy + 4.0, 8.5))
	for i in 120:
		p.simulate(1.0 / 60.0, idle)
		p.vitals.update(1.0 / 60.0, p.body, 1.62)
	check(p.vitals.health == 20, "3-block drop is safe")
	# Drowning: a column of water over the player's head.
	p.vitals.reset()
	for yy in range(sy + 1, sy + 4):
		w.set_raw(3, yy, 3, BlockRegistry.WATER)
		w.set_block(2, yy, 3, stone)
		w.set_block(4, yy, 3, stone)
		w.set_block(3, yy, 2, stone)
		w.set_block(3, yy, 4, stone)
	p.spawn_at(Vector3(3.5, sy + 1.0, 3.5))
	var t := 0.0
	while t < 20.0:
		p.vitals.update(0.1, p.body, 1.62)
		p.body.move(0.0)
		t += 0.1
	check(p.vitals.air <= 0.0, "air runs out under water")
	check(p.vitals.health < 20 and p.vitals.last_cause == "drown", "drowning damage (health %d)" % p.vitals.health)
	# Lava burns.
	p.vitals.reset()
	w.set_block(12, sy + 1, 12, BlockRegistry.LAVA)
	p.spawn_at(Vector3(12.5, sy + 1.0, 12.5))
	p.body.move(0.0)
	p.vitals.update(0.05, p.body, 1.62)
	check(p.body.in_lava and p.vitals.health == 16, "lava deals 4 damage (health %d)" % p.vitals.health)
	# Death drops the inventory and respawn restores the player.
	var died := []
	p.died.connect(func(m): died.append(m))
	p.inventory.clear()
	p.inventory.add_item("cobblestone", 10)
	p.spawn_point = Vector3(8.5, sy + 1.0, 8.5)
	p.vitals.invuln = 0.0
	p.vitals.damage(100, "lava")
	check(p.dead and died.size() == 1 and died[0] == "You tried to swim in lava", "death signal with message")
	check(p.inventory.count_of("cobblestone") == 0 and drops.get_child_count() >= 1, "inventory dropped on death")
	p.respawn()
	check(not p.dead and p.vitals.health == 20, "respawned with full health")
	check(p.body.position.distance_to(Vector3(8.5, sy + 1.01, 8.5)) < 0.1, "respawned at spawn point")
	# Creative takes no damage.
	p.set_game_mode("creative")
	p.vitals.invuln = 0.0
	check(not p.vitals.damage(5, "mob") and p.vitals.health == 20, "creative is invulnerable")
	var data := p.to_data()
	check(data.has("vitals") and data.has("spawn"), "player save includes vitals and spawn")
	p.queue_free()
	drops.queue_free()
	w.queue_free()
	w.wait_all_tasks()


## Flat world + player + spawner node for creature tests.
func _mob_arena(seed_v: int) -> Array:
	var w := VoxelWorld.new()
	w.setup(seed_v, TerrainGenerator.WorldType.FLAT, null, 3)
	root.add_child(w)
	w.focus_position = Vector3(8, 10, 8)
	_pump(w)
	var drops := Node3D.new()
	root.add_child(drops)
	var p := Player.new()
	p.setup(w, drops, "survival")
	root.add_child(p)
	var sp := MobSpawner.new()
	root.add_child(sp)
	sp.setup(w, p, drops, null)
	sp.enabled = false
	return [w, p, sp, drops]


func _free_arena(a: Array) -> void:
	# Free immediately so later tests do not see these nodes in groups.
	a[0].wait_all_tasks()
	for n in [a[2], a[1], a[3], a[0]]:
		n.get_parent().remove_child(n)
		n.free()


func test_mob_registry() -> void:
	MobRegistry.init()
	var keys := MobRegistry.keys()
	check(keys.size() >= 5, "at least 5 creatures (%d)" % keys.size())
	for k in keys:
		var d := MobRegistry.get_def(k)
		check(d.parts.size() >= 4, "%s has a model" % k)
		for dr in d.drops:
			check(ItemRegistry.exists(dr[0]), "%s drop %s is an item" % [k, dr[0]])
	for k in ["rotwalker", "bonecaster", "fusebloom", "skitterling", "mossback"]:
		check(MobRegistry.get_def(k) != null, "creature %s registered" % k)
	check(ItemRegistry.get_icon("bone") != null and ItemRegistry.get_icon("raw_mossback") != null, "material icons render")


func test_mob_combat() -> void:
	var a := _mob_arena(9001)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var drops: Node3D = a[3]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	# A Rotwalker 6 blocks away at night walks over and hits the player.
	var z := sp.spawn("rotwalker", Vector3(8.5, sy + 1.01, 14.5))
	z.is_night = true
	var t := 0.0
	while t < 8.0 and p.vitals.health == 20:
		z.update(1.0 / 30.0)
		t += 1.0 / 30.0
	check(z.target == p, "rotwalker targets the player")
	check(p.vitals.health == 17, "rotwalker melee hit deals 3 (health %d after %.1fs)" % [p.vitals.health, t])
	# Player punches it to death; it drops rot flesh.
	p.pitch = 0.0
	var hits := 0
	while not z.vitals.dead and hits < 30:
		z.vitals.invuln = 0.0
		z.hurt(Player.HAND_DAMAGE, p.body.position)
		hits += 1
	check(z.vitals.dead and hits == 10, "10 punches kill a rotwalker (took %d)" % hits)
	for i in 40:
		z.update(1.0 / 30.0)
	check(not is_instance_valid(z) or z.is_queued_for_deletion(), "dead mob removed after its death animation")
	# Melee targeting through the crosshair.
	var m := sp.spawn("mossback", Vector3(8.5, sy + 1.01, 6.0))
	m.update(0.0)
	p.yaw = 0.0
	p.pitch = -0.25
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	check(p.mob_in_sight() == m, "crosshair finds the mossback")
	check(p.attack_mob(m) and m.vitals.health == 8, "punch hurts the mossback")
	var start := m.body.position
	for i in 60:
		m.update(1.0 / 30.0)
	check(m.body.position.distance_to(start) > 1.5, "hurt mossback flees")
	# Sunlight burns undead; skitterlings are calm on the surface by day.
	var z2 := sp.spawn("rotwalker", Vector3(3.5, sy + 1.01, 3.5))
	z2.is_night = false
	for i in 90:
		z2.update(1.0 / 30.0)
	check(z2.vitals.health < 20, "rotwalker burns in daylight (health %d)" % z2.vitals.health)
	var s := sp.spawn("skitterling", Vector3(12.5, sy + 1.01, 12.5))
	s.is_night = false
	s.update(0.1)
	check(s.target == null, "skitterling ignores the player in daylight")
	s.hurt(2, p.body.position)
	s.update(0.1)
	check(s.target == p, "provoked skitterling attacks")
	# Creative players are ignored.
	p.set_game_mode("creative")
	s.update(0.1)
	check(s.target == null, "creative player is not targeted")
	_free_arena(a)


func test_mob_ranged_and_fuse() -> void:
	var a := _mob_arena(9002)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	var b := sp.spawn("bonecaster", Vector3(8.5, sy + 1.01, 18.5))
	b.is_night = true
	var arrow := b.shoot_at(p.body.position + Vector3(0, 1.2, 0))
	var t := 0.0
	while is_instance_valid(arrow) and not arrow.is_queued_for_deletion() and not arrow.stuck and t < 3.0:
		arrow.step(1.0 / 60.0)
		t += 1.0 / 60.0
	check(p.vitals.health == 17, "bonecaster arrow hits from 10 blocks (health %d, arrow at %s, t %.2f)" % [p.vitals.health, str(arrow.global_position) if is_instance_valid(arrow) else "gone", t])
	# The AI shoots on its own when it can see the player.
	p.vitals.reset()
	var shots := 0
	t = 0.0
	while t < 6.0:
		b.update(1.0 / 30.0)
		for n in sp.get_children():
			if n is Arrow and not n.stuck:
				n.step(1.0 / 30.0)
		t += 1.0 / 30.0
	for n in sp.get_children():
		if n is Arrow:
			shots += 1
	check(shots >= 1 or p.vitals.health < 20, "bonecaster AI fires arrows (%d, health %d)" % [shots, p.vitals.health])
	b.queue_free()
	# Fusebloom: swells next to the player and explodes, breaking blocks.
	p.vitals.reset()
	var cx := 30
	var stone := BlockRegistry.id_of("stone")
	p.spawn_at(Vector3(cx + 0.5, sy + 1.0, 8.5))
	var f := sp.spawn("fusebloom", Vector3(cx + 0.5, sy + 1.01, 10.5))
	f.is_night = true
	var before_solid := 0
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			if w.is_solid(cx + dx, sy, 10 + dz):
				before_solid += 1
	t = 0.0
	while t < 6.0 and not f.exploded:
		f.update(1.0 / 30.0)
		t += 1.0 / 30.0
	check(f.exploded, "fusebloom explodes near the player (%.1fs)" % t)
	var after_solid := 0
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			if w.is_solid(cx + dx, sy, 10 + dz):
				after_solid += 1
	check(after_solid < before_solid, "explosion destroys blocks (%d -> %d)" % [before_solid, after_solid])
	check(p.vitals.health < 20 and p.vitals.last_cause == "explosion", "explosion hurts the player (health %d)" % p.vitals.health)
	check(w.get_block(cx, 0, 10) == BlockRegistry.id_of("bedrock") or w.get_block(cx, 0, 10) != 0, "bedrock survives")
	_free_arena(a)


func test_mob_spawner() -> void:
	var a := _mob_arena(9003)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	w.set_render_distance(5)
	w.focus_position = p.body.position
	_pump(w)
	# Night: a tiny stand-in for the game clock.
	var gs := GameClock.new()
	gs.time_of_day = 0.0
	sp.game = gs
	check(sp.is_night(), "midnight counts as night")
	var spawned := 0
	for i in 400:
		spawned += sp.try_spawn().size()
	check(spawned > 0 and sp.count(true) > 0, "hostiles spawn at night (%d)" % spawned)
	check(sp.count(true) <= MobSpawner.HOSTILE_CAP, "hostile cap respected")
	for m in sp.mobs():
		check(m.body.position.distance_to(p.body.position) >= MobSpawner.SPAWN_MIN - 3.0, "spawned away from the player")
		break
	sp.peaceful = true
	sp._despawn()
	await_frames_free(sp)
	check(sp.count(true) == 0, "peaceful removes hostiles")
	gs.time_of_day = 0.5
	var passive := 0
	for i in 600:
		passive += sp.try_spawn().size()
	check(sp.count(true) == 0, "no hostiles in peaceful")
	check(passive > 0, "grazers spawn on grass by day (%d)" % passive)
	gs.free()
	_free_arena(a)


func await_frames_free(sp: Node) -> void:
	# queue_free'd children are still counted until the frame ends; free now.
	for c in sp.get_children():
		if c.is_queued_for_deletion():
			sp.remove_child(c)
			c.free()


class GameClock:
	extends Node
	var time_of_day := 0.0


func test_climate_biomes() -> void:
	var cl := Climate.new(123456, GenSettings.new())
	var seen := {}
	var heights := []
	for z in range(-6000, 6000, 150):
		for x in range(-6000, 6000, 150):
			var v := cl.column(x, z)
			seen[v.y] = true
			heights.append(v.x)
	check(seen.size() >= 20, "climate produces many biomes over 12x12 km (%d)" % seen.size())
	heights.sort()
	check(heights[0] < VC.SEA_LEVEL - 10, "oceans exist (min height %d)" % heights[0])
	check(heights[-1] > 130, "mountains exist (max height %d)" % heights[-1])
	# Determinism and seed dependence.
	var cl2 := Climate.new(123456, GenSettings.new())
	var cl3 := Climate.new(654321, GenSettings.new())
	var same := true
	var differs := false
	for i in 50:
		var a := cl.column(i * 97, i * 61)
		if a != cl2.column(i * 97, i * 61):
			same = false
		if a != cl3.column(i * 97, i * 61):
			differs = true
	check(same, "climate is deterministic")
	check(differs, "different seeds give different terrain")
	# Disabled biomes never appear.
	var gs := GenSettings.new()
	gs.disabled_biomes = PackedStringArray(["desert", "jungle"])
	var cl4 := Climate.new(123456, gs)
	var bad := 0
	for z in range(-6000, 6000, 300):
		for x in range(-6000, 6000, 300):
			var b := BiomeRegistry.get_biome(cl4.column(x, z).y).key
			if b == "desert" or b == "jungle":
				bad += 1
	check(bad == 0, "disabled biomes are replaced")


func test_overworld_gen() -> void:
	var g := OverworldGen.new(777777)
	var t0 := Time.get_ticks_usec()
	var cols := {}
	for cz in range(-2, 3):
		for cx in range(-2, 3):
			cols[Vector2i(cx, cz)] = g.generate_column(cx, cz)
	var ms := (Time.get_ticks_usec() - t0) / 25000.0
	print("      overworld v2: %.1f ms/column" % ms)
	check(ms < 600.0, "v2 generation under 600 ms/column")
	var bedrock := BlockRegistry.id_of("bedrock")
	var logs := 0
	var leaves := 0
	var cave_air := 0
	var ores := 0
	var plants := 0
	var ok_floor := true
	for k in cols:
		var res: Array = cols[k]
		var b: PackedInt32Array = res[0]
		var bios: PackedByteArray = res[1]
		check(bios.size() == 256, "biome map present")
		for z in 16:
			for x in 16:
				if b[x | (z << 4)] != bedrock:
					ok_floor = false
				var h := g.surface_height(k.x * 16 + x, k.y * 16 + z)
				for y in range(5, mini(h - 4, 250)):
					if b[x | (z << 4) | (y << 8)] == 0:
						cave_air += 1
		for v in b:
			var d := BlockRegistry.get_def(v & 0xFFFF)
			if d.key.ends_with("_log"):
				logs += 1
			elif d.key.ends_with("_leaves"):
				leaves += 1
			elif d.key.ends_with("_ore"):
				ores += 1
			elif d.render == BlockDef.Render.CROSS:
				plants += 1
	check(ok_floor, "bedrock floor everywhere")
	check(cave_air > 200, "caves carved underground (%d air)" % cave_air)
	check(ores > 100, "ores placed (%d)" % ores)
	print("      25 columns: logs %d leaves %d plants %d cave air %d ores %d" % [logs, leaves, plants, cave_air, ores])
	# Same seed -> identical chunk; trees match across a chunk border.
	var g2 := OverworldGen.new(777777)
	check((g2.generate_column(1, 1)[0] as PackedInt32Array) == (cols[Vector2i(1, 1)][0] as PackedInt32Array), "v2 generation is deterministic")
	# Find a forested chunk to be sure trees generate.
	var tree_found := false
	for i in 40:
		var cx := i * 7 - 140
		var bb := BiomeRegistry.get_biome(g.biome_at(cx * 16 + 8, 40)).key
		if bb.contains("forest") or bb == "taiga" or bb == "jungle":
			var res2: PackedInt32Array = g.generate_column(cx, 2)[0]
			for v in res2:
				if BlockRegistry.get_def(v & 0xFFFF).key.ends_with("_log"):
					tree_found = true
					break
			if tree_found:
				break
	check(tree_found or logs > 0, "trees generate in forests")
	# Caves off -> no carved air below the surface (apart from structures).
	var gs := GenSettings.new()
	gs.caves = false
	gs.structures = false
	var g3 := OverworldGen.new(777777, gs)
	var b3: PackedInt32Array = g3.generate_column(0, 0)[0]
	var air3 := 0
	for z in 16:
		for x in 16:
			var h := g3.surface_height(x, z)
			for y in range(5, mini(h - 4, 250)):
				if b3[x | (z << 4) | (y << 8)] == 0:
					air3 += 1
	check(air3 == 0, "caves can be turned off (%d air)" % air3)


func test_dimension_gens() -> void:
	var e := DimensionGen.new(4242, "emberdeep")
	var eb: PackedInt32Array = e.generate_column(0, 0)[0]
	var lava := 0
	var cinder := 0
	for v in eb:
		if v == BlockRegistry.LAVA:
			lava += 1
		elif v == BlockRegistry.id_of("cinderstone"):
			cinder += 1
	check(cinder > 5000, "emberdeep is cinderstone (%d)" % cinder)
	var lava_total := lava
	for i in 6:
		var b2: PackedInt32Array = e.generate_column(i * 3, -i)[0]
		for v in b2:
			if v == BlockRegistry.LAVA:
				lava_total += 1
	check(lava_total > 50, "emberdeep has a lava sea (%d)" % lava_total)
	check(eb[0] == BlockRegistry.id_of("bedrock") and eb[VC.index(0, DimensionGen.EMBER_CEIL + 3, 0)] == BlockRegistry.id_of("bedrock"), "emberdeep bedrock floor and ceiling")
	var s := DimensionGen.new(4242, "skylands")
	var grass := 0
	var low_solid := 0
	for cz in range(-2, 2):
		for cx in range(-2, 2):
			var sb: PackedInt32Array = s.generate_column(cx, cz)[0]
			for i in sb.size():
				var v := sb[i]
				if v == BlockRegistry.id_of("sky_grass"):
					grass += 1
				var y := i >> 8
				if y < 25 and v != 0:
					low_solid += 1
	check(grass > 20, "skylands has grassy islands (%d)" % grass)
	check(low_solid == 0, "nothing but void below the clouds")
	var h := DimensionGen.new(4242, "hollow_reach")
	var hb: PackedInt32Array = h.generate_column(0, 0)[0]
	check(hb[VC.index(0, DimensionGen.HOLLOW_Y - 2, 0)] == BlockRegistry.id_of("pale_stone"), "hollow reach central island")
	var far: PackedInt32Array = h.generate_column(9, 0)[0]
	var far_solid := 0
	for v in far:
		if v != 0:
			far_solid += 1
	check(far_solid == 0, "void between the central and outer islands")
	var pillars := 0
	for cz in range(-4, 4):
		for cx in range(-4, 4):
			for v in h.generate_column(cx, cz)[0]:
				if v == BlockRegistry.id_of("void_crystal"):
					pillars += 1
	check(pillars >= 10, "crystal pillars ring the island (%d crystal blocks)" % pillars)
	check(e.surface_height(8, 8) > DimensionGen.EMBER_LAVA_Y or e.surface_height(40, 40) > 0, "emberdeep has standable floors")


func test_dimension_world() -> void:
	var folder := "DimTest"
	var st := _test_storage(folder)
	var st_e := WorldStorage.new(folder, "emberdeep")
	check(st_e.chunk_dir == "dim_emberdeep/chunks" and st.chunk_dir == "chunks", "dimension chunk folders")
	var w := VoxelWorld.new()
	w.setup(99, TerrainGenerator.WorldType.DEFAULT, st_e, 2, 2, "emberdeep")
	root.add_child(w)
	w.focus_position = Vector3(8, 64, 8)
	check(_pump(w), "emberdeep streams and meshes")
	check(w.get_block(8, 0, 8) == BlockRegistry.id_of("bedrock"), "emberdeep column loaded")
	w.set_block(8, 60, 8, BlockRegistry.id_of("glass"))
	w.save_modified()
	check(FileAccess.file_exists(st_e.path.path_join("dim_emberdeep/chunks/r_0_0.dwr")), "emberdeep edits saved in their own folder")
	check(not FileAccess.file_exists(st.path.path_join("chunks/r_0_0.dwr")), "overworld folder untouched")
	w.wait_all_tasks()
	root.remove_child(w)
	w.free()
	# New overworld worlds use gen v2 with biome maps for tinting.
	var w2 := VoxelWorld.new()
	w2.setup(99, TerrainGenerator.WorldType.DEFAULT, null, 2, 2, "overworld")
	root.add_child(w2)
	w2.focus_position = Vector3(8, 80, 8)
	check(_pump(w2), "v2 overworld streams")
	var col := w2.get_column(Vector2i(0, 0))
	check(col != null and col.biomes.size() == 256, "columns carry biome maps")
	w2.wait_all_tasks()
	root.remove_child(w2)
	w2.free()
	WorldStorage.delete_world(folder)


class HudStub:
	extends Node
	var open := false
	func is_overlay_open() -> bool:
		return open


func test_touch_controls() -> void:
	var a := _mob_arena(9100)
	var p: Player = a[1]
	var stub := HudStub.new()
	root.add_child(stub)
	var slots := []
	for i in 9:
		var c := Control.new()
		c.position = Vector2(400 + i * 50, 640)
		c.size = Vector2(46, 46)
		stub.add_child(c)
		slots.append(c)
	var t := TouchControls.new()
	t.setup(p, stub, slots)
	root.add_child(t)
	t._layout()
	var vs := t.get_viewport_rect().size
	# Joystick: thumb down on the left, push up -> forward.
	t._touch_down(0, Vector2(200, 500))
	t._touch_drag(0, Vector2(200, 420), Vector2(0, -80))
	check(Input.get_action_strength("move_forward") > 0.8, "stick pushes forward (%.2f)" % Input.get_action_strength("move_forward"))
	t._touch_drag(0, Vector2(200, 380), Vector2(0, -40))
	check(Input.is_action_pressed("sprint"), "stick at the edge sprints")
	t._touch_up(0)
	check(Input.get_action_strength("move_forward") == 0.0 and not Input.is_action_pressed("sprint"), "releasing the stick stops")
	# Look: drag on the right half turns the camera.
	var yaw0 := p.yaw
	t._touch_down(1, Vector2(vs.x * 0.7, 300))
	t._touch_drag(1, Vector2(vs.x * 0.7 + 100, 300), Vector2(100, 0))
	check(absf(p.yaw - (yaw0 - 100 * TouchControls.LOOK_SENSITIVITY)) < 0.0001, "dragging turns the view")
	t._touch_up(1)
	# Buttons.
	var jr: Rect2 = t._buttons["jump"].rect
	t._touch_down(2, jr.get_center())
	check(Input.is_action_pressed("jump"), "jump button presses jump")
	t._touch_up(2)
	check(not Input.is_action_pressed("jump"), "jump released")
	var ar: Rect2 = t._buttons["attack"].rect
	t._touch_down(3, ar.get_center())
	check(Input.is_action_pressed("attack"), "mine button holds attack")
	t._touch_up(3)
	var sr: Rect2 = t._buttons["sneak"].rect
	t._touch_down(4, sr.get_center())
	t._touch_up(4)
	check(Input.is_action_pressed("sneak"), "sneak toggles on")
	t._touch_down(4, sr.get_center())
	t._touch_up(4)
	check(not Input.is_action_pressed("sneak"), "sneak toggles off")
	# Hotbar tap.
	t._touch_down(5, (slots[4] as Control).get_global_rect().get_center())
	t._touch_up(5)
	check(p.inventory.selected == 4, "tapping a hotbar slot selects it")
	# Overlays turn mouse emulation back on and release held buttons.
	t._touch_down(6, jr.get_center())
	stub.open = true
	t._process(0.016)
	check(Input.emulate_mouse_from_touch and not Input.is_action_pressed("jump"), "overlay restores menu taps and releases buttons")
	stub.open = false
	t._process(0.016)
	check(not Input.emulate_mouse_from_touch, "in game, touches are not mouse clicks")
	root.remove_child(t)
	t.free()
	stub.free()
	Input.emulate_mouse_from_touch = true
	_free_arena(a)


func test_springs_and_flow_flag() -> void:
	var W := BlockRegistry.WATER
	var stone := BlockRegistry.id_of("stone")
	# Synthetic column: a sealed source stays asleep, an exposed one is found.
	var b := PackedInt32Array()
	b.resize(VC.COLUMN_VOLUME)
	b.fill(stone)
	var sealed := 5 | (5 << 4) | (40 << 8)
	var open := 9 | (9 << 4) | (40 << 8)
	b[sealed] = W
	b[open] = W
	b[open + 1] = 0
	var found := FluidSim.find_unsettled(b)
	check(open in found, "exposed generated water is found")
	check(not (sealed in found), "sealed generated water is left still")
	# Generated worlds contain springs that can pour.
	var g := OverworldGen.new(777777)
	var spill := 0
	for cz in range(-3, 4):
		for cx in range(-3, 4):
			spill += FluidSim.find_unsettled(g.generate_column(cx, cz)[0]).size()
	print("      unsettled liquids in 49 columns: %d" % spill)
	check(spill > 0, "overworld has springs or openings that pour")
	# The mesher marks moving water so the shader can animate the current.
	var pd := PackedInt32Array()
	var P := ChunkMesher.P
	pd.resize(P * P * P)
	var pl := PackedByteArray()
	pl.resize(P * P * P)
	var pi := (1 + 1) * P * P + (1 + 1) * P + 1 + 1
	pd[pi] = W
	pl[pi] = 3
	var arr: Array = ChunkMesher.build(pd, pl, PackedByteArray())
	var water_surf: Array = arr[2]
	var uv2: PackedVector2Array = water_surf[Mesh.ARRAY_TEX_UV2] if water_surf.size() > Mesh.ARRAY_TEX_UV2 and water_surf[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
	check(uv2.size() > 0 and uv2[0].y >= 2.0, "flowing water faces carry the flow flag")


# ------------------------------------------------------------------ Phase 4

func _grid(keys: Array) -> Array:
	return keys.map(func(k): return String(k))


func test_recipes() -> void:
	Recipes.init()
	var r := Recipes.find(_grid(["oak_log", "", "", ""]), 2)
	check(r != null and r.output == "oak_planks" and r.count == 4, "log -> 4 planks (2x2, any cell)")
	r = Recipes.find(_grid(["", "", "", "birch_log"]), 2)
	check(r != null and r.output == "birch_planks", "birch log -> birch planks")
	r = Recipes.find(_grid(["oak_planks", "", "spruce_planks", ""]), 2)
	check(r != null and r.output == "stick" and r.count == 4, "two planks stacked -> 4 sticks (mixed woods)")
	r = Recipes.find(_grid(["oak_planks", "oak_planks", "oak_planks", "oak_planks"]), 2)
	check(r != null and r.output == "workbench", "4 planks -> crafting table")
	r = Recipes.find(_grid(["oak_planks", "oak_planks", "oak_planks", "", "stick", "", "", "stick", ""]), 3)
	check(r != null and r.output == "wooden_pickaxe" and r.needs_table(), "wooden pickaxe needs the table")
	r = Recipes.find(_grid(["", "cobblestone", "cobblestone", "", "stick", "cobblestone", "", "stick", ""]), 3)
	check(r != null and r.output == "stone_axe", "mirrored stone axe matches")
	r = Recipes.find(_grid(["iron_ingot", "iron_ingot", "iron_ingot", "iron_ingot", "", "iron_ingot", "", "", ""]), 3)
	check(r != null and r.output == "iron_helmet", "iron helmet (top rows)")
	r = Recipes.find(_grid(["cobblestone", "cobblestone", "cobblestone", "cobblestone", "", "cobblestone", "cobblestone", "cobblestone", "cobblestone"]), 3)
	check(r != null and r.output == "furnace", "8 cobblestone -> furnace")
	check(Recipes.find(_grid(["dirt", "stick", "", ""]), 2) == null, "nonsense grid has no recipe")
	# Recipe list crafting straight from the inventory.
	var inv := Inventory.new()
	inv.add_item("oak_log", 2)
	var planks: Recipes.Recipe = null
	for rr in Recipes.available(inv, false):
		if rr.output == "oak_planks":
			planks = rr
	check(planks != null and Recipes.craft_from_inventory(planks, inv, false) and inv.count_of("oak_planks") == 4 and inv.count_of("oak_log") == 1, "click-craft planks from the inventory")
	var outs := Recipes.available(inv, false).map(func(x): return x.output)
	check("workbench" in outs and "stick" in outs and not ("wooden_pickaxe" in outs), "available list respects table-only recipes")
	check(Recipes.smelt_result("iron_ore") == "iron_ingot" and Recipes.smelt_result("raw_mossback") == "cooked_mossback", "smelting table")
	check(Recipes.fuel_time("coal") == 80.0 and Recipes.fuel_time("oak_planks") > 0.0 and Recipes.fuel_time("dirt") == 0.0, "fuel table")
	# Every tool and armour piece has a recipe.
	var outputs := {}
	for rr in Recipes.recipes:
		outputs[rr.output] = true
	var missing: Array = []
	for k in ItemRegistry.order:
		var it := ItemRegistry.get_item(k)
		if ((it.is_tool() and it.bucket == "") or it.is_armor()) and not k.begins_with("abyssite_") and k != "hollow_crown":
			if not outputs.has(k):
				missing.append(k)
	check(missing.is_empty(), "every tool and armour piece is craftable (Abyssite: anvil upgrade) %s" % str(missing))
	# Icons render for every new item.
	var blank := 0
	for k in ["stick", "iron_ingot", "diamond", "iron_pickaxe", "diamond_sword", "gold_helmet", "iron_chestplate", "copper_leggings", "diamond_boots", "apple", "cooked_mossback", "coal"]:
		var img := ItemRegistry.get_icon(k).get_image()
		var opaque := 0
		for y in 32:
			for x in 32:
				if img.get_pixel(x, y).a > 0.5:
					opaque += 1
		if opaque < 30:
			blank += 1
	check(blank == 0, "new item icons are drawn")


func test_tools_and_tiers() -> void:
	var stone := BlockRegistry.get_def(BlockRegistry.id_of("stone"))
	var iron := BlockRegistry.get_def(BlockRegistry.id_of("iron_ore"))
	var diamond := BlockRegistry.get_def(BlockRegistry.id_of("diamond_ore"))
	var wp := ItemRegistry.get_item("wooden_pickaxe")
	var sp := ItemRegistry.get_item("stone_pickaxe")
	var ip := ItemRegistry.get_item("iron_pickaxe")
	check(not MiningRules.can_harvest(stone, null), "stone drops nothing by hand")
	check(MiningRules.can_harvest(stone, wp), "wooden pickaxe mines stone")
	check(not MiningRules.can_harvest(iron, wp) and MiningRules.can_harvest(iron, sp), "iron ore needs a stone pickaxe")
	check(not MiningRules.can_harvest(diamond, sp) and MiningRules.can_harvest(diamond, ip), "diamond ore needs an iron pickaxe")
	check(MiningRules.break_time(stone, sp) < MiningRules.break_time(stone, wp) and MiningRules.break_time(stone, wp) < MiningRules.break_time(stone, null), "better pickaxes mine faster")
	var log_def := BlockRegistry.get_def(BlockRegistry.id_of("oak_log"))
	check(MiningRules.can_harvest(log_def, null), "logs drop by hand")
	check(diamond.drop == "diamond" and BlockRegistry.get_def(BlockRegistry.id_of("coal_ore")).drop == "coal", "ores drop gems and coal")
	check(ItemRegistry.get_item("diamond_sword").attack_damage > ItemRegistry.get_item("wooden_sword").attack_damage, "better swords hit harder")
	# Asim's table: stone any pickaxe, iron stone+, gold iron/gold+, diamond iron+, obsidian diamond.
	var gold := BlockRegistry.get_def(BlockRegistry.id_of("gold_ore"))
	var obs := BlockRegistry.get_def(BlockRegistry.id_of("obsidian"))
	var gp := ItemRegistry.get_item("gold_pickaxe")
	var cp := ItemRegistry.get_item("copper_pickaxe")
	var dp := ItemRegistry.get_item("diamond_pickaxe")
	check(MiningRules.can_harvest(stone, gp) and not MiningRules.can_harvest(stone, ItemRegistry.get_item("wooden_shovel")), "stone: any pickaxe, not a shovel")
	check(not MiningRules.can_harvest(gold, sp) and not MiningRules.can_harvest(gold, cp) and MiningRules.can_harvest(gold, gp) and MiningRules.can_harvest(gold, ip) and MiningRules.can_harvest(gold, dp), "gold ore: iron, gold or diamond pickaxe")
	check(not MiningRules.can_harvest(diamond, gp) and MiningRules.can_harvest(diamond, dp), "diamond ore: not with gold")
	check(not MiningRules.can_harvest(obs, ip) and MiningRules.can_harvest(obs, dp), "obsidian: diamond pickaxe only")
	check(not MiningRules.can_harvest(iron, gp), "iron ore: not with gold")
	check(MiningRules.requirement_text(gold).contains("iron, gold") and MiningRules.requirement_text(stone) == "Stone needs any pickaxe", "player is told what tool is needed (%s)" % MiningRules.requirement_text(stone))


class BlockMapWorld:
	extends RefCounted
	var blocks := {}
	func get_block(x: int, y: int, z: int) -> int:
		return blocks.get(Vector3i(x, y, z), 0)
	func set_block(x: int, y: int, z: int, id: int) -> bool:
		blocks[Vector3i(x, y, z)] = id
		return true


func test_furnace() -> void:
	var f := Furnace.new()
	f.set_slot(Furnace.INPUT, ItemStack.new("iron_ore", 3))
	f.set_slot(Furnace.FUEL, ItemStack.new("coal", 1))
	var lit_changes := 0
	for i in 200:
		if f.tick(0.1):
			lit_changes += 1
	var out := f.get_slot(Furnace.OUTPUT)
	check(out != null and out.key == "iron_ingot" and out.count == 2, "20 s smelts 2 iron ingots (8 s each)")
	check(f.is_lit() and f.get_slot(Furnace.FUEL) == null and lit_changes == 1, "one coal lights the furnace and keeps burning")
	f.set_slot(Furnace.INPUT, ItemStack.new("raw_mossback", 1))
	f.set_slot(Furnace.OUTPUT, null)
	for i in 100:
		f.tick(0.1)
	check(f.get_slot(Furnace.OUTPUT) != null and f.get_slot(Furnace.OUTPUT).key == "cooked_mossback", "cooks food")
	var d := Furnace.from_data(JSON.parse_string(JSON.stringify(f.to_data())))
	check(d.get_slot(Furnace.OUTPUT).key == "cooked_mossback" and absf(d.burn_left - f.burn_left) < 0.01, "furnace save round-trip")
	# No fuel: nothing happens.
	var g := Furnace.new()
	g.set_slot(Furnace.INPUT, ItemStack.new("sand", 1))
	for i in 100:
		g.tick(0.1)
	check(g.get_slot(Furnace.OUTPUT) == null and not g.is_lit(), "no fuel, no smelting")
	# Manager: swaps the block while lit and spills when the block is gone.
	var fw := BlockMapWorld.new()
	var fid := BlockRegistry.id_of("furnace")
	var lid := BlockRegistry.id_of("lit_furnace")
	var pos := Vector3i(1, 2, 3)
	fw.blocks[pos] = fid
	var m := FurnaceManager.new()
	m.setup(null, null)
	m.world = fw
	var mf := m.get_furnace(pos)
	mf.set_slot(Furnace.INPUT, ItemStack.new("sand", 2))
	mf.set_slot(Furnace.FUEL, ItemStack.new("oak_planks", 1))
	m.tick(0.1)
	check(fw.blocks[pos] == lid, "furnace block lights up")
	for i in 200:
		m.tick(0.1)
	check(fw.blocks[pos] == fid and mf.get_slot(Furnace.OUTPUT).key == "glass", "goes out when fuel ends; sand became glass")
	var saved := m.to_data()
	fw.blocks[pos] = 0
	m.tick(0.1)
	check(m.furnaces.is_empty() and saved.has("1,2,3"), "broken furnace is removed (contents spill)")
	m.free()


func test_hunger() -> void:
	var v := Vitals.new()
	v.hunger_enabled = true
	var body := VoxelBody.new(FakeWorld.new())
	body.on_ground = true
	# One icon (2 points) lasts 3 minutes at rest.
	v.activity = 1.0
	for i in 179:
		v.update(1.0, body, 1.6)
	check(v.hunger == 19, "after 179 s at rest: 19/20 (%d)" % v.hunger)
	v.update(1.5, body, 1.6)
	check(v.hunger == 18, "one icon lasts 3 minutes at rest")
	# Normal play (activity 1.5): full bar in about 20 minutes.
	var w := Vitals.new()
	w.hunger_enabled = true
	w.activity = 1.5
	var t := 0
	while w.hunger > 0 and t < 3600:
		w.update(1.0, body, 1.6)
		t += 1
	check(t >= 1150 and t <= 1250, "full bar empties in ~20 min of normal play (%d s)" % t)
	# Starving kills.
	var deaths: Array = []
	w.died.connect(func(c): deaths.append(c))
	var s := 0
	while not w.dead and s < 200:
		w.update(1.0, body, 1.6)
		s += 1
	check(w.dead and deaths == ["starve"] and Vitals.death_message("starve").contains("starved"), "empty hunger bar kills (%d s)" % s)
	# Eating and healing.
	var e := Vitals.new()
	e.hunger_enabled = true
	e.hunger = 10
	check(e.eat(8) and e.hunger == 18, "eating restores hunger")
	e.health = 10
	e.activity = 0.0
	for i in 20:
		e.update(1.0, body, 1.6)
	check(e.health > 10 and e.hunger < 18, "well fed heals, which costs food")
	e.hunger = 20
	check(not e.eat(4), "cannot eat when full")
	var pz := Vitals.new()
	pz.hunger_enabled = true
	pz.hunger_paused = true
	for i in 600:
		pz.update(1.0, body, 1.6)
	check(pz.hunger == 20, "peaceful: no hunger drain")
	check(not Vitals.new().can_sprint() == false, "creatures may always sprint")


func test_armor() -> void:
	var inv := Inventory.new()
	inv.set_armor(0, ItemStack.new("iron_helmet", 1))
	inv.set_armor(1, ItemStack.new("iron_chestplate", 1))
	inv.set_armor(2, ItemStack.new("iron_leggings", 1))
	inv.set_armor(3, ItemStack.new("iron_boots", 1))
	check(inv.armor_points() == 15, "full iron = 15 defence")
	var v := Vitals.new()
	v.defense = inv.armor_points()
	v.damage(10, "mob")
	check(v.health == 16, "iron armour blocks 60%% of a mob hit (took %d)" % (20 - v.health))
	v.invuln = 0.0
	v.damage(4, "fall")
	check(v.health == 12, "armour does not stop fall damage")
	var d := inv.to_data()
	var inv2 := Inventory.new()
	inv2.from_data(JSON.parse_string(JSON.stringify(d)))
	check(inv2.armor_points() == 15, "armour saved with the inventory")


func test_emeralds() -> void:
	var ep := ItemRegistry.get_item("emerald_pickaxe")
	var dp := ItemRegistry.get_item("diamond_pickaxe")
	var ip := ItemRegistry.get_item("iron_pickaxe")
	check(ep != null and ItemRegistry.get_item("emerald_sword") != null and ItemRegistry.get_item("emerald_axe") != null and ItemRegistry.get_item("emerald_shovel") != null, "emerald tools exist")
	check(ep.tool_tier > dp.tool_tier and ep.tool_speed > dp.tool_speed and ep.durability > dp.durability, "emerald pickaxe beats diamond (tier, speed, durability)")
	check(ItemRegistry.get_item("emerald_sword").attack_damage > ItemRegistry.get_item("diamond_sword").attack_damage, "emerald sword hits harder than diamond")
	var eo := BlockRegistry.get_def(BlockRegistry.id_of("emerald_ore"))
	var obs := BlockRegistry.get_def(BlockRegistry.id_of("obsidian"))
	check(not MiningRules.can_harvest(eo, ip) and MiningRules.can_harvest(eo, dp) and MiningRules.can_harvest(eo, ep), "emerald ore needs a diamond pickaxe or better")
	check(eo.drop == "emerald", "emerald ore drops an emerald")
	check(MiningRules.can_harvest(obs, ep), "emerald pickaxe mines obsidian")
	check(MiningRules.break_time(obs, ep) < MiningRules.break_time(obs, dp), "emerald pickaxe digs faster than diamond")
	var r := Recipes.find(_grid(["emerald", "emerald", "emerald", "", "stick", "", "", "stick", ""]), 3)
	check(r != null and r.output == "emerald_pickaxe", "emerald pickaxe recipe")
	r = Recipes.find(_grid(["emerald", "", "emerald", "emerald", "emerald", "emerald", "emerald", "emerald", "emerald"]), 3)
	check(r != null and r.output == "emerald_chestplate", "emerald chestplate recipe")
	# Armour: same points as diamond (both reach the cap) plus toughness on top.
	var inv := Inventory.new()
	var dinv := Inventory.new()
	var parts := ["helmet", "chestplate", "leggings", "boots"]
	for i in 4:
		inv.set_armor(i, ItemStack.new("emerald_" + parts[i], 1))
		dinv.set_armor(i, ItemStack.new("diamond_" + parts[i], 1))
		check(ItemRegistry.get_item("emerald_" + parts[i]).durability > ItemRegistry.get_item("diamond_" + parts[i]).durability, "emerald %s lasts longer than diamond" % parts[i])
	check(is_equal_approx(inv.armor_toughness(), 0.1), "full emerald set adds 10%% toughness")
	var ve := Vitals.new()
	ve.defense = inv.armor_points()
	ve.toughness = inv.armor_toughness()
	var vd := Vitals.new()
	vd.defense = dinv.armor_points()
	vd.toughness = dinv.armor_toughness()
	ve.damage(20, "mob")
	vd.damage(20, "mob")
	check(ve.health > vd.health, "emerald armour blocks more than diamond (took %d vs %d)" % [20 - ve.health, 20 - vd.health])
	# Rarer than diamond: count both over the same area.
	var g := OverworldGen.new(777777)
	var em := BlockRegistry.id_of("emerald_ore")
	var e := 0
	var d := 0
	for cz in range(-3, 3):
		for cx in range(-3, 3):
			var b: PackedInt32Array = g.generate_column(cx * 9, cz * 9)[0]
			e += b.count(em)
			d += b.count(BlockRegistry.id_of("diamond_ore")) + b.count(BlockRegistry.id_of("deep_diamond_ore"))
	check(d > 0 and e < d / 5, "emerald ore much rarer than diamond (%d vs %d)" % [e, d])


func test_phase4_player() -> void:
	var a := _mob_arena(4242)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	for i in 30:
		p.simulate(1.0 / 60.0, {"move": Vector2.ZERO})
	# Sprint latch: one tap of Ctrl keeps running until you stop.
	p.yaw = 0.0
	p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "sprint": true})
	for i in 30:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "sprint": false})
	check(p.sprinting, "sprint continues after releasing Ctrl")
	p.simulate(1.0 / 60.0, {"move": Vector2.ZERO})
	check(not p.sprinting, "stopping ends the sprint")
	# Double-tap forward.
	p.simulate(1.0 / 60.0, {"move": Vector2(0, 1)})
	p.simulate(1.0 / 60.0, {"move": Vector2.ZERO})
	p.simulate(1.0 / 60.0, {"move": Vector2(0, 1)})
	check(p.sprinting, "double-tap forward sprints")
	p.vitals.hunger = 6
	p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "sprint": true})
	check(not p.sprinting, "too hungry to sprint")
	p.vitals.hunger = 20
	p.simulate(1.0 / 60.0, {"move": Vector2.ZERO})
	# Eating.
	p.vitals.hunger = 10
	p.inventory.set_slot(0, ItemStack.new("cooked_mossback", 2))
	p.inventory.selected = 0
	for i in 100:
		p._update_interaction(1.0 / 60.0, {"use": true})
	check(p.vitals.hunger == 18 and p.inventory.count_of("cooked_mossback") == 1, "holding Use eats (hunger %d)" % p.vitals.hunger)
	# L eats food from the bag even when holding something else.
	p.vitals.hunger = 10
	p.inventory.set_slot(0, ItemStack.new("dirt", 5))
	p.inventory.set_slot(20, ItemStack.new("apple", 2))
	for i in 100:
		p._update_interaction(1.0 / 60.0, {"eat": true})
	check(p.vitals.hunger == 14 and p.inventory.count_of("apple") == 1 and p.inventory.count_of("dirt") == 5, "holding L eats the first food in the bag")
	# Tool wear and breaking.
	p.inventory.set_slot(0, ItemStack.new("wooden_pickaxe", 1))
	p.use_selected_tool(10)
	check(int(p.inventory.get_selected().meta.get("dmg", 0)) == 10, "tool wears down")
	var msgs: Array = []
	p.notice.connect(func(t): msgs.append(t))
	p.use_selected_tool(100)
	check(p.inventory.get_selected() == null and msgs.size() > 0 and String(msgs[-1]).contains("broke"), "worn-out tool breaks")
	# Sword damage.
	p.inventory.set_slot(0, ItemStack.new("iron_sword", 1))
	var mob: Mob = a[2].spawn("rotwalker", Vector3(8.5, sy + 1.0, 10.5))
	var hp0 := mob.vitals.health
	p.attack_mob(mob)
	check(hp0 - mob.vitals.health == 6, "iron sword hits for 6 (did %d)" % (hp0 - mob.vitals.health))
	# Armour from the inventory protects the player.
	p.inventory.set_armor(1, ItemStack.new("diamond_chestplate", 1))
	check(p.vitals.defense == 8, "worn armour sets defence")
	p.vitals.invuln = 0.0
	p.vitals.health = 20
	p.vitals.damage(10, "mob")
	check(p.vitals.health == 13 and int(p.inventory.armor[1].meta.get("dmg", 0)) > 0, "armour soaks damage and wears")
	# Stations: Use on a crafting table or furnace opens it.
	var opened: Array = []
	p.station_opened.connect(func(k, pos): opened.append(k))
	w.set_block(8, sy + 1, 6, BlockRegistry.id_of("workbench"))
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	p.pitch = -0.3
	p.yaw = 0.0
	p._update_interaction(1.0 / 60.0, {"use": true, "use_pressed": true})
	check(opened == ["workbench"], "Use on a Crafting Table opens it")
	# Stone with a pickaxe drops cobblestone; by hand nothing.
	p.inventory.set_slot(0, null)
	w.set_block(5, sy, 5, BlockRegistry.id_of("stone"))
	p.break_block(Vector3i(5, sy, 5))
	var count_drops := func() -> int: return a[3].get_children().filter(func(n): return n is DroppedItem).size()
	var drops0: int = count_drops.call()
	p.inventory.set_slot(0, ItemStack.new("stone_pickaxe", 1))
	w.set_block(5, sy, 5, BlockRegistry.id_of("stone"))
	p.break_block(Vector3i(5, sy, 5))
	check(drops0 == 0 and count_drops.call() == 1, "stone only drops with a pickaxe")
	_free_arena(a)


func test_crafting_screen() -> void:
	var a := _mob_arena(99)
	var p: Player = a[1]
	var scr := InventoryScreen.new()
	root.add_child(scr)
	scr.setup(p)
	p.inventory.add_item("oak_planks", 8)
	p.inventory.add_item("stick", 2)
	scr.open(InventoryScreen.Station.TABLE)
	check(scr.grid_size == 3 and scr._grid_slots.size() == 9, "table opens a 3x3 grid")
	for i in [0, 1, 2]:
		scr.grid[i] = ItemStack.new("oak_planks", 1)
	scr.grid[4] = ItemStack.new("stick", 1)
	scr.grid[7] = ItemStack.new("stick", 1)
	var r := scr.current_recipe()
	check(r != null and r.output == "wooden_pickaxe", "grid shows a wooden pickaxe")
	scr._take_output(false)
	check(scr.held != null and scr.held.key == "wooden_pickaxe" and scr.grid.all(func(s): return s == null), "taking the output uses the ingredients")
	scr.held = null
	scr.grid[0] = ItemStack.new("oak_planks", 3)
	scr.close()
	check(p.inventory.count_of("oak_planks") == 11, "closing returns grid items")
	scr.open(InventoryScreen.Station.CRAFT)
	check(scr.grid_size == 2 and scr._recipe_list.get_child_count() > 0, "2x2 grid with a recipe list")
	var f := Furnace.new()
	scr.close()
	scr.open(InventoryScreen.Station.FURNACE, f)
	p.inventory.add_item("iron_ore", 3)
	p.inventory.add_item("coal", 2)
	var ore_i := -1
	var coal_i := -1
	for i in Inventory.SIZE:
		var s := p.inventory.get_slot(i)
		if s != null and s.key == "iron_ore":
			ore_i = i
		if s != null and s.key == "coal":
			coal_i = i
	scr._quick_move(scr._slots[ore_i])
	scr._quick_move(scr._slots[coal_i])
	check(f.get_slot(Furnace.INPUT) != null and f.get_slot(Furnace.INPUT).key == "iron_ore" and f.get_slot(Furnace.FUEL).key == "coal", "shift-click fills furnace input and fuel")
	scr.close()
	scr.free()
	_free_arena(a)


func test_chests() -> void:
	var c := Chest.new()
	check(c.add_item("cobblestone", 100) == 0 and c.slots[0].count == 64 and c.slots[1].count == 36, "chest stacks items")
	var c2 := Chest.from_data(JSON.parse_string(JSON.stringify(c.to_data())))
	check(c2.slots[1] != null and c2.slots[1].count == 36, "chest save round-trip")
	var fw := BlockMapWorld.new()
	var pos := Vector3i(4, 5, 6)
	fw.blocks[pos] = BlockRegistry.id_of("chest")
	var m := ChestManager.new()
	m.setup(fw, null)
	m.get_chest(pos).add_item("apple", 3)
	m.check()
	check(m.chests.size() == 1 and m.to_data().has("4,5,6"), "chest kept while its block stands")
	fw.blocks[pos] = 0
	m.check()
	check(m.chests.is_empty(), "broken chest is removed")
	m.free()
	var r := Recipes.find(_grid(["oak_planks", "oak_planks", "oak_planks", "oak_planks", "", "oak_planks", "oak_planks", "oak_planks", "oak_planks"]), 3)
	check(r != null and r.output == "chest", "8 planks -> chest")
	# Screen: shift-click moves into and out of the chest.
	var a := _mob_arena(77)
	var p: Player = a[1]
	var scr := InventoryScreen.new()
	root.add_child(scr)
	scr.setup(p)
	var box := Chest.new()
	p.inventory.add_item("dirt", 10)
	scr.open(InventoryScreen.Station.CHEST, null, box)
	var di := -1
	for i in Inventory.SIZE:
		if p.inventory.get_slot(i) != null and p.inventory.get_slot(i).key == "dirt":
			di = i
	scr._quick_move(scr._slots[di])
	check(box.slots[0] != null and box.slots[0].count == 10 and p.inventory.count_of("dirt") == 0, "shift-click puts items in the chest")
	scr._quick_move(scr._chest_slots[0])
	check(box.slots[0] == null and p.inventory.count_of("dirt") == 10, "shift-click takes them back")
	scr.close()
	scr.free()
	_free_arena(a)


func test_rifts() -> void:
	var fw := BlockMapWorld.new()
	var obs := BlockRegistry.id_of("obsidian")
	# Frame 4 wide x 5 tall in the x/y plane at z = 0 (opening x 1..2, y 1..3).
	for x in range(0, 4):
		for y in range(0, 5):
			if x == 0 or x == 3 or y == 0 or y == 4:
				fw.blocks[Vector3i(x, y, 0)] = obs
	# Close the world around it so the flood fill cannot leak in z.
	var dest := Rifts.try_light(fw, Vector3i(1, 0, 0), Vector3i(0, 1, 0))
	check(dest == "emberdeep", "obsidian frame opens a rift to Emberdeep")
	var rift := BlockRegistry.id_of("ember_rift")
	var filled := 0
	for x in range(1, 3):
		for y in range(1, 4):
			if fw.blocks.get(Vector3i(x, y, 0), 0) == rift:
				filled += 1
	check(filled == 6, "the 2x3 opening fills with rift blocks")
	check(Rifts.destination("ember_rift", "overworld") == "emberdeep" and Rifts.destination("ember_rift", "emberdeep") == "overworld", "rifts lead there and back")
	var body := VoxelBody.new(fw)
	body.position = Vector3(1.5, 1.0, 0.5)
	check(Rifts.rift_at(fw, body) == "ember_rift", "standing in the rift is detected")
	# Broken frame collapses the rift.
	fw.blocks[Vector3i(0, 2, 0)] = 0
	Rifts.collapse_near(fw, Vector3i(0, 2, 0))
	check(fw.blocks.get(Vector3i(1, 2, 0), 0) == 0 and fw.blocks.get(Vector3i(2, 3, 0), 0) == 0, "breaking the frame closes the rift")
	# Open (broken) frame does not light.
	check(Rifts.try_light(fw, Vector3i(1, 0, 0), Vector3i(0, 1, 0)) == "", "a frame with a gap does not light")
	check(Rifts.try_light(fw, Vector3i(5, 0, 5), Vector3i(0, 1, 0)) == "", "plain ground does not light")
	# Glow lamp frame -> Skylands; return portal builder.
	var fw2 := BlockMapWorld.new()
	Rifts.build_portal(fw2, Vector3i(10, 20, 10), "skylands")
	check(fw2.blocks.get(Vector3i(10, 20, 10), 0) == BlockRegistry.id_of("sky_rift") and fw2.blocks.get(Vector3i(9, 20, 10), 0) == BlockRegistry.id_of("glowstone_lamp"), "return portal is built and lit")
	check(Recipes.find(_grid(["iron_ingot", "coal", "", ""]), 2).output == "rift_striker", "iron + coal -> Rift Striker")


func test_mob_saving() -> void:
	var a := _mob_arena(31337)
	var w: VoxelWorld = a[0]
	var sp: MobSpawner = a[2]
	var sy := w.surface_y(8, 8)
	var m := sp.spawn("mossback", Vector3(8.5, sy + 1.0, 8.5))
	m.vitals.health = 5
	var data := sp.to_data()
	check(data.size() == 1 and data[0]["k"] == "mossback" and int(data[0]["h"]) == 5, "creatures are saved")
	m.get_parent().remove_child(m)
	m.free()
	sp.from_data(JSON.parse_string(JSON.stringify(data)))
	var back := sp.mobs()
	check(back.size() == 1 and back[0].vitals.health == 5 and back[0].def.key == "mossback", "creatures load back where they were")
	# Far (unloaded) creatures wait in the stash until their area loads.
	sp.from_data([{"k": "mossback", "p": [5000.5, 80.0, 5000.5], "h": 10}])
	var cc := Vector2i(5000 >> 4, 5000 >> 4)
	check(sp.stash.has(cc), "creature in an unloaded area is stored")
	check(sp.to_data().size() >= 1, "stored creatures are still saved")
	sp._on_column_loaded(cc)
	check(not sp.stash.has(cc), "it comes back when the area loads")
	_free_arena(a)


# ------------------------------------------------------------------ Phase 5

## Nine solid stone columns up to y = 60 for light tests.
func _light_region() -> Array:
	var stone := BlockRegistry.id_of("stone")
	var cols := []
	for ci in 9:
		var b := PackedInt32Array()
		b.resize(VC.COLUMN_VOLUME)
		for i in 61 * 256:
			b[i] = stone
		cols.append(b)
	return cols


func _light_run(cols: Array) -> Array:
	var hms := []
	var ems := []
	for c: PackedInt32Array in cols:
		hms.append(LightEngine.heightmap(c))
		ems.append(LightEngine.find_emitters(c))
	return LightEngine.compute(cols, hms, ems) + [hms[4]]


func test_light_engine() -> void:
	LightEngine.init_tables()
	var cols := _light_region()
	var centre: PackedInt32Array = cols[4]
	# A sealed pocket at y 50..52 and a shaft at (2, z 8) open to the sky.
	for x in range(2, 14):
		for y in range(50, 53):
			centre[VC.index(x, y, 8)] = 0
	for y in range(50, 61):
		centre[VC.index(2, y, 8)] = 0
	cols[4] = centre
	var r := _light_run(cols)
	var sky: PackedByteArray = r[0]
	var blk: PackedByteArray = r[1]
	var hm: PackedInt32Array = r[2]
	check(hm[2 | (8 << 4)] == 49 and hm[5 | (8 << 4)] == 60, "height map follows the shaft (%d, %d)" % [hm[2 | (8 << 4)], hm[5 | (8 << 4)]])
	var s := func(x: int, y: int, z: int) -> int: return LightEngine.sample(sky, blk, hm, x, y, z).x
	check(s.call(2, 51, 8) == 15, "the shaft is open sky")
	check(s.call(3, 51, 8) == 14 and s.call(5, 51, 8) == 12, "sky light fades into the tunnel (%d, %d)" % [s.call(3, 51, 8), s.call(5, 51, 8)])
	check(s.call(13, 51, 8) == 4, "far end of the tunnel is dim (%d)" % s.call(13, 51, 8))
	check(s.call(5, 30, 5) == 0, "solid rock is dark")
	check(s.call(5, 70, 5) == 15, "open air is fully lit")
	# A glow lamp in a sealed pocket lights it.
	cols = _light_region()
	centre = cols[4]
	for x in range(4, 12):
		for y in range(20, 23):
			centre[VC.index(x, y, 4)] = 0
	centre[VC.index(4, 21, 4)] = BlockRegistry.id_of("glowstone_lamp")
	cols[4] = centre
	r = _light_run(cols)
	sky = r[0]
	blk = r[1]
	hm = r[2]
	var b := func(x: int, y: int, z: int) -> int: return LightEngine.sample(sky, blk, hm, x, y, z).y
	check(b.call(5, 21, 4) == 14 and b.call(8, 21, 4) == 11, "block light fades from the lamp (%d, %d)" % [b.call(5, 21, 4), b.call(8, 21, 4)])
	check(LightEngine.sample(sky, blk, hm, 8, 21, 4).x == 0, "the pocket gets no sky light")
	check(b.call(8, 30, 4) == 0, "light does not pass through rock")
	# A lamp in the west neighbour lights the centre column through a gap.
	cols = _light_region()
	var west: PackedInt32Array = cols[3]
	centre = cols[4]
	for x in range(12, 16):
		west[VC.index(x, 30, 3)] = 0
	west[VC.index(12, 30, 3)] = BlockRegistry.id_of("glowstone_lamp")
	for x in range(0, 4):
		centre[VC.index(x, 30, 3)] = 0
	cols[3] = west
	cols[4] = centre
	r = _light_run(cols)
	check(LightEngine.sample(r[0], r[1], r[2], 0, 30, 3).y == 11, "light crosses column borders (%d)" % LightEngine.sample(r[0], r[1], r[2], 0, 30, 3).y)
	# Height map edits.
	var hm2 := LightEngine.heightmap(centre)
	centre[VC.index(1, 90, 1)] = BlockRegistry.id_of("stone")
	LightEngine.update_height(hm2, centre, 1, 1, 90)
	check(hm2[1 | 16] == 90, "placing a block raises the height map")
	centre[VC.index(1, 90, 1)] = 0
	LightEngine.update_height(hm2, centre, 1, 1, 90)
	check(hm2[1 | 16] == 60, "removing it lowers it again")
	var t0 := Time.get_ticks_usec()
	_light_run(_light_region())
	print("      light one column: %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))


func test_light_mesher() -> void:
	# One stone block in a dark padded section with one lit cell above it.
	var P := ChunkMesher.P
	var pd := PackedInt32Array()
	pd.resize(P * P * P)
	var plt := PackedByteArray()
	plt.resize(P * P * P)
	var pi := 9 * P * P + 9 * P + 9
	pd[pi] = BlockRegistry.id_of("stone")
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			plt[pi + P * P + dz * P + dx] = 0x0E  # above: no sky, block light 14
	var arr: Array = ChunkMesher.build(pd, PackedByteArray(), PackedByteArray(), plt)
	var op: Array = arr[0]
	check(op.size() > 0, "lit block meshed")
	var cols: PackedColorArray = op[Mesh.ARRAY_COLOR]
	var uv2: PackedVector2Array = op[Mesh.ARRAY_TEX_UV2]
	var normals: PackedVector3Array = op[Mesh.ARRAY_NORMAL]
	var top_blk := 0.0
	var side_sky := 1.0
	for i in normals.size():
		if normals[i].y > 0.5:
			top_blk = maxf(top_blk, uv2[i].y)
		else:
			side_sky = minf(side_sky, cols[i].a)
	check(absf(top_blk - 14.0 / 15.0) < 0.01, "top face carries block light (%.2f)" % top_blk)
	check(side_sky == 0.0, "dark sides carry no sky light")
	# Without light data everything is fully sky lit.
	arr = ChunkMesher.build(pd)
	cols = arr[0][Mesh.ARRAY_COLOR]
	check(cols[0].a == 1.0, "unlit meshes default to daylight")


func test_light_in_world() -> void:
	var w := _make_world(4242, 2)
	w.focus_position = Vector3(8, 80, 8)
	check(_pump(w), "lit world streams")
	var col := w.get_column(Vector2i(0, 0))
	check(col != null and col.lit and col.sky_light.size() == VC.COLUMN_VOLUME, "columns get lit")
	var y := w.surface_y(8, 8)
	check(w.light_at(8, y + 2, 8).x == 15, "surface is in daylight")
	check(w.light_at(8, 3, 8).x == 0, "deep rock is dark")
	# Dig a sealed room deep down and light it with a lamp.
	var stone := BlockRegistry.id_of("stone")
	for x in range(2, 9):
		for yy in range(10, 14):
			for z in range(2, 9):
				var edge := x == 2 or x == 8 or z == 2 or z == 8 or yy == 10 or yy == 13
				w.set_block(x, yy, z, stone if edge else 0)
	_pump(w, 10000)
	check(w.light_at(5, 11, 5) == Vector2i(0, 0), "a sealed room is pitch dark")
	# Creatures and dropped items in the dark room are darkened too.
	var di := DroppedItem.make(w, w, Vector3(5.5, 11.0, 5.5), ItemStack.new("stone", 1))
	var el: EntityLight = di.get_node("Light")
	for i in 40:
		el._process(0.05)
	var dm: StandardMaterial3D = di.get_node("Pivot").get_child(0).material_override
	check(el.value < 0.2 and dm.albedo_color.r < 0.2, "a dropped item in a dark cave is dark (%.2f)" % el.value)
	check(is_equal_approx(EntityLight.factor(w, Vector3(8.5, y + 2.0, 8.5)), 1.0), "things in daylight keep full colour")
	var mm := MobModel.new()
	w.add_child(mm)
	mm.build(MobRegistry.get_def("rotwalker"))
	mm.light = 0.15
	mm.animate(0.016, 0.0, 0.0, 0.0, 0.0, false)
	var lit_c: Color = mm.get("_base_colors")[0]
	var got_c: Color = mm.get("_materials")[0].albedo_color
	check(absf(got_c.r - lit_c.r * 0.15) < 0.01, "creature colours follow the light")
	mm.queue_free()
	di.queue_free()
	w.set_block(3, 11, 3, BlockRegistry.id_of("glowstone_lamp"))
	_pump(w, 10000)
	check(w.light_at(4, 11, 3).y == 14, "a lamp lights the room (%d)" % w.light_at(4, 11, 3).y)
	check(Fx.brightness(w, Vector3(4.5, 11.5, 3.5)) >= 0.79, "particles near the lamp are bright (%.2f)" % Fx.brightness(w, Vector3(4.5, 11.5, 3.5)))
	check(Fx.brightness(w, Vector3(8.5, 3.5, 8.5)) < 0.1, "particles in dark rock are dim")
	w.set_block(3, 11, 3, 0)
	_pump(w, 10000)
	check(w.light_at(4, 11, 3).y == 0, "removing it makes the room dark again")
	# Roof over the open sky: a block high above casts sky shade below it.
	var yy2 := w.surface_y(12, 12)
	for x in range(10, 15):
		for z in range(10, 15):
			w.set_block(x, yy2 + 4, z, stone)
	_pump(w, 10000)
	var under := w.light_at(12, yy2 + 1, 12).x
	check(under < 15 and under >= 10, "a roof shades the ground under it (%d)" % under)
	w.queue_free()
	w.wait_all_tasks()


func test_torch_and_fx() -> void:
	var torch := BlockRegistry.get_by_key("torch")
	check(torch != null and torch.light == 14 and not torch.solid, "torch block glows and can be walked through")
	var r := Recipes.find(_grid(["coal", "", "", "stick", "", "", "", "", ""]), 3)
	check(r != null and r.output == "torch" and r.count == 4, "coal over a stick makes 4 torches")
	var g := BlockRegistry.id_of("grass")
	var c := Fx.block_color(BlockRegistry.id_of("stone"))
	check(absf(c.r - c.g) < 0.1 and c.r > 0.3, "stone crumbs are grey (%s)" % str(c))
	check(Fx.block_color(g) != c, "grass crumbs differ from stone")
	var holder := Node3D.new()
	root.add_child(holder)
	var p := Fx.block_break(holder, null, Vector3i(0, 0, 0), g)
	check(p != null and p.one_shot and p.amount == 22, "breaking a block throws crumbs")
	check(Fx.mining_chips(holder, null, Vector3i(0, 0, 0), Vector3i(0, 1, 0), g) != null, "mining throws chips")
	Fx.explosion(holder, Vector3.ZERO)
	check(holder.get_child_count() == 4, "explosion adds smoke and sparks (%d)" % holder.get_child_count())
	check(Fx.lava_sparks(holder, Vector3.ZERO) != null and Fx.torch_smoke(holder, Vector3.ZERO) != null, "lava sparks and torch smoke")
	Fx.amount_scale = 0.0
	check(Fx.block_break(holder, null, Vector3i.ZERO, g) == null, "particles off makes no crumbs")
	Fx.amount_scale = 1.0
	holder.remove_from_group("player")
	holder.free()


func test_graphics_presets() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	check(gs != null, "GameState autoload present")
	if gs == null:
		return
	var saved: Dictionary = gs.settings.duplicate()
	check(Graphics.next_preset("low") == "medium" and Graphics.next_preset("ultra") == "low", "presets cycle")
	Graphics.choose("low")
	check(Graphics.current() == "low" and gs.settings.render_distance == 4 and not gs.settings.shadows, "Low lowers view distance and turns shadows off")
	var w := _make_world(77, 2)
	Graphics.apply(holder_node(w))
	check(w.render_distance == 4 and Fx.amount_scale == 0.5, "Low applies to the world and particles")
	check(float(w.mat_water.get_shader_parameter("wave_quality")) == 0.0, "Low turns off water waves")
	Graphics.choose("ultra")
	Graphics.apply(holder_node(w))
	check(w.render_distance == 12 and float(w.mat_cutout.get_shader_parameter("wind_strength")) == 1.0, "Ultra: far view and wind")
	gs.settings = saved
	gs.save_settings()
	Fx.amount_scale = 1.0
	w.queue_free()
	w.wait_all_tasks()


## A bare node exposing `world` like the game scene does.
func holder_node(w: VoxelWorld) -> Node:
	var s := GDScript.new()
	s.source_code = "extends Node\nvar world\nvar sun\nvar env\nvar ambient\n"
	s.reload()
	var n: Node = s.new()
	n.set("world", w)
	return n


class FakeNet:
	extends Node
	var hurts := []
	var gives := []
	func hurt_peer(id: int, amount: int, cause: String, from: Vector3) -> void:
		hurts.append([id, amount, cause])
	func give_peer(id: int, key: String, count: int, _meta: Dictionary) -> void:
		gives.append([id, key, count])


## Host side of multiplayer part 2: a joiner's stand-in is chased and hit by
## creatures, hurt by blasts, and collects dropped items.
func test_mp_proxy() -> void:
	var a := _mob_arena(5151)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var drops: Node3D = a[3]
	var sy := w.surface_y(8, 8)
	# Local player far away; the stand-in is close.
	p.spawn_at(Vector3(40.5, w.surface_y(40, 8) + 1.0, 8.5))
	var fn := FakeNet.new()
	root.add_child(fn)
	var r := RemotePlayer.new()
	r.setup(7, "Joiner")
	r.push_state(Vector3(8.5, sy + 1.0, 8.5), 0.0, 0.0, 0)
	r.make_proxy(fn, w, false)
	root.add_child(r)
	check(r.is_in_group("player") and r.is_in_group("living"), "stand-in is in the player groups")
	var z := sp.spawn("rotwalker", Vector3(8.5, sy + 1.01, 14.5))
	z.is_night = true
	var t := 0.0
	while t < 8.0 and fn.hurts.is_empty():
		z.update(1.0 / 30.0)
		r.vitals.invuln = maxf(0.0, r.vitals.invuln - 1.0 / 30.0)
		t += 1.0 / 30.0
	check(z.target == r, "creature chases the joiner's stand-in, not the far host")
	check(fn.hurts.size() == 1 and fn.hurts[0][0] == 7 and fn.hurts[0][2] == "mob", "creature hit is sent to the joiner (%s)" % str(fn.hurts))
	z.queue_free()
	# Dropped item next to the stand-in goes to the joiner.
	var d := DroppedItem.spawn(drops, w, Vector3(8.5, sy + 1.2, 9.0), ItemStack.new("apple", 3))
	d.age = 1.0
	for i in 20:
		if not is_instance_valid(d) or d.is_queued_for_deletion():
			break
		d._process(1.0 / 30.0)
	check(fn.gives.size() == 1 and fn.gives[0][1] == "apple" and fn.gives[0][2] == 3, "item picked up by the stand-in goes to the joiner (%s)" % str(fn.gives))
	# A blast near the stand-in.
	var before := fn.hurts.size()
	r.vitals.invuln = 0.0
	Explosion.explode(w, drops, Vector3(10.5, sy + 1.5, 8.5), 2.0, null)
	check(fn.hurts.size() == before + 1 and fn.hurts[-1][2] == "explosion", "blast damage is sent to the joiner")
	# Creature state bits for joiners.
	var m := sp.spawn("fusebloom", Vector3(20.5, sy + 1.01, 20.5))
	m.fuse = Mob.FUSE_TIME * 0.5
	m.vitals.burning = 1.0
	var f := m.net_flags()
	check((f & 2) != 0 and absi(((f >> 12) & 0xFF) - 127) <= 1, "creature flags carry fire and fuse")
	check(m.net_id > 0 and m.net_id != z.net_id, "creatures get unique ids")
	r.queue_free()
	fn.queue_free()
	m.queue_free()
	_free_arena(a)


func test_sounds() -> void:
	var t0 := Time.get_ticks_msec()
	var bad := []
	for k in SoundSynth.KEYS:
		var w := SoundSynth.get_sound(k)
		if w == null or w.data.size() < 200:
			bad.append(k)
	for kind in ["step", "hit", "break", "place"]:
		for m in SoundSynth.MATERIALS:
			var w2 := SoundSynth.get_sound("%s_%s" % [kind, m])
			if w2 == null or w2.data.size() < 200:
				bad.append(kind + "_" + m)
	check(bad.is_empty(), "every sound is made (%s)" % str(bad))
	print("      all sounds made in %d ms" % (Time.get_ticks_msec() - t0))
	check(SoundSynth.get_sound("amb_wind").loop_mode == AudioStreamWAV.LOOP_FORWARD, "ambience loops")
	check(SoundSynth.get_sound("click").loop_mode == AudioStreamWAV.LOOP_DISABLED, "one-shots do not loop")
	# Loudness: nothing clips, steps are quieter than breaking.
	var peak := func(w: AudioStreamWAV) -> int:
		var m := 0
		for i in range(0, w.data.size(), 2):
			m = maxi(m, absi(w.data.decode_s16(i)))
		return m
	check(peak.call(SoundSynth.get_sound("explosion")) <= 32000, "no clipping")
	check(peak.call(SoundSynth.get_sound("step_grass")) < peak.call(SoundSynth.get_sound("break_grass")), "steps quieter than breaking")
	var t1 := Time.get_ticks_msec()
	var mus := SoundSynth.make_music("overworld", 7, 6.0)
	print("      6 s of music made in %d ms" % (Time.get_ticks_msec() - t1))
	check(mus.data.size() == int(6.0 * SoundSynth.RATE) * 2 and peak.call(mus) > 1000, "music is made")
	check(SoundSynth.make_music("emberdeep", 7, 2.0).data != SoundSynth.make_music("skylands", 7, 2.0).data, "moods sound different")
	Sfx.play("click")  # no audio node in tests: must do nothing
	check(true, "playing without the audio node is safe")


func test_backups() -> void:
	var folder := WorldStorage.create_world("Backup Zip Test", 77, "survival")
	var st := WorldStorage.new(folder)
	var col := PackedInt32Array()
	col.resize(VC.COLUMN_VOLUME)
	col.fill(3)
	st.save_column(Vector2i(2, -1), col)
	st.flush()
	for p in WorldStorage.backups_of(folder):
		DirAccess.remove_absolute(p)
	var first := WorldStorage.make_backup(folder, true)
	check(first != "" and FileAccess.file_exists(first), "backup zip made")
	check(WorldStorage.make_backup(folder) == "", "no second backup within 20 minutes")
	for i in 4:
		WorldStorage.make_backup(folder, true)
	check(WorldStorage.backups_of(folder).size() == 3, "only the newest 3 backups kept")
	var newest: String = WorldStorage.backups_of(folder)[-1]
	var restored := WorldStorage.restore_backup(newest)
	check(restored != "" and restored != folder, "backup restored as a new world")
	var rs := WorldStorage.new(restored)
	check(String(rs.load_level().get("name", "")) == "Backup Zip Test (backup)", "restored world is named (backup)")
	check(rs.has_column(Vector2i(2, -1)) and rs.load_column(Vector2i(2, -1)) == col, "restored world keeps its blocks")
	var again := WorldStorage.restore_backup(newest)
	check(again != restored, "restoring twice makes a second copy")
	check(WorldStorage.restore_backup("user://no_such.zip") == "", "missing backup is refused")
	for f in [folder, restored, again]:
		WorldStorage.delete_world(f)
	for p in WorldStorage.backups_of(folder):
		DirAccess.remove_absolute(p)


func test_settings_and_keys() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	var saved: Dictionary = gs.settings.duplicate(true)
	InputSetup.ensure_actions()
	var jump_before := InputSetup.codes("jump")
	check(not jump_before.is_empty(), "jump has a default key")
	var ss := SettingsScreen.new()
	root.add_child(ss)
	check(ss.get_child_count() > 0, "settings screen builds")
	ss.bind_action("jump", KEY_J)
	check(InputSetup.codes("jump") == [KEY_J], "jump rebound to J")
	check(gs.settings["keys"].get("jump") == [KEY_J], "rebinding saved in settings")
	ss.bind_action("attack", InputSetup.code_of(InputSetup.event_for(-1 - MOUSE_BUTTON_RIGHT)))
	check(InputSetup.codes("attack") == [-1 - MOUSE_BUTTON_RIGHT], "mouse button binding works")
	check(InputSetup.code_name(-1 - MOUSE_BUTTON_RIGHT) == "Right mouse" and InputSetup.code_name(KEY_J) == "J", "key names shown")
	ss.call("_reset_keys")
	check(InputSetup.codes("jump") == jump_before and gs.settings["keys"].is_empty(), "reset restores default keys")
	InputSetup.apply_custom({"jump": [KEY_K]})
	check(InputSetup.codes("jump") == [KEY_K], "saved keys apply on start")
	ss.queue_free()
	gs.settings = saved
	gs.save_settings()
	InputSetup.ensure_actions()
	InputSetup.apply_custom(gs.settings.get("keys", {}))


func test_weather() -> void:
	var wx := Weather.new()
	root.add_child(wx)
	check(Weather.current == wx, "weather registers itself")
	check(wx.state == Weather.CLEAR and not wx.is_raining(), "starts clear")
	wx.set_state(Weather.RAIN, 100.0)
	for i in 30:
		wx.step(1.0)
	check(wx.rain > 0.99 and wx.storm == 0.0, "rain eases in over 20 s")
	wx.set_state(Weather.THUNDER, 100.0)
	for i in 30:
		wx.step(1.0)
	check(wx.storm > 0.99, "storm eases in")
	var d := wx.to_data()
	var wx2 := Weather.new()
	wx2.from_data(d)
	check(wx2.state == Weather.THUNDER and absf(wx2.time_left - wx.time_left) < 0.01 and wx2.rain == 1.0, "weather saves and loads")
	wx2.from_data({"state": "lava"})
	check(wx2.state == Weather.CLEAR, "bad saved weather becomes clear")
	wx2.free()
	# Spells end and the weather changes by itself.
	wx.set_state(Weather.CLEAR, 1.0)
	wx.step(2.0)
	check(wx.is_raining() and wx.time_left >= Weather.RAIN_TIME.x - 1.0, "clear spell ends in rain or a storm")
	wx.step(wx.time_left + 1.0)
	check(wx.state == Weather.CLEAR and wx.time_left >= Weather.CLEAR_TIME.x - 1.0, "rain ends in a clear spell")
	# Where rain falls: open sky in a rainy biome, not under a roof.
	var w := _make_world(4242, 2)
	w.focus_position = Vector3(8, 80, 8)
	_pump(w)
	wx.set_state(Weather.RAIN, 500.0)
	wx.rain = 1.0
	var y := w.surface_y(8, 8)
	var kind := wx._kind_at(w, 8, 8)
	check(kind in ["rain", "snow", "none", "ash"], "biome weather kind (%s)" % kind)
	if kind == "rain":
		check(wx.rain_at(w, Vector3(8.5, y + 1.0, 8.5)), "rain falls on open ground")
		w.set_block(8, y + 5, 8, BlockRegistry.id_of("stone"))
		check(not wx.rain_at(w, Vector3(8.5, y + 1.0, 8.5)), "no rain under a roof")
	wx.rain = 0.0
	check(not wx.rain_at(w, Vector3(8.5, y + 10.0, 8.5)), "no rain when clear")
	# Lightning makes a bolt and a flash; sounds need no audio node.
	wx.strike(Vector3(8.5, y + 1.0, 8.5), 30.0)
	check(wx.flash > 0.0 and wx.get_node_or_null("Bolt") != null, "lightning strikes with a flash")
	wx.step(1.0)
	wx.step(1.0)
	check(wx.flash == 0.0, "flash fades")
	check(SoundSynth.get_sound("amb_rain").loop_mode == AudioStreamWAV.LOOP_FORWARD and SoundSynth.get_sound("thunder").data.size() > 1000, "rain and thunder sounds")
	wx.queue_free()
	w.queue_free()
	w.wait_all_tasks()


func test_farming() -> void:
	check(ItemRegistry.exists("iron_hoe") and ItemRegistry.exists("sungrain_seeds") and ItemRegistry.exists("bread"), "hoes, seeds and loaf exist")
	check(Recipes.find(_grid(["sungrain", "sungrain", "sungrain", "", "", "", "", "", ""]), 3) != null, "three sungrain make a loaf")
	check(Recipes.find(_grid(["iron_ingot", "iron_ingot", "", "", "stick", "", "", "stick", ""]), 3) != null, "hoe recipe")
	check(Recipes.smelt_result("sweetroot") == "roasted_sweetroot", "sweetroot roasts")
	var w := _make_world(555, 2)
	w.focus_position = Vector3(8, 80, 8)
	_pump(w)
	var sy := w.surface_y(8, 8)
	var grass := BlockRegistry.id_of("grass")
	for x in range(4, 13):
		for z in range(4, 13):
			for yy in range(sy + 1, sy + 8):
				w.set_block(x, yy, z, 0)
			w.set_block(x, sy, z, grass)
	_pump(w, 5000)
	var fm := Farming.new()
	root.add_child(fm)
	fm.setup(w)
	var p := Player.new()
	p.setup(w, null, "survival")
	root.add_child(p)
	p.spawn_at(Vector3(8.5, sy + 1.0, 6.5))
	p.inventory.set_slot(0, ItemStack.new("stone_hoe", 1))
	p.inventory.set_slot(1, ItemStack.new("sungrain_seeds", 3))
	p.inventory.selected = 0
	p.target = VoxelRaycast.cast(w, Vector3(8.5, sy + 2.5, 8.5), Vector3.DOWN, 5.0)
	check(p.use_special(ItemRegistry.get_item("stone_hoe")), "hoe tills grass")
	check(w.get_block(8, sy, 8) == Farming.soil_id(), "tilled soil made")
	check(int(p.inventory.get_slot(0).meta.get("dmg", 0)) == 1, "hoe wears")
	check(not Farming.till(w, Vector3i(8, sy, 8)), "soil can't be tilled twice")
	p.inventory.selected = 1
	p.target = VoxelRaycast.cast(w, Vector3(8.5, sy + 2.5, 8.5), Vector3.DOWN, 5.0)
	check(p.use_special(ItemRegistry.get_item("sungrain_seeds")), "seeds planted")
	check(w.get_block(8, sy + 1, 8) == Farming.stage_id("sungrain", 0) and p.inventory.count_of("sungrain_seeds") == 2, "crop placed and one seed used")
	check(fm.crops.has(Vector3i(8, sy + 1, 8)), "crop is tracked")
	check(not Farming.plant(w, Vector3i(8, sy + 1, 8), "sungrain_seeds"), "can't plant on a crop")
	check(not Farming.plant(w, Vector3i(9, sy, 8), "sungrain_seeds"), "can't plant on grass")
	# Grow: daylight, dry soil (half speed). Simulate 40 minutes.
	for i in 2400:
		fm.tick(1.0)
	var id := w.get_block(8, sy + 1, 8)
	check(Farming.is_ripe(id), "crop ripens in daylight (stage %s)" % str(Farming.crop_info(id)))
	# A crop in a dark sealed box does not grow.
	Farming.till(w, Vector3i(11, sy, 11))
	Farming.plant(w, Vector3i(11, sy, 11), "sweetroot")
	var stone := BlockRegistry.id_of("stone")
	for x in range(10, 13):
		for z in range(10, 13):
			for yy in range(sy + 1, sy + 4):
				if not (x == 11 and z == 11 and yy == sy + 1):
					w.set_block(x, yy, z, stone)
	_pump(w, 10000)
	for i in 1200:
		fm.tick(1.0)
	check(w.get_block(11, sy + 1, 11) == Farming.stage_id("sweetroot", 0), "no growth in the dark")
	# Harvest a ripe crop by breaking it.
	var before := p.inventory.count_of("sungrain")
	p.break_block(Vector3i(8, sy + 1, 8))
	check(p.inventory.count_of("sungrain") == before + 1 and p.inventory.count_of("sungrain_seeds") >= 3, "ripe sungrain gives grain and seeds")
	check(not fm.crops.has(Vector3i(8, sy + 1, 8)), "harvested crop forgotten")
	# Unripe sweetroot gives itself back; breaking the soil pops the crop.
	var data := fm.to_data()
	check(data.size() == 1, "crop list saves")
	var fm2 := Farming.new()
	fm2.from_data(data)
	check(fm2.crops.has(Vector3i(11, sy + 1, 11)), "crop list loads")
	fm2.free()
	w.set_block(11, sy, 11, BlockRegistry.id_of("dirt"))
	fm.tick(1.0)
	check(w.get_block(11, sy + 1, 11) == 0, "crop pops off without soil")
	# Tall grass sometimes gives seeds.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var seeds := 0
	for i in 1000:
		for e in Farming.wild_drops("tall_grass", rng):
			if e[0] == "sungrain_seeds":
				seeds += 1
	check(seeds > 70 and seeds < 180, "tall grass drops seeds about 12%% of the time (%d/1000)" % seeds)
	p.queue_free()
	fm.queue_free()
	w.queue_free()
	w.wait_all_tasks()


func test_animals() -> void:
	for k in ["woolhorn", "bristleboar", "hopkit", "pebblehen"]:
		var d := MobRegistry.get_def(k)
		check(d != null and not d.hostile and not d.food.is_empty() and "surface_day_grass" in d.spawn_rules, "%s is a grass animal with a food" % k)
	check(ItemRegistry.get_icon("speckled_egg") != null and ItemRegistry.get_icon("feather") != null, "egg and feather icons")
	check(Recipes.smelt_result("raw_boar") == "cooked_boar" and ItemRegistry.get_item("cooked_boar").is_food(), "boar meat cooks")
	var a := _mob_arena(9011)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var drops: Node3D = a[3]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 2.5))
	# Holding its food tempts it closer.
	var w1 := sp.spawn("woolhorn", Vector3(8.5, sy + 1.01, 9.5))
	p.inventory.set_slot(0, ItemStack.new("sungrain", 10))
	p.inventory.selected = 0
	var d0 := w1.body.position.distance_to(p.body.position)
	for i in 120:
		w1.update(1.0 / 30.0)
	check(w1.body.position.distance_to(p.body.position) < d0 - 2.0, "woolhorn follows sungrain (%.1f -> %.1f)" % [d0, w1.body.position.distance_to(p.body.position)])
	# Feeding two makes them fall in love and have a baby.
	check(w1.feed("sungrain") and w1.love > 0.0, "fed woolhorn falls in love")
	check(not w1.feed("sungrain"), "can't feed one already in love")
	check(not w1.feed("sweetroot"), "wrong food refused")
	var w2 := sp.spawn("woolhorn", Vector3(11.5, sy + 1.01, 8.5))
	w2.feed("sungrain")
	var before := sp.mobs().size()
	var t := 0.0
	while t < 15.0 and sp.mobs().size() == before:
		w1.update(1.0 / 30.0)
		w2.update(1.0 / 30.0)
		t += 1.0 / 30.0
	check(sp.mobs().size() == before + 1, "a baby is born (%.1f s)" % t)
	var baby: Mob = null
	for m in sp.mobs():
		if m.is_baby():
			baby = m
	check(baby != null and is_equal_approx(baby.model.scale.x, Mob.BABY_SCALE), "baby is small")
	check(w1.love == 0.0 and w1.breed_cd > 0.0 and not w1.feed("sungrain"), "parents rest before breeding again")
	check((baby.net_flags() >> 20) & 1 == 1, "joiners are told it is a baby")
	# Babies save, grow up faster when fed, and grow up in time.
	var data := MobSpawner.mob_data(baby)
	check(float(data.get("b", 0.0)) > 0.0, "baby state is saved")
	var left := baby.baby_left
	baby.feed("sungrain")
	check(baby.baby_left < left, "feeding a baby speeds growth")
	for i in 700:
		baby.update(1.0)
	check(not baby.is_baby() and is_equal_approx(baby.model.scale.x, 1.0), "baby grows up")
	# Pebblehens lay eggs.
	var hen := sp.spawn("pebblehen", Vector3(5.5, sy + 1.01, 12.5))
	hen._lay_t = 0.01
	var n0 := drops.get_child_count()
	hen.update(1.0 / 30.0)
	var egg := false
	for c in drops.get_children():
		if c is DroppedItem and c.stack.key == "speckled_egg":
			egg = true
	check(egg, "pebblehen lays an egg")
	# Hopkits run from a player without food.
	p.inventory.set_slot(0, null)
	for other in root.get_tree().get_nodes_in_group("player"):
		if other != p:
			other.remove_from_group("player")  # leftovers from earlier tests
	var hop := sp.spawn("hopkit", Vector3(8.5, sy + 1.01, 5.5))
	var hd0 := hop.body.position.distance_to(p.body.position)
	for i in 60:
		hop.update(1.0 / 30.0)
	check(hop.body.position.distance_to(p.body.position) > hd0 + 1.0, "hopkit runs away")
	# Feeding through the player's right-click.
	var w3 := sp.spawn("woolhorn", Vector3(8.5, sy + 1.01, 4.5))
	w3.update(0.0)
	p.inventory.set_slot(0, ItemStack.new("sungrain", 3))
	for m in sp.mobs():
		if m != w3:
			m.body.position.x += 30.0
			m.position = m.body.position
	p.spawn_at(Vector3(8.5, sy + 1.0, 2.5))
	p.yaw = PI
	p.pitch = -0.3
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	if p.mob_in_sight() == w3:
		check(p.use_special(ItemRegistry.get_item("sungrain")) and w3.love > 0.0 and p.inventory.count_of("sungrain") == 2, "right-click feeds and uses one sungrain")
	else:
		check(false, "crosshair finds the woolhorn")
	_free_arena(a)


func test_fishing() -> void:
	# Slow frames: the float must not jump over a 1-block strip of water.
	var aw := _mob_arena(9022)
	var ww: VoxelWorld = aw[0]
	var pp: Player = aw[1]
	var ys := ww.surface_y(8, 8)
	for x in range(4, 13):
		ww.set_block(x, ys, 6, BlockRegistry.WATER)
	_pump(ww, 3000)
	var landed_ok := true
	for dt in [1.0 / 60.0, 0.1, 0.15, 0.2]:
		var fb := FishingBobber.cast_from(pp, ww, Vector3(8.5, ys + 2.63, 9.25), Vector3(0, -0.479, -0.878))
		for i in 200:
			fb.step(dt)
			if fb.in_water or fb.velocity == Vector3.ZERO:
				break
		landed_ok = landed_ok and fb.in_water
		fb.free()
	check(landed_ok, "the float lands in a narrow channel even with slow frames")
	_free_arena(aw)
	check(Recipes.find(_grid(["", "", "stick", "", "stick", "silk_thread", "stick", "", "silk_thread"]), 3) != null, "fishing rod recipe")
	check(Recipes.smelt_result("silverfin") == "cooked_silverfin", "fish cook")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var counts := {}
	for i in 2000:
		var c := FishingBobber.pick_catch(rng)
		counts[c] = int(counts.get(c, 0)) + 1
	check(int(counts.get("silverfin", 0)) > 1000 and int(counts.get("emerald", 0)) < 60 and counts.has("glowgill"), "catches: mostly fish, rare treasure")
	var a := _mob_arena(9021)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sy := w.surface_y(8, 8)
	# A pool to the north of the player.
	for x in range(5, 12):
		for z in range(-6, 3):
			w.set_block(x, sy, z, BlockRegistry.WATER)
			w.set_block(x, sy - 1, z, BlockRegistry.WATER)
	_pump(w, 5000)
	p.spawn_at(Vector3(8.5, sy + 1.0, 6.5))
	p.inventory.set_slot(0, ItemStack.new("fishing_rod", 1))
	p.inventory.selected = 0
	p.yaw = 0.0
	p.pitch = 0.2
	check(p.use_special(ItemRegistry.get_item("fishing_rod")) and p.bobber != null, "rod casts a line")
	var b := p.bobber
	for i in 120:
		b.step(1.0 / 60.0)
		if b.in_water:
			break
	check(b.in_water, "float lands in the water (at %s)" % str(b.position))
	check(p.reel_in() == "", "reeling with no bite catches nothing")
	p.use_special(ItemRegistry.get_item("fishing_rod"))
	b = p.bobber
	for i in 120:
		b.step(1.0 / 60.0)
		if b.in_water:
			break
	b.wait_left = 0.01
	b.step(0.05)
	check(b.biting, "a fish bites")
	var bag := 0
	for i in Inventory.SIZE:
		var st := p.inventory.get_slot(i)
		if st != null and st.key != "fishing_rod":
			bag += st.count
	var got := p.reel_in()
	var bag2 := 0
	for i in Inventory.SIZE:
		var st := p.inventory.get_slot(i)
		if st != null and st.key != "fishing_rod":
			bag2 += st.count
	check(got != "" and bag2 == bag + 1, "reeling during the bite catches %s" % got)
	check(int(p.inventory.get_slot(0).meta.get("dmg", 0)) == 2, "rod wears with use")
	# Switching away from the rod takes the line in.
	p.use_special(ItemRegistry.get_item("fishing_rod"))
	p.inventory.selected = 1
	p._update_interaction(1.0 / 60.0, {})
	check(p.bobber == null, "line comes in when the rod is put away")
	_free_arena(a)


func test_beds() -> void:
	check(Recipes.find(_grid(["white_wool", "red_wool", "white_wool", "oak_planks", "oak_planks", "birch_planks", "", "", ""]), 3) != null, "bed recipe takes any wool and planks")
	var a := _mob_arena(9031)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sy := w.surface_y(8, 8)
	# A bed down in a dug-out room.
	for x in range(3, 6):
		for z in range(3, 6):
			for yy in range(sy - 4, sy + 1):
				w.set_block(x, yy, z, 0)
	var bed := Vector3i(4, sy - 4, 4)
	w.set_block(bed.x, bed.y, bed.z, BlockRegistry.id_of("bed"))
	_pump(w, 5000)
	p.spawn_at(Vector3(4.5, sy - 3.0, 3.5))
	var used := [false]
	p.bed_used.connect(func(_b): used[0] = true)
	p.yaw = PI
	p.pitch = -1.2
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	check(p.target != null and p.target.block == bed, "looking at the bed")
	p._update_interaction(0.016, {"use_pressed": true, "use": true})
	check(used[0] and p.bed_pos == bed, "right-clicking a bed sets the respawn point")
	# Die far away: respawn at the bed, not on the surface.
	p.spawn_at(Vector3(12.5, sy + 1.0, 12.5))
	p.vitals.damage(100, "fall")
	p.respawn()
	check(p.body.position.distance_to(Vector3(4.5, bed.y + 1.01, 4.5)) < 0.1, "respawn at the bed (%s)" % str(p.body.position))
	var data := p.to_data()
	var p2 := Player.new()
	p2.setup(w, null, "survival")
	root.add_child(p2)
	p2.from_data(data)
	check(p2.bed_pos == bed and p2.bed_dim == "overworld", "bed saved with the player")
	p2.queue_free()
	# Bed broken: respawn at the world spawn on the surface.
	w.set_block(bed.x, bed.y, bed.z, 0)
	p.vitals.damage(100, "fall")
	p.respawn()
	check(p.bed_pos == Vector3i.MIN and p.body.position.y >= sy + 1.0, "missing bed: back to world spawn")
	_free_arena(a)


func test_shapes() -> void:
	for k in ["oak_stairs", "oak_slab", "oak_fence", "oak_door", "cobblestone_stairs", "stone_bricks_slab", "cherry_door"]:
		check(BlockRegistry.get_by_key(k) != null and BlockRegistry.get_by_key(k).render == BlockDef.Render.SHAPE and ItemRegistry.exists(k), "%s exists" % k)
	check(Recipes.find(_grid(["oak_planks", "oak_planks", "oak_planks", "", "", "", "", "", ""]), 3).output == "oak_slab", "slab recipe")
	check(Recipes.find(_grid(["oak_planks", "stick", "oak_planks", "oak_planks", "stick", "oak_planks", "", "", ""]), 3).output == "oak_fence", "fence recipe")
	var slab := BlockRegistry.id_of("oak_slab")
	var stairs := BlockRegistry.id_of("cobblestone_stairs")
	var fence := BlockRegistry.id_of("oak_fence")
	var door := BlockRegistry.id_of("oak_door")
	check(BlockShapes.boxes(BlockShapes.Shape.SLAB, 0)[0].size.y == 0.5 and BlockShapes.boxes(BlockShapes.Shape.SLAB, 1)[0].position.y == 0.5, "bottom and top slabs")
	check(BlockShapes.boxes(BlockShapes.Shape.STAIRS, 0).size() == 2, "stairs are two boxes")
	check(BlockShapes.boxes(BlockShapes.Shape.FENCE, 0, 5).size() == 5, "fence post with two arms")
	# Mesh: a lone slab makes 6 faces of half height.
	var pd := PackedInt32Array()
	pd.resize(ChunkMesher.P * ChunkMesher.P2)
	var pl := PackedByteArray()
	pl.resize(pd.size())
	var pi := 2 * ChunkMesher.P2 + 2 * ChunkMesher.P + 2
	pd[pi] = slab
	var res := ChunkMesher.build(pd, pl)
	var verts: PackedVector3Array = res[0][Mesh.ARRAY_VERTEX] if res[0].size() > 0 else PackedVector3Array()
	var top := -1.0
	for v in verts:
		top = maxf(top, v.y)
	check(verts.size() == 24 and is_equal_approx(top, 1.5), "slab mesh is half a block (%d verts, top %.2f)" % [verts.size(), top])
	# A world to walk in.
	var a := _mob_arena(9041)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sy := w.surface_y(8, 8)
	var gy := sy + 1
	w.set_raw(8, gy, 5, slab)
	w.set_raw(9, gy, 5, slab | (1 << 16))
	_pump(w, 5000)
	# Ray: through the empty top half of a bottom slab it misses; low it hits.
	var miss := VoxelRaycast.cast(w, Vector3(8.5, gy + 0.75, 3.0), Vector3(0, 0, 1), 4.0)
	check(miss == null or miss.block != Vector3i(8, gy, 5), "ray over a bottom slab passes")
	var hit := VoxelRaycast.cast(w, Vector3(8.5, gy + 0.25, 3.0), Vector3(0, 0, 1), 4.0)
	check(hit != null and hit.block == Vector3i(8, gy, 5) and hit.normal == Vector3i(0, 0, -1), "ray hits the slab's side")
	check(absf(hit.distance - 2.0) < 0.01, "hit distance on the box (%.2f)" % hit.distance)
	# Standing on a bottom slab: half a block up.
	p.spawn_at(Vector3(8.5, gy + 2.0, 5.5))
	var idle := {"move": Vector2.ZERO, "jump": false, "sneak": false, "sprint": false}
	for i in 60:
		p.simulate(1.0 / 60.0, idle)
	check(absf(p.body.position.y - (gy + 0.5)) < 0.02, "player stands on the slab (%.2f)" % (p.body.position.y - gy))
	# Walking into a bottom slab steps up onto it, no jump needed.
	p.spawn_at(Vector3(8.5, gy, 7.5))
	p.yaw = 0.0
	for i in 40:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "jump": false, "sneak": false, "sprint": false})
	check(p.body.position.y > gy + 0.45 and p.body.position.z < 6.0, "walks up onto a slab (y %.2f z %.2f)" % [p.body.position.y - gy, p.body.position.z])
	# Stairs climb; a full block does not.
	for z in range(3, 8):
		w.set_block(12, gy, z, 0)
	w.set_raw(12, gy, 5, stairs | (0 << 16))
	w.set_block(12, gy + 1, 4, BlockRegistry.id_of("cobblestone"))
	w.set_block(12, gy, 4, BlockRegistry.id_of("cobblestone"))
	_pump(w, 5000)
	p.spawn_at(Vector3(12.5, gy, 7.5))
	for i in 90:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "jump": false, "sneak": false, "sprint": false})
	check(p.body.position.y > gy + 0.95, "walks up stairs onto the block behind (y %.2f)" % (p.body.position.y - gy))
	# Fences: can't be jumped.
	for x in range(2, 7):
		w.set_block(x, gy, 10, fence)
	_pump(w, 5000)
	check(BlockShapes.fence_conn(w, 4, gy, 10) == 0b1010, "fences link to each other")
	p.spawn_at(Vector3(4.5, gy, 12.5))
	for i in 120:
		var jump := i % 20 == 0
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "jump": jump, "sneak": false, "sprint": false})
	check(p.body.position.z > 10.7, "a fence can't be jumped (z %.2f)" % p.body.position.z)
	# Placing: stairs face where the player looks, doors are two high.
	p.spawn_at(Vector3(8.5, gy, 13.5))
	p.inventory.set_slot(0, ItemStack.new("oak_door", 2))
	p.inventory.selected = 0
	p.yaw = 0.0
	p.pitch = -0.6
	p.target = VoxelRaycast.cast(w, p.eye_position(), p.look_direction(), 5.0)
	check(p.place_block_at_target(), "door placed")
	var dp: Vector3i = p.target.block + p.target.normal
	check(w.get_block(dp.x, dp.y, dp.z) == door and w.get_block(dp.x, dp.y + 1, dp.z) == door, "door is two blocks high")
	var st := (w.get_raw(dp.x, dp.y + 1, dp.z) >> 16) & 0xFF
	check(st & 8 != 0 and st & 3 == 0, "upper half, facing north")
	# Closed door blocks the way; open lets you through.
	p.spawn_at(Vector3(dp.x + 0.5, gy, dp.z + 1.6))
	for i in 60:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "jump": false, "sneak": false, "sprint": false})
	check(p.body.position.z > dp.z + 0.5, "closed door blocks (z %.2f)" % (p.body.position.z - dp.z))
	check(p.toggle_door(Vector3i(dp.x, dp.y + 1, dp.z)), "door opens")
	check(((w.get_raw(dp.x, dp.y, dp.z) >> 16) & 4) != 0, "both halves open")
	for i in 60:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1), "jump": false, "sneak": false, "sprint": false})
	check(p.body.position.z < dp.z + 0.2, "walks through the open door (z %.2f)" % (p.body.position.z - dp.z))
	check(p.break_block(Vector3i(dp.x, dp.y + 1, dp.z)) and w.get_block(dp.x, dp.y, dp.z) == 0, "breaking one half removes the door")
	# Two slabs make a full block.
	p.spawn_at(Vector3(8.5, gy + 0.5, 3.5))
	p.inventory.set_slot(0, ItemStack.new("oak_slab", 2))
	p.target = VoxelRaycast.cast(w, Vector3(8.5, gy + 1.5, 5.5), Vector3.DOWN, 3.0)
	check(p.target != null and p.target.block == Vector3i(8, gy, 5) and p.target.normal == Vector3i.UP, "aiming at the top of the slab")
	check(p.place_block_at_target() and w.get_block(8, gy, 5) == BlockRegistry.id_of("oak_planks"), "slab on slab becomes planks")
	# Stairs state from look direction.
	check(BlockShapes.place_state(BlockShapes.Shape.STAIRS, Vector3(1, 0, 0.2), Vector3i.UP, 0.0) == 1, "stairs face east when looking east")
	check(BlockShapes.place_state(BlockShapes.Shape.STAIRS, Vector3(0, 0, 1), Vector3i(0, 0, -1), 0.8) == 2 | 4, "clicking high on a side places upside-down stairs")
	_free_arena(a)


func test_abyssite() -> void:
	Recipes.init()
	check(Recipes.smelt_result("abyssal_debris") == "abyssite_scrap", "abyssal debris smelts to scrap")
	var g := _grid(["abyssite_scrap", "abyssite_scrap", "abyssite_scrap", "abyssite_scrap", "gold_ingot", "gold_ingot", "gold_ingot", "gold_ingot", ""])
	var r := Recipes.find(g, 3)
	check(r != null and r.output == "abyssite_ingot", "4 scrap + 4 gold = abyssite ingot")
	var pick := ItemRegistry.get_item("abyssite_pickaxe")
	var dia := ItemRegistry.get_item("diamond_pickaxe")
	check(pick != null and pick.tool_tier > dia.tool_tier and pick.durability > dia.durability and pick.tool_speed > dia.tool_speed, "abyssite pickaxe beats diamond")
	check(ItemRegistry.get_item("abyssite_sword").attack_damage > ItemRegistry.get_item("emerald_sword").attack_damage, "abyssite sword hits hardest")
	var chest := ItemRegistry.get_item("abyssite_chestplate")
	check(chest != null and chest.armor_points == 8 and chest.armor_toughness > ItemRegistry.get_item("emerald_chestplate").armor_toughness, "abyssite armour is toughest")
	# Abyssite gear is only made by upgrading diamond gear at an anvil.
	var made := false
	for rr in Recipes.recipes:
		if rr.output.begins_with("abyssite_") and rr.output != "abyssite_ingot":
			made = true
	check(not made, "no crafting recipe for abyssite gear")
	var dpick := ItemRegistry.get_item("diamond_pickaxe")
	var debris := BlockRegistry.get_by_key("abyssal_debris")
	check(MiningRules.can_harvest(debris, dpick) and MiningRules.can_harvest(debris, pick), "diamond and abyssite pickaxes mine abyssal debris")


func test_anvil() -> void:
	Recipes.init()
	var a := ItemStack.new("iron_pickaxe", 1)
	a.meta["dmg"] = 200
	var res := Anvil.combine(a, ItemStack.new("iron_ingot", 5))
	check(res.size() == 2 and int(res[1]) == 4 and not res[0].meta.has("dmg"), "iron ingots mend an iron pickaxe (4 used)")
	res = Anvil.combine(a, ItemStack.new("iron_ingot", 1))
	check(int(res[0].meta.get("dmg", 0)) == 200 - 62, "one ingot mends a quarter")
	var w := ItemStack.new("wooden_sword", 1)
	w.meta["dmg"] = 50
	res = Anvil.combine(w, ItemStack.new("birch_planks", 2))
	check(res.size() == 2 and int(res[1]) == 2, "planks mend wooden tools")
	check(Anvil.combine(a, ItemStack.new("gold_ingot", 3)).is_empty(), "wrong material does nothing")
	# Joining two worn items.
	var b := ItemStack.new("iron_pickaxe", 1)
	b.meta["dmg"] = 200
	b.meta["ench"] = {"swiftcut": 2}
	var a2 := ItemStack.new("iron_pickaxe", 1)
	a2.meta["dmg"] = 200
	a2.meta["ench"] = {"swiftcut": 2, "steadfast": 1}
	res = Anvil.combine(a2, b)
	check(res.size() == 2 and int(res[0].meta.get("dmg", 0)) < 200, "joining two worn pickaxes adds their wear")
	check(int(res[0].meta["ench"]["swiftcut"]) == 3 and int(res[0].meta["ench"]["steadfast"]) == 1, "equal enchantments go one level higher")
	# Upgrade.
	var d := ItemStack.new("diamond_sword", 1)
	d.meta["ench"] = {"keen": 3}
	d.meta["dmg"] = 10
	res = Anvil.combine(d, ItemStack.new("abyssite_ingot", 2))
	check(res.size() == 2 and res[0].key == "abyssite_sword" and int(res[1]) == 1 and int(res[0].meta["ench"]["keen"]) == 3, "abyssite ingot upgrades diamond gear and keeps enchantments")
	check(Anvil.combine(ItemStack.new("iron_sword", 1), ItemStack.new("abyssite_ingot", 1)).is_empty(), "only diamond gear upgrades")


func test_enchanting() -> void:
	Recipes.init()
	check(Recipes.find(_grid(["", "lapis", "", "diamond", "obsidian", "diamond", "obsidian", "obsidian", "obsidian"]), 3).output == "enchanting_table", "enchanting table recipe")
	check(Enchanting.can_enchant("iron_pickaxe") and Enchanting.can_enchant("diamond_boots") and Enchanting.can_enchant("fishing_rod"), "tools, armour and rods can be enchanted")
	check(not Enchanting.can_enchant("stick") and not Enchanting.can_enchant("bucket"), "sticks and buckets cannot")
	var s := ItemStack.new("diamond_pickaxe", 1)
	var o := Enchanting.offers(s, 5)
	check(o.size() == 3 and int(o[0]["cost"]) == 1 and int(o[2]["cost"]) == 3, "three offers costing 1, 2 and 3 lapis")
	var fits := true
	for offer in o:
		for k in offer["ench"]:
			fits = fits and k in ["swiftcut", "steadfast", "bounty"]
	check(fits, "pickaxe offers only pickaxe enchantments")
	check(Enchanting.offers(s, 5) == o, "same seed, same offers")
	var best_ok := true
	for sd in 40:
		var oo := Enchanting.offers(ItemStack.new("iron_sword", 1), sd)
		var has_max := false
		for k in oo[2]["ench"]:
			has_max = has_max or int(oo[2]["ench"][k]) == int(Enchanting.ENCHANTS[k]["max"])
		best_ok = best_ok and has_max
	check(best_ok, "the 3-lapis offer always has a top-level enchantment")
	var boots_ok := true
	for sd in 30:
		for offer in Enchanting.offers(ItemStack.new("iron_boots", 1), sd):
			for k in offer["ench"]:
				boots_ok = boots_ok and k in ["steadfast", "warding", "featherfall"]
				boots_ok = boots_ok and int(offer["ench"][k]) <= int(Enchanting.ENCHANTS[k]["max"])
	check(boots_ok, "boots get armour enchantments within max levels")
	Enchanting.apply(s, {"swiftcut": 3})
	check(Enchanting.level(s, "swiftcut") == 3 and Enchanting.offers(s, 5).is_empty(), "applied; enchanted items get no more offers")
	check(Enchanting.describe({"keen": 4}) == "Keen IV", "names with roman levels")
	# In play.
	var a := _mob_arena(9051)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	# Swiftcut: mines faster.
	var stone := BlockRegistry.id_of("stone")
	var tpos := Vector3i(8, sy + 1, 6)
	w.set_block(tpos.x, tpos.y, tpos.z, stone)
	_pump(w, 3000)
	p.inventory.set_slot(0, ItemStack.new("iron_pickaxe", 1))
	p.inventory.selected = 0
	p.yaw = 0.0
	p.pitch = -0.35
	p._update_interaction(0.0, {})
	var plain_t := -1.0
	var swift_t := -1.0
	for pass_i in 2:
		if pass_i == 1:
			p.inventory.get_selected().meta["ench"] = {"swiftcut": 3}
			w.set_block(tpos.x, tpos.y, tpos.z, stone)
			_pump(w, 3000)
			p._update_interaction(0.0, {})
		var t := 0.0
		while t < 5.0 and w.get_block(tpos.x, tpos.y, tpos.z) == stone:
			p._update_interaction(0.05, {"attack": true})
			t += 0.05
		if pass_i == 0:
			plain_t = t
		else:
			swift_t = t
	check(plain_t > 0.0 and swift_t > 0.0 and swift_t < plain_t * 0.7, "Swiftcut III mines faster (%.2f s vs %.2f s)" % [swift_t, plain_t])
	# Steadfast: tools wear slower.
	var st := ItemStack.new("iron_sword", 1)
	st.meta["ench"] = {"steadfast": 3}
	p.inventory.set_slot(0, st)
	for i in 100:
		p.use_selected_tool(1)
	var worn := int(p.inventory.get_slot(0).meta.get("dmg", 0))
	check(worn > 5 and worn < 50, "Steadfast III: 100 uses wear only %d" % worn)
	# Keen and Flame Edge on a creature.
	var m: Mob = (a[2] as MobSpawner).spawn("rotwalker", Vector3(8.5, sy + 1.0, 6.5))
	if m != null:
		var ks := ItemStack.new("iron_sword", 1)
		ks.meta["ench"] = {"keen": 4, "flame_edge": 1}
		p.inventory.set_slot(0, ks)
		var hp0: int = m.vitals.health
		p.attack_mob(m)
		check(hp0 - m.vitals.health == ItemRegistry.get_item("iron_sword").attack_damage + 6, "Keen IV adds 6 damage")
		check(m.vitals.burning > 0.0, "Flame Edge sets it burning")
	else:
		check(false, "could not spawn a creature")
	# Warding / Featherfall from worn armour.
	var boots := ItemStack.new("iron_boots", 1)
	boots.meta["ench"] = {"featherfall": 2, "warding": 2}
	p.inventory.set_armor(3, boots)
	check(is_equal_approx(p.vitals.featherfall, 0.3) and is_equal_approx(p.vitals.warding, 0.08), "armour enchantments reach the player's vitals")
	p.vitals.invuln = 0.0
	var h0 := p.vitals.health
	p.vitals.damage(10, "fall")
	check(h0 - p.vitals.health == 6, "Featherfall II + Warding II: 10 fall damage -> %d" % (h0 - p.vitals.health))
	_free_arena(a)


func test_brewing_and_effects() -> void:
	Recipes.init()
	check(Recipes.find(_grid(["glass", "", "glass", "", "glass", "", "", "", ""]), 3).output == "glass_bottle", "glass bottle recipe")
	check(Recipes.find(_grid(["", "ember_quartz", "", "cobblestone", "cobblestone", "cobblestone", "", "", ""]), 3).output == "brewing_stand", "brewing stand recipe")
	check(Recipes.find(_grid(["iron_ingot", "iron_ingot", "iron_ingot", "", "iron_ingot", "", "iron_ingot", "iron_ingot", "iron_ingot"]), 3).output == "anvil", "anvil recipe")
	check(Brewing.result("water_bottle", "skyshard") == "potion_swiftness" and Brewing.result("glass_bottle", "skyshard") == "", "brewing needs water bottles")
	for k in Brewing.RECIPES:
		check(ItemRegistry.exists(k) and ItemRegistry.exists(Brewing.RECIPES[k]), "ingredient %s and its potion exist" % k)
	var v := Vitals.new()
	v.health = 10
	Brewing.drink("potion_healing", v)
	check(v.health == 18, "healing potion: +4 hearts")
	Brewing.drink("potion_fire_guard", v)
	check(v.has_effect("fire_guard") and not v.damage(4, "lava") and v.health == 18, "Fire Guard: lava does no harm")
	v.invuln = 0.0
	check(v.damage(2, "mob"), "Fire Guard still lets other damage through")
	Brewing.drink("potion_regeneration", v)
	var h := v.health
	for i in 60:
		v._tick_effects(0.1)
	check(v.health >= h + 2, "regeneration heals over time (%d -> %d)" % [h, v.health])
	var d := v.to_data()
	var v2 := Vitals.new()
	v2.from_data(d)
	check(v2.has_effect("fire_guard") and v2.has_effect("regeneration"), "effects are saved")
	v2.effects["regeneration"] = 0.05
	v2._tick_effects(0.1)
	check(not v2.has_effect("regeneration"), "effects run out")
	# In play: fill, drink, water breathing, swiftness, night sight.
	var a := _mob_arena(9061)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sy := w.surface_y(8, 8)
	for x in range(6, 11):
		for z in range(2, 6):
			w.set_block(x, sy, z, BlockRegistry.WATER)
	_pump(w, 5000)
	p.spawn_at(Vector3(8.5, sy + 1.0, 7.5))
	p.inventory.set_slot(0, ItemStack.new("glass_bottle", 3))
	p.inventory.selected = 0
	p.yaw = 0.0
	p.pitch = -0.6
	p._update_interaction(0.0, {})
	check(p.use_special(ItemRegistry.get_item("glass_bottle")), "glass bottle fills at water")
	check(p.inventory.count_of("water_bottle") == 1 and p.inventory.count_of("glass_bottle") == 2, "one water bottle made")
	check(w.get_block(8, sy, 4) == BlockRegistry.WATER or w.get_block(8, sy, 3) == BlockRegistry.WATER, "the water stays")
	p.inventory.set_slot(1, ItemStack.new("potion_water_breath", 1))
	p.inventory.selected = 1
	check(p.use_special(ItemRegistry.get_item("potion_water_breath")) and p.vitals.has_effect("water_breath"), "drinking gives the effect")
	check(p.inventory.get_slot(1) != null and p.inventory.get_slot(1).key == "glass_bottle", "the empty bottle stays in hand")
	_free_arena(a)


func test_station_screens() -> void:
	Recipes.init()
	for k in ["anvil", "enchanting_table", "brewing_stand"]:
		var bd := BlockRegistry.get_by_key(k)
		check(bd != null and bd.render == BlockDef.Render.SHAPE and ItemRegistry.exists(k), "%s block exists" % k)
	var a := _mob_arena(9071)
	var p: Player = a[1]
	var scr := InventoryScreen.new()
	root.add_child(scr)
	scr.setup(p)
	# Anvil.
	scr.open(InventoryScreen.Station.ANVIL)
	check(scr._work_box.visible and not scr._craft_box.visible and scr._station_title.text == "Anvil", "anvil screen opens")
	var worn := ItemStack.new("iron_axe", 1)
	worn.meta["dmg"] = 100
	scr.work[0] = worn
	scr.work[1] = ItemStack.new("iron_ingot", 5)
	scr._refresh()
	check(scr._work_out.stack != null and scr._work_out.stack.key == "iron_axe", "anvil shows the mended axe")
	scr._take_anvil()
	check(scr.held != null and not scr.held.meta.has("dmg") and scr.work[0] == null and scr.work[1].count == 3, "taking it uses the axe and 2 ingots")
	scr.held = null
	scr.close()
	check(p.inventory.count_of("iron_ingot") == 3, "closing returns leftover ingots")
	# Enchanting.
	scr.open(InventoryScreen.Station.ENCHANT)
	scr.work[0] = ItemStack.new("diamond_sword", 1)
	scr.work[1] = ItemStack.new("lapis", 2)
	scr._refresh()
	check(scr.enchant_offers().size() == 3, "three offers for a sword")
	check(not scr.choose_offer(2), "not enough lapis for the 3-lapis offer")
	var seed0 := p.enchant_seed
	check(scr.choose_offer(1) and not Enchanting.enchants_of(scr.work[0]).is_empty() and scr.work[1] == null, "2-lapis offer enchants the sword")
	check(p.enchant_seed != seed0, "offers change after enchanting")
	check(not scr._work_accepts(1, ItemStack.new("coal", 1)) and scr._work_accepts(1, ItemStack.new("lapis", 1)), "right slot takes only lapis")
	scr.close()
	check(p.inventory.count_of("diamond_sword") == 1, "enchanted sword returned to the inventory")
	# Brewing.
	scr.open(InventoryScreen.Station.BREW)
	scr.work[0] = ItemStack.new("water_bottle", 1)
	scr.work[2] = ItemStack.new("water_bottle", 1)
	scr.work[3] = ItemStack.new("blast_spores", 2)
	scr._refresh()
	check(scr.brew_ready(), "ready to brew")
	scr.start_brew()
	for i in 60:
		scr.step_brew(0.1)
	check(scr.work[0] != null and scr.work[0].key == "potion_strength" and scr.work[2].key == "potion_strength" and scr.work[3].count == 1, "5 seconds: two Potions of Strength, one spore used")
	scr.close()
	check(p.inventory.count_of("potion_strength") == 2, "potions go to the inventory on close")
	# Strength in combat.
	p.inventory.set_slot(0, ItemStack.new("potion_strength", 1))
	p.inventory.selected = 0
	p.drink_potion()
	check(p.vitals.has_effect("strength"), "strength active")
	scr.queue_free()
	_free_arena(a)


func test_new_monsters() -> void:
	for k in ["slagbrute", "cinderwisp", "frostling", "gloomstalker", "wayfolk", "hollow_king"]:
		check(MobRegistry.get_def(k) != null, "%s exists" % k)
	check(MobRegistry.get_def("slagbrute").fire_immune and MobRegistry.get_def("cinderwisp").projectile == "ember", "Emberdeep creatures: fire immune, fire bolts")
	var a := _mob_arena(9081)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	# Earlier tests can leave living things behind; bolts would hit them.
	for n in root.get_tree().get_nodes_in_group("living"):
		if n != p:
			n.remove_from_group("living")
	# Spawn pools per dimension.
	var ember := {}
	var hollow := {}
	var cold := {}
	for i in 60:
		ember[sp.pick_def("ember").key] = true
		hollow[sp.pick_def("hollow").key] = true
		cold[sp.pick_def("cold_night").key] = true
	check(ember.keys().all(func(k): return k in ["slagbrute", "cinderwisp"]) and ember.size() == 2, "Emberdeep spawns Slagbrutes and Cinderwisps %s" % str(ember.keys()))
	check(hollow.keys() == ["gloomstalker"] and cold.keys() == ["frostling"], "Hollow Reach: Gloomstalkers; cold nights: Frostlings")
	sp.dimension = "emberdeep"
	var got := {}
	for i in 400:
		for m in sp.try_spawn():
			got[m.def.key] = true
	check(not got.is_empty() and got.keys().all(func(k): return k in ["slagbrute", "cinderwisp"]), "spawner in Emberdeep makes only Emberdeep creatures %s" % str(got.keys()))
	for m in sp.mobs():
		m.free()
	sp.dimension = "overworld"
	# Fire immunity.
	var brute := sp.spawn("slagbrute", Vector3(4.5, sy + 1.0, 4.5))
	check(not brute.vitals.damage(4, "lava") and brute.vitals.damage(4, "player"), "Slagbrute: lava can't hurt it, weapons can")
	# Fire bolt: sets the player burning.
	var wisp := sp.spawn("cinderwisp", Vector3(8.5, sy + 1.0, 2.5))
	var bolt := wisp.shoot_at(p.body.position + Vector3(0, 1.0, 0))
	check(bolt.kind == "ember" and bolt.is_bolt(), "Cinderwisp shoots an ember bolt")
	var h0 := p.vitals.health
	for i in 120:
		if not is_instance_valid(bolt) or bolt.is_queued_for_deletion():
			break
		bolt.step(1.0 / 60.0)
	check(p.vitals.health < h0 and p.vitals.burning > 0.0, "the bolt hits and sets the player burning")
	# Frost shard: slows.
	p.vitals.invuln = 0.0
	p.vitals.burning = 0.0
	var fr := sp.spawn("frostling", Vector3(8.5, sy + 1.0, 14.5))
	var shard := fr.shoot_at(p.body.position + Vector3(0, 1.0, 0))
	for i in 120:
		if not is_instance_valid(shard) or shard.is_queued_for_deletion():
			break
		shard.step(1.0 / 60.0)
	check(p.vitals.has_effect("slowness"), "a Frostling shard slows the player")
	var x0 := p.body.position.x
	p.yaw = -PI / 2
	for i in 60:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1)})
	var slow_d := p.body.position.x - x0
	p.vitals.effects.clear()
	x0 = p.body.position.x
	for i in 60:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1)})
	var fast_d := p.body.position.x - x0
	check(slow_d > 0.3 and slow_d < fast_d * 0.75, "slowed walking (%.2f m vs %.2f m)" % [slow_d, fast_d])
	check(Vitals.death_message("ember").contains("Cinderwisp"), "death message")
	_free_arena(a)


func test_villages() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var v := g.village_in_cell(-1, 0)
	check(not v.is_empty() and v["center"] == Vector2i(-5, 1), "seed 4242 has a village at chunk (-5, 1)")
	check(not g.village_for_chunk(-4, 2).is_empty() and g.village_for_chunk(-7, 1).is_empty(), "the village covers 3x3 chunks")
	check(g.villages_near(-72, 24, 10.0).size() == 1 and g.villages_near(400, 400, 10.0).is_empty(), "villages near a point")
	var count := {}
	var states := 0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var res: Array = g.generate_column(-5 + dx, 1 + dz)
			var blocks: PackedInt32Array = res[0]
			for raw in blocks:
				if raw <= 0:
					continue
				var key := BlockRegistry.get_def(raw & 0xFFFF).key
				count[key] = int(count.get(key, 0)) + 1
				if key == "oak_door" and (raw >> 16) != 0:
					states += 1
	check(int(count.get("gravel", 0)) > 150, "roads (%d gravel)" % int(count.get("gravel", 0)))
	check(int(count.get("oak_door", 0)) >= 4 and states > 0, "houses have doors (%d door blocks)" % int(count.get("oak_door", 0)))
	check(int(count.get("bed", 0)) >= 2 and int(count.get("glass", 0)) >= 8 and int(count.get("tilled_soil", 0)) > 10, "beds, windows and farms")
	check(int(count.get("glowstone_lamp", 0)) >= 1 and int(count.get("oak_slab", 0)) > 20, "lamps and roofs")
	# In a world: villagers arrive once the village is loaded.
	var w := VoxelWorld.new()
	w.setup(4242, TerrainGenerator.WorldType.DEFAULT, null, 4, 2)
	root.add_child(w)
	w.focus_position = Vector3(-72, 80, 24)
	_pump(w, 90000)
	var drops := Node3D.new()
	root.add_child(drops)
	var p := Player.new()
	p.setup(w, drops, "survival")
	root.add_child(p)
	var sy := w.surface_y(-72, 24)
	p.spawn_at(Vector3(-72.5, sy + 1.0, 30.5))
	var sp := MobSpawner.new()
	root.add_child(sp)
	sp.setup(w, p, drops, null)
	sp.enabled = false
	var folk := sp.populate_villages()
	check(folk.size() >= 4, "villagers appear (%d)" % folk.size())
	var profs := {}
	for m in folk:
		profs[m.profession] = true
	check(profs.size() == 3, "farmer, smith and scholar")
	check(sp.populate_villages().is_empty() and sp.populated.size() == 1, "only once per village")
	var d := MobSpawner.mob_data(folk[0])
	check(d.has("pr") and d.has("hm"), "profession and home are saved")
	# They wander home.
	var m0: Mob = folk[0]
	m0.body.position = m0.home + Vector3(30, 0, 0)
	var wt := m0.pick_wander_target()
	check(wt != Vector3.INF and Vector2(wt.x - m0.home.x, wt.z - m0.home.z).length() < 10.0, "a villager far from home heads back")
	w.wait_all_tasks()
	for n in [sp, p, drops, w]:
		n.get_parent().remove_child(n)
		n.free()


func test_trading() -> void:
	var inv := Inventory.new()
	inv.add_item("sungrain", 45)
	var t: Array = Trading.trades(0)[0]
	check(Trading.can_trade(inv, t) and Trading.trade(inv, t) == 0, "farmer buys 20 sungrain")
	check(inv.count_of("emerald") == 1 and inv.count_of("sungrain") == 25, "for an emerald")
	check(Trading.trade(inv, Trading.trades(1)[4]) == -1, "can't buy a diamond with one emerald")
	for prof in Trading.PROFESSIONS:
		for tt in prof["trades"]:
			check(ItemRegistry.exists(tt[0]) and ItemRegistry.exists(tt[2]), "trade items exist: %s" % Trading.describe(tt))
	# Through the screen, with a villager.
	var a := _mob_arena(9091)
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var sy: int = a[0].surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	p.yaw = 0.0
	p.pitch = -0.2
	var folk := sp.spawn("wayfolk", Vector3(8.5, sy + 1.0, 6.0))
	folk.set_profession(1)
	folk.yaw = 0.0
	var opened := []
	p.trade_opened.connect(func(m): opened.append(m))
	p.inventory.set_slot(0, ItemStack.new("coal", 40))
	p.inventory.selected = 0
	p._update_interaction(0.0, {})
	check(p.mob_in_sight() == folk, "looking at the villager")
	check(p.use_special(ItemRegistry.get_item("coal")) and opened == [folk], "right-click opens trading")
	var scr := InventoryScreen.new()
	root.add_child(scr)
	scr.setup(p)
	scr.open_trade(folk)
	check(scr.visible and scr.station == InventoryScreen.Station.TRADE and scr._station_title.text == "Wayfolk Smith", "smith's trade screen")
	check(scr._offer_list.get_child_count() == 5, "five trades listed")
	check(scr.do_trade(0) and scr.do_trade(0) and not scr.do_trade(0), "16 coal for an emerald, twice; then not enough")
	check(p.inventory.count_of("emerald") == 2 and p.inventory.count_of("coal") == 8, "two emeralds")
	check(scr.do_trade(4) and p.inventory.count_of("diamond") == 1, "2 emeralds buy a diamond")
	folk.body.position += Vector3(20, 0, 0)
	scr._process(0.1)
	check(not scr.visible, "screen closes when the villager walks away")
	scr.queue_free()
	_free_arena(a)


func test_boss() -> void:
	Recipes.init()
	check(Recipes.find(_grid(["gloom_shard", "obsidian", "gloom_shard", "obsidian", "glowstone_lamp", "obsidian", "gloom_shard", "obsidian", "gloom_shard"]), 3).output == "umbral_beacon", "umbral beacon recipe")
	var a := _mob_arena(9101)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	p.inventory.set_slot(0, ItemStack.new("umbral_beacon", 1))
	p.inventory.selected = 0
	var summoned := []
	p.boss_summoned.connect(func(pos): summoned.append(pos))
	check(not p.use_beacon() and summoned.is_empty() and p.inventory.count_of("umbral_beacon") == 1, "the beacon does nothing outside the Hollow Reach")
	var king := sp.spawn("hollow_king", Vector3(8.5, sy + 1.0, 5.5))
	check(king.def.boss and king.vitals.max_health == 400 and is_equal_approx(king.model.scale.x, 2.4), "the Hollow King: 400 health, towering")
	var h0 := p.vitals.health
	check(king.slam() == 1 and p.vitals.health == h0 - 9 and p.body.velocity.length() > 5.0, "slam hurts and throws back the player (9 damage)")
	var bolt := king.shoot_at(p.eye_position())
	check(bolt.kind == "shadow", "shadow bolts")
	bolt.queue_free()
	king.target = p
	king._has_los = true
	king.vitals.health = 199
	var n_before := sp.mobs().size()
	king._boss_ai(0.1)
	check(king._boss_phase2 and sp.mobs().size() == n_before + 2, "below half health it calls two Gloomstalkers")
	check(not king.vitals.damage(5, "lava"), "fire and lava don't hurt it")
	var flags := king.net_flags()
	check(absi(((flags >> 24) & 127) - 63) <= 1, "its health goes to joiners for the bar")
	# Death: the crown and treasure drop.
	king.vitals.invuln = 0.0
	king.vitals.damage(1000, "player")
	var keys := {}
	for d in a[3].get_children():
		if d is DroppedItem:
			keys[d.stack.key] = true
	check(keys.has("hollow_crown") and keys.has("abyssite_scrap") and keys.has("emerald"), "drops the Hollow Crown, abyssite scrap and emeralds")
	# The crown gives Night Sight while worn.
	p.inventory.set_armor(0, ItemStack.new("hollow_crown", 1))
	p._process(0.016)
	check(p.crowned and p.vitals.has_effect("night_sight"), "Hollow Crown: Night Sight while worn")
	_free_arena(a)


class CmdGame:
	extends Node
	var player: Player
	var world: VoxelWorld
	var mobs: MobSpawner
	func set_game_mode(m: String) -> void:
		player.set_game_mode(m)


func _cmd_game(a: Array) -> CmdGame:
	var g := CmdGame.new()
	g.world = a[0]
	g.player = a[1]
	g.mobs = a[2]
	root.add_child(g)
	return g


func test_commands() -> void:
	var a := _mob_arena(9111)
	var p: Player = a[1]
	var g := _cmd_game(a)
	var sy: int = a[0].surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	check(Commands.run(g, "help").size() >= 4, "/help lists commands")
	check(Commands.run(g, "nonsense").is_empty(), "unknown commands fall through")
	check(String(Commands.run(g, "give diamond 3")[0]).contains("creative"), "/give needs creative mode")
	check(String(Commands.run(g, "gamemode creative", true)[0]).contains("host"), "joiners can't change game mode")
	Commands.run(g, "gamemode creative")
	check(p.is_creative(), "/gamemode creative")
	Commands.run(g, "give diamond 3")
	check(p.inventory.count_of("diamond") == 3, "/give diamond 3")
	Commands.run(g, "give Builder's_Wand")
	check(p.inventory.count_of("builder_wand") == 1, "/give finds items by display name")
	check(String(Commands.run(g, "give nothing_here")[0]).begins_with("No item"), "/give rejects unknown items")
	Commands.run(g, "tp 20 %d 4" % (sy + 3))
	check(p.body.position.distance_to(Vector3(20, sy + 3, 4)) < 1.0, "/tp x y z")
	var before: int = g.mobs.mobs().size()
	Commands.run(g, "summon mossback")
	check(g.mobs.mobs().size() == before + 1, "/summon mossback")
	check(String(Commands.run(g, "summon dragon")[0]).begins_with("Creatures"), "/summon lists creatures for a bad name")
	check(String(Commands.run(g, "summon mossback", true)[0]).contains("host"), "joiners can't summon")
	Commands.run(g, "effect swiftness 30")
	check(p.vitals.has_effect("swiftness"), "/effect swiftness 30")
	Commands.run(g, "effect clear")
	check(p.vitals.effects.is_empty(), "/effect clear")
	p.vitals.health = 5
	Commands.run(g, "heal")
	check(p.vitals.health == p.vitals.max_health, "/heal")
	check(String(Commands.run(g, "seed")[0]) == "Seed: 9111", "/seed")
	Commands.run(g, "clear")
	check(p.inventory.count_of("diamond") == 0, "/clear empties the inventory")
	Commands.run(g, "gamemode survival")
	Commands.run(g, "kill")
	check(p.vitals.health <= 0, "/kill")
	g.free()
	_free_arena(a)


func test_world_editor() -> void:
	var a := _mob_arena(9112)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var g := _cmd_game(a)
	var sy: int = w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	p.set_game_mode("creative")
	check(String(Commands.run(g, "fill stone")[0]).contains("Select"), "fill needs a selection")
	# The wand: left-click corner 1, right-click corner 2.
	p.inventory.set_slot(0, ItemStack.new("builder_wand", 1))
	p.inventory.selected = 0
	p.yaw = 0.0
	p.pitch = -1.5
	p._update_interaction(0.0, {"attack_pressed": true, "attack": true})
	var c1 := p.sel_a
	check(c1 != Vector3i.MIN and w.get_block(c1.x, c1.y, c1.z) != 0, "wand left-click sets corner 1 on the block looked at")
	check(w.get_block(c1.x, c1.y, c1.z) != 0, "the wand does not break the block")
	p.sel_b = c1 + Vector3i(2, 3, 1)
	check(Commands.selection_text(p).contains("3x4x2 = 24"), "selection size")
	p._update_selection_box()
	check(p._edit_box != null and p._edit_box.visible and p._edit_box.scale.x > 2.9, "selection box drawn")
	var stone := BlockRegistry.get_by_key("stone").id
	Commands.run(g, "fill stone")
	var all_stone := true
	for x in 3:
		for y in 4:
			for z in 2:
				if w.get_block(c1.x + x, c1.y + y, c1.z + z) != stone:
					all_stone = false
	check(all_stone, "/fill stone fills the box")
	var glass := BlockRegistry.get_by_key("glass").id
	Commands.run(g, "replace stone glass")
	check(w.get_block(c1.x, c1.y + 3, c1.z) == glass, "/replace stone glass")
	Commands.run(g, "copy")
	check(p.clipboard.get("data", PackedInt32Array()).size() == 24, "/copy takes 24 blocks")
	p.spawn_at(p.body.position + Vector3(6, 0, 0))
	Commands.run(g, "paste")
	check(w.get_block(c1.x + 6, c1.y + 3, c1.z) == glass, "/paste puts a copy next to you")
	Commands.run(g, "undo")
	check(w.get_block(c1.x + 6, c1.y + 3, c1.z) != glass, "/undo removes the paste")
	Commands.run(g, "undo")
	check(w.get_block(c1.x, c1.y + 3, c1.z) == stone, "/undo again restores stone")
	Commands.run(g, "fill air")
	check(w.get_block(c1.x, c1.y + 3, c1.z) == 0, "/fill air clears")
	p.sel_b = c1 + Vector3i(100, 100, 100)
	check(String(Commands.run(g, "fill stone")[0]).begins_with("Too big"), "huge boxes are refused")
	p.set_game_mode("survival")
	p.inventory.set_slot(0, ItemStack.new("builder_wand", 1))
	var old_a := p.sel_a
	p._update_interaction(0.0, {"attack_pressed": true, "attack": true})
	check(p.sel_a == old_a, "the wand does nothing in survival")
	g.free()
	_free_arena(a)


class InputProbe:
	extends Node
	var events := []
	func _input(e: InputEvent) -> void:
		events.append(e)


func test_gamepad() -> void:
	InputSetup.ensure_actions()
	var has_pad := func(action: String, btn: int) -> bool:
		for ev in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton and ev.button_index == btn:
				return true
		return false
	check(has_pad.call("eat", JOY_BUTTON_DPAD_DOWN), "eat on d-pad down")
	check(has_pad.call("inventory", JOY_BUTTON_Y) and has_pad.call("pause", JOY_BUTTON_START), "inventory Y, pause Start")
	var gc := GamepadCursor.new()
	root.add_child(gc)
	gc.force_active = true
	var btn := Button.new()
	btn.position = Vector2(300, 200)
	btn.size = Vector2(120, 40)
	var hits := []
	btn.pressed.connect(func(): hits.append(1))
	var probe := InputProbe.new()
	root.add_child(probe)
	var canvas := CanvasLayer.new()
	canvas.add_child(btn)
	root.add_child(canvas)
	gc.pos = Vector2(100, 100)
	gc.step(0.1, Vector2(0.1, 0.1))
	check(gc.pos == Vector2(100, 100), "stick dead zone ignores drift")
	for i in 20:
		gc.step(0.05, Vector2(1, 0.5))
	check(gc.pos.x > 300 and gc.pos.y > 150, "stick moves the pointer (%s)" % gc.pos)
	gc.pos = Vector2(360, 220)
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.pressed = true
	gc._input(a)
	Input.flush_buffered_events()
	a = a.duplicate()
	a.pressed = false
	gc._input(a)
	Input.flush_buffered_events()
	check(hits.size() == 1, "A clicks the button under the pointer")
	var last: InputEvent = probe.events.back()
	check(last is InputEventMouseButton and last.position == Vector2(360, 220), "click lands at the pointer")
	probe.free()
	gc.force_active = false
	gc._seen_pad = false
	gc._process(0.016)
	check(not gc._arrow.visible, "pointer hidden when no controller is used")
	canvas.free()
	gc.free()


func test_language() -> void:
	for code in ["ur", "es"]:
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/lang/%s.json" % code))
		check(typeof(d) == TYPE_DICTIONARY and d.size() >= 100, "%s has 100+ phrases" % code)
	var font := load(Lang.URDU_FONT) as FontFile
	var all := true
	for ch in "ےہھںٹڈڑگکپچژیۓ":
		if not font.has_char(ch.unicode_at(0)):
			all = false
	check(all, "the bundled font has every Urdu letter")
	check(FileAccess.file_exists("res://assets/fonts/OFL-NotoNaskhArabic.txt"), "font licence bundled")
	Lang.apply("ur")
	check(Lang.current() == "ur" and tr("Play") == "کھیلیں", "Urdu: Play")
	var b := Button.new()
	b.text = "Resume"
	root.add_child(b)
	check(b.get_text() == "Resume" and Lang.t("Resume") == "جاری رکھیں", "buttons translate their text")
	check(ThemeDB.fallback_font.get_fallbacks().size() > 0 or ThemeDB.fallback_font is FontVariation, "Urdu font added as a fallback")
	Lang.apply("es")
	check(Lang.t("Settings") == "Ajustes", "Spanish: Settings")
	Lang.apply("xx")
	check(Lang.current() == "en" and Lang.t("Settings") == "Settings", "unknown code falls back to English")
	b.free()
	# Settings screen language page.
	var gs: Node = root.get_node_or_null("GameState")
	var saved: Dictionary = gs.settings.duplicate(true)
	var scr := SettingsScreen.new()
	root.add_child(scr)
	check(scr._tabs.has_node("Language") == Lang.CHOICE_ENABLED, "Language page shown only when the choice is switched on")
	check(Lang.CHOICE_ENABLED or Lang.current() == "en", "the game starts in English")
	scr.choose_language("es")
	check(gs.settings.get("language") == "es" and Lang.current() == "es", "choosing Spanish in settings saves it")
	scr.choose_language("en")
	scr.free()
	gs.settings = saved
	gs.save_settings()


func test_translations() -> void:
	ItemRegistry.init()
	MobRegistry.init()
	var names := []
	for k in ItemRegistry.order:
		names.append(ItemRegistry.get_item(k).display_name)
	for k in MobRegistry.keys():
		names.append(MobRegistry.get_def(k).display_name)
	for d in WorldGen.DIMENSIONS:
		names.append(WorldGen.display_name(d))
	for e in Brewing.EFFECT_NAMES.values():
		names.append(e)
	for e in Enchanting.ENCHANTS.values():
		names.append(e["name"])
		names.append(e["text"])
	for cause in ["fall", "lava", "fire", "drown", "void", "explosion", "arrow", "ember", "frost", "boss", "mob", "starve", "?"]:
		names.append(Vitals.death_message(cause))
	for t in MiningRules.TIER_TEXT.values():
		names.append(t)
	for code in ["ur", "es"]:
		var missing := []
		for n in names:
			if not Lang.has(code, n):
				missing.append(n)
		check(missing.is_empty(), "%s: every item, creature, place, effect and death message is translated %s" % [code, str(missing.slice(0, 6))])
		# A translation must keep the same %s / %d slots, or the game would
		# show a broken message.
		var bad := []
		for f in ["res://data/lang/%s.json" % code, "res://data/lang/%s_names.json" % code]:
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(f))
			for k in d:
				if _slots(String(k)) != _slots(String(d[k])):
					bad.append(k)
		check(bad.is_empty(), "%s: translations keep the same value slots %s" % [code, str(bad.slice(0, 4))])
	Lang.apply("ur")
	check(Lang.t("Iron Pickaxe") == "لوہے کی کدال" and Lang.t("Rotwalker") != "Rotwalker", "Urdu item and creature names")
	check(Lang.f("Ate %s", ["Apple"]) == "سیب کھایا", "Urdu message with a name put in (%s)" % Lang.f("Ate %s", ["Apple"]))
	var iron := BlockRegistry.get_by_key("iron_ore")
	check(MiningRules.requirement_text(iron).contains("کدال"), "Urdu tool needs message names the tool")
	var slot := ItemSlot.new()
	root.add_child(slot)
	slot.set_stack(ItemStack.new("diamond_sword", 1))
	check(slot.tooltip_text.begins_with("ہیرے کی تلوار") and slot.tooltip_text.contains("نقصان"), "item tooltips are translated")
	Lang.apply("es")
	check(Lang.t("Oak Stairs") == "Escaleras de roble" and Lang.f("Entered %s", ["Emberdeep"]) == "Has entrado en Brasahonda", "Spanish names and messages")
	slot.set_stack(ItemStack.new("cooked_mossback", 2))
	check(slot.tooltip_text.begins_with("Carne cocinada"), "Spanish tooltip")
	Lang.apply("en")
	slot.set_stack(ItemStack.new("diamond_sword", 1))
	check(slot.tooltip_text.begins_with("Diamond Sword") and Lang.f("Ate %s", ["Apple"]) == "Ate Apple", "English stays as it was")
	slot.free()


func _slots(t: String) -> Array:
	var out := []
	var i := t.find("%")
	while i >= 0 and i + 1 < t.length():
		out.append(t[i + 1])
		i = t.find("%", i + 2)
	out.sort()
	return out


func test_accessibility() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	var saved: Dictionary = gs.settings.duplicate(true)
	var scr := SettingsScreen.new()
	root.add_child(scr)
	scr.set_text_size(1.3)
	check(is_equal_approx(root.content_scale_factor, 1.3) and is_equal_approx(float(gs.settings.text_size), 1.3), "bigger text scales the screen and is saved")
	scr.set_text_size(9.0)
	check(is_equal_approx(root.content_scale_factor, 1.5), "text size is capped at 150%")
	scr.set_colour_filter("deuteranopia")
	var layer: CanvasLayer = gs.get_node_or_null(Access.LAYER_NAME)
	check(layer != null and int((layer.get_node("Rect").material as ShaderMaterial).get_shader_parameter("mode")) == 2, "colour-blind filter is put over the screen")
	check(layer.get_node("Rect").mouse_filter == Control.MOUSE_FILTER_IGNORE, "the filter does not block clicks")
	# Red and green look almost the same to a green-weak viewer; after the
	# filter they are told apart much more easily.
	var red := Color(0.8, 0.2, 0.15)
	var green := Color(0.3, 0.6, 0.15)
	for mode in [1, 2]:
		var before := _cdist(Access.simulate(red, mode), Access.simulate(green, mode))
		var after := _cdist(Access.simulate(Access.daltonize(red, mode), mode), Access.simulate(Access.daltonize(green, mode), mode))
		check(after > before * 1.2, "filter %d separates red and green (%.2f -> %.2f)" % [mode, before, after])
	var grey := Color(0.5, 0.5, 0.5)
	check(_cdist(Access.daltonize(grey, 2), grey) < 0.02, "greys are left alone")
	scr.set_colour_filter("off")
	check(gs.get_node_or_null(Access.LAYER_NAME) == null, "turning the filter off removes it")
	scr.set_text_size(1.0)
	check(is_equal_approx(root.content_scale_factor, 1.0), "normal text size")
	scr.free()
	gs.settings = saved
	gs.save_settings()


func test_exploration_items() -> void:
	Recipes.init()
	var outs := {}
	for r in Recipes.recipes:
		outs[r.output] = r
	for k in ["paper", "compass", "map", "boat"]:
		check(ItemRegistry.exists(k) and outs.has(k), "%s exists and can be crafted" % k)
		check(ItemRegistry.get_icon(k) != null, "%s has an icon" % k)
	check(outs["map"].requirements().get("compass", 0) == 1 and outs["map"].requirements().get("paper", 0) == 8, "a map is 8 paper around a compass")
	check(outs["paper"].requirements().get("bamboo", 0) == 3, "paper is made from bamboo")
	check(ItemRegistry.get_item("boat").max_stack == 1 and ItemRegistry.get_item("compass").max_stack == 1, "boats and compasses don't stack")
	check(InputMap.has_action("map"), "M opens the map")


func test_map_render() -> void:
	var a := _mob_arena(9150)
	var w: VoxelWorld = a[0]
	BiomeRegistry.init()
	var col: ChunkColumn = w.get_column(Vector2i(0, 0))
	var img := MapRender.draw_tile(col)
	var c := img.get_pixel(5, 5)
	check(img.get_size() == Vector2i(16, 16) and c.g > c.b, "flat grass shows green on the map (%s)" % str(c))
	var sy := w.surface_y(4, 4)
	for z in range(2, 6):
		for x in range(2, 6):
			w.set_block(x, sy, z, BlockRegistry.WATER)
	img = MapRender.draw_tile(col)
	c = img.get_pixel(3, 3)
	check(c.b > c.r and c.b > c.g, "water shows blue (%s)" % str(c))
	w.set_block(10, sy + 1, 10, BlockRegistry.id_of("stone"))
	w.set_block(10, sy + 2, 10, BlockRegistry.id_of("stone"))
	img = MapRender.draw_tile(col)
	check(img.get_pixel(10, 10) != img.get_pixel(12, 12), "a tall block shows (and is shaded)")
	var mr := MapRender.new()
	var area := mr.area(w, 8, 8, 96, 100)
	check(area.get_size() == Vector2i(96, 96) and mr.drawn > 4, "an area map is made from tiles (%d)" % mr.drawn)
	var again := mr.area(w, 8, 8, 96, 100)
	check(mr.drawn == 0 and again.get_pixel(48, 48) == area.get_pixel(48, 48), "unchanged tiles come from the cache")
	var far := mr.area(w, 5000, 5000, 32, 4)
	check(_cdist(far.get_pixel(16, 16), MapRender.UNKNOWN) < 0.01, "land that isn't loaded is unknown")
	_free_arena(a)


func test_waypoints_compass() -> void:
	var a := _mob_arena(9151)
	var p: Player = a[1]
	p.spawn_at(Vector3(0.5, 10, 0.5))
	check(p.add_waypoint("Home", Vector3(10, 5, 20)) and p.waypoints.size() == 1, "add a waypoint")
	check(p.add_waypoint("home", Vector3(1, 2, 3)) and p.waypoints.size() == 1 and Player.waypoint_pos(p.waypoints[0]) == Vector3(1, 2, 3), "same name moves it")
	check(not p.add_waypoint("   ", Vector3.ZERO), "a name is needed")
	p.add_waypoint("Cave", Vector3(-40, 20, 7))
	p.add_waypoint("Fire", Vector3(0, 60, 0), "emberdeep")
	check(p.waypoints_here().size() == 2, "only this place's waypoints are shown")
	var d := p.to_data()
	var q := Player.new()
	q.setup(a[0], a[3], "survival")
	root.add_child(q)
	q.from_data(JSON.parse_string(JSON.stringify(d)))
	check(q.waypoints.size() == 3 and String(q.waypoints[2]["dim"]) == "emberdeep", "waypoints are saved")
	q.get_parent().remove_child(q)
	q.free()
	check(p.remove_waypoint("CAVE") and p.waypoints.size() == 2, "remove a waypoint")
	var msg: Array = Commands.waypoint_command(p, ["add", "Tower", "Top"])
	check(String(msg[0]).contains("Tower Top") and p.waypoints.size() == 3, "/waypoint add (%s)" % str(msg))
	check(String(Commands.waypoint_command(p, ["list"])[0]).contains("m)"), "/waypoint list")
	for i in Player.MAX_WAYPOINTS:
		p.add_waypoint("w%d" % i, Vector3.ZERO)
	check(p.waypoints.size() == Player.MAX_WAYPOINTS, "at most %d waypoints" % Player.MAX_WAYPOINTS)
	# Compass.
	p.spawn_point = Vector3(0.5, 10, -50)
	check(p.home_position() == p.spawn_point, "home is the world spawn")
	p.bed_pos = Vector3i(60, 9, 0)
	p.bed_dim = "overworld"
	check(p.home_position() == Vector3(60.5, 9, 0.5), "home is your bed once you sleep")
	var dial := CompassDial.new()
	dial.player = p
	root.add_child(dial)
	p.yaw = 0.0
	dial._process(0.1)
	check(absf(dial.needle - PI * 0.5) < 0.05 and absf(dial.distance - 60.0) < 0.5, "needle points right at a bed to the east (%.2f, %.1f m)" % [dial.needle, dial.distance])
	p.yaw = -PI * 0.5   # facing east
	dial._process(0.1)
	check(absf(dial.needle) < 0.05, "and straight ahead when you face it (%.2f)" % dial.needle)
	p.bed_pos = Vector3i.MIN
	p.spawn_point = Vector3(0.5, 10, -50)
	p.yaw = 0.0
	dial._process(0.1)
	check(absf(dial.needle) < 0.05, "spawn to the north is straight ahead facing north (%.2f)" % dial.needle)
	dial.free()
	_free_arena(a)


func test_boats() -> void:
	var a := _mob_arena(9152)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sy := w.surface_y(8, 8)
	# A pond 6 wide (x 4..9) and 26 long (z -16..9), 3 deep.
	for z in range(-16, 10):
		for x in range(4, 10):
			for y in range(sy - 2, sy + 1):
				w.set_block(x, y, z, BlockRegistry.WATER)
	var at := Boat.place_point(w, Vector3(6.5, sy + 3.0, 6.5), Vector3(0, -1, 0), 6.0)
	check(at != Vector3.INF and absf(at.y - (sy + 0.9 - Boat.DRAFT)) < 0.01, "a boat goes on the water surface (%s)" % str(at))
	check(Boat.place_point(w, Vector3(14.5, sy + 3.0, 6.5), Vector3(0, -1, 0), 6.0).y == sy + 1, "or on the ground")
	var b := Boat.new()
	root.add_child(b)
	b.setup(w, Vector3(6.5, sy + 1.5, 6.5), 0.0)
	for i in 60:
		b.step(0.05, Vector3.ZERO)
	check(b.afloat and absf(b.body.position.y - (sy + 0.9 - Boat.DRAFT)) < 0.1, "the boat floats (y %.2f)" % b.body.position.y)
	p.spawn_at(Vector3(6.5, sy + 1, 7.5))
	p.mount(b)
	check(p.riding == b and b.rider == p, "sit in the boat")
	p.yaw = 0.0   # north, -Z, along the pond
	var start := b.body.position
	var t := 0.0
	while t < 2.0:
		p.simulate(0.05, {"move": Vector2(0, 1)})
		t += 0.05
	var moved := start.distance_to(b.body.position)
	check(moved > 6.0 and b.afloat, "rowing forward moves fast on water (%.1f blocks in 2 s)" % moved)
	check(p.body.position.distance_to(b.seat_position()) < 0.01, "the rider moves with the boat")
	while t < 8.0:
		p.simulate(0.05, {"move": Vector2(0, 1)})
		t += 0.05
	check(b.body.position.z > -16.5 and b.afloat, "the boat stops at the end of the pond (z %.1f)" % b.body.position.z)
	p.simulate(0.05, {"move": Vector2.ZERO, "sneak": true})
	check(p.riding == null and b.rider == null, "Sneak gets out")
	check(w.get_block(floori(p.body.position.x), floori(p.body.position.y), floori(p.body.position.z)) != BlockRegistry.WATER, "you get out onto land (%s)" % str(p.body.position))
	# Dragged over land it is slow.
	var lb := Boat.new()
	root.add_child(lb)
	lb.setup(w, Vector3(20.5, sy + 1, 20.5), 0.0)
	var ls := lb.body.position
	for i in 40:
		lb.step(0.05, Vector3(0, 0, -1))
	check(not lb.afloat and ls.distance_to(lb.body.position) < 3.0, "slow on land (%.1f blocks in 2 s)" % ls.distance_to(lb.body.position))
	check(not b.hit() and b.hit(), "two hits break a boat")
	check(b.to_data().size() == 4, "boats save their place and heading")
	b.free()
	lb.free()
	_free_arena(a)


func test_melting() -> void:
	var w := VoxelWorld.new()
	w.setup(9153, TerrainGenerator.WorldType.FLAT, null, 2)
	root.add_child(w)
	w.focus_position = Vector3(8, 10, 8)
	_pump(w)
	BiomeRegistry.init()
	var snowy := BiomeRegistry.id_of("snowy_plains")
	for c in w.columns.values():
		c.biomes.resize(256)
		c.biomes.fill(snowy)
	var plains_col = w.get_column(Vector2i(1, 0))
	plains_col.biomes.fill(BiomeRegistry.id_of("plains"))
	var layer := BlockRegistry.id_of("snow_layer")
	var ice := BlockRegistry.id_of("ice")
	var sy := w.surface_y(4, 4)
	w.set_raw(4, sy + 1, 4, layer | (2 << 16))
	w.set_block(20, sy, 4, ice)
	w.set_block(21, sy + 1, 4, layer)
	_pump(w, 10000)
	check(not Snowfall.melt_at(w, 4, sy + 1, 4) and w.get_block(4, sy + 1, 4) == layer, "snow stays in the cold")
	check(Snowfall.melt_at(w, 21, sy + 1, 4) and w.get_block(21, sy + 1, 4) == 0, "snow melts in warm plains")
	check(Snowfall.melt_at(w, 20, sy, 4) and w.get_block(20, sy, 4) == BlockRegistry.WATER, "ice melts back to water there")
	w.set_block(5, sy + 1, 4, BlockRegistry.id_of("torch"))
	_pump(w, 10000)
	check(Snowfall.melt_at(w, 4, sy + 1, 4) and (w.get_raw(4, sy + 1, 4) >> 16) == 1, "a torch thins the snow next to it")
	w.set_block(6, sy, 6, ice)
	w.set_block(8, sy + 1, 8, layer)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in 3000:
		Snowfall.melt_step(w, rng, Vector3(8, sy, 8), 20)
	check(w.get_block(4, sy + 1, 4) == 0, "it melts away in time next to the torch")
	check(w.get_block(8, sy + 1, 8) == layer, "cold snow away from light stays")
	w.wait_all_tasks()
	w.get_parent().remove_child(w)
	w.free()


func test_find_villages() -> void:
	BiomeRegistry.init()
	var g := OverworldGen.new(4242, GenSettings.new())
	var v := g.nearest_village(0, 0)
	check(v != Vector2i.MAX, "a village is found near spawn (%s)" % str(v))
	var cell := Vector2i(floori(float((v.x - 8) >> 4) / OverworldGen.VILLAGE_CELL), floori(float((v.y - 8) >> 4) / OverworldGen.VILLAGE_CELL))
	var vd := g.village_in_cell(cell.x, cell.y)
	check(not vd.is_empty() and Vector2i(vd["center"]) * 16 + Vector2i(8, 8) == v, "it is a real village")
	var next := g.nearest_village(v.x, v.y, 64.0)
	check(next != Vector2i.MAX and next != v and Vector2(next - v).length() >= 64.0, "the next one is another village (%s)" % str(next))
	var t0 := Time.get_ticks_msec()
	g.nearest_village(30000, -20000, 64.0)
	check(Time.get_ticks_msec() - t0 < 4000, "the search is quick (%d ms)" % (Time.get_ticks_msec() - t0))


func test_bow_items() -> void:
	Recipes.init()
	var bows := ["overworld_bow", "skylands_bow", "diamond_bow", "emerald_bow"]
	var outs := {}
	for r in Recipes.recipes:
		outs[r.output] = r
	var last_dmg := 0
	var last_draw := 99.0
	for i in bows.size():
		var b := ItemRegistry.get_item(bows[i])
		check(b != null and b.tool_type == "bow" and b.tool_tier == i + 1 and outs.has(bows[i]), "%s exists and can be crafted" % bows[i])
		var d := Player.arrow_damage(b, 1.0)
		check(d > last_dmg and b.draw_time < last_draw, "%s is stronger and quicker than the one before (%d damage, %.2f s)" % [bows[i], d, b.draw_time])
		last_dmg = d
		last_draw = b.draw_time
		if i > 0:
			check(outs[bows[i]].requirements().get(bows[i - 1], 0) == 1, "%s is made from the %s" % [bows[i], bows[i - 1]])
	check(Player.arrow_damage(ItemRegistry.get_item("emerald_bow"), 1.0) >= 2 * Player.arrow_damage(ItemRegistry.get_item("overworld_bow"), 1.0) - 1, "the Emerald Bow is the strongest by far")
	check(Player.arrow_damage(ItemRegistry.get_item("overworld_bow"), 0.2) < Player.arrow_damage(ItemRegistry.get_item("overworld_bow"), 1.0), "a full draw hits harder")
	check(outs.has("arrow") and outs["arrow"].count == 4 and outs.has("ember_arrow") and outs.has("frost_arrow"), "arrows, Ember and Frost arrows can be crafted")
	check(Enchanting.ENCHANTS["farshot"]["for"].has("bow") and Enchanting.ENCHANTS["quickdraw"]["for"].has("bow"), "bow enchantments")
	check(ItemRegistry.get_icon("emerald_bow") != null and ItemRegistry.get_icon("ember_arrow") != null, "bow and arrow icons")


func test_bow_shooting() -> void:
	var a := _mob_arena(9160)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	MobRegistry.init()
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.01, 8.5))
	p.inventory.clear()
	p.inventory.set_slot(0, ItemStack.new("overworld_bow", 1))
	p.inventory.set_slot(5, ItemStack.new("arrow", 5))
	p.inventory.selected = 0
	var bow := ItemRegistry.get_item("overworld_bow")
	var shot := []
	p.arrow_shot.connect(func(ar): shot.append(ar))
	p.yaw = 0.0
	p.pitch = 0.0
	for i in 30:
		p._update_bow(0.05, bow, {"use": true, "use_pressed": i == 0})
	check(is_equal_approx(p.bow_draw, 1.0), "holding use draws the bow fully in a second")
	p._update_bow(0.05, bow, {"use": false})
	check(shot.size() == 1 and p.bow_draw == 0.0, "letting go shoots an arrow")
	check(p.inventory.count_of("arrow") == 4 and int(p.inventory.get_slot(0).meta.get("dmg", 0)) == 1, "it uses an arrow and wears the bow")
	var ar: Arrow = shot[0]
	check(ar.damage == Player.arrow_damage(bow, 1.0) and ar.velocity.length() > 30.0 and ar.pickup_key == "arrow", "full-draw arrow: %d damage, %.0f blocks/s" % [ar.damage, ar.velocity.length()])
	# A creature 12 blocks ahead (north) takes the hit.
	var m: Mob = sp.spawn("rotwalker", Vector3(8.5, sy + 1.01, -3.5))
	var hp := m.vitals.health
	for i in 3:
		p._update_bow(0.5, bow, {"use": true})
	p.pitch = 0.02
	p._update_bow(0.05, bow, {"use": false})
	var ar2: Arrow = shot[1]
	for i in 40:
		if not is_instance_valid(ar2):
			break
		ar2.step(0.02)
	check(m.vitals.health < hp, "the arrow hurts the creature (%d -> %d)" % [hp, m.vitals.health])
	# Ember arrows set things on fire.
	p.inventory.set_slot(5, ItemStack.new("ember_arrow", 3))
	m.vitals.invuln = 0.0
	for i in 3:
		p._update_bow(0.5, bow, {"use": true})
	p._update_bow(0.05, bow, {"use": false})
	var ar3: Arrow = shot[2]
	check(ar3.cause == "ember", "Ember arrows are shot when you carry them")
	for i in 40:
		if not is_instance_valid(ar3):
			break
		ar3.step(0.02)
	check(m.vitals.burning > 0.0 or m.vitals.dead, "and set the creature burning")
	m.queue_free()
	# A short tap doesn't shoot.
	p._update_bow(0.05, bow, {"use": true})
	p._update_bow(0.05, bow, {"use": false})
	check(shot.size() == 3, "a quick tap doesn't loose an arrow")
	# Arrows stuck in the ground can be picked up again.
	p.pitch = -0.6
	for i in 3:
		p._update_bow(0.5, bow, {"use": true})
	p._update_bow(0.05, bow, {"use": false})
	var ar4: Arrow = shot[3]
	for i in 100:
		if ar4.stuck:
			break
		ar4.step(0.02)
	check(ar4.stuck, "the arrow sticks in the ground")
	var before := p.inventory.count_of("ember_arrow")
	p.spawn_at(ar4.global_position + Vector3(0, 0.1, 0))
	ar4.step(0.05)
	check(p.inventory.count_of("ember_arrow") == before + 1 and ar4.is_queued_for_deletion(), "walk over it to pick it up")
	# No arrows: nothing happens.
	p.inventory.set_slot(5, null)
	p.inventory.set_slot(6, null)
	for i in 30:
		p._update_bow(0.05, bow, {"use": true})
	check(p.bow_draw == 0.0, "no arrows, no draw in survival")
	p.set_game_mode("creative")
	for i in 30:
		p._update_bow(0.05, bow, {"use": true})
	p._update_bow(0.05, bow, {"use": false})
	check(shot.size() == 5 and (shot[4] as Arrow).pickup_key == "", "creative shoots without arrows")
	# Quickdraw.
	var eb := ItemRegistry.get_item("emerald_bow")
	p.inventory.set_slot(0, ItemStack.new("emerald_bow", 1))
	var full := p.draw_seconds(eb)
	Enchanting.apply(p.inventory.get_slot(0), {"quickdraw": 2})
	check(p.draw_seconds(eb) < full * 0.75, "Quickdraw makes drawing faster")
	for ar_any in shot:
		if is_instance_valid(ar_any):
			ar_any.queue_free()
	_free_arena(a)


func _cdist(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


func test_performance_bits() -> void:
	var a := _mob_arena(9113)
	var p: Player = a[1]
	for o in root.get_tree().get_nodes_in_group("player"):
		if o != p:
			o.remove_from_group("player")  # leftovers from earlier tests
	var sp: MobSpawner = a[2]
	var sy: int = a[0].surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	var near := sp.spawn("mossback", Vector3(10.5, sy + 1.0, 8.5))
	var far := sp.spawn("mossback", Vector3(8.5, sy + 1.0, 8.5))
	far._near_timer = 0.0
	p.body.position += Vector3(0, 0, 60)  # walk far away from it
	var ages := [far.age]
	for i in 6:
		far._process(0.03)
		ages.append(far.age)
	check(far._near_dist > Mob.LOD_DIST, "far creature notices nobody is near")
	var updates := 0
	for i in range(1, ages.size()):
		if ages[i] != ages[i - 1]:
			updates += 1
	check(updates == 2 and absf(far.age - ages[0] - 0.18) < 0.001, "far creature thinks every third frame but keeps time (%d updates, %.2f s)" % [updates, far.age - ages[0]])
	p.body.position = Vector3(10.5, sy + 1.0, 10.5)
	near._near_timer = 0.0
	var a0 := near.age
	near._process(0.03)
	near._process(0.03)
	check(absf(near.age - a0 - 0.06) < 0.001, "nearby creature updates every frame")
	Perf.reset()
	var t := Time.get_ticks_usec()
	Perf.add("x", t - 2000)
	Perf.frame()
	check(Perf.report()[0][0] == "x" and Perf.report()[0][1] >= 2.0 and Perf.summary().begins_with("ms/frame"), "frame profiler adds up time")
	_free_arena(a)


class GfxGame:
	extends Node
	var world = null
	var sun = null
	var env = null
	var ambient = null


func test_phone_settings() -> void:
	var gs: Node = root.get_node_or_null("GameState")
	var saved: Dictionary = gs.settings.duplicate(true)
	var g := GfxGame.new()
	root.add_child(g)
	Graphics.choose("low")
	Graphics.apply(g)
	check(is_equal_approx(root.scaling_3d_scale, 0.75), "low draws the world at 75% resolution")
	Graphics.choose("high")
	Graphics.apply(g)
	check(is_equal_approx(root.scaling_3d_scale, 1.0), "high draws at full resolution")
	gs.settings["fps_limit"] = 30
	Graphics.apply_fps_limit()
	check(Engine.max_fps == 30, "battery saver caps at 30 FPS")
	gs.settings["fps_limit"] = 0
	Graphics.apply_fps_limit()
	check(Engine.max_fps == 0, "no limit")
	var sp := MobSpawner.new()
	check(sp.hostile_cap == MobSpawner.HOSTILE_CAP, "desktop keeps 24 monsters")
	sp.free()
	g.free()
	gs.settings = saved
	gs.save_settings()
	Engine.max_fps = 0
	root.scaling_3d_scale = 1.0


func test_snowfall() -> void:
	var w := VoxelWorld.new()
	w.setup(9131, TerrainGenerator.WorldType.FLAT, null, 2)
	root.add_child(w)
	w.focus_position = Vector3(8, 10, 8)
	_pump(w)
	BiomeRegistry.init()
	var snowy := BiomeRegistry.id_of("snowy_plains")
	var col = w.get_column(Vector2i(0, 0))
	var plains_col = w.get_column(Vector2i(1, 0))
	col.biomes.resize(256)
	plains_col.biomes.resize(256)
	for i in 256:
		col.biomes[i] = snowy
		plains_col.biomes[i] = BiomeRegistry.id_of("plains")
	var layer := BlockRegistry.get_by_key("snow_layer")
	check(layer != null and BlockShapes.shape_of(layer.id) == BlockShapes.Shape.LAYER, "snow cover block exists")
	check(is_equal_approx(BlockShapes.boxes(BlockShapes.Shape.LAYER, 0)[0].size.y, 0.125), "snow cover is one eighth high")
	var sy := w.surface_y(4, 4)
	check(Snowfall.settle_at(w, 4, 4) and w.get_block(4, sy + 1, 4) == layer.id, "snow settles on the ground")
	check(Snowfall.settle_at(w, 4, 4) and (w.get_raw(4, sy + 1, 4) >> 16) == 1, "and gets thicker")
	Snowfall.settle_at(w, 4, 4)
	check(not Snowfall.settle_at(w, 4, 4) and (w.get_raw(4, sy + 1, 4) >> 16) == 2, "up to three eighths")
	check(not Snowfall.settle_at(w, 20, 4), "no snow in plains")
	var water := BlockRegistry.get_by_key("water").id
	w.set_block(6, sy, 6, water)
	check(Snowfall.settle_at(w, 6, 6) and w.get_block(6, sy, 6) == BlockRegistry.get_by_key("ice").id, "still water freezes")
	w.set_block(8, sy + 1, 8, BlockRegistry.get_by_key("torch").id)
	check(not Snowfall.settle_at(w, 8, 8) and w.get_block(8, sy + 2, 8) == 0, "no snow on a torch")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for c in w.columns.values():
		if c != plains_col:
			c.biomes.resize(256)
			c.biomes.fill(snowy)
	var n := Snowfall.step(w, rng, Vector3(8, sy, 8), 200)
	check(n > 30, "a snowfall covers the ground (%d spots)" % n)
	w.wait_all_tasks()
	w.get_parent().remove_child(w)
	w.free()


class RawMapWorld:
	extends RefCounted
	var world_seed := 4242
	var blocks := {}
	func get_raw(x: int, y: int, z: int) -> int:
		return blocks.get(Vector3i(x, y, z), 0)
	func get_block(x: int, y: int, z: int) -> int:
		return get_raw(x, y, z) & 0xFFFF
	func set_raw(x: int, y: int, z: int, raw: int) -> bool:
		blocks[Vector3i(x, y, z)] = raw
		return true


func test_dungeons() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var chest_id := BlockRegistry.id_of("chest")
	var found := []
	for cz in range(-6, 6):
		for cx in range(-6, 6):
			var blocks: PackedInt32Array = g.generate_column(cx, cz)[0]
			for i in blocks.size():
				var raw: int = blocks[i]
				if raw > 0 and (raw & 0xFFFF) == chest_id and Loot.has_loot(raw):
					found.append(Vector3i(cx * 16 + (i & 15), i >> 8, cz * 16 + ((i >> 4) & 15)))
	check(found.size() >= 2, "dungeon chests in 144 chunks of seed 4242 (%d)" % found.size())
	if found.is_empty():
		return
	var pos: Vector3i = found[0]
	var bw := RawMapWorld.new()
	bw.blocks[pos] = chest_id | OverworldGen.LOOT_BIT
	var cm := ChestManager.new()
	cm.setup(bw, null)
	var c := cm.get_chest(pos)
	var stacks := 0
	for s in c.slots:
		if s != null:
			stacks += 1
			check(ItemRegistry.exists(s.key), "loot item %s exists" % s.key)
	check(stacks >= 3, "first opening fills the chest (%d stacks)" % stacks)
	check(bw.blocks[pos] == chest_id, "and clears the loot mark")
	cm.chests.clear()
	check(cm.get_chest(pos).is_empty(), "opening again gives nothing new")
	var a := Chest.new()
	var b := Chest.new()
	Loot.fill(a, 77)
	Loot.fill(b, 77)
	check(str(a.to_data()) == str(b.to_data()), "same chest, same loot")
	cm.free()


func test_brewing_away() -> void:
	var a := _mob_arena(9141)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sy: int = w.surface_y(8, 8)
	var pos := Vector3i(9, sy + 1, 8)
	w.set_block(pos.x, pos.y, pos.z, BlockRegistry.id_of("brewing_stand"))
	var sm := StandManager.new()
	root.add_child(sm)
	sm.setup(w, a[3])
	var scr := InventoryScreen.new()
	root.add_child(scr)
	scr.setup(p)
	scr.open(InventoryScreen.Station.BREW, null, null, sm.get_stand(pos))
	scr.work[0] = ItemStack.new("water_bottle", 1)
	scr.work[1] = ItemStack.new("water_bottle", 1)
	scr.work[3] = ItemStack.new("skyshard", 1)
	check(scr.brew_ready(), "stand ready")
	scr.start_brew()
	scr.close()
	check(p.inventory.count_of("water_bottle") == 0, "closing leaves the bottles in the stand")
	for i in 30:
		sm.tick(0.1)
	var st := sm.get_stand(pos)
	check(st.brew_time > 2.5 and st.slots[0].key == "water_bottle", "still brewing with the screen closed")
	for i in 30:
		sm.tick(0.1)
	check(st.slots[0].key == "potion_swiftness" and st.slots[1].key == "potion_swiftness" and st.slots[3] == null, "potions finished while away")
	var data := sm.to_data()
	var sm2 := StandManager.new()
	sm2.from_data(JSON.parse_string(JSON.stringify(data)))
	check(sm2.get_stand(pos).slots[1].key == "potion_swiftness", "stands are saved")
	scr.open(InventoryScreen.Station.BREW, null, null, sm.get_stand(pos))
	check(scr.work[0] != null and scr.work[0].key == "potion_swiftness", "opening it again shows the potions")
	scr.close()
	w.set_block(pos.x, pos.y, pos.z, 0)
	sm.tick(0.1)
	var spilled := 0
	for d in a[3].get_children():
		if d is DroppedItem and d.stack.key == "potion_swiftness":
			spilled += 1
	check(spilled == 2 and sm.stands.is_empty(), "breaking the stand drops its potions")
	scr.free()
	sm.free()
	sm2.free()
	_free_arena(a)


func test_villager_families() -> void:
	var a := _mob_arena(9151)
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	for o in root.get_tree().get_nodes_in_group("player"):
		if o != p:
			o.remove_from_group("player")
	var sy: int = a[0].surface_y(8, 8)
	p.spawn_at(Vector3(4.5, sy + 1.0, 4.5))
	var home := Vector3(8.5, sy + 1, 8.5)
	var f1 := sp.spawn("wayfolk", Vector3(8.5, sy + 1.01, 8.5))
	var f2 := sp.spawn("wayfolk", Vector3(10.5, sy + 1.01, 8.5))
	for f in [f1, f2]:
		f.home = home
		f.set_profession(0)
	check(f1.feed("bread") and f1.love > 0.0, "bread makes a villager want a family")
	f2.feed("bread")
	var before := sp.mobs().size()
	var t := 0.0
	while t < 15.0 and sp.mobs().size() == before:
		f1.update(1.0 / 30.0)
		f2.update(1.0 / 30.0)
		t += 1.0 / 30.0
	var child: Mob = null
	for m in sp.mobs():
		if m.def.trader and m.is_baby():
			child = m
	check(child != null and child.home == home and child.profession >= 0, "a child is born with the same home (%.1f s)" % t)
	# Children don't trade; bread on a grown villager doesn't open trading.
	p.yaw = 0.0
	var opened := []
	p.trade_opened.connect(func(m): opened.append(m))
	p.inventory.set_slot(0, ItemStack.new("bread", 3))
	p.inventory.selected = 0
	# A full village refuses.
	for i in 8:
		var e := sp.spawn("wayfolk", Vector3(6.5 + i, sy + 1.01, 12.5))
		e.home = home
	var f3 := sp.spawn("wayfolk", Vector3(12.5, sy + 1.01, 4.5))
	f3.home = home
	check(f3.village_full() and not f3.feed("bread"), "no more children when the village has 10")
	var data := MobSpawner.mob_data(child)
	check(data.has("hm"), "the child's home is saved")
	_free_arena(a)


func test_raids() -> void:
	var a := _mob_arena(9152)
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	for o in root.get_tree().get_nodes_in_group("player"):
		if o != p:
			o.remove_from_group("player")
	var sy: int = a[0].surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.0, 8.5))
	p.set_game_mode("creative")  # raiders ignore creative players
	var center := Vector3(8.5, sy + 1, 8.5)
	var folk := sp.spawn("wayfolk", center + Vector3(2, 0.01, 0))
	folk.home = center
	var raiders := sp.start_raid(center, center + Vector3(-20, 0, 0))
	check(raiders.size() >= 4 and not sp.raid.is_empty(), "a raiding party arrives (%d)" % raiders.size())
	var r0: Mob = raiders[0]
	check(r0.raider and r0.body.position.distance_to(center) > 20.0, "raiders start outside the village")
	r0.is_night = true
	var d0 := r0.body.position.distance_to(center)
	for i in 90:
		r0.update(1.0 / 30.0)
	check(r0.body.position.distance_to(center) < d0 - 2.0, "raiders march on the village")
	r0.body.position = folk.body.position + Vector3(1.5, 0, 0)
	r0._pick_target(0.1)
	check(r0.target == folk, "raiders go for villagers")
	sp.update_raid()
	check(not sp.raid.is_empty(), "raid goes on while raiders live")
	for m in raiders:
		m.vitals.invuln = 0.0
		m.vitals.damage(1000, "player")
	sp.update_raid()
	var emeralds := 0
	for d in a[3].get_children():
		if d is DroppedItem and d.stack.key == "emerald":
			emeralds += d.stack.count
	check(sp.raid.is_empty() and emeralds == MobSpawner.RAID_REWARD, "beating the raid gives %d emeralds" % emeralds)
	check(SoundSynth.has_sound("raid_horn"), "raid horn sound")
	_free_arena(a)


# ------------------------------------------------------------------ Phase 17: companions

func test_companion_taming() -> void:
	MobRegistry.init()
	var dp := MobRegistry.get_def("duskpaw")
	var gl := MobRegistry.get_def("galloper")
	check(dp != null and dp.pet and dp.tame_item == "bone" and "surface_day_grass" in dp.spawn_rules, "Duskpaw: a wild pet, tamed with bones, found on grassland")
	check(gl != null and gl.rideable and gl.tame_item == "apple" and "surface_day_grass" in gl.spawn_rules, "Galloper: a wild mount, tamed with apples, found on grassland")
	Recipes.init()
	var outs := {}
	for r in Recipes.recipes:
		outs[r.output] = r
	check(ItemRegistry.exists("saddle") and outs.has("saddle") and ItemRegistry.get_item("saddle").max_stack == 1, "a Saddle can be crafted")
	var a := _mob_arena(9170)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.01, 8.5))
	p.player_name = "Asim"
	var m: Mob = sp.spawn("duskpaw", Vector3(10.5, sy + 1.01, 8.5))
	check(not m.model.role_visible("collar"), "a wild Duskpaw has no collar")
	check(not m.try_tame(p, 0.9), "a bone does not always work")
	check(m.try_tame(p, 0.1) and m.tamer == "Asim" and m.is_owned_by(p), "a lucky bone tames it, and it knows its owner by name")
	check(m.model.role_visible("collar"), "a tamed Duskpaw wears a collar")
	# Taming through the right-click: bones are used up, tries repeat.
	var m2: Mob = sp.spawn("duskpaw", Vector3(6.5, sy + 1.01, 8.5))
	p.inventory.clear()
	p.inventory.set_slot(0, ItemStack.new("bone", 30))
	p.inventory.selected = 0
	var tries := 0
	while not m2.is_tamed() and tries < 30:
		p.companion_use(m2)
		tries += 1
	check(m2.is_tamed() and p.inventory.count_of("bone") == 30 - tries, "right-clicking with bones tames it in the end (%d bones)" % tries)
	# Sit / stand.
	p.inventory.clear()
	p.companion_use(m)
	check(m.sitting, "right-click with an empty hand: it sits")
	p.companion_use(m)
	check(not m.sitting, "again: it follows")
	# Healing with meat.
	m.vitals.health = 5
	p.inventory.set_slot(0, ItemStack.new("raw_boar", 2))
	p.companion_use(m)
	check(m.vitals.health == 11 and p.inventory.count_of("raw_boar") == 1, "meat heals a tamed Duskpaw")
	# Someone else's pet does not obey.
	var other: Mob = sp.spawn("duskpaw", Vector3(8.5, sy + 1.01, 11.5))
	other.tamer = "SomeoneElse"
	other.refresh_gear()
	p.inventory.clear()
	check(other.is_owned_by(p), "in single player you look after every tamed creature (even after a name change)")
	var p2 := Player.new()
	p2.setup(w, a[3], "survival")
	root.add_child(p2)
	p2.player_name = "SomeoneElse"
	check(other.owner_node() == p2 and not other.is_owned_by(p), "a pet with another owner's name is not yours")
	# Save and load keep the owner and sitting.
	m.toggle_sit()
	var d := MobSpawner.mob_data(m)
	check(d.get("tm", "") == "Asim" and d.get("st", false) == true, "saving keeps the owner and sitting")
	var back: Mob = sp._restore(d)
	check(back.tamer == "Asim" and back.sitting and back.model.role_visible("collar"), "loading brings them back")
	root.remove_child(p2)
	p2.free()
	_free_arena(a)


func test_pet_follow_fight() -> void:
	MobRegistry.init()
	var a := _mob_arena(9171)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.01, 8.5))
	p.player_name = "Asim"
	var m: Mob = sp.spawn("duskpaw", Vector3(14.5, sy + 1.01, 8.5))
	m.try_tame(p, 0.0)
	for i in 100:
		m.update(0.05)
	var d := Vector2(m.body.position.x - 8.5, m.body.position.z - 8.5).length()
	check(d < Mob.PET_FOLLOW + 1.0, "a tamed Duskpaw comes to its owner (%.1f blocks away)" % d)
	# Sitting: it stays.
	m.toggle_sit()
	p.spawn_at(Vector3(8.5, sy + 1.01, 18.5))
	var sit_at := m.body.position
	for i in 60:
		m.update(0.05)
	check(m.body.position.distance_to(sit_at) < 0.5, "a sitting Duskpaw stays put")
	m.toggle_sit()
	# Far away: it jumps to you.
	p.spawn_at(Vector3(8.5, sy + 1.01, -22.5))
	for i in 3:
		m.update(0.05)
	d = Vector2(m.body.position.x - 8.5, m.body.position.z + 22.5).length()
	check(d < 4.0, "left far behind, it catches up by jumping to you (%.1f blocks)" % d)
	# It bites what hurts you.
	var z: Mob = sp.spawn("rotwalker", Vector3(m.body.position.x + 3.0, sy + 1.01, m.body.position.z))
	z.is_night = true
	var hp := z.vitals.health
	Mob.note_attack(z, p)
	check(p.last_attacker == z, "the owner remembers who hurt them")
	for i in 120:
		m.update(0.05)
		z.vitals.invuln = 0.0
		if z.vitals.dead:
			break
	check(z.vitals.health < hp, "the Duskpaw attacks the creature that hurt its owner (%d -> %d)" % [hp, z.vitals.health])
	# And what you attack.
	var boar: Mob = sp.spawn("bristleboar", Vector3(m.body.position.x - 3.0, sy + 1.01, m.body.position.z))
	m.pet_target = null
	p.last_attacker = null
	p.last_attacker_ms = 0
	m.last_attacker = null
	var bhp := boar.vitals.health
	p.attack_mob(boar)
	check(p.last_attacked == boar, "the owner remembers what they hit")
	boar.vitals.invuln = 0.0
	for i in 80:
		m.update(0.05)
		boar.vitals.invuln = 0.0
		if boar.vitals.dead:
			break
	check(boar.vitals.health < bhp - 1 or boar.vitals.dead, "and helps fight what its owner attacks")
	# It never attacks its owner's other pets.
	var m3: Mob = sp.spawn("duskpaw", Vector3(m.body.position.x + 1.5, sy + 1.01, m.body.position.z))
	m3.try_tame(p, 0.0)
	m.pet_target = null
	p.last_attacked = m3
	p.last_attacked_ms = Time.get_ticks_msec()
	m.update(0.05)
	check(m.pet_target == null, "it leaves its owner's other pets alone")
	_free_arena(a)


func test_galloper_riding() -> void:
	MobRegistry.init()
	var a := _mob_arena(9172)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var drops: Node3D = a[3]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.01, 8.5))
	var g: Mob = sp.spawn("galloper", Vector3(8.5, sy + 1.01, 6.5))
	p.inventory.clear()
	p.companion_use(g)
	check(p.riding == null, "a wild Galloper cannot be ridden")
	p.inventory.set_slot(0, ItemStack.new("apple", 40))
	p.inventory.selected = 0
	var tries := 0
	while not g.is_tamed() and tries < 40:
		p.companion_use(g)
		tries += 1
	check(g.is_tamed(), "apples win a Galloper over (%d apples)" % tries)
	p.inventory.clear()
	p.companion_use(g)
	check(p.riding == null and not g.saddled, "no saddle, no riding")
	p.inventory.set_slot(0, ItemStack.new("saddle", 1))
	p.companion_use(g)
	check(g.saddled and p.inventory.count_of("saddle") == 0 and g.model.role_visible("saddle"), "a Saddle goes on (and shows)")
	p.companion_use(g)
	check(p.riding == g and g.rider == p, "right-click a saddled Galloper to ride it")
	check(p.body.position.distance_to(g.seat_position()) < 0.01, "you sit in the saddle")
	p.yaw = 0.0
	var start := g.body.position
	var t := 0.0
	while t < 2.0:
		p.simulate(0.05, {"move": Vector2(0, 1)})
		t += 0.05
	var moved := Vector2(g.body.position.x - start.x, g.body.position.z - start.z).length()
	check(moved > 12.0, "it gallops much faster than walking (%.1f blocks in 2 s)" % moved)
	check(p.body.position.distance_to(g.seat_position()) < 0.01, "the rider moves with it")
	# Jump a two-block wall... no, one and a half: it clears a 1-block wall with ease.
	var gx := floori(g.body.position.x)
	var gz := floori(g.body.position.z)
	for x in range(gx - 3, gx + 4):
		w.set_block(x, sy + 1, gz - 3, BlockRegistry.id_of("stone"))
	var top := 0.0
	for i in 30:
		p.simulate(0.05, {"move": Vector2(0, 1), "jump": i < 3})
		top = maxf(top, g.body.position.y - (sy + 1))
	check(top > 1.2, "Jump leaps high (%.2f blocks)" % top)
	check(g.body.position.z < gz - 3, "and over a wall")
	p.simulate(0.05, {"move": Vector2.ZERO, "sneak": true})
	check(p.riding == null and g.rider == null, "Sneak gets off")
	var d := MobSpawner.mob_data(g)
	check(d.get("sd", false) == true and d.get("tm", "") != "", "saving keeps the saddle and the owner")
	# A Galloper that dies drops its saddle.
	var before := drops.get_child_count()
	g.vitals.damage(1000, "void")
	var saddle_dropped := false
	for n in drops.get_children():
		if n is DroppedItem and n.stack != null and n.stack.key == "saddle":
			saddle_dropped = true
	check(saddle_dropped and drops.get_child_count() > before, "a lost Galloper drops its saddle")
	_free_arena(a)


# ------------------------------------------------------------------ Phase 18: Glowdust circuits

func test_circuit_items() -> void:
	Recipes.init()
	var outs := {}
	for r in Recipes.recipes:
		outs[r.output] = r
	for k in ["lever", "stone_button", "stone_plate", "glowdust_block", "signal_lamp", "pusher"]:
		check(ItemRegistry.exists(k) and outs.has(k), "%s can be crafted" % k)
	check(outs.has("glowdust") and outs["glowdust"].count == 9, "a Glowdust Block turns back into 9 Glowdust")
	check(BlockRegistry.get_by_key("glowdust_trail").drop == "glowdust" and not BlockRegistry.get_by_key("glowdust_trail").solid, "a trail is walked through and drops its Glowdust")
	check(BlockRegistry.get_by_key("signal_lamp_on").light == 15, "a lit Signal Lamp gives full light")


func _circuit_arena(seed_v: int) -> Array:
	var a := _mob_arena(seed_v)
	var w: VoxelWorld = a[0]
	check(w.circuits != null, "the world runs circuits")
	return a


func test_circuit_power() -> void:
	var a := _circuit_arena(9180)
	var w: VoxelWorld = a[0]
	var c: Circuits = w.circuits
	var y := w.surface_y(8, 8) + 1
	# A trail 20 long from x=0, a lever at x=-1.
	for x in range(0, 20):
		w.set_block(x, y, 4, Circuits.TRAIL)
	c.settle()
	check(Circuits.trail_power(w.get_raw(0, y, 4)) == 0 and w.get_block(5, y, 4) == Circuits.TRAIL, "a trail with no source is dark")
	w.set_raw(-1, y, 4, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(w.get_block(-1, y, 4) == Circuits.LEVER, "a lever placed")
	w.set_raw(-1, y, 4, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(Circuits.trail_power(w.get_raw(0, y, 4)) == 15 and w.get_block(0, y, 4) == Circuits.TRAIL_ON, "lever on: the trail next to it has power 15")
	check(Circuits.trail_power(w.get_raw(14, y, 4)) == 1, "power drops 1 a block (15 blocks reach)")
	check(Circuits.trail_power(w.get_raw(15, y, 4)) == 0 and w.get_block(16, y, 4) == Circuits.TRAIL, "and stops after that")
	# Climbing a step.
	w.set_block(20, y, 4, BlockRegistry.id_of("stone"))
	w.set_block(20, y + 1, 4, Circuits.TRAIL)
	w.set_raw(-1, y, 4, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(w.get_block(5, y, 4) == Circuits.TRAIL, "lever off: the trail goes dark")
	w.set_block(19, y, 5, Circuits.GLOW_BLOCK)
	c.settle()
	check(Circuits.trail_power(w.get_raw(19, y, 4)) == 15 and Circuits.trail_power(w.get_raw(20, y + 1, 4)) == 14, "a Glowdust Block powers the trail, which climbs a step")
	# Cutting the trail cuts the power.
	w.set_block(18, y, 4, 0)
	c.settle()
	check(Circuits.trail_power(w.get_raw(17, y, 4)) == 0, "breaking a trail block cuts the power beyond it")
	_free_arena(a)


func test_circuit_outputs() -> void:
	var a := _circuit_arena(9181)
	var w: VoxelWorld = a[0]
	var c: Circuits = w.circuits
	var y := w.surface_y(8, 8) + 1
	var lamp := Vector3i(5, y, 0)
	w.set_block(lamp.x, lamp.y, lamp.z, Circuits.LAMP)
	for x in range(1, 5):
		w.set_block(x, y, 0, Circuits.TRAIL)
	w.set_raw(0, y, 0, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(w.get_block(lamp.x, lamp.y, lamp.z) == Circuits.LAMP, "an unpowered Signal Lamp is dark")
	w.set_raw(0, y, 0, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(w.get_block(lamp.x, lamp.y, lamp.z) == Circuits.LAMP_ON, "power on: the lamp lights")
	w.set_raw(0, y, 0, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(w.get_block(lamp.x, lamp.y, lamp.z) == Circuits.LAMP, "power off: it goes out")
	# A lamp right next to a Glowdust Block.
	w.set_block(8, y, 0, Circuits.GLOW_BLOCK)
	w.set_block(9, y, 0, Circuits.LAMP)
	c.settle()
	check(w.get_block(9, y, 0) == Circuits.LAMP_ON, "a lamp touching a Glowdust Block is lit")
	# A door at the end of a trail.
	var door := BlockRegistry.id_of("oak_door")
	w.set_raw(4, y, 3, door | (0 << 16))
	w.set_raw(4, y + 1, 3, door | (8 << 16))
	for x in range(1, 4):
		w.set_block(x, y, 3, Circuits.TRAIL)
	var lev := Vector3i(0, y, 3)
	w.set_raw(lev.x, lev.y, lev.z, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(((w.get_raw(4, y, 3) >> 16) & 4) == 0, "the door starts closed")
	w.set_raw(lev.x, lev.y, lev.z, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(((w.get_raw(4, y, 3) >> 16) & 4) != 0 and ((w.get_raw(4, y + 1, 3) >> 16) & 4) != 0, "power opens both halves of the door")
	w.set_raw(lev.x, lev.y, lev.z, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(((w.get_raw(4, y, 3) >> 16) & 4) == 0, "power off closes it")
	var p: Player = a[1]
	p.toggle_door(Vector3i(4, y, 3))
	c.settle()
	check(((w.get_raw(4, y, 3) >> 16) & 4) != 0, "you can still open it by hand")
	_free_arena(a)


func test_pusher() -> void:
	var a := _circuit_arena(9182)
	var w: VoxelWorld = a[0]
	var c: Circuits = w.circuits
	var y := w.surface_y(8, 8) + 1
	var stone := BlockRegistry.id_of("stone")
	var dirt := BlockRegistry.id_of("dirt")
	# Pusher at x=2 facing east (+X), two blocks in front.
	w.set_raw(2, y, 0, Circuits.PUSHER | (1 << 16))
	w.set_block(3, y, 0, stone)
	w.set_block(4, y, 0, dirt)
	w.set_raw(2, y, -1, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(w.get_block(3, y, 0) == stone, "an unpowered Pusher does nothing")
	w.set_raw(2, y, -1, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(w.get_block(3, y, 0) == Circuits.HEAD and w.get_block(4, y, 0) == stone and w.get_block(5, y, 0) == dirt, "powered: it pushes the row one block")
	check(((w.get_raw(2, y, 0) >> 16) & 8) != 0, "and shows as pushed out")
	w.set_raw(2, y, -1, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(w.get_block(3, y, 0) == 0 and w.get_block(4, y, 0) == stone and ((w.get_raw(2, y, 0) >> 16) & 8) == 0, "power off: the head pulls back (the blocks stay)")
	# Too long a row, or something unmovable: nothing moves.
	for x in range(3, 18):
		w.set_block(x, y, 0, stone)
	w.set_raw(2, y, -1, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(w.get_block(3, y, 0) == stone and ((w.get_raw(2, y, 0) >> 16) & 8) == 0, "a row of more than 12 is too heavy")
	for x in range(3, 18):
		w.set_block(x, y, 0, 0)
	w.set_block(3, y, 0, BlockRegistry.id_of("chest"))
	w.set_raw(2, y, -1, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	w.set_raw(2, y, -1, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(w.get_block(3, y, 0) == BlockRegistry.id_of("chest") and w.get_block(4, y, 0) == 0, "chests can't be pushed")
	# Upward pusher lifts a player standing on the block above.
	w.set_block(3, y, 0, 0)
	w.set_raw(8, y, 6, Circuits.PUSHER | (4 << 16))
	w.set_block(8, y + 1, 6, stone)
	var p: Player = a[1]
	p.spawn_at(Vector3(8.5, y + 2.0, 6.5))
	var py := p.body.position.y
	w.set_block(9, y, 6, Circuits.GLOW_BLOCK)
	c.settle()
	check(w.get_block(8, y + 2, 6) == stone and w.get_block(8, y + 1, 6) == Circuits.HEAD, "an upward Pusher lifts the block")
	check(p.body.position.y > py + 0.9, "and the player standing on it")
	# Breaking an extended pusher removes its head.
	w.set_block(8, y, 6, 0)
	c.settle()
	check(w.get_block(8, y + 1, 6) == 0, "breaking a Pusher takes its head too")
	_free_arena(a)


func test_plates_buttons() -> void:
	var a := _circuit_arena(9183)
	var w: VoxelWorld = a[0]
	var c: Circuits = w.circuits
	var p: Player = a[1]
	var y := w.surface_y(8, 8) + 1
	w.set_block(6, y, 6, Circuits.PLATE)
	w.set_block(7, y, 6, Circuits.LAMP)
	c.settle()
	p.spawn_at(Vector3(2.5, y, 2.5))
	c.update(0.2)
	c.settle()
	check(w.get_block(7, y, 6) == Circuits.LAMP, "nobody on the plate: lamp dark")
	p.spawn_at(Vector3(6.5, y, 6.5))
	c.update(0.2)
	c.settle()
	check(((w.get_raw(6, y, 6) >> 16) & 1) == 1 and w.get_block(7, y, 6) == Circuits.LAMP_ON, "stepping on a pressure plate powers the lamp")
	p.spawn_at(Vector3(2.5, y, 2.5))
	c.update(0.2)
	c.settle()
	check(w.get_block(7, y, 6) == Circuits.LAMP, "stepping off turns it off")
	# A creature works too.
	var m: Mob = a[2].spawn("woolhorn", Vector3(6.5, y + 0.01, 6.5))
	c.update(0.2)
	c.settle()
	check(w.get_block(7, y, 6) == Circuits.LAMP_ON, "an animal on the plate presses it")
	m.queue_free()
	a[2].remove_child(m)
	m.free()
	c.update(0.2)
	c.settle()
	# Buttons: on for a second.
	w.set_raw(10, y, 10, Circuits.BUTTON | ((4 << 1) << 16))
	w.set_block(11, y, 10, Circuits.LAMP)
	p.use_switch(Vector3i(10, y, 10))
	c.settle()
	check(w.get_block(11, y, 10) == Circuits.LAMP_ON, "pressing a button powers the lamp")
	c.update(0.5)
	c.settle()
	check(w.get_block(11, y, 10) == Circuits.LAMP_ON, "still on after half a second")
	c.update(0.6)
	c.settle()
	check(w.get_block(11, y, 10) == Circuits.LAMP and ((w.get_raw(10, y, 10) >> 16) & 1) == 0, "the button springs back after a second")
	# Levers through use_switch.
	w.set_raw(10, y, 14, Circuits.LEVER | ((4 << 1) << 16))
	w.set_block(11, y, 14, Circuits.LAMP)
	p.use_switch(Vector3i(10, y, 14))
	c.settle()
	check(w.get_block(11, y, 14) == Circuits.LAMP_ON, "flipping a lever on lights the lamp")
	c.update(2.0)
	c.settle()
	check(w.get_block(11, y, 14) == Circuits.LAMP_ON, "a lever stays on")
	_free_arena(a)


func test_circuit_placing() -> void:
	var a := _circuit_arena(9184)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var y := w.surface_y(8, 8) + 1
	p.spawn_at(Vector3(8.5, y, 8.5))
	p.inventory.clear()
	p.inventory.set_slot(0, ItemStack.new("glowdust", 5))
	p.inventory.selected = 0
	p.pitch = -1.2
	p.yaw = 0.0
	p._update_interaction(0.05, {})
	check(p.target != null and p.target.normal == Vector3i.UP, "looking at the ground")
	check(p.place_trail() and Circuits.is_trail(w.get_block(p.target.block.x, y, p.target.block.z)), "Glowdust is laid on the ground as a trail")
	check(p.inventory.count_of("glowdust") == 4, "using one Glowdust")
	# Lever on a wall: facing away from the wall.
	var st := BlockShapes.place_state(BlockShapes.Shape.LEVER, Vector3(0, 0, -1), Vector3i(0, 0, 1), 0.5)
	check((st >> 1) == 2 and (st & 1) == 0, "a lever on a wall faces out of it, off")
	check(BlockShapes.place_state(BlockShapes.Shape.LEVER, Vector3(0, -1, 0), Vector3i.UP, 0.5) >> 1 == 4, "a lever on the floor stands up")
	check(BlockShapes.place_state(BlockShapes.Shape.PUSHER, Vector3(0, 0.9, -0.1), Vector3i.UP, 0.5) == 4, "a Pusher faces where you look (up)")
	# Shapes face the right way.
	var bx: Array = BlockShapes.boxes(BlockShapes.Shape.PUSHER, 1 | 8, 0)
	check(bx.size() == 1 and is_equal_approx(bx[0].position.x, 0.0) and is_equal_approx(bx[0].size.x, 0.75), "a pushed-out east Pusher is the back 3/4 of its cell")
	var hd: Array = BlockShapes.boxes(BlockShapes.Shape.PUSHER_HEAD, 1, 0)
	check(is_equal_approx(hd[0].position.x, 0.75), "its head plate is on the east side")
	_free_arena(a)


## Phase 19: the shared right-click rules used for joiners on the host.
func test_companions_shared() -> void:
	MobRegistry.init()
	var a := _mob_arena(9190)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.01, 8.5))
	p.player_name = "Asim"
	var holder := RemotePlayer.new()
	holder.player_name = "Bilal"
	w.get_parent().add_child(holder)
	holder.add_to_group("player")
	var g: Mob = sp.spawn("galloper", Vector3(8.5, sy + 1.01, 5.5))
	var r := Companions.use(holder, g, "", false)
	check(r.done and not r.mount and r.notice != "", "a wild Galloper: an empty hand only gets a hint")
	r = Companions.use(holder, g, "apple", true)
	check(r.done and not r.consume and g.is_tamed(), "a creative apple always tames, and is not used up")
	check(g.tamer == "Bilal", "the joiner's name is kept as the owner")
	r = Companions.use(p, g, "saddle", false)
	check(r.done and not g.saddled and r.notice.contains("belongs to"), "someone else cannot saddle another player's Galloper")
	r = Companions.use(holder, g, "saddle", false)
	check(r.done and r.consume and g.saddled, "the owner saddles it, and the saddle is used up")
	r = Companions.use(holder, g, "", false)
	check(r.done and r.mount, "then the owner gets on")
	var d: Mob = sp.spawn("duskpaw", Vector3(10.5, sy + 1.01, 8.5))
	r = Companions.use(p, d, "bone", true)
	check(r.done and d.is_owned_by(p), "a Duskpaw tamed by the player belongs to the player")
	r = Companions.use(p, d, "", false)
	check(r.done and d.sitting, "empty hand: it sits")
	r = Companions.use(holder, d, "", false)
	check(r.done and d.sitting and r.notice.contains("belongs to"), "a joiner cannot order someone else's pet around")
	holder.remove_from_group("player")
	holder.free()
	_free_arena(a)


# ------------------------------------------------------------ Phase 20: the sea

## A stone tank of still water: x 0..15, z 0..15, y 5..12 (floor y 4).
func _sea_tank(w: VoxelWorld) -> void:
	var stone := BlockRegistry.id_of("stone")
	for z in range(-1, 17):
		for x in range(-1, 17):
			var edge := x < 0 or z < 0 or x > 15 or z > 15
			for y in range(5, 13):
				w.set_block(x, y, z, stone if edge else BlockRegistry.WATER)
	w.set_block(-1, 4, -1, stone)


func test_sea_items() -> void:
	for k in ["brinegrass", "tidewrack", "glowpolyp"]:
		var d := BlockRegistry.get_by_key(k)
		check(d != null and d.wet and d.render == BlockDef.Render.CROSS and BlockRegistry.is_watery(d.id), "%s is a sea plant that counts as water" % k)
	check(BlockRegistry.get_by_key("glowpolyp").light > 0, "Glowpolyps glow")
	check(BlockRegistry.get_by_key("driftlamp").light == 15, "a Driftlamp gives full light")
	check(not BlockRegistry.is_watery(BlockRegistry.id_of("tall_grass")), "land plants are not water")
	check(not FluidSim.can_replace(BlockRegistry.id_of("brinegrass")), "flowing water does not wash sea plants away")
	Recipes.init()
	var outs := {}
	for r in Recipes.recipes:
		outs[r.output] = true
	for k in ["tide_helm", "swimfins", "driftlamp"]:
		check(outs.has(k), "%s can be crafted" % k)
	check(Recipes.smelt_result("tidewrack") == "roasted_tidewrack" and ItemRegistry.get_item("roasted_tidewrack").food > 0, "Tidewrack roasts into food")
	check(ItemRegistry.get_item("tide_helm").armor_slot == 0 and ItemRegistry.get_item("swimfins").armor_slot == 3, "Tide Helm is a helmet, Swimfins are boots")
	for k in ["drift_gel", "murk_scale"]:
		check(ItemRegistry.exists(k), "%s exists" % k)


func test_sea_plants() -> void:
	var a := _mob_arena(9200)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var drops: Node3D = a[3]
	_sea_tank(w)
	var grass := BlockRegistry.id_of("brinegrass")
	var wrack := BlockRegistry.id_of("tidewrack")
	# Placement rules.
	check(p.can_place_sea_plant(Vector3i(3, 5, 3), grass), "Brinegrass goes into still water on the floor")
	check(not p.can_place_sea_plant(Vector3i(3, 7, 3), grass), "but not floating in mid-water")
	check(not p.can_place_sea_plant(Vector3i(20, 5, 20), grass), "and not on dry land (no free water)")
	w.set_block(3, 5, 3, grass)
	# Standing in it you are in water; it is drawn as part of the water.
	p.body.position = Vector3(3.5, 5.0, 3.5)
	p.body._update_water()
	check(p.body.in_water and p.body.eye_in_water(0.1), "a body in Brinegrass is in water")
	# Breaking it leaves water.
	p.inventory.clear()
	check(p.break_block(Vector3i(3, 5, 3)) and w.get_block(3, 5, 3) == BlockRegistry.WATER, "breaking Brinegrass leaves water behind")
	# Tidewrack: a column; cutting it low frees the rest.
	for y in range(5, 10):
		w.set_block(6, y, 6, wrack)
	check(p.can_place_sea_plant(Vector3i(6, 10, 6), wrack), "Tidewrack grows on Tidewrack")
	var before := drops.get_child_count()
	p.break_block(Vector3i(6, 6, 6))
	var all_water := true
	for y in range(6, 10):
		if w.get_block(6, y, 6) != BlockRegistry.WATER:
			all_water = false
	var got := 0
	for d in drops.get_children():
		if d is DroppedItem and d.stack.key == "tidewrack":
			got += d.stack.count
	check(all_water and w.get_block(6, 5, 6) == wrack, "cutting Tidewrack low frees the pieces above (water again)")
	check(got == 4 and drops.get_child_count() > before, "and drops every piece (%d)" % got)
	# The mesher treats sea plants as water: no water faces against them.
	w.set_block(9, 5, 9, grass)
	var pd := PackedInt32Array()
	pd.resize(18 * 18 * 18)
	for y in range(2, 14):
		for z in range(2, 14):
			for x in range(2, 14):
				pd[y * 324 + z * 18 + x] = BlockRegistry.WATER
	var mid := 9 * 18 * 18 + 9 * 18 + 9
	pd[mid] = grass
	var with_plant: Array = ChunkMesher.build(pd)
	pd[mid] = BlockRegistry.WATER
	var plain: Array = ChunkMesher.build(pd)
	check(_water_quads(plain) > 0 and _water_quads(with_plant) == _water_quads(plain), "no water walls drawn around a sea plant (%d vs %d)" % [_water_quads(with_plant), _water_quads(plain)])
	_free_arena(a)


func _water_quads(res: Array) -> int:
	# res[2] is the water surface (see ChunkMesher.build).
	if res.size() < 3 or res[2] == null:
		return 0
	var arrs = res[2]
	if arrs is Array and arrs.size() > 0 and arrs[0] is PackedVector3Array:
		return (arrs[0] as PackedVector3Array).size()
	return 0


func test_sea_gen() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var want := {"ocean": Vector2i(1 << 30, 0), "deep_ocean": Vector2i(1 << 30, 0), "warm_ocean": Vector2i(1 << 30, 0), "coral_reef": Vector2i(1 << 30, 0)}
	var found := 0
	for r in range(0, 4000, 48):
		for i in 16:
			var ang := i * TAU / 16.0
			var wx := int(cos(ang) * r)
			var wz := int(sin(ang) * r)
			var key := BiomeRegistry.get_biome(g.biome_at(wx, wz)).key
			if want.has(key) and want[key].x == 1 << 30:
				want[key] = Vector2i(wx, wz)
				found += 1
		if found == want.size():
			break
	var counts := {"brinegrass": 0, "tidewrack": 0, "glowpolyp": 0}
	var floating := 0
	var near_top := 0
	for key in want:
		var at: Vector2i = want[key]
		if at.x == 1 << 30:
			continue
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var cx := (at.x >> 4) + dx
				var cz := (at.y >> 4) + dz
				var b: PackedInt32Array = g.generate_column(cx, cz)[0]
				for i in b.size():
					var k := BlockRegistry.get_def(b[i] & 0xFFFF).key
					if counts.has(k):
						counts[k] += 1
						var y := i >> 8
						var below := BlockRegistry.get_def(b[i - 256] & 0xFFFF)
						if not (below.solid or below.key == "tidewrack") and y > 1:
							floating += 1
						if y + 1 < VC.WORLD_HEIGHT and b[i + 256] != BlockRegistry.WATER and not BlockRegistry.is_watery(b[i + 256]):
							near_top += 1
	print("      sea biomes found: %s, plants %s" % [str(want), str(counts)])
	check(found >= 3, "oceans, deep oceans and reefs found near spawn (%d kinds)" % found)
	check(counts["brinegrass"] > 50, "Brinegrass meadows on the sea floor (%d)" % counts["brinegrass"])
	check(counts["tidewrack"] > 30, "Tidewrack columns in open sea (%d)" % counts["tidewrack"])
	check(counts["glowpolyp"] > 5 or want["coral_reef"].x == 1 << 30 and want["warm_ocean"].x == 1 << 30, "Glowpolyps on warm reefs (%d)" % counts["glowpolyp"])
	check(near_top == 0, "sea plants stay under the surface (%d poke out)" % near_top)
	check(floating < 10, "sea plants stand on the floor (%d floating, caves can undercut a few)" % floating)


func test_sea_creatures() -> void:
	MobRegistry.init()
	for k in ["silverfin", "driftbell", "murkfang"]:
		var d := MobRegistry.get_def(k)
		check(d != null and d.aquatic, "%s lives in the sea" % k)
	var a := _mob_arena(9201)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	_sea_tank(w)
	# A fish swims about inside the water and never drowns.
	var f: Mob = sp.spawn("silverfin", Vector3(8.5, 8.0, 8.5))
	var lowest := 99.0
	var highest := -99.0
	var start := f.body.position
	var far := 0.0
	for i in 400:
		f.update(0.05)
		lowest = minf(lowest, f.body.position.y)
		highest = maxf(highest, f.body.position.y)
		far = maxf(far, f.body.position.distance_to(start))
	check(not f.vitals.dead and f.vitals.air >= Vitals.MAX_AIR - 0.01, "a Silverfin breathes water (air %.1f)" % f.vitals.air)
	check(far > 1.0, "and swims around (%.1f blocks)" % far)
	check(highest + f.def.height < 13.2 and lowest >= 4.99, "staying inside the water (y %.1f..%.1f)" % [lowest, highest])
	# Out of water it chokes.
	var g: Mob = sp.spawn("silverfin", Vector3(30.5, 5.01, 30.5))
	for i in 600:
		g.update(0.05)
	check(g.vitals.dead or g.vitals.health < g.def.max_health, "a fish on land runs out of air and gets hurt (%d hp)" % g.vitals.health)
	# A fish darts away from a close swimmer.
	var h: Mob = sp.spawn("silverfin", Vector3(5.5, 8.0, 5.5))
	p.spawn_at(Vector3(4.5, 7.5, 5.5))
	var d0 := h.body.position.distance_to(p.body.position)
	for i in 30:
		h.update(0.05)
	check(h.body.position.distance_to(p.body.position) > d0 + 0.5, "fish swim away from you (%.1f -> %.1f)" % [d0, h.body.position.distance_to(p.body.position)])
	# Murkfang hunts a swimmer.
	p.spawn_at(Vector3(3.5, 7.0, 3.5))
	p.body._update_water()
	var m: Mob = sp.spawn("murkfang", Vector3(12.5, 7.0, 12.5))
	var hp := p.vitals.health
	for i in 200:
		p.body._update_water()
		p.vitals.invuln = 0.0
		m.update(0.05)
		if p.vitals.health < hp:
			break
	check(p.vitals.health < hp, "a Murkfang swims up and bites a swimmer (%d -> %d)" % [hp, p.vitals.health])
	# ...but not someone on dry land.
	p.vitals.health = p.vitals.max_health
	p.spawn_at(Vector3(24.5, 5.01, 3.5))
	p.body._update_water()
	m.body.position = Vector3(14.0, 6.0, 4.0)
	m.target = null
	hp = p.vitals.health
	for i in 100:
		p.vitals.invuln = 0.0
		m.update(0.05)
	check(p.vitals.health == hp and m.body.in_water, "it stays in the water and leaves people on land alone")
	# Driftbell stings whoever touches it, and slows them.
	var bell: Mob = sp.spawn("driftbell", Vector3(10.5, 6.0, 3.5))
	p.vitals.health = p.vitals.max_health
	p.vitals.invuln = 0.0
	p.spawn_at(Vector3(10.5, 6.0, 3.6))
	for i in 3:
		bell.body.position = Vector3(10.5, 6.0, 3.5)
		bell.update(0.05)
	check(p.vitals.health < p.vitals.max_health and p.vitals.has_effect("slowness"), "touching a Driftbell stings and slows you")
	# Drops.
	var drop_keys := []
	for k in ["silverfin", "driftbell", "murkfang"]:
		for e in MobRegistry.get_def(k).drops:
			drop_keys.append(e[0])
	check("silverfin" in drop_keys and "drift_gel" in drop_keys and "murk_scale" in drop_keys, "they drop Silverfin, Drift Gel and Murk Scales")
	_free_arena(a)


func test_sea_spawning() -> void:
	MobRegistry.init()
	var a := _mob_arena(9202)
	var w: VoxelWorld = a[0]
	var sp: MobSpawner = a[2]
	var sea := {}
	for i in 60:
		var d := sp.pick_def("sea")
		sea[d.key] = true
	check(sea.has("silverfin") and sea.has("driftbell") and not sea.has("murkfang"), "open water: fish and Driftbells")
	check(sp.pick_def("deep_sea").key == "murkfang", "deep water: Murkfangs")
	# Sea creatures have their own cap and do not use up the land animal cap.
	sp.spawn("silverfin", Vector3(8.5, 8, 8.5))
	check(sp.count(false) == 0 and sp.count_sea() == 1, "sea creatures are counted apart from land animals")
	_free_arena(a)


func test_sea_gear() -> void:
	var a := _mob_arena(9203)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	_sea_tank(w)
	p.inventory.clear()
	p.inventory.set_armor(0, ItemStack.new("tide_helm", 1))
	p._on_inventory_changed()
	check(is_equal_approx(p.vitals.air_drain, 1.0 / 3.0) and p.underwater_sight() > 30.0, "a Tide Helm makes air last three times as long and clears the view")
	p.spawn_at(Vector3(8.5, 6.0, 8.5))
	for i in 60:
		p.vitals.update(0.1, p.body, p._eye)
	check(absf(p.vitals.air - (Vitals.MAX_AIR - 2.0)) < 0.2, "6 s under water uses 2 s of air (%.1f left)" % p.vitals.air)
	p.inventory.set_armor(0, null)
	p._on_inventory_changed()
	check(p.vitals.air_drain == 1.0 and p.underwater_sight() < 20.0, "without it, normal air and a short view")
	check(p.head_under_water(), "the camera knows it is under water")
	# Swimfins: faster swimming.
	var speed_plain := _swim_speed(p)
	p.inventory.set_armor(3, ItemStack.new("swimfins", 1))
	p._on_inventory_changed()
	var speed_fins := _swim_speed(p)
	check(speed_fins > speed_plain * 1.4, "Swimfins swim faster (%.1f vs %.1f blocks/s)" % [speed_fins, speed_plain])
	_free_arena(a)


func _swim_speed(p: Player) -> float:
	p.spawn_at(Vector3(2.5, 7.0, 8.5))
	p.yaw = -PI / 2.0  # face +x
	var x0 := p.body.position.x
	for i in 40:
		p.simulate(0.05, {"move": Vector2(0, 1)})
	return absf(p.body.position.x - x0) / 2.0


# ------------------------------------------------------------ Phase 21: more circuit parts

func _tick_circuits(c: Circuits, seconds: float) -> void:
	var t := 0.0
	while t < seconds - 0.0001:
		c.update(0.05)
		c.settle()
		t += 0.05


func test_relay_parts() -> void:
	Circuits.init_ids()
	for k in ["glowdust_relay", "glowdust_relay_on", "glowdust_inverter", "glowdust_inverter_on", "clinging_pusher"]:
		check(BlockRegistry.get_by_key(k) != null, "%s exists" % k)
	check(Circuits.is_diode(Circuits.RELAY) and Circuits.is_diode(Circuits.INVERTER_ON) and Circuits.is_pusher(Circuits.CLING), "the new parts are circuit parts")
	check(Circuits.is_conductor(BlockRegistry.id_of("stone")) and not Circuits.is_conductor(BlockRegistry.id_of("glass")) and not Circuits.is_conductor(Circuits.LAMP), "stone carries power, glass and lamps do not")
	Recipes.init()
	var outs := {}
	for r in Recipes.recipes:
		outs[r.output] = true
	for k in ["glowdust_relay", "glowdust_inverter", "clinging_pusher"]:
		check(outs.has(k), "%s can be crafted" % k)
	# The relay's nub points where its output goes.
	var east: Array = BlockShapes.boxes(BlockShapes.Shape.RELAY, 1)
	var north: Array = BlockShapes.boxes(BlockShapes.Shape.RELAY, 0)
	check((east[1] as AABB).position.x > 0.7 and (north[1] as AABB).position.z < 0.3, "the relay's nub shows its output side")
	var slow: Array = BlockShapes.boxes(BlockShapes.Shape.RELAY, 3 << 2)
	check((slow[2] as AABB).position.z > (north[2] as AABB).position.z + 0.3, "its pin moves back with more delay")
	check(BlockShapes.place_state(BlockShapes.Shape.RELAY, Vector3(1, -0.3, 0.1), Vector3i.UP, 0.5) == 1, "placed facing where you look")


func test_relay() -> void:
	var a := _circuit_arena(9210)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var c: Circuits = w.circuits
	var y := w.surface_y(8, 8) + 1
	# Lever at x=-1, trail x=0..13 (power 15 down to 2), relay at x=14 facing east,
	# 15 more trail behind it, a lamp at the end.
	w.set_raw(-1, y, 4, Circuits.LEVER | ((4 << 1) << 16))
	for x in range(0, 14):
		w.set_block(x, y, 4, Circuits.TRAIL)
	w.set_raw(14, y, 4, Circuits.RELAY | (1 << 16))
	for x in range(15, 30):
		w.set_block(x, y, 4, Circuits.TRAIL)
	w.set_block(30, y, 4, Circuits.LAMP)
	_tick_circuits(c, 0.3)
	check(w.get_block(30, y, 4) == Circuits.LAMP and w.get_block(14, y, 4) == Circuits.RELAY, "everything dark at first")
	w.set_raw(-1, y, 4, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(w.get_block(14, y, 4) == Circuits.RELAY, "the relay waits its delay before switching on")
	_tick_circuits(c, 0.15)
	check(w.get_block(14, y, 4) == Circuits.RELAY_ON, "then it switches on (0.1 s)")
	check(Circuits.trail_power(w.get_raw(15, y, 4)) == 15 and w.get_block(30, y, 4) == Circuits.LAMP_ON, "and sends full power on: the lamp 30 blocks away lights")
	w.set_raw(-1, y, 4, Circuits.LEVER | ((4 << 1) << 16))
	_tick_circuits(c, 0.2)
	check(w.get_block(14, y, 4) == Circuits.RELAY and w.get_block(30, y, 4) == Circuits.LAMP, "lever off: the relay and lamp go off")
	# One way only: power in front does not run backwards.
	var y2 := y
	w.set_raw(2, y2, 10, Circuits.RELAY | (1 << 16))
	w.set_block(1, y2, 10, Circuits.LAMP)
	w.set_block(3, y2, 10, Circuits.GLOW_BLOCK)
	_tick_circuits(c, 0.3)
	check(w.get_block(2, y2, 10) == Circuits.RELAY and w.get_block(1, y2, 10) == Circuits.LAMP, "power does not go backwards through a relay")
	# Right-click adds delay: 4 steps = 0.4 s.
	for i in 3:
		p.use_switch(Vector3i(14, y, 4))
	check(((w.get_raw(14, y, 4) >> 18) & 3) == 3, "three right-clicks set the longest delay")
	w.set_raw(-1, y, 4, Circuits.LEVER | (((4 << 1) | 1) << 16))
	_tick_circuits(c, 0.3)
	check(w.get_block(14, y, 4) == Circuits.RELAY, "with 0.4 s delay it is still off after 0.3 s")
	_tick_circuits(c, 0.15)
	check(w.get_block(14, y, 4) == Circuits.RELAY_ON, "and on after 0.45 s")
	p.use_switch(Vector3i(14, y, 4))
	check(((w.get_raw(14, y, 4) >> 18) & 3) == 0 and w.get_block(14, y, 4) == Circuits.RELAY_ON, "a fourth click wraps back to the shortest delay")
	_free_arena(a)


func test_inverter() -> void:
	var a := _circuit_arena(9211)
	var w: VoxelWorld = a[0]
	var c: Circuits = w.circuits
	var y := w.surface_y(8, 8) + 1
	w.set_raw(0, y, 4, Circuits.LEVER | ((4 << 1) << 16))
	w.set_raw(1, y, 4, Circuits.INVERTER | (1 << 16))
	w.set_block(2, y, 4, Circuits.LAMP)
	_tick_circuits(c, 0.2)
	check(w.get_block(1, y, 4) == Circuits.INVERTER_ON and w.get_block(2, y, 4) == Circuits.LAMP_ON, "no input: the inverter is on and lights the lamp")
	w.set_raw(0, y, 4, Circuits.LEVER | (((4 << 1) | 1) << 16))
	_tick_circuits(c, 0.2)
	check(w.get_block(1, y, 4) == Circuits.INVERTER and w.get_block(2, y, 4) == Circuits.LAMP, "lever on: the inverter turns off, lamp out")
	# A clock: an inverter feeding itself through a trail loop blinks.
	var y2 := y
	w.set_raw(10, y2, 10, Circuits.INVERTER | (1 << 16))
	for p in [Vector3i(11, y2, 10), Vector3i(11, y2, 11), Vector3i(10, y2, 11), Vector3i(9, y2, 11), Vector3i(9, y2, 10)]:
		w.set_block(p.x, p.y, p.z, Circuits.TRAIL)
	var changes := 0
	var last := w.get_block(10, y2, 10)
	for i in 40:
		_tick_circuits(c, 0.05)
		var now := w.get_block(10, y2, 10)
		if now != last:
			changes += 1
			last = now
	check(changes >= 4, "an inverter wired back into itself blinks (%d changes in 2 s)" % changes)
	_free_arena(a)


func test_power_through_blocks() -> void:
	var a := _circuit_arena(9212)
	var w: VoxelWorld = a[0]
	var c: Circuits = w.circuits
	var y := w.surface_y(8, 8) + 1
	var stone := BlockRegistry.id_of("stone")
	# 1. A lever on top of a stone block lights a lamp on the stone's side.
	w.set_block(2, y, 2, stone)
	w.set_raw(2, y + 1, 2, Circuits.LEVER | ((4 << 1) << 16))
	w.set_block(3, y, 2, Circuits.LAMP)
	c.settle()
	check(w.get_block(3, y, 2) == Circuits.LAMP, "lamp beside the stone starts dark")
	w.set_raw(2, y + 1, 2, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(w.get_block(3, y, 2) == Circuits.LAMP_ON, "a lever on a stone block powers the lamp beside the block")
	# 2. A trail running into a stone block powers what is behind it.
	w.set_block(6, y, 6, Circuits.GLOW_BLOCK)
	w.set_block(7, y, 6, Circuits.TRAIL)
	w.set_block(8, y, 6, Circuits.TRAIL)
	w.set_block(9, y, 6, stone)
	w.set_block(10, y, 6, Circuits.LAMP)
	c.settle()
	check(w.get_block(10, y, 6) == Circuits.LAMP_ON, "a trail ending at a stone block powers the lamp behind it")
	# ...but a trail running past it does not.
	w.set_block(6, y, 12, Circuits.GLOW_BLOCK)
	for x in range(7, 12):
		w.set_block(x, y, 12, Circuits.TRAIL)
	w.set_block(9, y, 13, stone)
	w.set_block(9, y, 14, Circuits.LAMP)
	c.settle()
	check(w.get_block(9, y, 14) == Circuits.LAMP, "a trail running past a block does not power through it")
	# 3. A relay pointing into a block powers it strongly: the trail beyond gets full power.
	w.set_block(0, y, 20, Circuits.GLOW_BLOCK)
	w.set_raw(1, y, 20, Circuits.RELAY | (1 << 16))
	w.set_block(2, y, 20, stone)
	for x in range(3, 6):
		w.set_block(x, y, 20, Circuits.TRAIL)
	_tick_circuits(c, 0.2)
	check(Circuits.trail_power(w.get_raw(3, y, 20)) == 15, "a relay powers a block, and the block powers the trail after it (15)")
	# Glass does not carry power.
	w.set_block(2, y, 24, BlockRegistry.id_of("glass"))
	w.set_raw(2, y + 1, 24, Circuits.LEVER | (((4 << 1) | 1) << 16))
	w.set_block(3, y, 24, Circuits.LAMP)
	c.settle()
	check(w.get_block(3, y, 24) == Circuits.LAMP, "glass does not carry power")
	_free_arena(a)


func test_clinging_pusher() -> void:
	var a := _circuit_arena(9213)
	var w: VoxelWorld = a[0]
	var c: Circuits = w.circuits
	var y := w.surface_y(8, 8) + 1
	var planks := BlockRegistry.id_of("oak_planks")
	# Clinging Pusher facing east (DIRS6 1) at x=2, planks at x=3, lever at x=1.
	w.set_raw(2, y, 4, Circuits.CLING | (1 << 16))
	w.set_block(3, y, 4, planks)
	w.set_raw(1, y, 4, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	w.set_raw(1, y, 4, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(w.get_block(3, y, 4) == Circuits.HEAD and w.get_block(4, y, 4) == planks, "a Clinging Pusher pushes like a Pusher")
	w.set_raw(1, y, 4, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(w.get_block(3, y, 4) == planks and w.get_block(4, y, 4) == 0 and w.get_block(2, y, 4) == Circuits.CLING, "and pulls the block back when the power goes")
	check(c.pulls == 1, "one pull counted")
	# It will not pull a chest.
	w.set_block(3, y, 4, 0)
	w.set_block(4, y, 4, BlockRegistry.id_of("chest"))
	w.set_raw(1, y, 4, Circuits.LEVER | (((4 << 1) | 1) << 16))
	c.settle()
	check(w.get_block(3, y, 4) == Circuits.HEAD, "pushed out against nothing")
	w.set_raw(1, y, 4, Circuits.LEVER | ((4 << 1) << 16))
	c.settle()
	check(w.get_block(4, y, 4) == BlockRegistry.id_of("chest") and w.get_block(3, y, 4) == 0, "a chest stays where it is")
	_free_arena(a)


# ------------------------------------------------------------ Phase 22: ruins and treasure hunts

func test_treasure_items() -> void:
	check(ItemRegistry.exists("treasure_map") and ItemRegistry.get_item("treasure_map").max_stack == 1, "a Treasure Map exists (one per slot)")
	Recipes.init()
	var outs := {}
	for r in Recipes.recipes:
		outs[r.output] = true
	check(outs.has("treasure_map"), "a Treasure Map can be made (Map, Emerald, Compass)")
	var sells := false
	for pr in Trading.PROFESSIONS:
		for t in pr["trades"]:
			if t[2] == "treasure_map":
				sells = true
	check(sells, "Scholars sell Treasure Maps")
	for kind in [OverworldGen.LOOT_DUNGEON, OverworldGen.LOOT_SHIPWRECK, OverworldGen.LOOT_RUIN, OverworldGen.LOOT_TREASURE]:
		var ok := true
		for e in Loot.table_for(kind):
			if not ItemRegistry.exists(e[0]):
				ok = false
				print("      missing loot item ", e[0])
		check(ok, "every item in loot table %d exists" % kind)
	check(OverworldGen.loot_kind(BlockRegistry.id_of("chest") | OverworldGen.loot_raw(OverworldGen.LOOT_TREASURE)) == OverworldGen.LOOT_TREASURE and Loot.has_loot(OverworldGen.loot_raw(2)), "a chest's loot kind is kept in its state bits")
	# Shipwreck chests always hold a map; treasure chests are rich.
	var maps := 0
	var em_treasure := 0
	var em_dungeon := 0
	for i in 20:
		var c := Chest.new()
		Loot.fill(c, 1000 + i, OverworldGen.LOOT_SHIPWRECK)
		for st in c.slots:
			if st != null and st.key == "treasure_map":
				maps += 1
		var t := Chest.new()
		Loot.fill(t, 2000 + i, OverworldGen.LOOT_TREASURE)
		var d := Chest.new()
		Loot.fill(d, 2000 + i, OverworldGen.LOOT_DUNGEON)
		for st in t.slots:
			if st != null and st.key == "emerald":
				em_treasure += st.count
		for st in d.slots:
			if st != null and st.key == "emerald":
				em_dungeon += st.count
	check(maps >= 20, "every shipwreck chest has a Treasure Map (%d of 20)" % maps)
	check(em_treasure > em_dungeon * 3, "buried treasure holds far more emeralds than dungeons (%d vs %d)" % [em_treasure, em_dungeon])
	# Opening a shipwreck chest in the world fills it from its own table.
	var bw := RawMapWorld.new()
	var pos := Vector3i(3, 40, 3)
	var chest_id := BlockRegistry.id_of("chest")
	bw.blocks[pos] = chest_id | OverworldGen.loot_raw(OverworldGen.LOOT_SHIPWRECK)
	var cm := ChestManager.new()
	cm.setup(bw, null)
	var got := cm.get_chest(pos)
	var maps_in := 0
	for st in got.slots:
		if st != null and st.key == "treasure_map":
			maps_in += st.count
	check(maps_in == 1 and bw.blocks[pos] == chest_id, "a shipwreck chest opens with its map, and the loot mark goes")


func _count_ids(blocks: PackedInt32Array) -> Dictionary:
	var out := {}
	for v in blocks:
		var k := BlockRegistry.get_def(v & 0xFFFF).key
		out[k] = int(out.get(k, 0)) + 1
	return out


func test_shipwreck_build() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var chest_id := BlockRegistry.id_of("chest")
	var with_two := 0
	for seed_i in 12:
		var blocks := PackedInt32Array()
		blocks.resize(16 * 16 * VC.WORLD_HEIGHT)
		for i in blocks.size():
			var y := i >> 8
			blocks[i] = BlockRegistry.id_of("sand") if y <= 40 else (BlockRegistry.WATER if y <= 63 else 0)
		var rng := RandomNumberGenerator.new()
		rng.seed = 500 + seed_i
		g._shipwreck(blocks, 40, rng)
		var chests := 0
		var kinds_ok := true
		for v in blocks:
			if (v & 0xFFFF) == chest_id:
				chests += 1
				if OverworldGen.loot_kind(v) != OverworldGen.LOOT_SHIPWRECK or not Loot.has_loot(v):
					kinds_ok = false
		var c := _count_ids(blocks)
		var planks := int(c.get("oak_planks", 0)) + int(c.get("spruce_planks", 0))
		if seed_i == 0:
			check(planks > 40 and chests >= 1 and kinds_ok, "a shipwreck: a plank hull (%d planks) with a shipwreck chest" % planks)
			check(int(c.get("air", 0)) == 16 * 16 * (VC.WORLD_HEIGHT - 64), "it stays flooded (no air pockets under water)")
		if chests == 2:
			with_two += 1
		if chests < 1 or not kinds_ok:
			check(false, "shipwreck %d has a chest" % seed_i)
	check(with_two >= 2, "some wrecks have a second chest (%d of 12)" % with_two)


func test_shipwrecks_in_world() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var chest_id := BlockRegistry.id_of("chest")
	var tried := 0
	var wrecks := 0
	for cz in range(-40, 41):
		for cx in range(-40, 41):
			if tried >= 6:
				break
			var wx := cx * 16 + 8
			var wz := cz * 16 + 8
			var b := BiomeRegistry.get_biome(g.biome_at(wx, wz))
			if b == null or b.category != "water" or g.surface_height(wx, wz) >= OverworldGen.SEA - 5:
				continue
			if g._rng(cx, cz, 5).randf() >= OverworldGen.SHIPWRECK_CHANCE or not g.village_for_chunk(cx, cz).is_empty():
				continue
			tried += 1
			var blocks: PackedInt32Array = g.generate_column(cx, cz)[0]
			for v in blocks:
				if (v & 0xFFFF) == chest_id and OverworldGen.loot_kind(v) == OverworldGen.LOOT_SHIPWRECK:
					wrecks += 1
					break
	print("      shipwreck chunks checked: %d, with a wreck chest: %d" % [tried, wrecks])
	check(tried >= 3 and wrecks >= tried - 1, "deep sea chunks picked for wrecks really have them (%d of %d)" % [wrecks, tried])


func test_buried_treasure() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var at := g.nearest_treasure(0, 0)
	check(at != Vector3i.MAX, "there is buried treasure near spawn (%s)" % str(at))
	if at == Vector3i.MAX:
		return
	check(Vector2(at.x, at.z).length() < 8 * 16 * 3, "within a few hundred blocks (%.0f)" % Vector2(at.x, at.z).length())
	var cx := at.x >> 4
	var cz := at.z >> 4
	check(g.is_treasure_chunk(cx, cz), "the map's chunk is a treasure chunk")
	var blocks: PackedInt32Array = g.generate_column(cx, cz)[0]
	var raw: int = blocks[(at.x & 15) | ((at.z & 15) << 4) | (at.y << 8)]
	check((raw & 0xFFFF) == BlockRegistry.id_of("chest") and OverworldGen.loot_kind(raw) == OverworldGen.LOOT_TREASURE, "a treasure chest is buried there (raw %d at y %d)" % [raw, at.y])
	var above := BlockRegistry.get_def(blocks[(at.x & 15) | ((at.z & 15) << 4) | ((at.y + 1) << 8)] & 0xFFFF)
	check(above.solid or BlockRegistry.is_watery(above.id), "it is buried, not lying in the open (%s above)" % above.key)
	# Nearest really is the nearest of the cells around.
	var far := g.nearest_treasure(at.x + 2000, at.z)
	check(far != at, "a different place finds a different treasure")
	check(g.nearest_treasure(at.x + 3, at.z - 2) == at, "standing next to it finds the same one")
	# Same seed, same places.
	check(OverworldGen.new(4242, GenSettings.new()).nearest_treasure(0, 0) == at, "treasure places come from the seed")
	var gs := GenSettings.new()
	gs.structures = false
	check(OverworldGen.new(4242, gs).nearest_treasure(0, 0) == Vector3i.MAX, "no treasure when structures are off")


func test_treasure_map_use() -> void:
	var a := _mob_arena(9220)
	var p: Player = a[1]
	var msgs := []
	p.notice.connect(func(t): msgs.append(t))
	var g := OverworldGen.new(4242, GenSettings.new())
	var at := p.read_treasure_map(g)
	var wp := {}
	for w2 in p.waypoints:
		if w2["name"] == "Treasure":
			wp = w2
	check(at != Vector3i.MAX and not wp.is_empty(), "reading a Treasure Map adds a Treasure waypoint")
	if not wp.is_empty():
		check(absf(float(wp["pos"][0]) - (at.x + 0.5)) < 0.2 and absf(float(wp["pos"][2]) - (at.z + 0.5)) < 0.2, "at the buried chest")
	check(msgs.size() > 0 and String(msgs[-1]).contains("blocks"), "and says how far and which way (%s)" % (msgs[-1] if msgs.size() > 0 else ""))
	check(Player.compass_word(Vector2(0, -10)) == "north" and Player.compass_word(Vector2(10, 10)) == "south-east", "directions read right")
	p.read_treasure_map(g)
	var n := 0
	for w2 in p.waypoints:
		if w2["name"] == "Treasure":
			n += 1
	check(n == 1, "reading it again does not add a second waypoint")
	_free_arena(a)


func test_ruin_chests() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var chest_id := BlockRegistry.id_of("chest")
	var with_chest := 0
	for seed_i in 20:
		var blocks := PackedInt32Array()
		blocks.resize(16 * 16 * VC.WORLD_HEIGHT)
		var rng := RandomNumberGenerator.new()
		rng.seed = 900 + seed_i
		g._ruin(blocks, 8, 70, 8, rng)
		for v in blocks:
			if (v & 0xFFFF) == chest_id and OverworldGen.loot_kind(v) == OverworldGen.LOOT_RUIN:
				with_chest += 1
				break
	check(with_chest >= 6 and with_chest <= 18, "most ruins hide an old chest (%d of 20)" % with_chest)


# ================================================================== Phase 23

func test_circuit_save() -> void:
	var a := _circuit_arena(9230)
	var w: VoxelWorld = a[0]
	var c: Circuits = w.circuits
	var y := w.surface_y(8, 8) + 1
	# Glowdust block -> Relay (0.4 s, facing east) -> lamp.
	w.set_raw(0, y, 4, Circuits.RELAY | ((1 | (3 << 2)) << 16))
	w.set_block(1, y, 4, Circuits.LAMP)
	_tick_circuits(c, 0.2)
	w.set_block(-1, y, 4, Circuits.GLOW_BLOCK)
	c.settle()
	_tick_circuits(c, 0.15)
	check(w.get_block(0, y, 4) == Circuits.RELAY, "the Relay is still counting its 0.4 s delay")
	# A pressed Button too.
	w.set_block(5, y - 1, 8, BlockRegistry.id_of("stone"))
	w.set_raw(5, y, 8, Circuits.BUTTON | ((4 << 1 | 1) << 16))
	c.settle()
	var d := c.to_data()
	var back = JSON.parse_string(JSON.stringify(d))
	check(back is Dictionary and back.timers.size() == 1 and back.buttons.size() == 1, "the waiting switch and the pressed Button are saved (%s)" % JSON.stringify(d))
	# Load into a fresh circuit runner, as after reopening the world.
	c.from_data({})
	c.from_data(back)
	_tick_circuits(c, 0.4)
	check(w.get_block(0, y, 4) == Circuits.RELAY_ON and w.get_block(1, y, 4) == Circuits.LAMP_ON, "after loading, the Relay switches on and lights the lamp")
	_tick_circuits(c, 1.6)
	check(((w.get_raw(5, y, 8) >> 16) & 1) == 0, "and the loaded Button pops back up")
	_free_arena(a)


func test_two_riders() -> void:
	MobRegistry.init()
	var a := _mob_arena(9231)
	var w: VoxelWorld = a[0]
	var p: Player = a[1]
	var sp: MobSpawner = a[2]
	var drops: Node3D = a[3]
	var p2 := Player.new()
	p2.setup(w, drops, "survival")
	root.add_child(p2)
	var sy := w.surface_y(8, 8)
	# --- A boat: the first in rows, the second sits behind.
	var b := Boat.new()
	root.add_child(b)
	b.setup(w, Vector3(8.5, sy + 1.0, 8.5), 0.0)
	p.spawn_at(Vector3(8.5, sy + 1.01, 10.5))
	p2.spawn_at(Vector3(9.5, sy + 1.01, 10.5))
	p.mount(b)
	p2.mount(b, 0 if b.rider == null else 1)
	check(b.rider == p and b.passenger == p2 and p2.ride_seat == 1, "two people fit in a boat: one rows, one sits behind")
	p2.simulate(0.05, {"move": Vector2.ZERO})
	var gap := b.seat_position(0).distance_to(p2.body.position)
	check(p2.body.position.distance_to(b.seat_position(1)) < 0.01 and gap > 0.4 and gap < 0.8, "the passenger sits just behind the rower (%.2f)" % gap)
	var bp := b.body.position
	p2.simulate(0.05, {"move": Vector2(0, 1)})
	check(b.body.position == bp, "the passenger cannot steer")
	p.yaw = 0.0
	for i in 20:
		p.simulate(0.05, {"move": Vector2(0, 1)})
		p2.simulate(0.05, {"move": Vector2.ZERO})
	check(b.body.position.distance_to(bp) > 0.3 and p2.body.position.distance_to(b.seat_position(1)) < 0.01, "the passenger moves with the boat (%.1f)" % b.body.position.distance_to(bp))
	p2.simulate(0.05, {"move": Vector2.ZERO, "sneak": true})
	check(p2.riding == null and b.passenger == null and p.riding == b, "Sneak gets the passenger out; the rower stays")
	p2.mount(b, 1)
	p.simulate(0.05, {"move": Vector2.ZERO, "sneak": true})
	b._process(0.05)
	check(p2.riding == null and b.passenger == null, "when the rower gets out, so does the passenger")
	b.queue_free()
	# --- A Galloper: its owner rides, anyone else may sit behind.
	var g: Mob = sp.spawn("galloper", Vector3(8.5, sy + 1.01, 4.5))
	g.try_tame(p, 0.0)
	g.saddled = true
	p.inventory.clear()
	p2.inventory.clear()
	p2.companion_use(g)
	check(p2.riding == null, "nobody can sit behind an empty saddle")
	p.companion_use(g)
	check(p.riding == g and g.rider == p, "the owner rides")
	p2.companion_use(g)
	check(p2.riding == g and g.passenger == p2 and p2.ride_seat == 1, "a friend sits behind the owner")
	var gs := g.body.position
	p.yaw = 0.0
	for i in 30:
		p.simulate(0.05, {"move": Vector2(0, 1)})
		p2.simulate(0.05, {"move": Vector2.ZERO})
	check(g.body.position.distance_to(gs) > 3.0 and p2.body.position.distance_to(g.seat_position(1)) < 0.01, "both ride along")
	g.hurt(1000, g.body.position)
	g.update(0.05)
	check(p.riding == null and p2.riding == null, "if the Galloper dies, both get off")
	p2.get_parent().remove_child(p2)
	p2.free()
	_free_arena(a)


func test_tide_blocks() -> void:
	for k in ["tidestone", "tidestone_bricks", "tide_lantern"]:
		check(BlockRegistry.id_of(k) > 0 and ItemRegistry.exists(k), "%s exists as a block and an item" % k)
	check(BlockRegistry.get_by_key("tide_lantern").light == 15, "a Tide Lantern gives full light")
	Recipes.init()
	var outs := {}
	for r in Recipes.recipes:
		outs[r.output] = true
	check(outs.has("tidestone_bricks") and outs.has("tide_lantern"), "Tidestone Bricks and Tide Lanterns can be made")


func test_tide_temple() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var list := g.temples_near(0, 0, 3000.0)
	check(list.size() >= 2, "Tide Temples exist in the seas of seed 4242 (%d within 3000 blocks)" % list.size())
	if list.is_empty():
		return
	var t: Vector3i = list[0]
	var cx := t.x >> 4
	var cz := t.z >> 4
	check(g.is_temple_chunk(cx, cz) and not g.is_treasure_chunk(cx, cz), "its chunk is a temple chunk (%s)" % str(t))
	check(t.y - 1 < OverworldGen.SEA - OverworldGen.TEMPLE_DEPTH, "it lies on a deep sea floor (floor %d)" % (t.y - 1))
	var blocks: PackedInt32Array = g.generate_column(cx, cz)[0]
	var at := func(x: int, y: int, z: int) -> int: return blocks[x | (z << 4) | (y << 8)]
	var base := t.y
	var chest: int = at.call(8, base + 1, 8)
	check((chest & 0xFFFF) == BlockRegistry.id_of("chest") and OverworldGen.loot_kind(chest) == OverworldGen.LOOT_TREASURE, "a chest of riches waits in the vault (raw %d)" % chest)
	check((at.call(8, base + 9, 8) & 0xFFFF) == BlockRegistry.id_of("tide_lantern") and base + 9 < OverworldGen.SEA, "a Tide Lantern crowns the roof, still under water")
	var bricks := 0
	for y in range(base, base + 10):
		for z in 16:
			for x in 16:
				var id: int = at.call(x, y, z) & 0xFFFF
				if id == BlockRegistry.id_of("tidestone_bricks") or id == BlockRegistry.id_of("tidestone"):
					bricks += 1
	check(bricks > 300, "it is built of Tidestone (%d blocks)" % bricks)
	check((at.call(8, base + 1, 2) & 0xFFFF) == BlockRegistry.WATER and (at.call(8, base + 3, 2) & 0xFFFF) != BlockRegistry.WATER, "a door in the wall, flooded")
	check((at.call(5, base + 2, 8) & 0xFFFF) == BlockRegistry.WATER, "the hall inside is full of water")
	check((at.call(8, base + 1, 10) & 0xFFFF) == BlockRegistry.WATER and (at.call(7, base + 1, 10) & 0xFFFF) == BlockRegistry.id_of("tidestone_bricks"), "the vault has one way in")
	var gs := GenSettings.new()
	gs.structures = false
	check(OverworldGen.new(4242, gs).temples_near(0, 0, 3000.0).is_empty(), "no temples when structures are off")


func test_sunken_ruins() -> void:
	var g := OverworldGen.new(4242, GenSettings.new())
	var found := 0
	var tried := 0
	for cz in range(-30, 31):
		for cx in range(-30, 31):
			if found >= 3:
				break
			var wx := cx * 16 + 8
			var wz := cz * 16 + 8
			var b := BiomeRegistry.get_biome(g.biome_at(wx, wz))
			if b == null or b.category != "water" or g.is_temple_chunk(cx, cz) or not g.village_for_chunk(cx, cz).is_empty():
				continue
			var rng := g._rng(cx, cz, 5)
			if g.is_treasure_chunk(cx, cz):
				continue
			var h := g.surface_height(wx, wz)
			var r1 := rng.randf()
			if h < OverworldGen.SEA - 5 and r1 < OverworldGen.SHIPWRECK_CHANCE:
				continue
			if not (h < OverworldGen.SEA - 3 and rng.randf() < OverworldGen.SUNKEN_RUIN_CHANCE):
				continue
			tried += 1
			var blocks: PackedInt32Array = g.generate_column(cx, cz)[0]
			for v in blocks:
				if (v & 0xFFFF) == BlockRegistry.id_of("tidestone_bricks"):
					found += 1
					break
	check(tried >= 2 and found == tried, "sea chunks picked for sunken ruins have Tidestone walls (%d of %d)" % [found, tried])


# ================================================================== Phase 24

func test_region_files() -> void:
	var st := _test_storage("__test_region")
	var g := TerrainGenerator.new(78)
	var cols := {}
	for cz in range(-2, 3):
		for cx in range(-2, 3):
			var col := g.generate(cx, cz)
			col[VC.index(3, 90, 3)] = BlockRegistry.id_of("bricks") | ((cx & 7) << 16)
			cols[Vector2i(cx, cz)] = col
			st.save_column(Vector2i(cx, cz), col)
	check(st.flush(), "25 columns written")
	var files := DirAccess.get_files_at(st.path.path_join(st.chunk_dir))
	check(files.size() == 4 and Array(files).all(func(f): return f.ends_with(".dwr")), "they sit in 4 region files, not 25 files (%s)" % ", ".join(files))
	var st2 := WorldStorage.new(st.folder)
	var same := true
	for c in cols:
		if st2.load_column(c) != cols[c]:
			same = false
	check(same, "a fresh reader gets every column back, state bits included")
	check(st2.has_column(Vector2i(-1, 2)) and not st2.has_column(Vector2i(40, 40)), "has_column knows what is saved")
	# Saving one column again keeps its neighbours.
	var c0: PackedInt32Array = cols[Vector2i(0, 0)].duplicate()
	c0[VC.index(1, 95, 1)] = BlockRegistry.id_of("glass")
	st2.save_column(Vector2i(0, 0), c0)
	st2.flush()
	var st3 := WorldStorage.new(st.folder)
	check(st3.load_column(Vector2i(0, 0)) == c0 and st3.load_column(Vector2i(1, 1)) == cols[Vector2i(1, 1)], "an update rewrites the region and keeps the rest")
	WorldStorage.delete_world("__test_region")


func test_region_migration() -> void:
	var st := _test_storage("__test_migrate")
	var g := TerrainGenerator.new(79)
	var col := g.generate(5, -3)
	col[VC.index(2, 80, 2)] = BlockRegistry.id_of("diamond_ore")
	# Write it the old way: one file for the column.
	DirAccess.make_dir_recursive_absolute(st.path.path_join(st.chunk_dir))
	var raw := col.to_byte_array()
	var payload := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out := PackedByteArray()
	out.append_array("DWC1".to_ascii_buffer())
	out.resize(12)
	out.encode_u32(4, payload.size())
	out.encode_u32(8, raw.size())
	out.append_array(payload)
	var f := FileAccess.open(st._chunk_path(Vector2i(5, -3)), FileAccess.WRITE)
	f.store_buffer(out)
	f.close()
	check(st.has_column(Vector2i(5, -3)) and st.load_column(Vector2i(5, -3)) == col, "an older save's column file is still read")
	st.flush()
	check(not FileAccess.file_exists(st._chunk_path(Vector2i(5, -3))) and FileAccess.file_exists(st._region_path(WorldStorage.region_of(Vector2i(5, -3)))), "and moves into its region file")
	check(WorldStorage.new(st.folder).load_column(Vector2i(5, -3)) == col, "nothing lost on the way")
	# A damaged region file: its columns regenerate, the game goes on.
	var rp := st._region_path(WorldStorage.region_of(Vector2i(5, -3)))
	var bad := FileAccess.open(rp, FileAccess.WRITE)
	bad.store_string("DWR1 broken broken broken")
	bad.close()
	var st2 := WorldStorage.new(st.folder)
	check(st2.load_column(Vector2i(5, -3)).is_empty() and FileAccess.file_exists(rp + ".corrupt"), "a damaged region file is set aside")
	WorldStorage.delete_world("__test_migrate")


# ================================================================== Phase 26

func test_bag_close_button() -> void:
	var a := _mob_arena(9260)
	var p: Player = a[1]
	var scr := InventoryScreen.new()
	root.add_child(scr)
	scr.setup(p)
	p.inventory.clear()
	p.inventory.add_item("oak_planks", 4)
	scr.open(InventoryScreen.Station.CRAFT)
	scr.grid[0] = ItemStack.new("oak_planks", 1)
	p.inventory.remove_item("oak_planks", 1)
	check(scr.visible and scr.close_button != null and scr.close_button.is_visible_in_tree(), "the bag has a close (X) button")
	check(scr.close_button.custom_minimum_size.x >= 44, "big enough for a finger")
	scr.close_button.pressed.emit()
	check(not scr.visible, "pressing it closes the bag")
	check(p.inventory.count_of("oak_planks") == 4, "items left on the crafting grid come back")
	scr.queue_free()
	_free_arena(a)


func test_player_hits() -> void:
	var a := _mob_arena(9261)
	var p: Player = a[1]
	var w: VoxelWorld = a[0]
	var sy := w.surface_y(8, 8)
	p.spawn_at(Vector3(8.5, sy + 1.01, 8.5))
	p.yaw = 0.0  # looking north (-Z)
	p.pitch = -0.1
	for old in root.get_tree().get_nodes_in_group("remote_players"):
		old.remove_from_group("remote_players")  # left by earlier network tests
	var rp := RemotePlayer.new()
	root.add_child(rp)
	rp.setup(2, "Friend")
	rp.global_position = Vector3(8.5, sy + 1.0, 6.5)
	check(rp.is_in_group("remote_players"), "other players can be aimed at")
	p.target = null
	check(p.player_in_sight() == rp, "the player in front is in sight")
	rp.flags = RemotePlayer.FLAG_DEAD
	check(p.player_in_sight() == null, "not when they are down")
	rp.flags = 0
	rp.global_position = Vector3(8.5, sy + 1.0, 1.5)
	check(p.player_in_sight() == null, "nor out of reach")
	p.inventory.clear()
	p.inventory.set_slot(0, ItemStack.new("diamond_sword", 1))
	p.inventory.selected = 0
	check(p.melee_damage() == ItemRegistry.get_item("diamond_sword").attack_damage, "a sword hits players as hard as creatures (%d)" % p.melee_damage())
	check(Vitals.death_message("player") != Vitals.death_message(""), "a death by another player has its own message")
	check(NetSession.is_private_address("192.168.1.4") and NetSession.is_private_address("100.72.3.1") and NetSession.is_private_address("10.0.0.2") and not NetSession.is_private_address("39.45.10.20"), "home and shared provider addresses are told apart from public ones")
	# Arrows: players' arrows pass through players when PvP is off.
	var arr := Arrow.new()
	root.add_child(arr)
	var fake := Node3D.new()
	fake.add_to_group("player")
	root.add_child(fake)
	check(arr.pvp_allows(p, fake), "PvP on (no game scene): a player's arrow can hit a player")
	check(arr.pvp_allows(null, fake) and arr.pvp_allows(p, rp), "creatures' arrows always can")
	arr.queue_free()
	root.remove_child(fake)
	fake.free()
	rp.queue_free()
	_free_arena(a)


class FakeHud:
	extends RefCounted
	var open := false
	func is_overlay_open() -> bool:
		return open


## Android TV: the remote can be controller 0, so a PlayStation/Xbox pad is
## another device. Every binding must answer any device, and in a world the
## on-screen pointer only takes the pad while a screen is open.
func test_tv_controller() -> void:
	InputSetup.ensure_actions()
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.pressed = true
	a.device = 3
	check(a.is_action_pressed("jump"), "a second controller's A jumps")
	var m := InputEventJoypadMotion.new()
	m.axis = JOY_AXIS_LEFT_Y
	m.axis_value = -1.0
	m.device = 2
	check(m.is_action("move_forward"), "a second controller's stick walks")
	var t := InputEventJoypadMotion.new()
	t.axis = JOY_AXIS_TRIGGER_RIGHT
	t.axis_value = 1.0
	t.device = 1
	check(t.is_action("attack"), "a second controller's R2 attacks")
	var k := InputEventKey.new()
	k.physical_keycode = KEY_UP
	k.pressed = true
	k.device = 5
	check(k.is_action_pressed("move_forward"), "a remote's arrow key from another device walks")
	var gc := GamepadCursor.new()
	root.add_child(gc)
	var hud := FakeHud.new()
	gc.test_hud = hud
	gc._input(a)
	check(gc.pad_device == 3, "the pointer follows the controller in use")
	check(not gc.active(), "in play the pad is not a pointer, even if the mouse is not captured")
	hud.open = true
	check(gc.active(), "with the bag or pause menu open the pad moves the pointer")
	gc.queue_free()


# ================================================================== Phase 27: join codes

func test_relay_codes() -> void:
	check(RelayLink.looks_like_code("k7q2mx") and RelayLink.looks_like_code(" K7Q-2MX "), "join codes are read in any case, with a dash or spaces")
	check(not RelayLink.looks_like_code("192.168.1.20") and not RelayLink.looks_like_code("localhost") and not RelayLink.looks_like_code("K7Q2M0"), "addresses and codes with 0/O look-alikes are not codes")
	check(RelayLink.clean_code("k7q-2mx") == "K7Q2MX", "codes are cleaned up")
	check(RelayLink.split_server("1.2.3.4") == ["1.2.3.4", 24680] and RelayLink.split_server("relay.example.com:3000") == ["relay.example.com", 3000], "relay server address with or without a port")
	var gs := root.get_node_or_null("GameState")
	if gs != null:
		check(gs.settings.has("relay_server") and gs.settings.has("relay_hosting"), "join-code settings exist")
## A join nobody answers gives up with advice instead of waiting forever.
func test_join_timeout() -> void:
	check(NetSession.no_answer_message("192.168.1.5").contains("Firewall"), "LAN join advice mentions the firewall")
	check(NetSession.no_answer_message("39.45.1.2").contains("CGNAT"), "internet join advice mentions CGNAT and port 24680")
	var net: NetSession = root.get_node("GameState").net
	var got := []
	var cb := func(r: String): got.append(r)
	net.join_failed.connect(cb)
	check(net.join("127.0.0.1", 24799, "Tester") == OK, "join starts")
	net._join_deadline = Time.get_ticks_msec() - 1
	net._process(0.016)
	check(got.size() == 1 and net.mode == NetSession.Mode.OFF, "join gives up after the timeout (%s)" % [got])
	net.join_failed.disconnect(cb)
	net.stop()
