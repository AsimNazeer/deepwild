class_name Circuits
extends RefCounted
## Glowdust circuits (Phase 18). Power comes from Levers, Buttons, Pressure
## Plates and Glowdust Blocks, runs along Glowdust Trails (losing 1 per
## block, so a trail reaches 15 blocks) and switches what it touches:
## Signal Lamps light up, doors open, Pushers push.
##
## Runs where the world is authoritative (single player and the host);
## joiners just see the blocks change. All state lives in the blocks' state
## bits, so saving needs nothing extra.

const MAX_POWER := 15
## A trail network bigger than this is cut off (keeps a frame cheap).
const MAX_NETWORK := 2048
## Buttons stay pressed this long (s).
const BUTTON_TIME := 1.0
## Pushers move at most this many blocks in a row.
const PUSH_LIMIT := 12
const PLATE_INTERVAL := 0.1
## Updates handled per frame (the rest wait for the next frame).
const BUDGET := 64

static var TRAIL := -1
static var TRAIL_ON := -1
static var LEVER := -1
static var BUTTON := -1
static var PLATE := -1
static var GLOW_BLOCK := -1
static var LAMP := -1
static var LAMP_ON := -1
static var PUSHER := -1
static var HEAD := -1
## Phase 21 parts.
static var RELAY := -1
static var RELAY_ON := -1
static var INVERTER := -1
static var INVERTER_ON := -1
static var CLING := -1
## One delay step of a Relay or Inverter (s).
const STEP := 0.1
## 1 = the block matters to circuits (changes near it are looked at).
static var relevant := PackedByteArray()
## Blocks a Pusher will not move (block entities, rifts, bedrock...).
static var unmovable := PackedByteArray()
static var _ids_ready := false

var world
var _queue: Dictionary = {}
var _buttons: Dictionary = {}   # Vector3i -> seconds left
var _plates: Dictionary = {}    # Vector3i -> true while pressed
var _plate_t := 0.0
var _applying := false
## Relays / Inverters waiting to switch: Vector3i -> [seconds left, on?].
var _timers: Dictionary = {}
## Counters for tests.
var pushes := 0
var pulls := 0


func _init(p_world) -> void:
	world = p_world
	init_ids()


static func init_ids() -> void:
	if _ids_ready or BlockRegistry.count() == 0:
		return
	TRAIL = BlockRegistry.id_of("glowdust_trail")
	TRAIL_ON = BlockRegistry.id_of("glowdust_trail_on")
	LEVER = BlockRegistry.id_of("lever")
	BUTTON = BlockRegistry.id_of("stone_button")
	PLATE = BlockRegistry.id_of("stone_plate")
	GLOW_BLOCK = BlockRegistry.id_of("glowdust_block")
	LAMP = BlockRegistry.id_of("signal_lamp")
	LAMP_ON = BlockRegistry.id_of("signal_lamp_on")
	PUSHER = BlockRegistry.id_of("pusher")
	HEAD = BlockRegistry.id_of("pusher_head")
	RELAY = BlockRegistry.id_of("glowdust_relay")
	RELAY_ON = BlockRegistry.id_of("glowdust_relay_on")
	INVERTER = BlockRegistry.id_of("glowdust_inverter")
	INVERTER_ON = BlockRegistry.id_of("glowdust_inverter_on")
	CLING = BlockRegistry.id_of("clinging_pusher")
	var n := BlockRegistry.count()
	relevant.resize(n)
	relevant.fill(0)
	unmovable.resize(n)
	unmovable.fill(0)
	BlockShapes.link_tbl.resize(n)
	BlockShapes.link_tbl.fill(0)
	for id in [TRAIL, TRAIL_ON, LEVER, BUTTON, PLATE, GLOW_BLOCK, LAMP, LAMP_ON, PUSHER, HEAD, RELAY, RELAY_ON, INVERTER, INVERTER_ON, CLING]:
		if id > 0:
			relevant[id] = 1
	for id in [TRAIL, TRAIL_ON, LEVER, BUTTON, PLATE, GLOW_BLOCK, LAMP, LAMP_ON, PUSHER, RELAY, RELAY_ON, INVERTER, INVERTER_ON, CLING]:
		if id > 0:
			BlockShapes.link_tbl[id] = 1
	for d in BlockRegistry.defs:
		if d.shape == BlockShapes.Shape.DOOR:
			relevant[d.id] = 1
			unmovable[d.id] = 1
		if d.hardness < 0.0 or d.key in ["chest", "furnace", "lit_furnace", "brewing_stand", "bed", "rift", "enchanting_table", "anvil", "pusher_head"]:
			unmovable[d.id] = 1
		if d.key.ends_with("rift") or d.key.ends_with("_rift"):
			unmovable[d.id] = 1
	_ids_ready = true


static func is_trail(id: int) -> bool:
	return id >= 0 and (id == TRAIL or id == TRAIL_ON)


static func is_pusher(id: int) -> bool:
	return id > 0 and (id == PUSHER or id == CLING)


## Relays and Inverters: one-way parts with a facing (state bits 0-1).
static func is_diode(id: int) -> bool:
	return id > 0 and (id == RELAY or id == RELAY_ON or id == INVERTER or id == INVERTER_ON)


static func diode_on(id: int) -> bool:
	return id > 0 and (id == RELAY_ON or id == INVERTER_ON)


## Solid full blocks carry power to what touches them (Phase 21): stone,
## planks and the like, but not circuit parts or see-through blocks.
static func is_conductor(id: int) -> bool:
	if id <= 0 or id >= relevant.size() or relevant[id] == 1:
		return false
	return BlockRegistry.render_tbl[id] == BlockDef.Render.CUBE and BlockRegistry.opaque_tbl[id] == 1 and BlockRegistry.solid_tbl[id] == 1

## Called by VoxelWorld.set_raw for every change.
func notify(p: Vector3i, old_raw: int, new_raw: int) -> void:
	if _applying:
		return
	var old := old_raw & 0xFFFF
	var id := new_raw & 0xFFFF
	var rel := (old > 0 and old < relevant.size() and relevant[old] == 1) or (id > 0 and id < relevant.size() and relevant[id] == 1)
	if not rel:
		return
	_queue[p] = true
	# A button pressed by anyone (also a joiner's edit) springs back later.
	if id == BUTTON and ((new_raw >> 16) & 1) != 0:
		_buttons[p] = BUTTON_TIME
	# A Pusher taken away takes its head with it.
	if is_pusher(old) and id != old and ((old_raw >> 16) & 8) != 0:
		var f := (old_raw >> 16) & 7
		var hp: Vector3i = p + BlockShapes.DIRS6[f]
		if world.get_block(hp.x, hp.y, hp.z) == HEAD:
			_put_raw(hp, BlockRegistry.AIR)
	# A head knocked off: the Pusher counts as pulled back.
	if old == HEAD and id != HEAD:
		var f2 := (old_raw >> 16) & 7
		var bp: Vector3i = p - BlockShapes.DIRS6[f2]
		var braw: int = world.get_raw(bp.x, bp.y, bp.z)
		if braw > 0 and is_pusher(braw & 0xFFFF) and ((braw >> 16) & 8) != 0:
			_put_raw(bp, (braw & 0xFFFF) | ((((braw >> 16) & 0xFF) & ~8) << 16))
			_queue[bp] = true


func update(dt: float) -> void:
	if not _ids_ready:
		init_ids()
		if not _ids_ready:
			return
	_tick_buttons(dt)
	_tick_timers(dt)
	_plate_t -= dt
	if _plate_t <= 0.0:
		_plate_t = PLATE_INTERVAL
		_tick_plates()
	if _queue.is_empty():
		return
	var n := 0
	while not _queue.is_empty() and n < BUDGET:
		var p: Vector3i = _queue.keys()[0]
		_queue.erase(p)
		update_from(p)
		n += 1


## Runs everything queued now (tests).
func settle(max_rounds: int = 20) -> void:
	for i in max_rounds:
		if _queue.is_empty():
			return
		var keys := _queue.keys()
		_queue.clear()
		for p in keys:
			update_from(p)


func _tick_buttons(dt: float) -> void:
	if _buttons.is_empty():
		return
	for p in _buttons.keys():
		_buttons[p] -= dt
		if _buttons[p] > 0.0:
			continue
		_buttons.erase(p)
		var raw: int = world.get_raw(p.x, p.y, p.z)
		if raw > 0 and (raw & 0xFFFF) == BUTTON and ((raw >> 16) & 1) != 0:
			world.set_raw(p.x, p.y, p.z, BUTTON | ((((raw >> 16) & 0xFF) & ~1) << 16))
			Sfx.play("click", Vector3(p) + Vector3(0.5, 0.5, 0.5), -6.0, 0.8)


## Phase 23: pending Relay / Inverter switches and pressed Buttons, so a
## circuit caught mid-change carries on after a save.
func to_data() -> Dictionary:
	var t := []
	for p: Vector3i in _timers:
		t.append([p.x, p.y, p.z, snappedf(float(_timers[p][0]), 0.001), 1 if _timers[p][1] else 0])
	var b := []
	for p: Vector3i in _buttons:
		b.append([p.x, p.y, p.z, snappedf(float(_buttons[p]), 0.001)])
	return {"timers": t, "buttons": b}


func from_data(d: Dictionary) -> void:
	_timers.clear()
	_buttons.clear()
	for e in d.get("timers", []):
		if e is Array and e.size() >= 5:
			_timers[Vector3i(int(e[0]), int(e[1]), int(e[2]))] = [maxf(float(e[3]), 0.0), int(e[4]) != 0]
	for e in d.get("buttons", []):
		if e is Array and e.size() >= 4:
			_buttons[Vector3i(int(e[0]), int(e[1]), int(e[2]))] = maxf(float(e[3]), 0.0)


## Relays and Inverters switch once their delay has run out.
func _tick_timers(dt: float) -> void:
	if _timers.is_empty():
		return
	for p in _timers.keys():
		var e: Array = _timers[p]
		e[0] -= dt
		if e[0] > 0.0:
			continue
		_timers.erase(p)
		var raw: int = world.get_raw(p.x, p.y, p.z)
		if raw <= 0 or not is_diode(raw & 0xFFFF):
			continue
		var id := raw & 0xFFFF
		var relay := id == RELAY or id == RELAY_ON
		var want_id := (RELAY_ON if e[1] else RELAY) if relay else (INVERTER_ON if e[1] else INVERTER)
		if want_id != id:
			_put_raw(p, want_id | (raw & ~0xFFFF))
			_queue[p] = true


## Pressure plates: pressed while a player or creature stands on one.
func _tick_plates() -> void:
	if PLATE < 0 or not world.is_inside_tree():
		return
	var now := {}
	for n in world.get_tree().get_nodes_in_group("living"):
		if not ("body" in n) or n.body == null or ("vitals" in n and n.vitals != null and n.vitals.dead):
			continue
		var bp: Vector3 = n.body.position
		var c := Vector3i(floori(bp.x), floori(bp.y + 0.05), floori(bp.z))
		if world.get_block(c.x, c.y, c.z) == PLATE:
			now[c] = true
	for c in now:
		if not _plates.has(c):
			var raw: int = world.get_raw(c.x, c.y, c.z)
			world.set_raw(c.x, c.y, c.z, PLATE | (1 << 16))
			if raw != (PLATE | (1 << 16)):
				Sfx.play("click", Vector3(c) + Vector3(0.5, 0.1, 0.5), -6.0, 1.1)
	for c in _plates:
		if not now.has(c) and world.get_block(c.x, c.y, c.z) == PLATE:
			world.set_raw(c.x, c.y, c.z, PLATE)
	_plates = now


# ------------------------------------------------------------------ power

## Power a source block gives out (0 = none).
static func source_power(raw: int) -> int:
	if raw <= 0:
		return 0
	var id := raw & 0xFFFF
	var st := (raw >> 16) & 0xFF
	if id == GLOW_BLOCK:
		return MAX_POWER
	if (id == LEVER or id == BUTTON or id == PLATE) and (st & 1) != 0:
		return MAX_POWER
	return 0


## Power level of a trail block (0 when not a trail).
static func trail_power(raw: int) -> int:
	if raw <= 0 or not is_trail(raw & 0xFFFF):
		return 0
	return (raw >> 16) & 15


## Trails next to this one: same level, or one step up or down.
func _trail_neighbours(c: Vector3i) -> Array:
	var out := []
	for f in 4:
		var d: Vector3i = BlockShapes.DIRS[f]
		for dy in [0, 1, -1]:
			var n: Vector3i = c + d + Vector3i(0, dy, 0)
			if is_trail(world.get_block(n.x, n.y, n.z)):
				out.append(n)
	return out


## Recomputes the trail network around `p` and everything it touches.
func update_from(p: Vector3i) -> void:
	var seeds: Array = [p]
	for d in BlockShapes.DIRS6:
		seeds.append(p + d)
	for f in 4:
		var d2: Vector3i = BlockShapes.DIRS[f]
		seeds.append(p + d2 + Vector3i(0, 1, 0))
		seeds.append(p + d2 + Vector3i(0, -1, 0))
	# Power can pass through a solid block next to p: its trails count too.
	for i in range(1, 7):
		var sb: Vector3i = seeds[i]
		if is_conductor(world.get_block(sb.x, sb.y, sb.z)):
			for d3 in BlockShapes.DIRS6:
				seeds.append(sb + d3)
	# 1. The connected trail cells.
	var comp := {}
	var stack: Array = []
	for s in seeds:
		if is_trail(world.get_block(s.x, s.y, s.z)) and not comp.has(s):
			comp[s] = true
			stack.append(s)
	while not stack.is_empty() and comp.size() < MAX_NETWORK:
		var c: Vector3i = stack.pop_back()
		for n in _trail_neighbours(c):
			if not comp.has(n):
				comp[n] = true
				stack.append(n)
	# 2. Power: sources touching a trail give 15, each step loses 1.
	var power := {}
	var buckets: Array = []
	buckets.resize(MAX_POWER + 1)
	for i in MAX_POWER + 1:
		buckets[i] = []
	for c in comp:
		var best := 0
		for d in BlockShapes.DIRS6:
			var n: Vector3i = c + d
			var nraw: int = world.get_raw(n.x, n.y, n.z)
			best = maxi(best, source_power(nraw))
			if best < MAX_POWER and nraw > 0:
				var nid := nraw & 0xFFFF
				if diode_on(nid) and feeds(n, c):
					best = MAX_POWER
				elif d.y >= 0 and is_conductor(nid) and strongly_powered(n):
					best = MAX_POWER
		power[c] = best
		if best > 0:
			buckets[best].append(c)
	for lvl in range(MAX_POWER, 1, -1):
		for c in buckets[lvl]:
			if power[c] != lvl:
				continue
			for n in _trail_neighbours(c):
				if comp.has(n) and power[n] < lvl - 1:
					power[n] = lvl - 1
					buckets[lvl - 1].append(n)
	# 3. Write the trails.
	for c in comp:
		var lv: int = power[c]
		var want := (TRAIL_ON if lv > 0 else TRAIL) | (lv << 16)
		if world.get_raw(c.x, c.y, c.z) != want:
			_put_raw(c, want)
	# 4. Everything the network (or p) touches.
	var touched := {}
	for s in seeds:
		touched[s] = true
	for c in comp:
		for d in BlockShapes.DIRS6:
			touched[c + d] = true
	# Solid blocks pass power on: look at what touches them too.
	for c in touched.keys():
		if is_conductor(world.get_block(c.x, c.y, c.z)):
			for d in BlockShapes.DIRS6:
				touched[c + d] = true
	for c in touched:
		_refresh(c)


## Does the Relay or Inverter at `n` send its output into `c`?
func feeds(n: Vector3i, c: Vector3i) -> bool:
	var raw: int = world.get_raw(n.x, n.y, n.z)
	if raw <= 0 or not diode_on(raw & 0xFFFF):
		return false
	return n + BlockShapes.DIRS[(raw >> 16) & 3] == c


## A solid block with a lit Lever, Button, Plate or Glowdust Block on it, or
## a Relay / Inverter pointing into it. It powers trails beside it too.
func strongly_powered(b: Vector3i) -> bool:
	for d in BlockShapes.DIRS6:
		var n: Vector3i = b + d
		var raw: int = world.get_raw(n.x, n.y, n.z)
		if raw <= 0:
			continue
		if source_power(raw) > 0 or feeds(n, b):
			return true
	return false


## A solid block that a live trail lies on, or that a trail runs into.
func weakly_powered(b: Vector3i) -> bool:
	var up: Vector3i = b + Vector3i(0, 1, 0)
	if trail_power(world.get_raw(up.x, up.y, up.z)) > 0:
		return true
	for f in 4:
		var t: Vector3i = b + BlockShapes.DIRS[f]
		if trail_power(world.get_raw(t.x, t.y, t.z)) > 0 and _trail_points_into(t, b):
			return true
	return false


## A trail end (or a lone dot) aims at the block in front of it.
func _trail_points_into(t: Vector3i, b: Vector3i) -> bool:
	var ns := _trail_neighbours(t)
	if ns.is_empty():
		return true
	if ns.size() != 1:
		return false
	var other: Vector3i = ns[0]
	var away := Vector2i(t.x - other.x, t.z - other.z)
	return away == Vector2i(b.x - t.x, b.z - t.z)


func conductor_powered(b: Vector3i) -> bool:
	return strongly_powered(b) or weakly_powered(b)


## A Relay or Inverter's input: power right behind it (a trail, a source, a
## powered block, or another Relay pointing at it).
func diode_input(c: Vector3i, raw: int) -> bool:
	var back: Vector3i = c - BlockShapes.DIRS[(raw >> 16) & 3]
	var braw: int = world.get_raw(back.x, back.y, back.z)
	if braw <= 0:
		return false
	if source_power(braw) > 0 or trail_power(braw) > 0 or feeds(back, c):
		return true
	return is_conductor(braw & 0xFFFF) and conductor_powered(back)


func _refresh_diode(c: Vector3i, raw: int) -> void:
	var id := raw & 0xFFFF
	var relay := id == RELAY or id == RELAY_ON
	var inp := diode_input(c, raw)
	var want := inp if relay else not inp
	if want == diode_on(id):
		_timers.erase(c)
		return
	if _timers.has(c) and _timers[c][1] == want:
		return
	var delay := (((raw >> 16) >> 2) & 3) + 1 if relay else 1
	_timers[c] = [delay * STEP - 0.0001, want]


## Is this cell fed power by a neighbour (a source, or a live trail)?
func is_powered(c: Vector3i) -> bool:
	for d in BlockShapes.DIRS6:
		var n: Vector3i = c + d
		var raw: int = world.get_raw(n.x, n.y, n.z)
		if raw <= 0:
			continue
		if source_power(raw) > 0:
			return true
		if trail_power(raw) > 0:
			# A trail powers the block under it and the blocks beside it.
			if d.y >= 0:
				return true
		var nid := raw & 0xFFFF
		if diode_on(nid) and feeds(n, c):
			return true
		if is_conductor(nid) and conductor_powered(n):
			return true
	return false


func _refresh(c: Vector3i) -> void:
	var raw: int = world.get_raw(c.x, c.y, c.z)
	if raw <= 0:
		return
	var id := raw & 0xFFFF
	if id == LAMP or id == LAMP_ON:
		var want := LAMP_ON if is_powered(c) else LAMP
		if id != want:
			_put_raw(c, want)
	elif is_pusher(id):
		_refresh_pusher(c, raw)
	elif is_diode(id):
		_refresh_diode(c, raw)
	elif id < BlockShapes.shape_tbl.size() and BlockShapes.shape_tbl[id] == BlockShapes.Shape.DOOR:
		_refresh_door(c, raw)


## Doors open while powered (bit 4 of the lower half remembers the power,
## so a door you opened by hand stays as it is until the power changes).
func _refresh_door(c: Vector3i, raw: int) -> void:
	var id := raw & 0xFFFF
	var st := (raw >> 16) & 0xFF
	var lower := c - Vector3i(0, 1, 0) if (st & 8) != 0 else c
	var upper := lower + Vector3i(0, 1, 0)
	var lraw: int = world.get_raw(lower.x, lower.y, lower.z)
	if lraw <= 0 or (lraw & 0xFFFF) != id:
		return
	var lst := (lraw >> 16) & 0xFF
	var powered := is_powered(lower) or is_powered(upper)
	var was := (lst & 16) != 0
	if powered == was:
		return
	for cell in [lower, upper]:
		var r2: int = world.get_raw(cell.x, cell.y, cell.z)
		if r2 <= 0 or (r2 & 0xFFFF) != id:
			continue
		var s2 := (r2 >> 16) & 0xFF
		s2 = (s2 & ~(4 | 16)) | (4 if powered else 0) | (16 if powered else 0)
		_put_raw(cell, id | (s2 << 16))
	Sfx.play("place_wood", Vector3(lower) + Vector3(0.5, 0.5, 0.5), -2.0, 1.3 if powered else 0.9)


func _refresh_pusher(c: Vector3i, raw: int) -> void:
	var st := (raw >> 16) & 0xFF
	var f := st & 7
	var out := (st & 8) != 0
	var powered := is_powered(c)
	var id := raw & 0xFFFF
	if powered and not out:
		if push(c, f):
			_put_raw(c, id | ((st | 8) << 16))
	elif not powered and out:
		var d: Vector3i = BlockShapes.DIRS6[f]
		var hp: Vector3i = c + d
		if world.get_block(hp.x, hp.y, hp.z) == HEAD:
			_put_raw(hp, BlockRegistry.AIR)
			# A Clinging Pusher pulls the block in front back with it.
			if id == CLING:
				var fp: Vector3i = hp + d
				var fraw: int = world.get_raw(fp.x, fp.y, fp.z)
				var fid := fraw & 0xFFFF if fraw > 0 else 0
				if fid > 0 and BlockRegistry.replace_tbl[fid] == 0 and unmovable[fid] == 0 and not (is_pusher(fid) and ((fraw >> 16) & 8) != 0):
					_put_raw(hp, fraw)
					_put_raw(fp, BlockRegistry.AIR)
					_queue_around(hp)
					_queue_around(fp)
					pulls += 1
		_put_raw(c, id | ((st & ~8) << 16))
		Sfx.play("place_wood", Vector3(c) + Vector3(0.5, 0.5, 0.5), -4.0, 0.7)


## Moves the row of blocks in front of a Pusher one step and puts the head
## in front of it. False (nothing moves) if the row is too long, ends in
## something solid that can't be pushed into, or holds an unmovable block.
func push(c: Vector3i, f: int) -> bool:
	var d: Vector3i = BlockShapes.DIRS6[f]
	var row: Array = []
	var cell: Vector3i = c + d
	while true:
		if cell.y < 0 or cell.y >= VC.WORLD_HEIGHT - 1:
			return false
		var raw: int = world.get_raw(cell.x, cell.y, cell.z)
		if raw < 0:
			return false  # not loaded
		var id := raw & 0xFFFF
		if id == 0 or BlockRegistry.replace_tbl[id] == 1:
			break
		if unmovable[id] == 1 or (is_pusher(id) and ((raw >> 16) & 8) != 0):
			return false
		row.append([cell, raw])
		if row.size() > PUSH_LIMIT:
			return false
		cell += d
	# Far end first.
	for i in range(row.size() - 1, -1, -1):
		var from: Vector3i = row[i][0]
		_put_raw(from + d, row[i][1])
	_put_raw(c + d, HEAD | (f << 16))
	_queue_around(c + d)
	for e in row:
		_queue_around(e[0] + d)
		_queue_around(e[0])
	_shove_entities(c, d, row.size() + 1)
	pushes += 1
	Sfx.play("place_wood", Vector3(c) + Vector3(0.5, 0.5, 0.5), -2.0, 0.6)
	return true


## Creatures and players in the way get moved along with the blocks.
func _shove_entities(c: Vector3i, d: Vector3i, n: int) -> void:
	if not world.is_inside_tree():
		return
	var box := AABB(Vector3(c + d), Vector3.ONE)
	for i in range(1, n):
		box = box.merge(AABB(Vector3(c + d * (i + 1)), Vector3.ONE))
	for e in world.get_tree().get_nodes_in_group("living"):
		if not ("body" in e) or e.body == null:
			continue
		var mn: Vector3 = e.body.aabb_min()
		var mx: Vector3 = e.body.aabb_max()
		if AABB(mn, mx - mn).intersects(box):
			e.body.position += Vector3(d)
			if "position" in e:
				e.position = e.body.position


func _queue_around(p: Vector3i) -> void:
	_queue[p] = true


## Writes a block without the change coming back to us as an event; the
## cells around it are looked at again on the next round.
func _put_raw(p: Vector3i, raw: int) -> void:
	_applying = true
	world.set_raw(p.x, p.y, p.z, raw)
	_applying = false
