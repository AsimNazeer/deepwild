class_name RelayLink
extends Node
## Join codes over the internet (Phase 27). Talks to the Deepwild relay
## server (relay/deepwild_relay.py), which both the host and the joiners can
## always reach, so home routers and shared mobile addresses don't matter.
##
## The game's ENet traffic is left as it is: this node only carries its UDP
## packets to and from the relay.
## * Host: registers a room and gets a 6-letter code. For each joiner the
##   relay reports, a local socket talks to the host's own ENet server on
##   127.0.0.1, so to the game every joiner is just another connection.
## * Joiner: opens a local socket on 127.0.0.1; the game's ENet client
##   connects to it, and its packets go to the relay with the code.

signal code_ready(code: String)
signal accepted
signal failed(reason: String)

const MAGIC := "DWR1"
const DEFAULT_PORT := 24680
## The join-code server built into this version ("" = none; set one in
## Settings, Multiplayer).
const DEFAULT_SERVER := ""
const CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const CODE_LEN := 6
const PING_INTERVAL := 2.0
const ANSWER_TIMEOUT := 8.0
const LOCAL_IDLE_TIMEOUT := 60.0
const MAX_PER_FRAME := 256

enum Role { HOST, JOINER }

var role := Role.HOST
var code := ""
## The status line the pause menu shows.
var status := ""
var is_ready := false
## Joiner: the local port the game's ENet client must connect to.
var local_port := 0

var _relay := PacketPeerUDP.new()
## Packets are passed on a thread of their own, every millisecond, so the
## relay adds no frame-rate delay (ENet itself is polled each frame as on LAN).
var _thread: Thread
var _running := false
var _t_code := ""
var _t_ready := false
var _server := ""
var _port := DEFAULT_PORT
var _resolve_id := -1
var _resolved := false
var _game_port := 0
var _wanted := ""
var _magic := MAGIC.to_ascii_buffer()
## Host: joiner id -> PacketPeerUDP talking to the local ENet server.
var _locals := {}
var _local_seen := {}
## Joiner: socket the game's ENet client sends to, and its address.
var _local: PacketPeerUDP
var _client_port := 0


## "relay.example.com", "1.2.3.4" or "1.2.3.4:24680" -> [host, port].
static func split_server(text: String) -> Array:
	var t := text.strip_edges()
	var port := DEFAULT_PORT
	if t.count(":") == 1:
		port = t.get_slice(":", 1).to_int()
		t = t.get_slice(":", 0)
	return [t, port if port > 0 else DEFAULT_PORT]


## True when the text the player typed looks like a join code, not an address.
static func looks_like_code(text: String) -> bool:
	var t := text.strip_edges().to_upper().replace("-", "").replace(" ", "")
	if t.length() != CODE_LEN:
		return false
	for ch in t:
		if not CODE_ALPHABET.contains(ch):
			return false
	return true


static func clean_code(text: String) -> String:
	return text.strip_edges().to_upper().replace("-", "").replace(" ", "")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)


## Host: open a room for the ENet server on `game_port`. `wanted` asks for the
## same code as last time, so friends can keep using it.
func start_host(server: String, game_port: int, wanted: String = "") -> void:
	role = Role.HOST
	_game_port = game_port
	_wanted = wanted if looks_like_code(wanted) else ""
	_t_code = _wanted
	status = "Getting a join code..."
	_begin(server)


## Joiner: returns the local port the ENet client should connect to (0 on error).
func start_join(server: String, p_code: String) -> int:
	role = Role.JOINER
	code = clean_code(p_code)
	_t_code = code
	_local = PacketPeerUDP.new()
	if _local.bind(0, "127.0.0.1") != OK:
		return 0
	local_port = _local.get_local_port()
	status = "Looking for game %s..." % code
	_begin(server)
	return local_port


func _begin(server: String) -> void:
	var sp := split_server(server)
	_server = sp[0]
	_port = sp[1]
	if _server.is_valid_ip_address():
		_resolved = true
		_open()
	else:
		_resolve_id = IP.resolve_hostname_queue_item(_server, IP.TYPE_IPV4)


func _open() -> void:
	_relay.close()
	if _relay.bind(0) != OK:
		_fail("Could not open a network socket")
		return
	_relay.set_dest_address(_server, _port)
	_running = true
	_thread = Thread.new()
	_thread.start(_loop)


func _fail(reason: String) -> void:
	status = reason
	is_ready = false
	failed.emit(reason)


func stop() -> void:
	if _thread != null:
		_running = false
		_thread.wait_to_finish()
		_thread = null
	if _resolved and _relay.is_bound() and role == Role.JOINER and _t_ready:
		_send("X", PackedByteArray())
	_relay.close()
	for id in _locals:
		_locals[id].close()
	_locals.clear()
	_local_seen.clear()
	if _local != null:
		_local.close()
		_local = null
	if _resolve_id >= 0:
		IP.erase_resolve_item(_resolve_id)
		_resolve_id = -1
	is_ready = false
	_t_ready = false
	set_process(false)


func _exit_tree() -> void:
	stop()


func _process(_dt: float) -> void:
	if not _resolved and _resolve_id >= 0:
		_poll_resolve()


func _poll_resolve() -> void:
	match IP.get_resolve_item_status(_resolve_id):
		IP.RESOLVER_STATUS_DONE:
			var ip := IP.get_resolve_item_address(_resolve_id)
			IP.erase_resolve_item(_resolve_id)
			_resolve_id = -1
			if ip == "":
				_fail("Could not find the join-code server %s" % _server)
				return
			_server = ip
			_resolved = true
			_open()
		IP.RESOLVER_STATUS_ERROR, IP.RESOLVER_STATUS_NONE:
			IP.erase_resolve_item(_resolve_id)
			_resolve_id = -1
			_fail("Could not find the join-code server %s (check the internet connection)" % _server)


# ------------------------------------------------------------------ thread
# Everything below runs on the relay thread; it reaches the game only
# through call_deferred.

func _loop() -> void:
	var start := Time.get_ticks_msec()
	var last_hello := -100000
	while _running:
		var now := Time.get_ticks_msec()
		var gap := 1000 if not _t_ready else int(PING_INTERVAL * 1000.0)
		if now - last_hello >= gap:
			last_hello = now
			if role == Role.HOST or not _t_ready:
				_hello()
			else:
				_send("P", PackedByteArray())
		if not _t_ready and now - start > ANSWER_TIMEOUT * 1000.0:
			_fail.call_deferred("Could not reach the join-code server %s" % _server)
			return
		if not _pump_relay():
			return
		if role == Role.HOST:
			_pump_host_locals(now)
		else:
			_pump_joiner_local()
		OS.delay_usec(1000)


func _hello() -> void:
	if role == Role.HOST:
		_send("H", _t_code.to_ascii_buffer())
	else:
		_send("J", _t_code.to_ascii_buffer())


func _send(kind: String, body: PackedByteArray) -> void:
	var pkt := _magic.duplicate()
	pkt.append(kind.unicode_at(0))
	pkt.append_array(body)
	_relay.put_packet(pkt)


## Main thread: the relay gave (or renewed) the host's code.
func _got_code(c: String) -> void:
	var fresh := c != code or not is_ready
	code = c
	is_ready = true
	status = "Friends anywhere join with code: %s" % code
	if fresh:
		code_ready.emit(code)


## Main thread: the relay let the joiner in.
func _got_accept() -> void:
	if not is_ready:
		is_ready = true
		status = "Joined game %s" % code
		accepted.emit()


## Returns false when the thread should stop.
func _pump_relay() -> bool:
	var n := 0
	while _relay.get_available_packet_count() > 0 and n < MAX_PER_FRAME:
		n += 1
		var pkt := _relay.get_packet()
		if pkt.size() < 5 or pkt.slice(0, 4) != _magic:
			continue
		var kind := char(pkt[4])
		match kind:
			"D":
				if role == Role.HOST:
					if pkt.size() < 7:
						continue
					var id := (pkt[5] << 8) | pkt[6]
					var sock := _local_for(id)
					if sock != null:
						sock.put_packet(pkt.slice(7))
						_local_seen[id] = Time.get_ticks_msec()
				elif _local != null and _client_port > 0:
					_local.put_packet(pkt.slice(5))
			"C":
				var c := pkt.slice(5).get_string_from_ascii()
				if c != _t_code or not _t_ready:
					_t_code = c
					_t_ready = true
					_got_code.call_deferred(c)
			"A":
				if not _t_ready:
					_t_ready = true
					_got_accept.call_deferred()
			"X":
				if role == Role.HOST and pkt.size() >= 7:
					_drop_local((pkt[5] << 8) | pkt[6])
			"E":
				var why := pkt.slice(5).get_string_from_utf8()
				if role == Role.JOINER or not _t_ready:
					_t_ready = false
					_fail.call_deferred(why)
					return false
	return true


func _local_for(id: int) -> PacketPeerUDP:
	if _locals.has(id):
		return _locals[id]
	var s := PacketPeerUDP.new()
	if s.bind(0, "127.0.0.1") != OK:
		return null
	s.set_dest_address("127.0.0.1", _game_port)
	_locals[id] = s
	_local_seen[id] = Time.get_ticks_msec()
	return s


func _drop_local(id: int) -> void:
	if _locals.has(id):
		_locals[id].close()
		_locals.erase(id)
		_local_seen.erase(id)


func _pump_host_locals(now: int) -> void:
	for id in _locals.keys():
		var s: PacketPeerUDP = _locals[id]
		var n := 0
		while s.get_available_packet_count() > 0 and n < MAX_PER_FRAME:
			n += 1
			var data := s.get_packet()
			var body := PackedByteArray([(id >> 8) & 0xff, id & 0xff])
			body.append_array(data)
			_send("D", body)
			_local_seen[id] = now
		if now - int(_local_seen[id]) > LOCAL_IDLE_TIMEOUT * 1000.0:
			_send("X", PackedByteArray([(id >> 8) & 0xff, id & 0xff]))
			_drop_local(id)


func _pump_joiner_local() -> void:
	if _local == null:
		return
	var n := 0
	while _local.get_available_packet_count() > 0 and n < MAX_PER_FRAME:
		n += 1
		var data := _local.get_packet()
		if _client_port == 0:
			_client_port = _local.get_packet_port()
			_local.set_dest_address("127.0.0.1", _client_port)
		if _t_ready:
			_send("D", data)
