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


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dw-nettest="):
			role = a.substr(13)
		elif a.begins_with("--dw-out="):
			out_dir = a.substr(9)
		elif a.begins_with("--dw-port="):
			port = a.substr(10).to_int()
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
	print("[nettest:%s] %s" % [role, s])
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
	_note("host_ready", {"spawn": [sp.x, sp.y, sp.z], "heights": heights})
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
	_check(net.join("127.0.0.1", port, "Tester2") == OK, "connecting")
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
	_check(net.join("127.0.0.1", port, "Tester2") == OK, "connecting again")
	_check(await _until(func(): return not net.welcome.is_empty(), 30.0), "welcomed again")
	await _wait(0.5)
	_check(await _wait_ready(300.0), "client world ready again")
	g = _game()
	_check(g.player.body.position.distance_to(left_at) < 3.0, "came back where it left (%s vs %s)" % [str(g.player.body.position), str(left_at)])
	_check(g.world.get_block(cx, cy, cz) == brick, "own block still there after rejoining")
	_note("client_done", {})
	await _wait(0.5)
	_finish()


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
