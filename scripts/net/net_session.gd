class_name NetSession
extends Node
## Multiplayer (Phase 6). Lives under the GameState autoload as "Net", so the
## same node path exists on every machine and survives scene changes.
##
## Model: the host (a player's game, or a dedicated server) owns the world:
## generation, saving, liquids. Clients ask the host for terrain columns,
## predict their own block edits and send them; the host checks every edit
## (reach, rate, unbreakable blocks) and sends all voxel changes to everyone.
## Movement is simulated by each client and checked by the host for speed.
## Each joined player's position, inventory and health are saved by the host
## in <world>/players/<name>.json.

signal joined(welcome: Dictionary)
signal join_failed(reason: String)
signal disconnected(reason: String)
signal chat(from: String, text: String)
signal players_changed

const PROTOCOL := 6
const DEFAULT_PORT := 24680
const MAX_CLIENTS := 8
const STATE_INTERVAL := 0.05
const TIME_INTERVAL := 2.0
const SAVE_INTERVAL := 30.0
const COLUMNS_PER_FRAME := 6
const HELLO_TIMEOUT_MS := 10000
## Anti-cheat limits.
const EDIT_RATE := 30.0
const EDIT_BURST := 60.0
const REACH_SURVIVAL := 7.5
const REACH_CREATIVE := 9.5
const SPEED_SURVIVAL := 10.0
const SPEED_CREATIVE := 28.0
const CLIMB_SURVIVAL := 11.0
const CLIMB_CREATIVE := 28.0

enum Mode { OFF, HOST, CLIENT }

var mode := Mode.OFF
var dedicated := false
var player_name := "Player"
var game: Node = null
## Client: what the host sent on joining.
var welcome := {}
var my_id := 1
## Every player in the game, id -> name (the host is 1 unless dedicated).
var names := {}
var remotes := {}
var last_error := ""
## Host: per-client records.
var peers := {}
var bans: Array = []
var edits_rejected := 0
var moves_corrected := 0

var _blocks_out := PackedInt32Array()
var _edits_out := PackedInt32Array()
var _requests_out := PackedInt32Array()
var _state_t := 0.0
## Creatures, items, chests/furnaces and rift travel (part 2).
var sync: NetSync
var _time_t := 0.0
var _save_t := 0.0


# ================================================================== setup

func _ready() -> void:
	sync = NetSync.new()
	sync.name = "Sync"
	add_child(sync)


func is_host() -> bool:
	return mode == Mode.HOST


func is_client() -> bool:
	return mode == Mode.CLIENT


func is_active() -> bool:
	return mode != Mode.OFF


## The running session when one is active (hosting or joined), else null.
static func active() -> NetSession:
	var ml := Engine.get_main_loop() as SceneTree
	if ml == null or ml.root == null:
		return null
	var n := ml.root.get_node_or_null("GameState/Net") as NetSession
	return n if n != null and n.is_active() else null


static func palette_hash() -> int:
	return hash(",".join(BlockRegistry.palette()))


static func clean_name(n: String) -> String:
	var out := ""
	for ch in n.strip_edges():
		if ch.is_valid_identifier() or ch.is_valid_int() or ch == "-" or ch == " ":
			out += ch
	out = out.strip_edges().left(16)
	return out if out != "" else "Player"


## Starts hosting the running game `g` (single-player world becomes a server).
func host_game(g: Node, port: int = DEFAULT_PORT, p_dedicated: bool = false) -> int:
	stop()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		last_error = "Could not open port %d (%s)" % [port, error_string(err)]
		return err
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	dedicated = p_dedicated
	my_id = 1
	_connect_signals()
	game = g
	names = {} if dedicated else {1: player_name}
	bans = Array(g.level.get("bans", []))
	on_world_changed()
	_log("Hosting on port %d%s" % [port, " (dedicated)" if dedicated else ""])
	var gs := get_node_or_null("/root/GameState")
	var allow := gs == null or bool(gs.settings.get("internet_hosting", true))
	if allow and not "--dw-no-upnp" in OS.get_cmdline_user_args() and not "--dw-nettest" in " ".join(OS.get_cmdline_user_args()):
		open_internet(port)
	if gs == null or bool(gs.settings.get("relay_hosting", true)):
		open_relay(port)
	players_changed.emit()
	return OK


## Client: connects; `joined` or `join_failed` follows.
func join(address: String, port: int, p_name: String) -> int:
	stop()
	player_name = clean_name(p_name)
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		last_error = "Could not start connection (%s)" % error_string(err)
		return err
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	_connect_signals()
	_join_address = address
	_join_deadline = Time.get_ticks_msec() + JOIN_TIMEOUT_MS
	return OK


## Client: joins with a join code through the relay server (Phase 27).
func join_code(p_code: String, p_name: String, server: String = "") -> int:
	stop()
	player_name = clean_name(p_name)
	if server.strip_edges() == "":
		server = relay_server()
	if server == "":
		last_error = "Joining with a code needs the join-code server: set it in Settings, Multiplayer"
		return ERR_UNCONFIGURED
	relay = RelayLink.new()
	relay.name = "Relay"
	add_child(relay)
	relay.failed.connect(_on_relay_join_failed)
	var lp := relay.start_join(server, p_code)
	if lp == 0:
		last_error = "Could not open a network socket"
		close_relay()
		return ERR_CANT_CREATE
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client("127.0.0.1", lp)
	if err != OK:
		last_error = "Could not start connection (%s)" % error_string(err)
		close_relay()
		return err
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	_connect_signals()
	_log("Joining game %s through %s" % [relay.code, server])
	_join_address = "code:" + relay.code
	_join_deadline = Time.get_ticks_msec() + JOIN_TIMEOUT_MS
	return OK


func _on_relay_join_failed(reason: String) -> void:
	last_error = reason
	if mode == Mode.CLIENT and welcome.is_empty():
		stop()
		join_failed.emit(reason)
## A join that gets no answer gives up after this long, with advice.
const JOIN_TIMEOUT_MS := 15000
var _join_deadline := 0
var _join_address := ""


## The message for a join the host never answered.
static func no_answer_message(address: String) -> String:
	if address.begins_with("code:"):
		return "The game %s did not answer. The relay found it, but the host's game may be busy or closing; ask the host to check the pause menu still shows that code." % address.substr(5)
	if is_private_address(address):
		return "The host did not answer. Check that the host pressed \"Open to others\", that both are on the same Wi-Fi (not a guest network), and that Windows Firewall allows Deepwild."
	return "The host did not answer over the internet. If you are in the same house as the host, use the LAN address instead. Otherwise the host's router may not have opened UDP port 24680, or their internet provider shares one address (CGNAT): see INTERNET_PLAY.md or use Tailscale."


## Client: the game scene is ready; hook the world up to the host.
func attach_client_game(g: Node) -> void:
	game = g
	g.world.make_remote(self)
	if not g.world.local_edit.is_connected(_on_local_edit):
		g.world.local_edit.connect(_on_local_edit)
	_requests_out.clear()
	_edits_out.clear()
	sync.client_ready()


func stop() -> void:
	close_internet()
	close_relay()
	if multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	mode = Mode.OFF
	peers.clear()
	names.clear()
	remotes.clear()
	welcome = {}
	game = null
	dedicated = false
	if sync != null:
		sync.reset()
	_blocks_out.clear()
	_edits_out.clear()
	_requests_out.clear()


## Host: hook up the game's (new) world, e.g. after travelling through a rift.
func on_world_changed() -> void:
	var w: VoxelWorld = game.world
	w.broadcast_edits = true
	if not w.raw_changed.is_connected(_on_world_raw_changed):
		w.raw_changed.connect(_on_world_raw_changed)
	if not w.column_loaded.is_connected(_on_world_column_loaded):
		w.column_loaded.connect(_on_world_column_loaded)
	_blocks_out.clear()
	for id in peers:
		peers[id].queue = []
		peers[id].waiting = {}
	for id in remotes:
		var r = remotes[id]
		if is_instance_valid(r) and r.body != null:
			r.body.world = w


func hurt_peer(id: int, amount: int, cause: String, from: Vector3) -> void:
	sync.hurt_peer(id, amount, cause, from)


func give_peer(id: int, key: String, count: int, meta: Dictionary) -> void:
	sync.give_peer(id, key, count, meta)


func _connect_signals() -> void:
	var m := multiplayer
	if not m.peer_connected.is_connected(_on_peer_connected):
		m.peer_connected.connect(_on_peer_connected)
		m.peer_disconnected.connect(_on_peer_disconnected)
		m.connected_to_server.connect(_on_connected)
		m.connection_failed.connect(_on_connection_failed)
		m.server_disconnected.connect(_on_server_disconnected)


func _log(t: String) -> void:
	print("[net] ", t)


# ================================================================== frame

func _process(dt: float) -> void:
	if mode == Mode.CLIENT and _join_deadline > 0 and welcome.is_empty() \
			and Time.get_ticks_msec() > _join_deadline:
		var r := no_answer_message(_join_address)
		_join_deadline = 0
		stop()
		join_failed.emit(r)
		return
	if mode == Mode.HOST and game != null and is_instance_valid(game):
		_host_frame(dt)
	elif mode == Mode.CLIENT and game != null and is_instance_valid(game):
		_client_frame(dt)


func _host_frame(dt: float) -> void:
	var w: VoxelWorld = game.world
	if w == null:
		return
	# Keep terrain loaded around every player.
	var foci: Array[Vector3] = []
	var now := Time.get_ticks_msec()
	for id in peers.keys():
		var info: Dictionary = peers[id]
		if info.welcomed:
			foci.append(info.pos)
		elif now - int(info.joined_at) > HELLO_TIMEOUT_MS:
			kick(id, "No hello")
	w.extra_foci = foci
	if not _blocks_out.is_empty():
		var batch := _blocks_out
		_blocks_out = PackedInt32Array()
		for id in _welcomed():
			s_blocks.rpc_id(id, sync.epoch, batch)
	_send_columns(w)
	_state_t += dt
	if _state_t >= STATE_INTERVAL:
		_state_t = 0.0
		_broadcast_states()
	_time_t += dt
	if _time_t >= TIME_INTERVAL:
		_time_t = 0.0
		for id in _welcomed():
			s_time.rpc_id(id, float(game.time_of_day))
			if game.weather != null:
				s_weather.rpc_id(id, game.weather.state)


func _client_frame(dt: float) -> void:
	if not _requests_out.is_empty():
		c_request_columns.rpc_id(1, sync.epoch, _requests_out)
		_requests_out = PackedInt32Array()
	if not _edits_out.is_empty():
		c_edits.rpc_id(1, sync.epoch, _edits_out)
		_edits_out = PackedInt32Array()
	_state_t += dt
	var p: Player = game.player
	if _state_t >= STATE_INTERVAL and p != null and not game.spawn_pending:
		_state_t = 0.0
		c_state.rpc_id(1, sync.epoch, p.body.position, p.yaw, p.pitch, _flags_of(p))
	_save_t += dt
	if _save_t >= SAVE_INTERVAL:
		_save_t = 0.0
		send_player_data()


func _flags_of(p: Player) -> int:
	var f := 0
	if Input.is_action_pressed("sneak") and p.input_enabled:
		f |= RemotePlayer.FLAG_SNEAK
	if p.flying:
		f |= RemotePlayer.FLAG_FLYING
	if p.dead:
		f |= RemotePlayer.FLAG_DEAD
	if p.teleported:
		f |= RemotePlayer.FLAG_TELEPORT
		p.teleported = false
	return f


func _welcomed() -> Array:
	var out := []
	for id in peers.keys():
		if peers[id].welcomed:
			out.append(id)
	return out


# ================================================================== connection events

func _on_peer_connected(id: int) -> void:
	if mode != Mode.HOST:
		return
	peers[id] = {
		"name": "", "welcomed": false, "joined_at": Time.get_ticks_msec(),
		"pos": Vector3.ZERO, "last_ok": Vector3.ZERO, "has_pos": false,
		"yaw": 0.0, "pitch": 0.0, "flags": 0, "creative": false,
		"tokens": EDIT_BURST, "tokens_t": Time.get_ticks_msec(),
		"waiting": {}, "queue": [], "data": {},
	}


func _on_peer_disconnected(id: int) -> void:
	if mode != Mode.HOST or not peers.has(id):
		return
	var info: Dictionary = peers[id]
	peers.erase(id)
	if not info.welcomed:
		return
	_save_peer(info)
	names.erase(id)
	_remove_remote(id)
	for other in _welcomed():
		s_player_leave.rpc_id(other, id)
	_system_chat("%s left the game" % info.name)
	players_changed.emit()


func _on_connected() -> void:
	c_hello.rpc_id(1, player_name, PROTOCOL, palette_hash())


func _on_connection_failed() -> void:
	_join_deadline = 0
	var r := no_answer_message(_join_address)
	stop()
	join_failed.emit(r)


func _on_server_disconnected() -> void:
	var r := last_error if last_error != "" else "The host closed the game"
	var was_playing := not welcome.is_empty()
	stop()
	if was_playing:
		disconnected.emit(r)
	else:
		join_failed.emit(r)


# ================================================================== client -> host

@rpc("any_peer", "call_remote", "reliable")
func c_hello(p_name: String, protocol: int, pal: int) -> void:
	if mode != Mode.HOST:
		return
	var id := multiplayer.get_remote_sender_id()
	if not peers.has(id):
		return
	var n := clean_name(p_name)
	var reason := ""
	if protocol != PROTOCOL or pal != palette_hash():
		reason = "Different game version: update Deepwild on both devices"
	elif bans.has(n.to_lower()):
		reason = "You are banned from this world"
	elif names.values().any(func(x): return String(x).to_lower() == n.to_lower()):
		reason = "Someone called %s is already playing" % n
	if reason != "":
		s_reject.rpc_id(id, reason)
		_disconnect_later(id)
		return
	var info: Dictionary = peers[id]
	info.name = n
	info.welcomed = true
	var data: Dictionary = game.storage.load_player(n) if game.storage != null else {}
	if String(data.get("dim", "overworld")) != String(game.dimension):
		data.erase("pos")  # saved in another dimension: start beside the host
	var pmode := String(data.get("mode", game.level.get("game_mode", "survival")))
	info.creative = pmode == "creative"
	info.data = data
	var start: Vector3 = game.player.spawn_point if game.dimension == "overworld" else game.player.body.position
	if data.has("pos"):
		var pp: Array = data.pos
		info.pos = Vector3(pp[0], pp[1], pp[2])
	else:
		info.pos = start
	info.last_ok = info.pos
	names[id] = n
	var lv: Dictionary = game.level
	var w: VoxelWorld = game.world
	var wl := {
		"peer": id,
		"epoch": sync.epoch,
		"names": names,
		"view": w.render_distance,
		"level": {
			"name": lv.get("name", "World"), "seed": str(WorldStorage.seed_of(lv)),
			"world_type": lv.get("world_type", "default"), "gen_version": lv.get("gen_version", 1),
			"gen": lv.get("gen", {}), "dimension": game.dimension, "time_of_day": game.time_of_day,
			"game_mode": pmode, "player": data, "spawns": lv.get("spawns", {}),
			"spawn": lv.get("spawn", []) if game.dimension == "overworld" else [start.x, start.y, start.z],
		},
	}
	s_welcome.rpc_id(id, wl)
	for other in _welcomed():
		if other != id:
			s_player_join.rpc_id(other, id, n)
	_ensure_remote(id, n)
	_system_chat("%s joined the game" % n)
	players_changed.emit()


@rpc("any_peer", "call_remote", "reliable", 1)
func c_request_columns(ep: int, coords: PackedInt32Array) -> void:
	var info := _sender_info()
	if info.is_empty() or ep != sync.epoch:
		return
	var w: VoxelWorld = game.world
	var lim := w.render_distance + 4
	var pc := VC.chunk_of_pos(info.pos)
	for i in range(0, coords.size() - 1, 2):
		var cc := Vector2i(coords[i], coords[i + 1])
		if absi(cc.x - pc.x) > lim or absi(cc.y - pc.y) > lim:
			continue  # asked for terrain far from where they are
		if w.get_column(cc) != null:
			info.queue.append(cc)
		else:
			info.waiting[cc] = true


@rpc("any_peer", "call_remote", "reliable")
func c_edits(ep: int, edits: PackedInt32Array) -> void:
	var info := _sender_info()
	if info.is_empty() or ep != sync.epoch:
		return
	var id := multiplayer.get_remote_sender_id()
	var w: VoxelWorld = game.world
	var fix := PackedInt32Array()
	for i in range(0, edits.size() - 3, 4):
		var x := edits[i]
		var y := edits[i + 1]
		var z := edits[i + 2]
		var raw := edits[i + 3]
		var why := check_edit(info, x, y, z, raw)
		if why == "":
			_edit_sound(w, x, y, z, raw, i)
			w.set_raw(x, y, z, raw)
		else:
			edits_rejected += 1
			var cur := w.get_raw(x, y, z)
			if cur >= 0:
				fix.append_array([x, y, z, cur])
	if not fix.is_empty():
		s_blocks.rpc_id(id, sync.epoch, fix)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func c_state(ep: int, pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	var info := _sender_info()
	if info.is_empty() or ep != sync.epoch:
		return
	var id := multiplayer.get_remote_sender_id()
	if not check_move(info, pos, flags):
		moves_corrected += 1
		s_correct.rpc_id(id, info.last_ok)
		return
	info.yaw = yaw
	info.pitch = pitch
	info.flags = flags
	var r: RemotePlayer = remotes.get(id)
	if r != null:
		r.push_state(pos, yaw, pitch, flags)


@rpc("any_peer", "call_remote", "reliable")
func c_chat(text: String) -> void:
	var info := _sender_info()
	if info.is_empty():
		return
	text = text.strip_edges().left(200)
	if text == "" or text.begins_with("/"):
		return
	_broadcast_chat(info.name, text)


@rpc("any_peer", "call_remote", "reliable")
func c_player_data(json: String) -> void:
	var info := _sender_info()
	if info.is_empty() or json.length() > 200000:
		return
	var d = JSON.parse_string(json)
	if typeof(d) != TYPE_DICTIONARY:
		return
	d["mode"] = "creative" if info.creative else "survival"
	d["dim"] = String(game.dimension)
	info.data = d
	_save_peer(info)


func _sender_info() -> Dictionary:
	if mode != Mode.HOST or game == null:
		return {}
	var id := multiplayer.get_remote_sender_id()
	var info: Dictionary = peers.get(id, {})
	if info.is_empty() or not info.welcomed:
		return {}
	return info


# ================================================================== anti-cheat

## "" when the edit is allowed, otherwise why not.
func check_edit(info: Dictionary, x: int, y: int, z: int, raw: int) -> String:
	var w: VoxelWorld = game.world
	var id := raw & 0xFFFF
	if id >= BlockRegistry.count():
		return "unknown block"
	var cur := w.get_raw(x, y, z)
	if cur < 0:
		return "not loaded"
	var now := Time.get_ticks_msec()
	info.tokens = minf(EDIT_BURST, float(info.tokens) + (now - int(info.tokens_t)) / 1000.0 * EDIT_RATE)
	info.tokens_t = now
	if info.tokens < 1.0:
		return "too fast"
	info.tokens -= 1.0
	var eye: Vector3 = info.pos + Vector3(0, 1.6, 0)
	var reach := REACH_CREATIVE if info.creative else REACH_SURVIVAL
	if eye.distance_to(Vector3(x, y, z) + Vector3(0.5, 0.5, 0.5)) > reach:
		return "too far"
	var old := BlockRegistry.get_def(cur & 0xFFFF)
	if old.hardness < 0.0 and (cur & 0xFFFF) != id and not info.creative and not BlockRegistry.is_liquid(cur & 0xFFFF):
		return "unbreakable"
	return ""


## True when a reported position is a believable step from the last one.
func check_move(info: Dictionary, pos: Vector3, flags: int) -> bool:
	var now := Time.get_ticks_msec()
	if not info.has_pos or (flags & RemotePlayer.FLAG_TELEPORT) != 0 or (flags & RemotePlayer.FLAG_DEAD) != 0:
		info.has_pos = true
		info.pos = pos
		info.last_ok = pos
		info.move_t = now
		return true
	var dt := maxf((now - int(info.get("move_t", now))) / 1000.0, 0.05)
	# Riding the host's boat or mount (Phase 19): the joiner sits where it is.
	var ride: Node3D = sync.riding_of(info) if sync != null else null
	if ride != null and pos.distance_to(ride.seat_position(int(info.get("seat", 0)))) < 4.0:
		info.pos = pos
		info.last_ok = pos
		info.move_t = now
		return true
	var d: Vector3 = pos - info.last_ok
	var horiz := Vector2(d.x, d.z).length()
	var max_h := (SPEED_CREATIVE if info.creative else SPEED_SURVIVAL) * dt + 1.5
	var max_up := (CLIMB_CREATIVE if info.creative else CLIMB_SURVIVAL) * dt + 1.5
	if horiz > max_h or d.y > max_up:
		return false
	info.pos = pos
	info.last_ok = pos
	info.move_t = now
	return true


# ================================================================== host helpers

func _send_columns(w: VoxelWorld) -> void:
	for id in _welcomed():
		var info: Dictionary = peers[id]
		var sent := 0
		var q: Array = info.queue
		while sent < COLUMNS_PER_FRAME and not q.is_empty():
			var cc: Vector2i = q.pop_front()
			var col := w.get_column(cc)
			if col == null:
				info.waiting[cc] = true
				continue
			var payload := col.blocks.to_byte_array().compress(FileAccess.COMPRESSION_ZSTD)
			s_column.rpc_id(id, sync.epoch, cc.x, cc.y, payload, col.biomes)
			sent += 1


func _on_world_column_loaded(cc: Vector2i) -> void:
	for id in peers.keys():
		var info: Dictionary = peers[id]
		if info.waiting.has(cc):
			info.waiting.erase(cc)
			info.queue.append(cc)


func _on_world_raw_changed(x: int, y: int, z: int, raw: int) -> void:
	if not peers.is_empty():
		_blocks_out.append_array([x, y, z, raw])


func _broadcast_states() -> void:
	var ids := PackedInt32Array()
	var vals := PackedFloat32Array()
	var flags := PackedInt32Array()
	if not dedicated and game.player != null:
		var p: Player = game.player
		ids.append(1)
		vals.append_array([p.body.position.x, p.body.position.y, p.body.position.z, p.yaw, p.pitch])
		flags.append(_host_flags(p))
	for id in _welcomed():
		var info: Dictionary = peers[id]
		ids.append(id)
		vals.append_array([info.pos.x, info.pos.y, info.pos.z, info.yaw, info.pitch])
		flags.append(int(info.flags))
	if ids.is_empty():
		return
	for id in _welcomed():
		s_states.rpc_id(id, ids, vals, flags)


func _host_flags(p: Player) -> int:
	var f := 0
	if p.flying:
		f |= RemotePlayer.FLAG_FLYING
	if p.dead:
		f |= RemotePlayer.FLAG_DEAD
	if Input.is_action_pressed("sneak") and p.input_enabled:
		f |= RemotePlayer.FLAG_SNEAK
	return f


func _save_peer(info: Dictionary) -> void:
	if game == null or game.storage == null or String(info.name) == "" or info.data.is_empty():
		return
	game.storage.save_player(info.name, info.data)


## Host: saves every connected player (called when the world is saved).
func save_all_players() -> void:
	for id in _welcomed():
		_save_peer(peers[id])


func kick(id: int, reason: String) -> void:
	if mode != Mode.HOST or not peers.has(id):
		return
	s_reject.rpc_id(id, reason)
	_disconnect_later(id)


func _disconnect_later(id: int) -> void:
	await get_tree().create_timer(0.3).timeout
	if multiplayer.multiplayer_peer != null and mode == Mode.HOST and multiplayer.get_peers().has(id):
		multiplayer.multiplayer_peer.disconnect_peer(id)


func peer_by_name(n: String) -> int:
	for id in peers.keys():
		if String(peers[id].name).to_lower() == n.to_lower():
			return id
	return -1


func _system_chat(text: String) -> void:
	_broadcast_chat("", text)


func _broadcast_chat(from: String, text: String) -> void:
	for id in _welcomed():
		s_chat.rpc_id(id, from, text)
	chat.emit(from, text)
	if dedicated:
		_log(("<%s> " % from if from != "" else "") + text)


## Local player typed a chat line (host: also handles /commands).
func send_chat(text: String) -> void:
	text = text.strip_edges().left(200)
	if text == "":
		return
	if mode == Mode.CLIENT:
		if text.begins_with("/"):
			# Joiners run their own (non-world) commands locally.
			var out := Commands.run(_local_game(), text.substr(1), true) if _local_game() != null else []
			if out.is_empty() and not _is_known_command(text):
				out = ["Unknown command (try /help)"]
			for line in out:
				chat.emit("", String(line))
			return
		c_chat.rpc_id(1, text)
		return
	if mode != Mode.HOST:
		# Single player: only commands.
		if text.begins_with("/"):
			_command(text)
		return
	if mode == Mode.HOST:
		if text.begins_with("/"):
			_command(text)
		else:
			_broadcast_chat(player_name if not dedicated else "Server", text)


func _is_known_command(text: String) -> bool:
	var c := text.substr(1).split(" ", false)
	return c.size() > 0 and String(c[0]).to_lower() in ["kill"]


## The running game, also in single player (where `game` stays null).
func _local_game() -> Node:
	if game != null and is_instance_valid(game):
		return game
	for c in get_tree().root.get_children():
		if c.has_method("save_game") and "player" in c:
			return c
	return null


func _command(text: String) -> void:
	var g := _local_game()
	if g != null and g.player != null and not dedicated:
		var out := Commands.run(g, text.substr(1), false)
		if not out.is_empty() or _is_known_command(text):
			for line in out:
				chat.emit("", String(line))
			return
	var parts := text.substr(1).split(" ", false, 1)
	var cmd := parts[0].to_lower() if parts.size() > 0 else ""
	var arg := parts[1].strip_edges() if parts.size() > 1 else ""
	match cmd:
		"list":
			chat.emit("", "Players: " + ", ".join(names.values()))
		"kick":
			var id := peer_by_name(arg)
			if id < 0:
				chat.emit("", "No player called %s" % arg)
			else:
				kick(id, "You were kicked by the host")
				_system_chat("%s was kicked" % arg)
		"ban":
			var key := clean_name(arg).to_lower()
			if not bans.has(key):
				bans.append(key)
			if game != null:
				game.level["bans"] = bans
			var id2 := peer_by_name(arg)
			if id2 >= 0:
				kick(id2, "You are banned from this world")
			_system_chat("%s was banned" % arg)
		"unban":
			bans.erase(clean_name(arg).to_lower())
			if game != null:
				game.level["bans"] = bans
			chat.emit("", "%s can join again" % arg)
		"weather", "time":
			if g == null or (mode != Mode.HOST and (g.player == null or not g.player.is_creative())):
				chat.emit("", "/%s needs creative mode (or hosting)" % cmd)
				return
			if cmd == "weather":
				if g.weather == null or not arg in ["clear", "rain", "thunder"]:
					chat.emit("", "Use /weather clear, /weather rain or /weather thunder")
					return
				g.weather.set_state(arg)
				_system_chat("Weather: %s" % arg)
			else:
				var times := {"day": 0.3, "noon": 0.5, "sunset": 0.74, "night": 0.85, "midnight": 0.0}
				if not times.has(arg):
					chat.emit("", "Use /time day, noon, sunset, night or midnight")
					return
				g.time_of_day = float(times[arg])
				for id in _welcomed():
					s_time.rpc_id(id, float(g.time_of_day))
				_system_chat("Time: %s" % arg)
		_:
			chat.emit("", "Unknown command. Try /help (host: /list, /kick, /ban, /unban)")


# ================================================================== host -> client

@rpc("authority", "call_remote", "reliable")
func s_welcome(wl: Dictionary) -> void:
	welcome = wl
	_join_deadline = 0
	sync.epoch = int(wl.get("epoch", 0))
	my_id = int(wl.get("peer", multiplayer.get_unique_id()))
	names = {}
	var nm: Dictionary = wl.get("names", {})
	for k in nm:
		names[int(k)] = nm[k]
	joined.emit(wl)


@rpc("authority", "call_remote", "reliable")
func s_reject(reason: String) -> void:
	last_error = reason


@rpc("authority", "call_remote", "reliable", 1)
func s_column(ep: int, cx: int, cz: int, payload: PackedByteArray, bios: PackedByteArray) -> void:
	if ep != sync.epoch or game == null or not is_instance_valid(game) or game.world == null:
		return
	var raw := payload.decompress(VC.COLUMN_VOLUME * 4, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != VC.COLUMN_VOLUME * 4:
		return
	game.world.receive_column(Vector2i(cx, cz), raw.to_int32_array(), bios)


@rpc("authority", "call_remote", "reliable")
func s_blocks(ep: int, changes: PackedInt32Array) -> void:
	if ep != sync.epoch or game == null or not is_instance_valid(game) or game.world == null:
		return
	var w: VoxelWorld = game.world
	for i in range(0, changes.size() - 3, 4):
		_edit_sound(w, changes[i], changes[i + 1], changes[i + 2], changes[i + 3], i)
		w.apply_remote(changes[i], changes[i + 1], changes[i + 2], changes[i + 3])


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func s_states(ids: PackedInt32Array, vals: PackedFloat32Array, flags: PackedInt32Array) -> void:
	if game == null or not is_instance_valid(game):
		return
	for i in ids.size():
		var id := ids[i]
		if id == my_id:
			continue
		var r := _ensure_remote(id, String(names.get(id, "Player")))
		if r != null:
			var o := i * 5
			r.push_state(Vector3(vals[o], vals[o + 1], vals[o + 2]), vals[o + 3], vals[o + 4], flags[i])


@rpc("authority", "call_remote", "reliable")
func s_player_join(id: int, n: String) -> void:
	names[id] = n
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func s_player_leave(id: int) -> void:
	names.erase(id)
	_remove_remote(id)
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func s_time(t: float) -> void:
	if game != null and is_instance_valid(game):
		game.time_of_day = t


@rpc("authority", "call_remote", "reliable")
func s_weather(st: String) -> void:
	if game != null and is_instance_valid(game) and game.weather != null and st != game.weather.state:
		game.weather.set_state(st, 99999.0)


@rpc("authority", "call_remote", "reliable")
func s_chat(from: String, text: String) -> void:
	chat.emit(from, text)


@rpc("authority", "call_remote", "reliable")
func s_correct(pos: Vector3) -> void:
	if game == null or not is_instance_valid(game) or game.player == null:
		return
	var p: Player = game.player
	p.body.position = pos
	p.body.velocity = Vector3.ZERO
	p.position = pos


## Break/place sound for someone else's edit (before it is applied). Our own
## predicted edits come back unchanged and stay silent; so do liquids.
func _edit_sound(w: VoxelWorld, x: int, y: int, z: int, raw: int, i: int) -> void:
	if i >= 16:
		return  # a big batch (blast, flood): the first few are enough
	var cur := w.get_raw(x, y, z)
	if cur < 0 or (cur & 0xFFFF) == (raw & 0xFFFF):
		return
	var old_id := cur & 0xFFFF
	var new_id := raw & 0xFFFF
	if BlockRegistry.is_liquid(old_id) or BlockRegistry.is_liquid(new_id):
		return
	var at := Vector3(x + 0.5, y + 0.5, z + 0.5)
	if new_id == 0:
		Sfx.block("break", old_id, at)
	else:
		Sfx.block("place", new_id, at)


# ================================================================== client helpers

## VoxelWorld asks for a column (client).
func request_column(cc: Vector2i) -> void:
	_requests_out.append_array([cc.x, cc.y])


func _on_local_edit(x: int, y: int, z: int, raw: int) -> void:
	_edits_out.append_array([x, y, z, raw])


func send_player_data() -> void:
	if mode != Mode.CLIENT or game == null or game.player == null:
		return
	c_player_data.rpc_id(1, JSON.stringify(game.player.to_data()))


## Client: save and disconnect politely.
func leave() -> void:
	if mode == Mode.CLIENT:
		send_player_data()
		if not _edits_out.is_empty():
			c_edits.rpc_id(1, sync.epoch, _edits_out)
		await get_tree().create_timer(0.3).timeout
	stop()


func _ensure_remote(id: int, n: String) -> RemotePlayer:
	if remotes.has(id) and is_instance_valid(remotes[id]):
		return remotes[id]
	if game == null or not is_instance_valid(game):
		return null
	var r := RemotePlayer.new()
	r.setup(id, n)
	if mode == Mode.HOST and peers.has(id):
		r.make_proxy(self, game.world, bool(peers[id].creative))
	game.add_child(r)
	remotes[id] = r
	return r


func _remove_remote(id: int) -> void:
	var r = remotes.get(id)
	remotes.erase(id)
	if r != null and is_instance_valid(r):
		r.queue_free()


## Phase 26: a line from the game itself to everyone (and the host's chat).
func broadcast_notice(text: String) -> void:
	_broadcast_chat("", text)


# ================================================================== internet (Phase 26)

## Hosting over the internet: the host asks its router (UPnP) to pass the
## game's UDP port through, and learns its public address. `internet_status`
## is the line the pause menu shows; `internet_address` is "ip:port" when
## the router agreed.
var internet_status := ""
var internet_address := ""
var _upnp: UPNP
var _upnp_port := 0
var _upnp_thread: Thread


func open_internet(port: int) -> void:
	if _upnp_thread != null:
		return
	internet_status = "Opening the router for internet play..."
	internet_address = ""
	players_changed.emit()
	_upnp_thread = Thread.new()
	_upnp_thread.start(_upnp_work.bind(port))


func _upnp_work(port: int) -> void:
	var u := UPNP.new()
	var err := u.discover(2000, 2)
	var status := ""
	var addr := ""
	if err != UPNP.UPNP_RESULT_SUCCESS or u.get_gateway() == null or not u.get_gateway().is_valid_gateway():
		status = "Your router did not answer, so internet play needs the port opened by hand or a VPN app (see the guide)."
	else:
		var r := u.add_port_mapping(port, port, "Deepwild", "UDP", 0)
		var ext := u.query_external_address()
		if r != UPNP.UPNP_RESULT_SUCCESS:
			status = "Your router would not open port %d, so internet play needs the port opened by hand or a VPN app (see the guide)." % port
		elif ext == "" or is_private_address(ext):
			status = "The router opened port %d, but your internet provider shares one address between many homes, so friends can't reach it. Use a VPN app (see the guide)." % port
			_keep_mapping.call_deferred(u, port)
		else:
			addr = "%s:%d" % [ext, port]
			status = "Over the internet, friends join with: %s" % addr
			_keep_mapping.call_deferred(u, port)
	_upnp_done.call_deferred(status, addr)


func _keep_mapping(u: UPNP, port: int) -> void:
	_upnp = u
	_upnp_port = port


func _upnp_done(status: String, addr: String) -> void:
	if _upnp_thread != null:
		_upnp_thread.wait_to_finish()
		_upnp_thread = null
	if mode != Mode.HOST:
		close_internet()
		return
	internet_status = status
	internet_address = addr
	_log(status)
	players_changed.emit()


func close_internet() -> void:
	if _upnp_thread != null:
		_upnp_thread.wait_to_finish()
		_upnp_thread = null
	if _upnp != null and _upnp_port > 0:
		_upnp.delete_port_mapping(_upnp_port, "UDP")
	_upnp = null
	_upnp_port = 0
	internet_status = ""
	internet_address = ""


## True for addresses that only work inside a home or a provider's network
## (10.x, 172.16-31.x, 192.168.x, 100.64-127.x shared by providers, 127.x).
static func is_private_address(a: String) -> bool:
	var p := a.split(".")
	if p.size() != 4:
		return false
	var b0 := p[0].to_int()
	var b1 := p[1].to_int()
	return b0 == 10 or b0 == 127 or (b0 == 172 and b1 >= 16 and b1 <= 31) or (b0 == 192 and b1 == 168) \
			or (b0 == 100 and b1 >= 64 and b1 <= 127) or (b0 == 169 and b1 == 254)


# ================================================================== join codes (Phase 27)
## The relay server (see relay/README.md) passes game traffic between the
## host and joiners, so neither needs an open router port.
var relay: RelayLink


## The join-code server from the settings, or the built-in one.
func relay_server() -> String:
	var gs := get_node_or_null("/root/GameState")
	var s := "" if gs == null else String(gs.settings.get("relay_server", "")).strip_edges()
	return s if s != "" else RelayLink.DEFAULT_SERVER


func open_relay(port: int) -> void:
	close_relay()
	var server := relay_server()
	if server == "" or "--dw-no-relay" in OS.get_cmdline_user_args():
		return
	relay = RelayLink.new()
	relay.name = "Relay"
	add_child(relay)
	relay.code_ready.connect(_on_relay_code)
	relay.failed.connect(func(reason: String):
		_log("Join codes: " + reason)
		players_changed.emit())
	var wanted := ""
	if game != null and is_instance_valid(game) and game.get("level") is Dictionary:
		wanted = String(game.level.get("relay_code", ""))
	relay.start_host(server, port, wanted)


func _on_relay_code(c: String) -> void:
	_log("Join code: %s" % c)
	if game != null and is_instance_valid(game) and game.get("level") is Dictionary:
		game.level["relay_code"] = c
	players_changed.emit()


func close_relay() -> void:
	if relay != null:
		relay.stop()
		relay.queue_free()
		relay = null


## The pause-menu line for join codes ("" when not in use).
func relay_status() -> String:
	return "" if relay == null else relay.status
