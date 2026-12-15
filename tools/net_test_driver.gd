extends Node
## Two-copy multiplayer check. Start a host and a client copy of the game:
##   godot --path . -- --dw-nettest=host --dw-out=DIR --dw-port=24690
##   godot --path . -- --dw-nettest=client --dw-out=DIR --dw-port=24690
## The two copies talk through the network for real and swap small notes
## through files in DIR so each side knows what to look for. Each writes
## DIR/<role>_result.txt and quits with 0 when every check passed.

var role := "host"
var out_dir := "/tmp/nettest"
var port := 24690
var log_lines: PackedStringArray = []
var _fail := 0
var chats: Array = []
## --dw-relay=ADDR: go through a relay server with a join code (Phase 27).
var relay := ""
var relay_code := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dw-nettest="):
			role = a.substr(13)
		elif a.begins_with("--dw-out="):
			out_dir = a.substr(9)
		elif a.begins_with("--dw-port="):
			port = a.substr(10).to_int()
		elif a.begins_with("--dw-relay="):
			relay = a.substr(11)
	if relay != "":
		GameState.settings["relay_server"] = relay
	DirAccess.make_dir_recursive_absolute(out_dir)
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameState.settings["render_distance"] = 4
	GameState.net.chat.connect(func(f, t): chats.append([f, t]))
	if role == "host":
		_host.call_deferred()
	elif role == "joinonly":
		_join_only.call_deferred()
	else:
		_client.call_deferred()


func _log(s: String) -> void:
	print("[nettest:%s %5.1fs] %s" % [role, Time.get_ticks_msec() / 1000.0, s])
	log_lines.append(s)


func _check(cond: bool, msg: String) -> void:
	_log(("OK   " if cond else "FAIL ") + msg)
	if not cond:
		_fail += 1


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png(out_dir.path_join(n + ".png"))
		_log("screenshot " + n)


func _game() -> Node:
	return get_tree().current_scene


func _wait_ready(max_sec: float) -> bool:
	var t := 0.0
	while t < max_sec:
		var g := _game()
		if g != null and g.has_method("save_game") and g.world != null and not g.spawn_pending and g.world.is_idle():
			return true
		await _wait(0.25)
		t += 0.25
	return false


func _note(n: String, d: Dictionary) -> void:
	var f := FileAccess.open(out_dir.path_join(n + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()


## Waits for the other copy's note; {} on timeout.
func _read_note(n: String, max_sec: float) -> Dictionary:
	var p := out_dir.path_join(n + ".json")
	var t := 0.0
	while t < max_sec:
		if FileAccess.file_exists(p):
			var d = JSON.parse_string(FileAccess.get_file_as_string(p))
			if typeof(d) == TYPE_DICTIONARY:
				return d
		await _wait(0.25)
		t += 0.25
	return {}


func _has_chat(text: String) -> bool:
	for c in chats:
		if String(c[1]).contains(text):
			return true
	return false


func _finish() -> void:
	_log("%s: %d failed" % [role, _fail])
	var f := FileAccess.open(out_dir.path_join(role + "_result.txt"), FileAccess.WRITE)
	f.store_string("\n".join(log_lines) + "\n")
	f.close()
	get_tree().quit(1 if _fail > 0 else 0)


func _until(cond: Callable, max_sec: float) -> bool:
	var t := 0.0
	while t < max_sec:
		if cond.call():
			return true
		await _wait(0.2)
		t += 0.2
	return bool(cond.call())


# ================================================================== host

func _host() -> void:
	WorldStorage.delete_world("Net_Test")
	var folder := WorldStorage.create_world("Net Test", 424242, "survival")
	GameState.net.player_name = "HostPlayer"
	GameState.host_port = port
	GameState.host_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(300.0), "host world ready")
	var g := _game()
	var net: NetSession = GameState.net
	var w: VoxelWorld = g.world
	var p: Player = g.player
	_check(net.is_host(), "hosting on port %d" % port)
	var sp := p.body.position
	var heights := []
	for i in 8:
		heights.append([floori(sp.x) + i - 4, floori(sp.z) + 3 - i, w.surface_y(floori(sp.x) + i - 4, floori(sp.z) + 3 - i)])
	var code := ""
	if relay != "":
		_check(await _until(func(): return net.relay != null and net.relay.is_ready, 20.0), "got a join code from the relay")
		code = net.relay.code if net.relay != null else ""
		_check(RelayLink.looks_like_code(code), "join code looks right (%s)" % code)
	_note("host_ready", {"spawn": [sp.x, sp.y, sp.z], "heights": heights, "code": code})
	# Wait for the client to join.
	_check(await _until(func(): return net._welcomed().size() == 1, 180.0), "client joined")
	var cid: int = net._welcomed()[0] if net._welcomed().size() > 0 else -1
	_check(String(net.names.get(cid, "")) == "Tester2", "client name is Tester2")
	_check(await _until(func(): return net.remotes.has(cid) and is_instance_valid(net.remotes[cid]) and net.remotes[cid].is_inside_tree(), 10.0), "client avatar shown on host")
	_check(await _until(func(): return bool(net.peers.get(cid, {}).get("has_pos", false)), 60.0), "host gets client positions")
	# Host edit: a block of gold in the air next to spawn.
	var hx := floori(sp.x) + 2
	var hz := floori(sp.z)
	var hy := w.surface_y(hx, hz) + 3
	w.set_block(hx, hy, hz, BlockRegistry.id_of("moss_block"))
	_note("host_edit", {"x": hx, "y": hy, "z": hz, "block": "moss_block"})
	net.send_chat("hello from host")
	# Client edit arrives.
	var ce := await _read_note("client_edit", 120.0)
	_check(not ce.is_empty(), "client made its edits")
	if not ce.is_empty():
		var bid := BlockRegistry.id_of(String(ce.block))
		_check(await _until(func(): return w.get_block(int(ce.x), int(ce.y), int(ce.z)) == bid, 10.0), "client's block appears in the host world")
		_check(await _until(func(): return net.edits_rejected >= 1, 10.0), "host refused the too-far edit (%d refused)" % net.edits_rejected)
		_check(w.get_block(int(ce.fx), int(ce.fy), int(ce.fz)) != bid, "too-far edit not applied on host")
	_check(await _until(func(): return _has_chat("hello from client"), 30.0), "host got the client's chat")
	_check(await _until(func(): return net.moves_corrected >= 1, 60.0), "host pulled back a too-fast move (%d)" % net.moves_corrected)
	await _host_part2(g, net, cid)
	w = g.world
	sp = p.body.position
	# Screenshots up in the open air, clear of trees: host 8 blocks above
	# spawn, the client 4 blocks east of the host.
	var up := Vector3(sp.x, maxf(sp.y, w.surface_y(floori(sp.x), floori(sp.z)) + 1.0) + 8.0, sp.z)
	p.spawn_at(up)
	p.frozen = true
	_note("host_up", {"pos": [up.x, up.y, up.z]})
	await _read_note("client_posed", 60.0)
	await _wait(1.0)
	var r: Node3D = net.remotes.get(cid)
	if r != null and is_instance_valid(r):
		p.frozen = true
		var to := r.global_position - (p.body.position + Vector3(0, 1.6, 0))
		p.yaw = atan2(-to.x, -to.z)
		p.pitch = 0.0
		await _wait(0.6)
		await _shot("host_sees_client")
		_check(r.global_position.distance_to(up + Vector3(4, 0, 0)) < 1.5, "client avatar is where the client is (%s)" % str(r.global_position))
	_note("host_shot_done", {})
	# The client leaves; its data must be saved in this world.
	_check(await _until(func(): return net._welcomed().is_empty(), 60.0), "client left")
	_check(await _until(func(): return not net.remotes.has(cid), 5.0), "client avatar removed")
	var pd: Dictionary = g.storage.load_player("Tester2")
	_check(not pd.is_empty() and pd.has("pos"), "client's player data saved by host")
	_check(_has_chat("Tester2 left the game"), "leave message")
	# Second join: client must come back where it left.
	_note("host_ready2", {})
	_check(await _until(func(): return net._welcomed().size() == 1, 120.0), "client joined again")
	await _read_note("client_done", 120.0)
	g.save_game()
	_finish()


# ================================================================== client

func _client() -> void:
	var hr := await _read_note("host_ready", 400.0)
	_check(not hr.is_empty(), "host is ready")
	var net: NetSession = GameState.net
	relay_code = String(hr.get("code", ""))
	_check(_connect() == OK, "connecting")
	_check(await _until(func(): return not net.welcome.is_empty(), 30.0), "welcomed by host")
	await _wait(0.5)
	_check(await _wait_ready(300.0), "client world ready")
	var g := _game()
	var w: VoxelWorld = g.world
	var p: Player = g.player
	_check(g.storage == null and net.is_client(), "client has no local save")
	var bad := 0
	for h in hr.heights:
		if w.surface_y(int(h[0]), int(h[1])) != int(h[2]):
			bad += 1
	_check(bad == 0, "terrain matches the host (%d of 8 differ)" % bad)
	var sp := Vector3(hr.spawn[0], hr.spawn[1], hr.spawn[2])
	_check(p.body.position.distance_to(sp) < 4.0, "spawned at the host's spawn point")
	_check(await _until(func(): return net.remotes.has(1) and is_instance_valid(net.remotes[1]), 10.0), "host avatar shown on client")
	if net.remotes.has(1):
		_check(await _until(func(): return net.remotes[1].global_position.distance_to(sp) < 3.0, 10.0), "host avatar at the host's position")
	_check(await _until(func(): return _has_chat("Tester2 joined the game"), 10.0), "join message")
	# Host's edit.
	var he := await _read_note("host_edit", 60.0)
	var gid := BlockRegistry.id_of("moss_block")
	_check(await _until(func(): return w.get_block(int(he.x), int(he.y), int(he.z)) == gid, 10.0), "host's block appears for the client")
	_check(await _until(func(): return _has_chat("hello from host"), 10.0), "client got the host's chat")
	# Client edits: one in reach, one far away (must be refused and undone).
	var cx := floori(sp.x) - 2
	var cz := floori(sp.z)
	var cy := w.surface_y(cx, cz) + 3
	var fx := floori(sp.x) + 20
	var fz := floori(sp.z)
	var fy := w.surface_y(fx, fz) + 2
	var brick := BlockRegistry.id_of("stone_bricks")
	var before := w.get_block(fx, fy, fz)
	w.set_block(cx, cy, cz, brick)
	w.set_block(fx, fy, fz, brick)
	_check(w.get_block(fx, fy, fz) == brick, "far edit shows at once (prediction)")
	_note("client_edit", {"x": cx, "y": cy, "z": cz, "fx": fx, "fy": fy, "fz": fz, "block": "stone_bricks"})
	_check(await _until(func(): return w.get_block(fx, fy, fz) == before, 10.0), "host undid the too-far edit on the client")
	_check(w.get_block(cx, cy, cz) == brick, "in-reach edit kept")
	net.send_chat("hello from client")
	# Speed cheat: jump 40 blocks without a teleport; the host must pull us back.
	await _wait(0.5)
	var home := p.body.position
	p.body.position = home + Vector3(40, 0, 0)
	p.position = p.body.position
	_check(await _until(func(): return p.body.position.distance_to(home) < 3.0, 10.0), "host pulled the client back after a too-fast move")
	await _client_part2(home)
	w = g.world
	var hb := await _read_note("p2_back_home", 60.0)
	sp = Vector3(hb.pos[0], hb.pos[1], hb.pos[2])
	# Pose 4 blocks east of the host (both up in the air) looking at it.
	var hu := await _read_note("host_up", 60.0)
	var hup := Vector3(hu.pos[0], hu.pos[1], hu.pos[2])
	p.spawn_at(hup + Vector3(4, 0, 0))
	p.frozen = true
	p.yaw = PI * 0.5
	p.pitch = -0.05
	await _wait(1.5)
	_check(net.remotes.has(1) and net.remotes[1].global_position.distance_to(hup) < 1.5, "host avatar moved up with the host")
	_note("client_posed", {})
	await _shot("client_sees_host")
	await _read_note("host_shot_done", 60.0)
	# Walk-off spot on the ground (a saved spot in mid-air would just fall).
	var lx := floori(sp.x) + 3
	var lz := floori(sp.z) + 2
	p.spawn_at(Vector3(lx + 0.5, w.surface_y(lx, lz) + 1.01, lz + 0.5))
	p.frozen = false
	await _wait(1.5)
	var left_at := p.body.position
	# Leave (saves on the host), then join again.
	await g.save_and_quit()
	await _wait(1.0)
	_check(not net.is_active(), "left the game")
	await _read_note("host_ready2", 60.0)
	_check(_connect() == OK, "connecting again")
	_check(await _until(func(): return not net.welcome.is_empty(), 30.0), "welcomed again")
	await _wait(0.5)
	_check(await _wait_ready(300.0), "client world ready again")
	g = _game()
	_check(g.player.body.position.distance_to(left_at) < 3.0, "came back where it left (%s vs %s)" % [str(g.player.body.position), str(left_at)])
	_check(g.world.get_block(cx, cy, cz) == brick, "own block still there after rejoining")
	_note("client_done", {})
	await _wait(0.5)
	_finish()


## Joins by address, or by join code through the relay with --dw-relay.
func _connect() -> int:
	if relay != "":
		_log("joining with code %s through %s" % [relay_code, relay])
		return GameState.net.join_code(relay_code, "Tester2")
	return GameState.net.join("127.0.0.1", port, "Tester2")


# ================================================================== dedicated server check

## Joins a dedicated server (started with --dw-server) and checks the basics.
func _join_only() -> void:
	var net: NetSession = GameState.net
	await _wait(1.0)
	_check(net.join("127.0.0.1", port, "Visitor") == OK, "connecting to dedicated server")
	_check(await _until(func(): return not net.welcome.is_empty(), 30.0), "welcomed by dedicated server")
	await _wait(0.5)
	_check(await _wait_ready(300.0), "world ready from dedicated server")
	var g := _game()
	_check(g.world.surface_y(floori(g.player.body.position.x), floori(g.player.body.position.z)) > 0, "terrain received")
	await _wait(1.0)
	_check(not net.remotes.has(1), "no avatar for a dedicated server")
	net.send_chat("hi server")
	await _wait(1.0)
	await g.save_and_quit()
	await _wait(1.0)
	_finish()


# ================================================================== part 2: creatures, items, chests, rifts

func _items_with(sync: NetSync, key: String) -> int:
	var n := 0
	for d in sync.items.values():
		if is_instance_valid(d) and d.stack.key == key:
			n += d.stack.count
	return n


func _ground(w: VoxelWorld, x: int, z: int) -> Vector3:
	return Vector3(x + 0.5, w.surface_y(x, z) + 1.01, z + 0.5)


func _host_part2(g: Node, net: NetSession, cid: int) -> void:
	var sync: NetSync = net.sync
	var w: VoxelWorld = g.world
	var cpos: Vector3 = net.peers[cid].pos
	var cx := floori(cpos.x)
	var cz := floori(cpos.z)
	# Host steps well away so it doesn't collect the joiner's drops.
	g.player.spawn_at(_ground(w, cx + 30, cz))
	# 1. A grazer next to the joiner, who hits it to death.
	var m: Mob = g.mobs.spawn("mossback", _ground(w, cx + 2, cz))
	var mid := m.net_id
	_note("p2_mob", {"id": mid})
	_check(await _until(func(): return not is_instance_valid(m) or m.vitals.dead, 30.0), "joiner's hits killed the creature on the host (%d hits)" % sync.hits_applied)
	await _read_note("p2_mob_seen_dead", 30.0)
	# 1b. Phase 16: the joiner shoots a second creature with a bow.
	var bm: Mob = g.mobs.spawn("mossback", _ground(w, cx + 3, cz + 3))
	_note("p2_bow", {"id": bm.net_id})
	_check(await _until(func(): return not is_instance_valid(bm) or bm.vitals.dead, 45.0), "joiner's arrows killed a creature on the host (%d shots)" % sync.shots_applied)
	await _read_note("p2_bow_done", 30.0)
	# 2. Items: the joiner walks over the creature's drops and gets them.
	_check(await _until(func(): return _items_with(sync, "raw_mossback") == 0, 30.0), "joiner collected the creature's drops (host items left: %d)" % _items_with(sync, "raw_mossback"))
	# 3. A hostile creature at night chases and hurts the joiner.
	await _read_note("p2_on_ground", 30.0)
	await _wait(1.0)
	g.time_of_day = 0.0
	cpos = net.peers[cid].pos
	var r: Mob = g.mobs.spawn("rotwalker", cpos + Vector3(1.5, 0.01, 0.0))
	r.provoked = true
	r.is_night = true
	for i in 12:
		if FileAccess.file_exists(out_dir.path_join("p2_hurt.json")) or not is_instance_valid(r):
			break
		_log("rotwalker at %s target=%s night=%s hostile=%s hp=%d joiner at %s" % [str(r.body.position), str(r.target), str(r.is_night), str(r.is_hostile_now()), r.vitals.health, str(net.peers[cid].pos)])
		await _wait(2.5)
	var hurt_note := await _read_note("p2_hurt", 40.0)
	_check(not hurt_note.is_empty(), "host creature hurt the joiner")
	if is_instance_valid(r):
		r.vitals.damage(1000, "test")
	g.time_of_day = 0.3
	await _wait(1.0)
	# 4. A blast next to the joiner.
	cpos = net.peers[cid].pos
	Explosion.explode(w, g.mobs, cpos + Vector3(2.5, 0.5, 0.0), 2.0, g.drops)
	_check(not (await _read_note("p2_boom", 60.0)).is_empty(), "joiner felt and saw the blast")
	# 5. The joiner throws an item: the host makes it.
	_check(await _until(func(): return _items_with(sync, "cobblestone") >= 3, 20.0), "joiner's thrown item exists on the host (%d made)" % sync.drops_made)
	# 6. A chest the joiner empties.
	cpos = net.peers[cid].pos
	var chest_pos := Vector3i(floori(cpos.x) + 2, floori(cpos.y), floori(cpos.z) + 1)
	w.set_block(chest_pos.x, chest_pos.y, chest_pos.z, BlockRegistry.id_of("chest"))
	var chest: Chest = g.chests.get_chest(chest_pos)
	chest.set_slot(0, ItemStack.new("iron_ingot", 5))
	_note("p2_chest", {"pos": [chest_pos.x, chest_pos.y, chest_pos.z]})
	_check(await _until(func(): return chest.get_slot(0) == null, 30.0), "joiner took the ingots out of the host's chest")
	# 7. A furnace the joiner fills; the host cooks.
	var fpos := Vector3i(chest_pos.x, chest_pos.y, chest_pos.z - 2)
	w.set_block(fpos.x, fpos.y, fpos.z, BlockRegistry.id_of("furnace"))
	var fur: Furnace = g.furnaces.get_furnace(fpos)
	_note("p2_furnace", {"pos": [fpos.x, fpos.y, fpos.z]})
	_check(await _until(func(): return fur.is_lit(), 30.0), "joiner's ore and coal lit the host's furnace")
	_check(await _until(func(): return fur.get_slot(Furnace.OUTPUT) != null, 30.0), "host furnace cooked the joiner's ore")
	await _read_note("p2_furnace_done", 40.0)
	# 8. The host takes everyone to Emberdeep.
	g.travel_to("emberdeep")
	_check(await _until(func(): return g.dimension == "emberdeep" and not g.spawn_pending, 120.0), "host arrived in Emberdeep")
	w = g.world
	var at: Vector3 = g.player.body.position
	_note("p2_ember", {"pos": [at.x, at.y, at.z], "h": [floori(at.x) + 3, floori(at.z), w.surface_y(floori(at.x) + 3, floori(at.z))]})
	var ce := await _read_note("p2_ember_edit", 120.0)
	_check(not ce.is_empty() and await _until(func(): return w.get_block(int(ce.x), int(ce.y), int(ce.z)) == BlockRegistry.id_of("moss_block"), 10.0), "joiner's block in Emberdeep appears on the host")
	# 9. A rift beside the joiner; the joiner walks in and takes everyone home.
	cpos = net.peers[cid].pos
	var base := Vector3i(floori(cpos.x) + 3, floori(cpos.y), floori(cpos.z))
	Rifts.build_portal(w, base, "emberdeep")
	_note("p2_rift", {"base": [base.x, base.y, base.z]})
	_check(await _until(func(): return g.dimension == "overworld" and not g.spawn_pending, 120.0), "joiner's rift took the group back to the overworld")
	var home: Vector3 = g.player.body.position
	_note("p2_back_home", {"pos": [home.x, home.y, home.z]})
	await _read_note("p2_client_home", 120.0)
	# 10. Phase 18: the joiner flips a lever and steps on a plate; the host's
	# circuits light the lamps and the joiner sees them lit.
	await _wait(2.0)
	var w2: VoxelWorld = g.world
	var cp2: Vector3 = net.peers[cid].pos
	var spot := _flat_spot(w2, cp2 + Vector3(4, 0, 0))
	var lv := Vector3i(floori(spot.x), floori(spot.y), floori(spot.z))
	w2.set_raw(lv.x, lv.y, lv.z, Circuits.LEVER | ((4 << 1) << 16))
	w2.set_block(lv.x + 1, lv.y, lv.z, Circuits.LAMP)
	_note("p2_circuit", {"lever": [lv.x, lv.y, lv.z]})
	_check(await _until(func(): return w2.get_block(lv.x + 1, lv.y, lv.z) == Circuits.LAMP_ON, 30.0), "joiner's lever lit the host's lamp")
	# A plate where the joiner stands now (teleporting them would be pulled back).
	await _read_note("p2_lever_done", 30.0)
	var cp3: Vector3 = net.peers[cid].pos
	var pl := Vector3i(floori(cp3.x), floori(cp3.y + 0.05), floori(cp3.z))
	w2.set_block(pl.x, pl.y, pl.z, Circuits.PLATE)
	if w2.get_block(pl.x + 1, pl.y, pl.z) == 0 or BlockRegistry.replace_tbl[w2.get_block(pl.x + 1, pl.y, pl.z)] == 1:
		w2.set_block(pl.x + 1, pl.y, pl.z, Circuits.LAMP)
	else:
		w2.set_block(pl.x, pl.y + 2, pl.z, Circuits.LAMP)
	var lamp2 := Vector3i(pl.x + 1, pl.y, pl.z) if w2.get_block(pl.x + 1, pl.y, pl.z) == Circuits.LAMP else Vector3i(pl.x, pl.y + 2, pl.z)
	_note("p2_plate", {"lamp": [lamp2.x, lamp2.y, lamp2.z]})
	_check(await _until(func(): return w2.get_block(lamp2.x, lamp2.y, lamp2.z) == Circuits.LAMP_ON, 30.0), "joiner standing on a plate lit the host's lamp")
	await _read_note("p2_circuit_seen", 40.0)
	# 11. Phase 19: the joiner tames a pet, rides a Galloper and uses a boat.
	var cp4: Vector3 = net.peers[cid].pos
	var pet: Mob = g.mobs.spawn("duskpaw", cp4 + Vector3(1.5, 0.3, 0))
	var gal: Mob = g.mobs.spawn("galloper", cp4 + Vector3(-1.5, 0.3, 0))
	var jname := String(net.peers[cid].name)
	var proxy: Node3D = net.remotes.get(cid)
	_note("p3_pets", {"pet": pet.net_id, "gal": gal.net_id})
	_check(await _until(func(): return pet.tamer == jname, 60.0), "joiner tamed a Duskpaw (owner %s)" % pet.tamer)
	_check(await _until(func(): return gal.saddled and gal.rider == proxy, 90.0), "joiner saddled a Galloper and got on")
	var gstart := gal.body.position
	await _read_note("p3_gal_off", 120.0)
	var gmoved := Vector2(gal.body.position.x - gstart.x, gal.body.position.z - gstart.z).length()
	_check(gmoved > 3.0, "the joiner's steering moved the Galloper on the host (%.1f blocks)" % gmoved)
	_check(await _until(func(): return gal.rider == null, 30.0), "the joiner got off")
	_note("p3_gal_checked", {})
	await _read_note("p3_boat_rowing", 120.0)
	var boat: Boat = g.boats.get_children()[0] if g.boats.get_children().size() > 0 else null
	_check(boat != null, "the joiner's boat is on the host")
	if boat != null:
		_check(boat.rider == proxy, "the joiner sits in it")
		_check(sync.rides_driven > 0 and boat.body.position.distance_to(Vector3(net.peers[cid].pos)) < 4.0, "the host moves it with the joiner's steering (%d steps)" % sync.rides_driven)
	_note("p3_boat_seen", {})
	await _read_note("p3_done", 120.0)
	_check(boat == null or not is_instance_valid(boat) or boat.is_queued_for_deletion(), "the joiner broke the boat")
	# 12. Phase 20: a little pool beside the joiner with Brinegrass and a fish.
	var w3: VoxelWorld = g.world
	var cp5: Vector3 = net.peers[cid].pos
	var pc := Vector3i(floori(cp5.x) + 3, floori(cp5.y + 0.05), floori(cp5.z))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for yy in range(pc.y - 3, pc.y):
				w3.set_block(pc.x + dx, yy, pc.z + dz, BlockRegistry.WATER)
			w3.set_block(pc.x + dx, pc.y - 4, pc.z + dz, BlockRegistry.id_of("stone"))
	var plant := Vector3i(pc.x, pc.y - 3, pc.z)
	w3.set_block(plant.x, plant.y, plant.z, BlockRegistry.id_of("brinegrass"))
	var fish: Mob = g.mobs.spawn("silverfin", Vector3(pc.x + 0.5, pc.y - 2.0, pc.z + 0.5))
	_note("p4_sea", {"plant": [plant.x, plant.y, plant.z], "fish": fish.net_id})
	_check(await _until(func(): return w3.get_block(plant.x, plant.y, plant.z) == BlockRegistry.WATER, 60.0), "the joiner broke the Brinegrass and the host has water there")
	await _read_note("p4_done", 60.0)
	_check(is_instance_valid(fish) and not fish.vitals.dead and fish.body.in_water, "the Silverfin lives on in the pool")
	# 13. Phase 21: a Relay line beside the joiner; the joiner changes its delay.
	var cp6: Vector3 = net.peers[cid].pos
	# Right beside the joiner (within reach), on stone, so the host accepts the click.
	var rl := Vector3i(floori(cp6.x) - 3, floori(cp6.y + 0.05), floori(cp6.z))
	for dx in range(-1, 2):
		w3.set_block(rl.x + dx, rl.y - 1, rl.z, BlockRegistry.id_of("stone"))
		w3.set_block(rl.x + dx, rl.y + 1, rl.z, BlockRegistry.AIR)
	w3.set_block(rl.x - 1, rl.y, rl.z, Circuits.GLOW_BLOCK)
	w3.set_raw(rl.x, rl.y, rl.z, Circuits.RELAY | (1 << 16))
	w3.set_block(rl.x + 1, rl.y, rl.z, Circuits.LAMP)
	_check(await _until(func(): return w3.get_block(rl.x + 1, rl.y, rl.z) == Circuits.LAMP_ON, 20.0), "host: a Relay passes power on to a lamp")
	_note("p5_relay", {"relay": [rl.x, rl.y, rl.z]})
	_check(await _until(func(): return ((w3.get_raw(rl.x, rl.y, rl.z) >> 18) & 3) == 1, 40.0), "the joiner's right-click set the Relay's delay on the host (%d refused)" % net.edits_rejected)
	_check(w3.get_block(rl.x, rl.y, rl.z) == Circuits.RELAY_ON and w3.get_block(rl.x + 1, rl.y, rl.z) == Circuits.LAMP_ON, "and the Relay keeps working")
	_note("p5_checked", {})
	# 14. Phase 22: the joiner reads a Treasure Map; the host agrees on the spot.
	var pn6 := await _read_note("p6_map", 120.0)
	_check(not pn6.is_empty() and int(pn6.get("ok", 0)) == 1, "the joiner's Treasure Map found treasure")
	if not pn6.is_empty() and int(pn6.get("ok", 0)) == 1:
		var want: Vector3i = g.village_finder().nearest_treasure(int(pn6.from[0]), int(pn6.from[1]))
		_check(want == Vector3i(int(pn6.at[0]), int(pn6.at[1]), int(pn6.at[2])), "the host's world has the treasure at the same spot (%s)" % str(want))
	# 15. Phase 23: two in one boat. The host rows, the joiner sits behind.
	var cp7: Vector3 = net.peers[cid].pos
	var bx := floori(cp7.x) + 2
	var bz := floori(cp7.z)
	var b7: Boat = g.spawn_boat(Vector3(bx + 0.5, w3.surface_y(bx, bz) + 1.0, bz + 0.5), 0.0)
	var was_frozen: bool = g.player.frozen
	g.player.frozen = false
	g.player.mount(b7)
	g.player.yaw = 0.0
	_note("p7_boat", {"id": b7.net_id})
	_check(await _until(func(): return b7.passenger == proxy and int(net.peers[cid].get("seat", 0)) == 1, 30.0), "the joiner sits behind the host in the boat")
	await _read_note("p7_seated", 60.0)
	var corr0 := net.moves_corrected
	var b7s := b7.body.position
	Input.action_press("move_forward")
	await _wait(2.5)
	Input.action_release("move_forward")
	_check(b7.body.position.distance_to(b7s) > 0.8, "the host rows the boat (%.1f blocks)" % b7.body.position.distance_to(b7s))
	_check(await _until(func(): return Vector3(net.peers[cid].pos).distance_to(b7.seat_position(1)) < 1.5, 10.0), "the joiner rides along in the seat behind")
	_check(net.moves_corrected == corr0, "and is not pulled back for moving (%d corrections)" % (net.moves_corrected - corr0))
	_note("p7_drove", {})
	await _read_note("p7_rode", 60.0)
	g.player.dismount()
	_check(await _until(func(): return not net.peers[cid].has("riding"), 10.0), "when the host gets out, the joiner is put down too")
	await _read_note("p7_off", 60.0)
	b7.remove_from_group("boats")
	b7.queue_free()
	g.player.frozen = was_frozen
	# 16. Phase 26: players hit each other (and not when PvP is off).
	# Stand two blocks from the joiner at its own height (it may have just
	# left the boat on water): a stone floor, air above and in between.
	await _wait(1.0)
	var cp8: Vector3 = net.peers[cid].pos
	var hx := floori(cp8.x) + 2
	var hz := floori(cp8.z)
	var hy := floori(cp8.y + 0.05)
	var stone8 := BlockRegistry.id_of("stone")
	for dx in range(-1, 2):
		w3.set_block(hx + dx, hy - 1, hz, stone8)
		for dy in 3:
			w3.set_block(hx + dx, hy + dy, hz, 0)
	g.player.spawn_at(Vector3(hx + 0.5, hy + 0.01, hz + 0.5))
	g.player.vitals.invuln = 0.0
	g.player.vitals.vulnerable = true
	g.pvp = true
	var hp0: int = g.player.vitals.health
	_note("p8_ready", {})
	_check(await _until(func(): return g.player.vitals.health < hp0, 20.0), "the joiner's hit hurts the host (%d -> %d health)" % [hp0, g.player.vitals.health])
	_check(sync.pvp_hits >= 1, "the host counted a player hit")
	g.pvp = false
	var hp1: int = g.player.vitals.health
	g.player.vitals.invuln = 0.0
	_note("p8_off", {})
	await _read_note("p8_tried", 60.0)
	await _wait(1.0)
	_check(sync.pvp_refused >= 1 and g.player.vitals.health == hp1, "with PvP off the joiner's hit is refused (%d refused)" % sync.pvp_refused)
	g.pvp = true
	var rj: Node3D = net.remotes.get(cid)
	g.player.frozen = false
	var seen: Node3D = null
	for _try in 10:
		var to_j: Vector3 = (rj.global_position + Vector3(0, 1.0, 0)) - g.player.eye_position()
		g.player.yaw = atan2(-to_j.x, -to_j.z)
		g.player.pitch = atan2(to_j.y, Vector2(to_j.x, to_j.z).length())
		await _wait(0.3)
		seen = g.player.player_in_sight()
		if seen == rj:
			break
	_check(seen == rj, "the host aims at the joiner")
	_check(seen != null and g.player.attack_player(seen), "the host hits the joiner")
	g.player.frozen = was_frozen
	await _read_note("p8_done", 60.0)
	g.player.vitals.health = 20


func _client_part2(home: Vector3) -> void:
	var g := _game()
	var net: NetSession = GameState.net
	var sync: NetSync = net.sync
	var p: Player = g.player
	var hurt := []
	p.vitals.damaged.connect(func(a, c, _f): hurt.append([a, c]))
	# 1. Hit the host's creature until it dies.
	var mn := await _read_note("p2_mob", 60.0)
	var mid := int(mn.get("id", -1))
	_check(await _until(func(): return sync.puppets.has(mid), 10.0), "host creature shows up for the joiner")
	var tries := 0
	while tries < 20 and sync.puppets.has(mid) and is_instance_valid(sync.puppets[mid]) and not sync.puppets[mid].vitals.dead:
		var pup: MobPuppet = sync.puppets[mid]
		p.spawn_at(pup.target_pos + Vector3(1.2, 0.2, 0))
		await _wait(0.3)
		p.attack_mob(pup)
		await _wait(0.4)
		tries += 1
	_check(sync.puppets.has(mid) == false or sync.puppets[mid].vitals.dead, "creature died on the joiner's screen too (%d swings)" % tries)
	_note("p2_mob_seen_dead", {})
	# 1b. Shoot a creature with a bow (the host fires the real arrows).
	var bn := await _read_note("p2_bow", 60.0)
	var bid := int(bn.get("id", -1))
	_check(await _until(func(): return sync.puppets.has(bid), 10.0), "bow target shows up for the joiner")
	p.inventory.set_slot(0, ItemStack.new("emerald_bow", 1))
	p.inventory.set_slot(1, ItemStack.new("arrow", 16))
	p.inventory.selected = 0
	var shots := 0
	while shots < 12 and sync.puppets.has(bid) and is_instance_valid(sync.puppets[bid]) and not sync.puppets[bid].vitals.dead:
		var bp: MobPuppet = sync.puppets[bid]
		p.spawn_at(bp.target_pos + Vector3(4.0, 0.3, 0))
		await _wait(0.4)
		bp = sync.puppets.get(bid)
		if bp == null or not is_instance_valid(bp):
			break
		var aim: Vector3 = bp.target_pos + Vector3(0, 0.6, 0) - p.eye_position()
		p.yaw = atan2(-aim.x, -aim.z)
		p.pitch = atan2(aim.y, Vector2(aim.x, aim.z).length())
		p.shoot_bow(ItemRegistry.get_item("emerald_bow"), 1.0)
		shots += 1
		await _wait(0.7)
	_check(not sync.puppets.has(bid) or sync.puppets[bid].vitals.dead, "creature shot dead on the joiner's screen (%d shots)" % shots)
	_check((p.is_creative() or p.inventory.count_of("arrow") == 16 - shots) and shots > 0, "each shot used an arrow (%d left)" % p.inventory.count_of("arrow"))
	_note("p2_bow_done", {})
	# 2. Walk over the drops (of both creatures: the bow one dropped some too).
	var got := false
	for i in 60:
		var left := sync.items.values().filter(func(d): return is_instance_valid(d) and d.stack.key == "raw_mossback").size()
		if p.inventory.count_of("raw_mossback") > 0 and left == 0:
			got = true
			break
		for d in sync.items.values():
			if is_instance_valid(d) and d.stack.key == "raw_mossback":
				p.spawn_at(d.body.position + Vector3(0, 0.05, 0))
				break
		await _wait(0.25)
	_check(got, "joiner picked up the creature's drops (%d)" % p.inventory.count_of("raw_mossback"))
	# Stand on open ground for the next part (drops can land on leaves).
	p.spawn_at(_flat_spot(g.world, home))
	await _wait(1.0)
	_note("p2_on_ground", {})
	# 3. Get hurt by the host's creature.
	_check(await _until(func(): return hurt.any(func(h): return h[1] == "mob"), 60.0), "host creature hit the joiner (%s)" % str(hurt))
	_note("p2_hurt", {"ok": true})
	await _wait(1.5)
	# 4. The blast.
	var before := hurt.size()
	_check(await _until(func(): return sync.booms >= 1, 20.0), "joiner saw the blast")
	_check(await _until(func(): return hurt.size() > before, 5.0), "blast hurt the joiner")
	_note("p2_boom", {"ok": true})
	# 5. Throw something: the host makes the item.
	DroppedItem.spawn(g.drops, g.world, p.eye_position(), ItemStack.new("cobblestone", 3), Vector3(0, 2, 6))
	await _wait(1.0)
	# 6. Chest: open it, take the ingots, close it.
	var cn := await _read_note("p2_chest", 60.0)
	var cpos := Vector3i(int(cn.pos[0]), int(cn.pos[1]), int(cn.pos[2]))
	p.spawn_at(Vector3(cpos.x - 1.5, cpos.y + 0.01, cpos.z + 0.5))
	await _wait(0.8)
	g.hud._on_station_opened("chest", cpos)
	_check(await _until(func(): return g.hud.inventory_screen.visible, 10.0), "chest screen opens for the joiner")
	var chest: Chest = g.chests.get_chest(cpos)
	var s0 := chest.get_slot(0)
	_check(s0 != null and s0.key == "iron_ingot" and s0.count == 5, "joiner sees the host's chest contents")
	var had := p.inventory.count_of("iron_ingot")
	if s0 != null:
		p.inventory.add_item(s0.key, s0.count)
		chest.set_slot(0, null)
	await _wait(1.0)
	g.hud.inventory_screen.close()
	_check(p.inventory.count_of("iron_ingot") == had + 5, "ingots in the joiner's inventory")
	# 7. Furnace: put in ore and coal, watch it cook.
	var fn := await _read_note("p2_furnace", 60.0)
	var fpos := Vector3i(int(fn.pos[0]), int(fn.pos[1]), int(fn.pos[2]))
	g.hud._on_station_opened("furnace", fpos)
	_check(await _until(func(): return g.hud.inventory_screen.visible, 10.0), "furnace screen opens for the joiner")
	var fur: Furnace = g.furnaces.get_furnace(fpos)
	fur.set_slot(Furnace.INPUT, ItemStack.new("iron_ore", 1))
	fur.set_slot(Furnace.FUEL, ItemStack.new("coal", 2))
	_check(await _until(func(): return fur.get_slot(Furnace.OUTPUT) != null and fur.get_slot(Furnace.OUTPUT).key == "iron_ingot", 30.0), "joiner sees the cooked ingot appear")
	_check(fur.progress >= 0.0 and fur.get_slot(Furnace.INPUT) == null, "ore used up on the joiner's screen")
	g.hud.inventory_screen.close()
	_note("p2_furnace_done", {})
	# 8. Taken to Emberdeep by the host.
	var en := await _read_note("p2_ember", 180.0)
	_check(await _until(func(): return g.dimension == "emberdeep", 30.0), "joiner followed the host to Emberdeep")
	_check(await _wait_ready(300.0), "Emberdeep terrain arrived")
	var at := Vector3(en.pos[0], en.pos[1], en.pos[2])
	_check(p.body.position.distance_to(at) < 4.0, "joiner landed beside the host (%s vs %s)" % [str(p.body.position), str(at)])
	_check(g.world.surface_y(int(en.h[0]), int(en.h[1])) == int(en.h[2]), "Emberdeep terrain matches the host")
	var ex := floori(at.x) - 2
	var ez := floori(at.z)
	var ey := floori(at.y) + 1
	g.world.set_block(ex, ey, ez, BlockRegistry.id_of("moss_block"))
	_note("p2_ember_edit", {"x": ex, "y": ey, "z": ez})
	# 9. Step into the rift the host built: everyone goes home.
	var rn := await _read_note("p2_rift", 120.0)
	await _wait(1.0)
	var base := Vector3(rn.base[0], rn.base[1], rn.base[2])
	p.frozen = false
	p.spawn_at(base + Vector3(1.0, 0.01, 0.5))
	await _wait(0.2)
	g._rift_lock = false
	_check(await _until(func(): return g.dimension == "overworld", 90.0), "joiner's rift took the group home")
	_check(await _wait_ready(300.0), "overworld terrain arrived again")
	_note("p2_client_home", {})
	# 10. Circuits: flip the host's lever, stand on its plate.
	var cn2 := await _read_note("p2_circuit", 120.0)
	var lv := Vector3i(int(cn2.lever[0]), int(cn2.lever[1]), int(cn2.lever[2]))
	_check(await _until(func(): return g.world.get_block(lv.x, lv.y, lv.z) == BlockRegistry.id_of("lever"), 30.0), "joiner sees the host's lever")
	p.spawn_at(Vector3(lv.x + 0.5, lv.y + 0.01, lv.z - 1.5))
	await _wait(0.5)
	p.use_switch(lv)
	_check(await _until(func(): return g.world.get_block(lv.x + 1, lv.y, lv.z) == BlockRegistry.id_of("signal_lamp_on"), 30.0), "joiner sees the lamp light after flipping the lever")
	await _wait(1.0)
	_note("p2_lever_done", {})
	var pn := await _read_note("p2_plate", 40.0)
	var lamp2 := Vector3i(int(pn.lamp[0]), int(pn.lamp[1]), int(pn.lamp[2]))
	_check(await _until(func(): return g.world.get_block(lamp2.x, lamp2.y, lamp2.z) == BlockRegistry.id_of("signal_lamp_on"), 30.0), "joiner sees the plate's lamp light while standing on it")
	_note("p2_circuit_seen", {})
	# 11. Pets, a mount and a boat.
	var pn3 := await _read_note("p3_pets", 120.0)
	var pet_id := int(pn3.pet)
	var gal_id := int(pn3.gal)
	_check(await _until(func(): return sync.puppets.has(pet_id) and sync.puppets.has(gal_id), 20.0), "joiner sees the wild Duskpaw and Galloper")
	p.inventory.set_slot(0, ItemStack.new("bone", 40))
	p.inventory.set_slot(1, ItemStack.new("apple", 40))
	p.inventory.set_slot(2, ItemStack.new("saddle", 1))
	p.inventory.set_slot(3, ItemStack.new("boat", 1))
	p.inventory.set_slot(4, null)
	var ptries := 0
	p.inventory.selected = 0
	while ptries < 40 and not sync.puppets[pet_id].model.role_visible("collar"):
		p.companion_use(sync.puppets[pet_id])
		ptries += 1
		await _wait(0.4)
	_check(sync.puppets[pet_id].model.role_visible("collar"), "joiner tamed the Duskpaw with bones (%d tries); its collar shows" % ptries)
	_check(p.inventory.count_of("bone") == 40 - ptries, "each try used a bone (%d left)" % p.inventory.count_of("bone"))
	p.inventory.selected = 1
	ptries = 0
	while ptries < 40 and not sync.puppets[gal_id].model.role_visible("collar") and p.inventory.count_of("apple") > 0:
		var apples_before := p.inventory.count_of("apple")
		p.companion_use(sync.puppets[gal_id])
		ptries += 1
		await _wait(0.4)
		if p.inventory.count_of("apple") == apples_before:
			break  # tamed (no apple used) or out of reach
	p.inventory.selected = 2
	p.companion_use(sync.puppets[gal_id])
	await _wait(0.6)
	_check(sync.puppets[gal_id].model.role_visible("saddle"), "joiner put the saddle on the Galloper")
	p.inventory.selected = 4
	p.companion_use(sync.puppets[gal_id])
	_check(await _until(func(): return p.riding == sync.puppets.get(gal_id), 10.0), "joiner rides the Galloper")
	p.yaw = PI * 0.5
	Input.action_press("move_forward")
	await _wait(2.5)
	Input.action_release("move_forward")
	await _wait(0.5)
	_check(p.body.position.distance_to(sync.puppets[gal_id].seat_position()) < 1.0, "joiner stays in the saddle")
	Input.action_press("sneak")
	await _wait(0.3)
	Input.action_release("sneak")
	await _wait(0.5)
	_check(p.riding == null, "Sneak gets the joiner off")
	_note("p3_gal_off", {})
	await _read_note("p3_gal_checked", 120.0)
	# The boat: put it on the ground, sit in it, row a little, break it.
	p.inventory.selected = 3
	p.pitch = -1.2
	await _wait(0.3)
	_check(p.place_boat() and p.inventory.count_of("boat") == 0, "joiner put a boat down")
	_check(await _until(func(): return not sync.boats.is_empty(), 10.0), "joiner sees their boat")
	var bt: Boat = sync.boats.values()[0] if not sync.boats.is_empty() else null
	if bt != null:
		sync.client_mount_boat(bt.net_id)
		_check(await _until(func(): return p.riding == bt, 10.0), "joiner sits in the boat")
		Input.action_press("move_forward")
		await _wait(3.0)
		Input.action_release("move_forward")
		_note("p3_boat_rowing", {})
		await _read_note("p3_boat_seen", 120.0)
		Input.action_press("sneak")
		await _wait(0.3)
		Input.action_release("sneak")
		await _wait(0.5)
		_check(p.riding == null, "and gets out")
		var boat_id := bt.net_id
		sync.client_boat_hit(boat_id)
		await _wait(0.3)
		sync.client_boat_hit(boat_id)
		_check(await _until(func(): return not sync.boats.has(boat_id), 10.0), "two hits break the boat")
	_note("p3_done", {})
	# 12. The sea: a sea plant and a fish in a pool the host dug.
	var pn4 := await _read_note("p4_sea", 120.0)
	var plant := Vector3i(int(pn4.plant[0]), int(pn4.plant[1]), int(pn4.plant[2]))
	var fish_id := int(pn4.fish)
	var gw: VoxelWorld = g.world
	_check(await _until(func(): return gw.get_block(plant.x, plant.y, plant.z) == BlockRegistry.id_of("brinegrass"), 20.0), "joiner sees the Brinegrass")
	_check(await _until(func(): return sync.puppets.has(fish_id) and sync.puppets[fish_id].def.key == "silverfin", 20.0), "joiner sees the Silverfin")
	p.inventory.selected = 4
	_check(p.break_block(plant) and gw.get_block(plant.x, plant.y, plant.z) == BlockRegistry.WATER, "joiner breaks the Brinegrass: water is left")
	_note("p4_done", {})
	# 13. Relays: the joiner sees one switched on and changes its delay.
	var pn5 := await _read_note("p5_relay", 120.0)
	var rl := Vector3i(int(pn5.relay[0]), int(pn5.relay[1]), int(pn5.relay[2]))
	_check(await _until(func(): return gw.get_block(rl.x, rl.y, rl.z) == BlockRegistry.id_of("glowdust_relay_on"), 20.0), "joiner sees the Relay switched on")
	_check(await _until(func(): return gw.get_block(rl.x + 1, rl.y, rl.z) == BlockRegistry.id_of("signal_lamp_on"), 20.0), "and the lamp it lights")
	_check(p.use_switch(rl), "joiner right-clicks the Relay")
	await _read_note("p5_checked", 60.0)
	# 14. A Treasure Map works for joiners.
	var tmap := p.read_treasure_map()
	var has_wp := false
	for w2 in p.waypoints:
		if w2["name"] == "Treasure":
			has_wp = true
	_check(tmap != Vector3i.MAX and has_wp, "joiner reads a Treasure Map: a Treasure waypoint appears")
	_note("p6_map", {"ok": 1 if tmap != Vector3i.MAX else 0, "at": [tmap.x, tmap.y, tmap.z], "from": [floori(p.body.position.x), floori(p.body.position.z)]})
	# 15. Two in one boat: sit behind the host.
	var pn7 := await _read_note("p7_boat", 120.0)
	var bid7 := int(pn7.get("id", -1))
	_check(await _until(func(): return sync.boats.has(bid7), 20.0), "joiner sees the host's boat")
	if sync.boats.has(bid7):
		var jb: Boat = sync.boats[bid7]
		sync.client_mount_boat(bid7)
		_check(await _until(func(): return p.riding == jb and p.ride_seat == 1, 10.0), "joiner gets in behind the host (seat 2)")
		_note("p7_seated", {})
		await _read_note("p7_drove", 60.0)
		await _wait(0.5)
		_check(p.riding == jb and p.body.position.distance_to(jb.seat_position(1)) < 0.6, "joiner moved with the boat and still sits behind")
		_note("p7_rode", {})
		_check(await _until(func(): return p.riding == null, 15.0), "when the host gets out, so does the joiner")
	else:
		_note("p7_seated", {})
		_note("p7_rode", {})
	_note("p7_off", {})
	# 16. Hitting the host, then PvP off, then being hit.
	await _read_note("p8_ready", 120.0)
	var hostfig: Node3D = net.remotes.get(1)
	_check(hostfig != null, "joiner sees the host's figure")
	var jhp0: int = p.vitals.health
	if hostfig != null:
		await _wait(1.0)
		var aim: Node3D = null
		for _try in 15:
			var to_h: Vector3 = (hostfig.global_position + Vector3(0, 1.0, 0)) - p.eye_position()
			p.yaw = atan2(-to_h.x, -to_h.z)
			p.pitch = atan2(to_h.y, Vector2(to_h.x, to_h.z).length())
			await _wait(0.3)
			aim = p.player_in_sight()
			if aim == hostfig:
				break
		_check(aim == hostfig, "joiner aims at the host")
		if aim != null:
			p.attack_player(aim)
	await _read_note("p8_off", 60.0)
	var msgs := []
	net.chat.connect(func(_f, t): msgs.append(t))
	if hostfig != null:
		await _wait(0.6)
		p._attack_cd = 0.0
		p.attack_player(hostfig)
	_check(await _until(func(): return msgs.any(func(t): return String(t).contains("can't hurt")), 10.0), "joiner is told players can't hurt each other")
	_note("p8_tried", {})
	_check(await _until(func(): return p.vitals.health < jhp0, 20.0), "the host's hit hurts the joiner (%d -> %d health)" % [jhp0, p.vitals.health])
	p.vitals.health = 20
	_note("p8_done", {})


## Open, level grass near `at` (x..x+3 same height, nothing above), so a
## creature can walk straight up to the player.
func _flat_spot(w: VoxelWorld, at: Vector3) -> Vector3:
	var grass := BlockRegistry.id_of("grass")
	for r in range(0, 24):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var x := floori(at.x) + dx
				var z := floori(at.z) + dz
				var y := w.surface_y(x, z)
				var ok := true
				for i in 4:
					if w.surface_y(x + i, z) != y or w.get_block(x + i, y, z) != grass:
						ok = false
						break
				if ok:
					return Vector3(x + 0.5, y + 1.01, z + 0.5)
	return at
