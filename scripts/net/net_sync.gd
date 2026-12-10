class_name NetSync
extends Node
## Multiplayer part 2: everything besides terrain and players. Lives under
## NetSession as "Sync" (same node path on every machine).
##
## * Creatures run only on the host. Joiners get a snapshot of nearby
##   creatures 10 times a second and show MobPuppets; their hits are sent to
##   the host, which checks reach and applies the damage. Host creatures
##   chase, shoot and blow up joiners through their stand-ins (RemotePlayer
##   proxies); the damage is passed on to the joiner's game.
## * Dropped items exist on the host. Joiners see copies; the host decides
##   who picks an item up and sends it to that player. A joiner's own drops
##   (mined blocks, thrown items, death) are made by the host.
## * Chests and furnaces stay on the host. A joiner who opens one gets its
##   contents and live updates while it is open; their changes are sent back.
## * Rifts take the whole group: when anyone (host or joiner) goes through,
##   the host's world changes dimension and every joiner follows. `epoch`
##   counts these changes so late messages about the old world are ignored.

const MOB_INTERVAL := 0.1
const BOX_INTERVAL := 0.25
const NEAR := 80.0
const HIT_REACH := 6.0
const HIT_COOLDOWN_MS := 150
const MAX_HIT := 12
const DROP_REACH := 10.0
const BOX_REACH := 8.0

var net: Node
## Bumped each time the host's world changes dimension.
var epoch := 0
## Host: id -> DroppedItem. Joiner: id -> copy.
var items := {}
## Joiner: creature id -> MobPuppet.
var puppets := {}
var hits_applied := 0
var drops_made := 0
var booms := 0
var _next_item := 1
var _mob_t := 0.0
var _box_t := 0.0
var _mob_index := {}
## Joiner: the chest/furnace being opened {"pos", "kind", "shown"}.
var _box := {}
var _applying := false
var _hooked := {}


func _ready() -> void:
	net = get_parent()


func reset() -> void:
	for d in items.values():
		if is_instance_valid(d) and d.remote_copy:
			d.queue_free()
	items.clear()
	for p in puppets.values():
		if is_instance_valid(p):
			p.queue_free()
	puppets.clear()
	_box = {}
	_hooked.clear()
	for b in boats.values():
		if is_instance_valid(b):
			b.queue_free()
	boats.clear()
	epoch = 0


func _game_ok() -> bool:
	return net.game != null and is_instance_valid(net.game) and net.game.world != null


func _process(dt: float) -> void:
	if not net.is_host() or not _game_ok():
		return
	_mob_t += dt
	if _mob_t >= MOB_INTERVAL:
		_mob_t = 0.0
		_send_mobs()
	_drive_rides(dt)
	_boat_t += dt
	if _boat_t >= MOB_INTERVAL:
		_boat_t = 0.0
		_send_boats()
	_box_t += dt
	if _box_t >= BOX_INTERVAL:
		_box_t = 0.0
		for id in net._welcomed():
			_push_box(id, net.peers[id])


func _near_peers(at: Vector3) -> Array:
	var out := []
	for id in net._welcomed():
		if Vector3(net.peers[id].pos).distance_to(at) <= NEAR:
			out.append(id)
	return out


# ================================================================== creatures

func _kind_index(key: String) -> int:
	if _mob_index.is_empty():
		var ks := MobRegistry.keys()
		for i in ks.size():
			_mob_index[ks[i]] = i
	return int(_mob_index.get(key, 0))


func _send_mobs() -> void:
	var g = net.game
	if g.mobs == null:
		return
	var list: Array = g.mobs.mobs()
	for id in net._welcomed():
		var at: Vector3 = net.peers[id].pos
		var ids := PackedInt32Array()
		var kinds := PackedByteArray()
		var vals := PackedFloat32Array()
		var flags := PackedInt32Array()
		for m: Mob in list:
			if m.body.position.distance_to(at) > NEAR:
				continue
			ids.append(m.net_id)
			kinds.append(_kind_index(m.def.key))
			vals.append_array([m.body.position.x, m.body.position.y, m.body.position.z, m.yaw, m.swim_pitch if m.def.aquatic else m._look_pitch])
			flags.append(m.net_flags())
		s_mobs.rpc_id(id, epoch, ids, kinds, vals, flags)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func s_mobs(ep: int, ids: PackedInt32Array, kinds: PackedByteArray, vals: PackedFloat32Array, flags: PackedInt32Array) -> void:
	if ep != epoch or not _game_ok():
		return
	var g = net.game
	var keys := MobRegistry.keys()
	var seen := {}
	for i in ids.size():
		var id := ids[i]
		seen[id] = true
		var p = puppets.get(id)
		if p == null or not is_instance_valid(p):
			if kinds[i] >= keys.size():
				continue
			p = MobPuppet.new()
			p.setup(id, MobRegistry.get_def(keys[kinds[i]]), g.world)
			g.puppet_root().add_child(p)
			puppets[id] = p
		var o := i * 5
		p.push(Vector3(vals[o], vals[o + 1], vals[o + 2]), vals[o + 3], vals[o + 4], flags[i])
	for id in puppets.keys():
		if not seen.has(id):
			var p = puppets[id]
			puppets.erase(id)
			if is_instance_valid(p) and not p.vitals.dead:
				p.queue_free()


## Joiner: the player lay down in a bed.
func client_sleep() -> void:
	c_sleep.rpc_id(1, epoch)


@rpc("any_peer", "call_remote", "reliable")
func c_sleep(ep: int) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	info["sleep_until"] = Time.get_ticks_msec() + 10000


## Host: every joiner is in bed.
func joiners_asleep() -> bool:
	var now := Time.get_ticks_msec()
	for id in net._welcomed():
		if int(net.peers[id].get("sleep_until", 0)) < now:
			return false
	return true


## Host: the night was skipped; joiners wake up.
func everyone_wake(t: float) -> void:
	for id in net._welcomed():
		net.peers[id]["sleep_until"] = 0
		s_wake.rpc_id(id, t)


@rpc("authority", "call_remote", "reliable")
func s_wake(t: float) -> void:
	var g = net.game
	if g != null and is_instance_valid(g):
		g.time_of_day = t
		g.wake_up()
		g.hud.toast("Good morning")


## Joiner: the player fed an animal.
func client_feed(id: int, item_key: String) -> void:
	c_feed.rpc_id(1, epoch, id, item_key)


@rpc("any_peer", "call_remote", "reliable")
func c_feed(ep: int, id: int, item_key: String) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	for m: Mob in net.game.mobs.mobs():
		if m.net_id == id:
			if Vector3(info.pos).distance_to(m.body.position) <= HIT_REACH + 2.0:
				m.feed(item_key)
			return


## Joiner: the player hit a creature.
func client_hit(id: int, amount: int) -> void:
	c_hit.rpc_id(1, epoch, id, amount)


@rpc("any_peer", "call_remote", "reliable")
func c_hit(ep: int, id: int, amount: int) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var now := Time.get_ticks_msec()
	if now - int(info.get("hit_t", 0)) < HIT_COOLDOWN_MS:
		return
	info.hit_t = now
	for m: Mob in net.game.mobs.mobs():
		if m.net_id != id:
			continue
		var eye: Vector3 = Vector3(info.pos) + Vector3(0, 1.6, 0)
		var c := m.body.position + Vector3(0, m.def.height * 0.5, 0)
		if eye.distance_to(c) > HIT_REACH + m.def.half_width:
			return
		var dmg := 1000 if info.creative else clampi(amount, 1, MAX_HIT)
		if m.hurt(dmg, info.pos, "player"):
			hits_applied += 1
			Mob.note_attack(net.remotes.get(multiplayer.get_remote_sender_id()), m)
		return


# ---- players hitting players (Phase 26)

## Counts for tests.
var pvp_hits := 0
var pvp_refused := 0


## A player hits another player's figure: on the host it is decided here,
## a joiner asks the host. Returns true when the hit went out.
func player_hits_player(victim_peer: int, dmg: int, from: Vector3) -> bool:
	if not _game_ok() or not net.is_active():
		return false
	if net.is_host():
		return _apply_pvp(1, victim_peer, dmg, from)
	c_hit_player.rpc_id(1, epoch, victim_peer, dmg)
	return true


@rpc("any_peer", "call_remote", "reliable")
func c_hit_player(ep: int, victim_peer: int, dmg: int) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var now := Time.get_ticks_msec()
	if now - int(info.get("hit_t", 0)) < HIT_COOLDOWN_MS:
		return
	info.hit_t = now
	var attacker := multiplayer.get_remote_sender_id()
	if victim_peer == attacker:
		return
	var vpos := _peer_position(victim_peer)
	if vpos == Vector3.INF or Vector3(info.pos).distance_to(vpos) > HIT_REACH + 1.0:
		return
	_apply_pvp(attacker, victim_peer, clampi(dmg, 1, MAX_HIT), Vector3(info.pos))


## Host: where a player stands (1 = the host), or INF if unknown.
func _peer_position(peer: int) -> Vector3:
	if peer == 1:
		if net.dedicated or net.game.player == null:
			return Vector3.INF
		return net.game.player.body.position
	if not net.peers.has(peer):
		return Vector3.INF
	return Vector3(net.peers[peer].pos)


func _player_node(peer: int) -> Node:
	if peer == 1:
		return null if net.dedicated else net.game.player
	return net.remotes.get(peer)


## Host: the hit lands if the world allows players to hurt each other.
func _apply_pvp(attacker: int, victim: int, dmg: int, from: Vector3) -> bool:
	var g = net.game
	if not bool(g.pvp):
		pvp_refused += 1
		var msg := "Players can't hurt each other in this world (the host can switch it on in the pause menu)"
		if attacker == 1:
			g.hud.toast(msg)
		elif net.peers.has(attacker):
			net.s_chat.rpc_id(attacker, "", msg)
		return false
	var vnode := _player_node(victim)
	if vnode == null:
		return false
	var hit := false
	if victim == 1:
		hit = g.player.vitals.damage(dmg, "player", from)
	else:
		hurt_peer(victim, dmg, "player", from)
		hit = true
	if hit:
		pvp_hits += 1
		Mob.note_attack(_player_node(attacker), vnode)
	return hit


## Host: a creature or blast hurt a joiner's stand-in.
func hurt_peer(peer: int, amount: int, cause: String, from: Vector3) -> void:
	s_hurt.rpc_id(peer, amount, cause, from)


@rpc("authority", "call_remote", "reliable")
func s_hurt(amount: int, cause: String, from: Vector3) -> void:
	if _game_ok() and net.game.player != null and not net.game.spawn_pending:
		net.game.player.vitals.damage(amount, cause, from)


func arrow_fired(from: Vector3, vel: Vector3, kind: String = "arrow", cause: String = "") -> void:
	for id in _near_peers(from):
		s_arrow.rpc_id(id, epoch, from, vel, kind, cause)


@rpc("authority", "call_remote", "unreliable", 2)
func s_arrow(ep: int, from: Vector3, vel: Vector3, kind: String, cause: String = "") -> void:
	if ep != epoch or not _game_ok():
		return
	var a := Arrow.fire(net.game.puppet_root(), net.game.world, from, vel, 0, null, kind, cause)
	a.visual = true


## Most damage a joiner's arrow may do, and its top speed (Phase 16).
const MAX_ARROW_DAMAGE := 24
const MAX_ARROW_SPEED := 60.0
## Shots seen per joiner (tests).
var shots_applied := 0


## Joiner: the player shot an arrow; the host fires the real one.
func client_shoot(from: Vector3, vel: Vector3, dmg: int, cause: String) -> void:
	c_shoot.rpc_id(1, epoch, from, vel, dmg, cause)


@rpc("any_peer", "call_remote", "reliable")
func c_shoot(ep: int, from: Vector3, vel: Vector3, dmg: int, cause: String) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var now := Time.get_ticks_msec()
	if now - int(info.get("shoot_t", 0)) < 250:
		return
	info.shoot_t = now
	# Must start at the shooter's head, at a sane speed and damage.
	if from.distance_to(Vector3(info.pos) + Vector3(0, 1.6, 0)) > 2.5 or vel.length() > MAX_ARROW_SPEED:
		return
	if not cause in ["", "ember", "frost"]:
		cause = ""
	var shooter: Node = net.remotes.get(multiplayer.get_remote_sender_id())
	Arrow.fire(net.game.drops, net.game.world, from, vel, clampi(dmg, 1, MAX_ARROW_DAMAGE), shooter, "arrow", cause)
	shots_applied += 1


func explosion_fx(center: Vector3) -> void:
	for id in _near_peers(center):
		s_boom.rpc_id(id, epoch, center)


@rpc("authority", "call_remote", "reliable")
func s_boom(ep: int, center: Vector3) -> void:
	if ep == epoch and _game_ok():
		booms += 1
		Explosion.show_fx(net.game.puppet_root(), center)


# ================================================================== dropped items

## Host: a new item, or one whose count changed.
func item_added(d: DroppedItem) -> void:
	if d.net_id == 0:
		d.net_id = _next_item
		_next_item += 1
	items[d.net_id] = d
	for id in net._welcomed():
		_send_item(id, d)


func _send_item(peer: int, d: DroppedItem) -> void:
	s_item.rpc_id(peer, epoch, d.net_id, d.stack.to_data(), d.body.position, d.body.velocity)


func item_removed(id: int) -> void:
	items.erase(id)
	for p in net._welcomed():
		s_item_gone.rpc_id(p, epoch, id)


@rpc("authority", "call_remote", "reliable")
func s_item(ep: int, id: int, data: Dictionary, pos: Vector3, vel: Vector3) -> void:
	if ep != epoch or not _game_ok():
		return
	var st := ItemStack.from_data(data)
	if st == null:
		return
	var old = items.get(id)
	if old != null and is_instance_valid(old):
		old.stack = st
		return
	var d := DroppedItem.make(net.game.drops, net.game.world, pos, st, Vector3(0, 0.01, 0))
	d.body.velocity = vel
	d.remote_copy = true
	d.net_id = id
	items[id] = d


@rpc("authority", "call_remote", "reliable")
func s_item_gone(ep: int, id: int) -> void:
	if ep != epoch:
		return
	var d = items.get(id)
	items.erase(id)
	if d != null and is_instance_valid(d):
		d.queue_free()


## Joiner: their game wants to drop something; the host makes it.
func client_drop(st: ItemStack, pos: Vector3, impulse: Vector3) -> void:
	c_drop.rpc_id(1, epoch, st.to_data(), pos, impulse)


@rpc("any_peer", "call_remote", "reliable")
func c_drop(ep: int, data: Dictionary, pos: Vector3, vel: Vector3) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	if pos.distance_to(info.pos) > DROP_REACH or vel.length() > 20.0:
		return
	var st := ItemStack.from_data(data)
	if st == null:
		return
	var d := DroppedItem.spawn(net.game.drops, net.game.world, pos, st, vel)
	if d != null and vel.length() > 4.0:
		d.age = -1.0  # thrown: don't fly straight back
	drops_made += 1


## Host: items picked up by a joiner's stand-in go to their game.
func give_peer(peer: int, key: String, count: int, meta: Dictionary) -> void:
	s_give.rpc_id(peer, key, count, meta)


@rpc("authority", "call_remote", "reliable")
func s_give(key: String, count: int, meta: Dictionary) -> void:
	if not _game_ok() or net.game.player == null or not ItemRegistry.exists(key):
		return
	var p: Player = net.game.player
	var left := p.inventory.add_item(key, count, meta)
	if left < count:
		p.on_item_picked(key, count - left)
	if left > 0:
		var st := ItemStack.new(key, left)
		st.meta = meta
		client_drop(st, p.body.position + Vector3(0, 1.0, 0), Vector3(0, 2.0, 0))


## Joiner: ask for everything already lying around once the game is ready.
func client_ready() -> void:
	c_ready.rpc_id(1, epoch)


@rpc("any_peer", "call_remote", "reliable")
func c_ready(ep: int) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var id: int = multiplayer.get_remote_sender_id()
	for d in items.values():
		if is_instance_valid(d):
			_send_item(id, d)


# ================================================================== chests and furnaces

func client_open(kind: String, pos: Vector3i) -> void:
	_box = {"pos": pos, "kind": kind, "shown": false}
	c_open.rpc_id(1, epoch, pos)


func client_close() -> void:
	if _box.is_empty():
		return
	_box = {}
	c_close.rpc_id(1, epoch)


func _box_kind(pos: Vector3i) -> String:
	var id: int = net.game.world.get_block(pos.x, pos.y, pos.z)
	if id <= 0:
		return ""
	var key := BlockRegistry.get_def(id).key
	if key == "chest":
		return "chest"
	if key == "furnace" or key == "lit_furnace":
		return "furnace"
	return ""


func _box_obj(kind: String, pos: Vector3i):
	return net.game.chests.get_chest(pos) if kind == "chest" else net.game.furnaces.get_furnace(pos)


@rpc("any_peer", "call_remote", "reliable")
func c_open(ep: int, pos: Vector3i) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var eye: Vector3 = Vector3(info.pos) + Vector3(0, 1.6, 0)
	if eye.distance_to(Vector3(pos) + Vector3(0.5, 0.5, 0.5)) > BOX_REACH or _box_kind(pos) == "":
		return
	info.open = pos
	info.open_sent = ""
	_push_box(multiplayer.get_remote_sender_id(), info)


@rpc("any_peer", "call_remote", "reliable")
func c_close(_ep: int) -> void:
	var info: Dictionary = net._sender_info()
	if not info.is_empty():
		info.erase("open")


## Host: sends a joiner the contents of what they have open, when it changed.
func _push_box(peer: int, info: Dictionary) -> void:
	if not info.has("open"):
		return
	var pos: Vector3i = info.open
	var kind := _box_kind(pos)
	if kind == "":
		info.erase("open")
		s_box_gone.rpc_id(peer, epoch, pos)
		return
	var data: Dictionary = _box_obj(kind, pos).to_data()
	var js := JSON.stringify(data)
	if js == String(info.get("open_sent", "")):
		return
	info.open_sent = js
	s_box.rpc_id(peer, epoch, pos, kind, data)


@rpc("authority", "call_remote", "reliable")
func s_box(ep: int, pos: Vector3i, kind: String, data: Dictionary) -> void:
	if ep != epoch or not _game_ok():
		return
	var obj = _box_obj(kind, pos)
	_applying = true
	obj.apply_data(data)
	_applying = false
	var key: int = obj.get_instance_id()
	if not _hooked.has(key):
		_hooked[key] = true
		obj.changed.connect(_on_box_changed.bind(pos, obj))
	if not _box.is_empty() and _box.pos == pos and not _box.shown:
		_box.shown = true
		net.game.hud.open_shared_container(kind, obj)


@rpc("authority", "call_remote", "reliable")
func s_box_gone(ep: int, pos: Vector3i) -> void:
	if ep != epoch or not _game_ok():
		return
	if not _box.is_empty() and _box.pos == pos:
		_box = {}
		net.game.hud.close_shared_container()


func _on_box_changed(pos: Vector3i, obj) -> void:
	if _applying or _box.is_empty() or _box.pos != pos:
		return
	c_box.rpc_id(1, epoch, pos, obj.to_data())


@rpc("any_peer", "call_remote", "reliable")
func c_box(ep: int, pos: Vector3i, data: Dictionary) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch or not info.has("open") or info.open != pos:
		return
	var kind := _box_kind(pos)
	if kind == "":
		return
	var obj = _box_obj(kind, pos)
	if kind == "furnace":
		obj.apply_data(data, true)
	else:
		obj.apply_data(data)
	info.open_sent = JSON.stringify(obj.to_data())


# ================================================================== rifts (group travel)

## Joiner: stood in a rift long enough; the host takes everyone through.
func client_rift() -> void:
	c_rift.rpc_id(1, epoch)


@rpc("any_peer", "call_remote", "reliable")
func c_rift(ep: int) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var r = net.remotes.get(multiplayer.get_remote_sender_id())
	if r == null or not is_instance_valid(r) or r.body == null:
		return
	r.body.position = info.pos
	var rk := Rifts.rift_at(net.game.world, r.body)
	if rk != "":
		net.game.take_rift(rk)


## Host: the world just changed dimension. Everyone follows.
func host_travelled() -> void:
	epoch += 1
	items.clear()
	net.on_world_changed()
	var g = net.game
	while _game_ok() and g.spawn_pending:
		await get_tree().process_frame
	if not _game_ok() or not net.is_host():
		return
	var at: Vector3 = g.player.body.position
	for id in net._welcomed():
		var info: Dictionary = net.peers[id]
		info.pos = at
		info.last_ok = at
		info.has_pos = false
		info.erase("open")
		var r = net.remotes.get(id)
		if r != null and is_instance_valid(r):
			r.push_state(at, 0.0, 0.0, RemotePlayer.FLAG_TELEPORT)
		s_travel.rpc_id(id, epoch, g.dimension, at)


@rpc("authority", "call_remote", "reliable")
func s_travel(ep: int, dim: String, at: Vector3) -> void:
	epoch = ep
	for d in items.values():
		if is_instance_valid(d):
			d.queue_free()
	items.clear()
	for p in puppets.values():
		if is_instance_valid(p):
			p.queue_free()
	puppets.clear()
	_box = {}
	_hooked.clear()
	if _game_ok():
		net.game.client_travel(dim, at)


# ================================================================== Phase 19: joiners' pets, mounts and boats

## Joiner copies of the host's boats: net_id -> Boat (remote).
var boats := {}
var _boat_t := 0.0
var _ride_send_t := 0.0
var rides_driven := 0
const RIDE_TIMEOUT_MS := 600
const BOAT_REACH := 8.0


func _proxy(peer: int) -> Node3D:
	var r = net.remotes.get(peer)
	return r if r != null and is_instance_valid(r) else null


func _mob_by_id(id: int) -> Mob:
	for m: Mob in net.game.mobs.mobs():
		if m.net_id == id:
			return m
	return null


func _boat_by_id(id: int) -> Boat:
	for b in net.game.boats.get_children():
		if b is Boat and b.net_id == id and not b.is_queued_for_deletion():
			return b
	return null


## Joiner: right-click on a pet or mount; the host answers with s_companion.
func client_companion(id: int, held: String) -> void:
	c_companion.rpc_id(1, epoch, id, held)


@rpc("any_peer", "call_remote", "reliable")
func c_companion(ep: int, id: int, held: String) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var peer := multiplayer.get_remote_sender_id()
	var m := _mob_by_id(id)
	var proxy := _proxy(peer)
	if m == null or proxy == null or Vector3(info.pos).distance_to(m.body.position) > HIT_REACH + 2.0:
		return
	var res := Companions.use(proxy, m, held, bool(info.creative))
	if res.mount:
		var seat := int(res.get("seat", 0))
		var taken = m.passenger if seat == 1 else m.rider
		if taken != null and is_instance_valid(taken):
			res.mount = false
		else:
			if seat == 1:
				m.passenger = proxy
			else:
				m.rider = proxy
			info.riding = m
			info.seat = seat
			info.ride_wish = Vector3.ZERO
			info.ride_jump = false
	s_companion.rpc_id(peer, epoch, id, held, res)


@rpc("authority", "call_remote", "reliable")
func s_companion(ep: int, id: int, held: String, res: Dictionary) -> void:
	if ep != epoch or not _game_ok():
		return
	var pl = net.game.player
	var pup = puppets.get(id)
	pl.apply_companion_result(res, held, pup if pup != null and is_instance_valid(pup) else null)


## Joiner: steering while riding (sent at most 20 times a second).
func client_ride(wish: Vector3, jump: bool, dt: float) -> void:
	_ride_send_t -= dt
	if _ride_send_t > 0.0 and not jump:
		return
	_ride_send_t = 0.05
	c_ride.rpc_id(1, epoch, wish, jump)


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func c_ride(ep: int, wish: Vector3, jump: bool) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	info.ride_wish = wish.limit_length(1.0)
	info.ride_jump = jump or bool(info.get("ride_jump", false))
	info.ride_t = Time.get_ticks_msec()


func client_dismount() -> void:
	c_dismount.rpc_id(1, epoch)


@rpc("any_peer", "call_remote", "reliable")
func c_dismount(ep: int) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	_end_ride(info)


func _end_ride(info: Dictionary) -> void:
	var e = info.get("riding")
	if e != null and is_instance_valid(e):
		if int(info.get("seat", 0)) == 1:
			e.passenger = null
		else:
			e.rider = null
	info.erase("riding")
	info.erase("seat")


## Host: moves every boat or mount a joiner rides, with their steering.
func _drive_rides(dt: float) -> void:
	dt = minf(dt, 0.05)
	var now := Time.get_ticks_msec()
	for id in net._welcomed():
		var info: Dictionary = net.peers[id]
		var e = info.get("riding")
		if e == null:
			continue
		var proxy := _proxy(id)
		var seat := int(info.get("seat", 0))
		var sat = (e.passenger if seat == 1 else e.rider) if is_instance_valid(e) else null
		if not is_instance_valid(e) or proxy == null or sat != proxy or ("vitals" in e and e.vitals.dead):
			if is_instance_valid(e) and sat == proxy:
				if seat == 1:
					e.passenger = null
				else:
					e.rider = null
			info.erase("riding")
			info.erase("seat")
			s_unmount.rpc_id(id, epoch)
			continue
		if seat == 1:
			continue  # sits behind; whoever is in front steers
		var wish: Vector3 = info.get("ride_wish", Vector3.ZERO)
		if now - int(info.get("ride_t", 0)) > RIDE_TIMEOUT_MS:
			wish = Vector3.ZERO
		var jump := bool(info.get("ride_jump", false))
		info.ride_jump = false
		if e.has_method("ride_step"):
			e.ride_step(dt, wish, jump)
		else:
			e.step(dt, wish)
		rides_driven += 1


## Host: the joiner has to get off (the mount died, the boat broke).
@rpc("authority", "call_remote", "reliable")
func s_unmount(ep: int) -> void:
	if ep != epoch or not _game_ok():
		return
	var pl = net.game.player
	if pl.riding != null:
		pl.dismount()


## Is this joiner sitting on something the host moves? (Move checks allow
## the speed then.)
func riding_of(info: Dictionary) -> Node3D:
	var e = info.get("riding")
	return e if e != null and is_instance_valid(e) else null


# ---- boats

func _send_boats() -> void:
	var g = net.game
	if g.boats == null:
		return
	var list: Array = g.boats.get_children().filter(func(b): return b is Boat and not b.is_queued_for_deletion())
	for id in net._welcomed():
		var at: Vector3 = net.peers[id].pos
		var ids := PackedInt32Array()
		var vals := PackedFloat32Array()
		for b: Boat in list:
			if b.body.position.distance_to(at) > NEAR:
				continue
			ids.append(b.net_id)
			vals.append_array([b.body.position.x, b.body.position.y, b.body.position.z, b.yaw])
		s_boats.rpc_id(id, epoch, ids, vals)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func s_boats(ep: int, ids: PackedInt32Array, vals: PackedFloat32Array) -> void:
	if ep != epoch or not _game_ok():
		return
	var g = net.game
	var seen := {}
	for i in ids.size():
		var id := ids[i]
		seen[id] = true
		var pos := Vector3(vals[i * 4], vals[i * 4 + 1], vals[i * 4 + 2])
		var b = boats.get(id)
		if b == null or not is_instance_valid(b):
			b = Boat.new()
			b.remote = true
			g.boats.add_child(b)
			b.setup(g.world, pos, vals[i * 4 + 3])
			b.net_id = id
			boats[id] = b
		b.push(pos, vals[i * 4 + 3])
	for id in boats.keys():
		if not seen.has(id):
			var b = boats[id]
			boats.erase(id)
			if is_instance_valid(b):
				if g.player.riding == b:
					g.player.riding = null
				b.queue_free()


func client_place_boat(at: Vector3, p_yaw: float) -> void:
	c_place_boat.rpc_id(1, epoch, at, p_yaw)


@rpc("any_peer", "call_remote", "reliable")
func c_place_boat(ep: int, at: Vector3, p_yaw: float) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	if Vector3(info.pos).distance_to(at) > BOAT_REACH:
		return
	net.game.spawn_boat(at, p_yaw)


func client_boat_hit(id: int) -> void:
	c_boat_hit.rpc_id(1, epoch, id)


@rpc("any_peer", "call_remote", "reliable")
func c_boat_hit(ep: int, id: int) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var b := _boat_by_id(id)
	if b == null or Vector3(info.pos).distance_to(b.body.position) > BOAT_REACH:
		return
	if not (b.hit() or info.creative):
		return
	# Broken: whoever sat in it gets out; the boat drops as an item.
	b.drop_passenger()
	if b.rider != null and is_instance_valid(b.rider):
		if b.rider.has_method("dismount"):
			b.rider.dismount()
	if true:
		for pid in net._welcomed():
			if riding_of(net.peers[pid]) == b:
				net.peers[pid].erase("riding")
				s_unmount.rpc_id(pid, epoch)
	if not info.creative:
		DroppedItem.spawn(net.game.drops, net.game.world, b.body.position + Vector3(0, 0.5, 0), ItemStack.new("boat", 1), Vector3(0, 3, 0))
	b.remove_from_group("boats")
	b.queue_free()


func client_mount_boat(id: int) -> void:
	c_mount_boat.rpc_id(1, epoch, id)


@rpc("any_peer", "call_remote", "reliable")
func c_mount_boat(ep: int, id: int) -> void:
	var info: Dictionary = net._sender_info()
	if info.is_empty() or ep != epoch:
		return
	var peer := multiplayer.get_remote_sender_id()
	var b := _boat_by_id(id)
	var proxy := _proxy(peer)
	if b == null or proxy == null or Vector3(info.pos).distance_to(b.body.position) > BOAT_REACH:
		return
	var seat := 0
	if b.rider != null and is_instance_valid(b.rider):
		seat = 1  # Phase 23: the seat behind the rower
		if b.passenger != null and is_instance_valid(b.passenger):
			return
	if seat == 1:
		b.passenger = proxy
	else:
		b.rider = proxy
	info.riding = b
	info.seat = seat
	info.ride_wish = Vector3.ZERO
	s_mounted_boat.rpc_id(peer, epoch, id, seat)


@rpc("authority", "call_remote", "reliable")
func s_mounted_boat(ep: int, id: int, seat: int) -> void:
	if ep != epoch or not _game_ok():
		return
	var b = boats.get(id)
	if b != null and is_instance_valid(b) and net.game.player.riding == null:
		net.game.player.mount(b, seat)
