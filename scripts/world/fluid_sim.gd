class_name FluidSim
extends RefCounted
## Flowing liquids (water and lava) driven by a scheduled block-update queue.
##
## Liquid state lives in the high 16 bits of a voxel (see VC / ChunkColumn):
##   bits 0-2  flow level: 0 = source / full, larger = thinner, up to MAX_LEVEL
##   bit  3    falling flag (liquid pouring straight down)
## A raw value of `id` with state 0 is a source block, so every liquid placed by
## world generation or older saves is a still source.
##
## Rules (checked each time a liquid block is updated):
##  * Flowing blocks recompute their level from their neighbours: fed from
##    above -> falling; otherwise the lowest level of a horizontal neighbour
##    that spreads sideways, plus the liquid's step. Unfed blocks dry up.
##  * Liquid flows down first. Only when it cannot fall does it spread to the
##    four sides, one level thinner each block.
##  * Water: a flowing block between two or more sources, resting on something
##    solid or on a source, becomes a new source (infinite water).
##  * Lava touching water hardens: a lava source becomes obsidian, flowing lava
##    becomes cobblestone; lava pouring down onto water turns it to stone.
## Updates are spread over time (water every 5 ticks, lava every 30 at 20 Hz)
## and capped per tick so a large flood cannot stall a frame.

const TICK_RATE := 20.0
const MAX_UPDATES_PER_TICK := 1500
const FALLING := 8
const WATER_DELAY := 5
const LAVA_DELAY := 30
const WATER_STEP := 1
const LAVA_STEP := 2
const MAX_LEVEL := 7

const SIDES: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const ALL_DIRS: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0)]

## Anything with get_raw(x,y,z) -> int (-1 when unloaded) and
## set_raw(x,y,z,raw) -> bool (VoxelWorld or a test double).
var world
var tick_count := 0
## Total liquid block updates processed (debug / tests).
var updates_done := 0

var _accum := 0.0
## tick -> Array[Vector3i]
var _buckets: Dictionary = {}
## pos -> tick it is scheduled for (dedupes repeated requests)
var _scheduled: Dictionary = {}
var _cobble := 0
var _obsidian := 0
var _stone := 0


func _init(p_world = null) -> void:
	world = p_world
	_cobble = BlockRegistry.id_of("cobblestone")
	_obsidian = BlockRegistry.id_of("obsidian")
	_stone = BlockRegistry.id_of("stone")


static func level_of(raw: int) -> int:
	return (raw >> 16) & 15


static func make(id: int, level: int, falling: bool) -> int:
	return id | ((level | (FALLING if falling else 0)) << 16)


static func is_source(raw: int) -> bool:
	return ((raw >> 16) & 15) == 0


static func delay_for(id: int) -> int:
	return LAVA_DELAY if id == BlockRegistry.LAVA else WATER_DELAY


static func step_for(id: int) -> int:
	return LAVA_STEP if id == BlockRegistry.LAVA else WATER_STEP


## Blocks a liquid can wash away / flow into.
static func can_replace(id: int) -> bool:
	if id == 0:
		return true
	if BlockRegistry.render_tbl[id] == BlockDef.Render.LIQUID or BlockRegistry.wet_tbl[id] == 1:
		return false
	return BlockRegistry.render_tbl[id] == BlockDef.Render.CROSS or BlockRegistry.replace_tbl[id] == 1


## Scans a freshly loaded column (blocks indexed x | z<<4 | y<<8) for liquid
## cells that could still move inside it: open space below or beside them.
## World generation places every liquid as a still source, so without this a
## spring on a cliff or a lake beside a cave would never pour. Returns flat
## indices, capped at `limit` so a flooded cave cannot swamp the queue.
static func find_unsettled(blocks: PackedInt32Array, limit: int = 192) -> PackedInt32Array:
	var out := PackedInt32Array()
	var render := BlockRegistry.render_tbl
	var n := blocks.size()
	for i in n:
		var raw := blocks[i]
		if raw <= 0:
			continue
		var id := raw & 0xFFFF
		if render[id] != BlockDef.Render.LIQUID:
			continue
		var x := i & 15
		var z := (i >> 4) & 15
		var open := false
		if i >= 256 and can_replace(blocks[i - 256] & 0xFFFF):
			open = true
		elif x > 0 and can_replace(blocks[i - 1] & 0xFFFF):
			open = true
		elif x < 15 and can_replace(blocks[i + 1] & 0xFFFF):
			open = true
		elif z > 0 and can_replace(blocks[i - 16] & 0xFFFF):
			open = true
		elif z < 15 and can_replace(blocks[i + 16] & 0xFFFF):
			open = true
		if open:
			out.append(i)
			if out.size() >= limit:
				break
	return out


func pending_count() -> int:
	return _scheduled.size()


func clear() -> void:
	_buckets.clear()
	_scheduled.clear()


## Called after any block change: wakes the block and its six neighbours.
func notify_changed(p: Vector3i) -> void:
	_schedule_if_liquid(p)
	for d in ALL_DIRS:
		_schedule_if_liquid(p + d)


func _schedule_if_liquid(p: Vector3i) -> void:
	var raw: int = world.get_raw(p.x, p.y, p.z)
	if raw <= 0:
		return
	var id := raw & 0xFFFF
	if BlockRegistry.render_tbl[id] != BlockDef.Render.LIQUID:
		return
	schedule(p, delay_for(id))


func schedule(p: Vector3i, delay: int) -> void:
	var due := tick_count + maxi(delay, 1)
	var cur: int = _scheduled.get(p, -1)
	if cur >= 0 and cur <= due:
		return
	_scheduled[p] = due
	if not _buckets.has(due):
		_buckets[due] = []
	_buckets[due].append(p)


## Advances the simulation by real time. Returns the number of ticks run.
func update(delta: float) -> int:
	_accum = minf(_accum + delta, 0.5)
	var n := 0
	while _accum >= 1.0 / TICK_RATE:
		_accum -= 1.0 / TICK_RATE
		step()
		n += 1
	return n


## One simulation tick.
func step() -> void:
	tick_count += 1
	var list: Array = _buckets.get(tick_count, [])
	_buckets.erase(tick_count)
	var done := 0
	var i := 0
	while i < list.size():
		var p: Vector3i = list[i]
		i += 1
		if _scheduled.get(p, -1) != tick_count:
			continue
		if done >= MAX_UPDATES_PER_TICK:
			# Over budget: push the rest to the next tick.
			_scheduled[p] = tick_count + 1
			if not _buckets.has(tick_count + 1):
				_buckets[tick_count + 1] = []
			_buckets[tick_count + 1].append(p)
			continue
		_scheduled.erase(p)
		_update_block(p)
		done += 1
	updates_done += done


## Runs ticks until nothing is scheduled (tests / settling). Returns ticks run.
func settle(max_ticks: int = 4000) -> int:
	var n := 0
	while not _scheduled.is_empty() and n < max_ticks:
		step()
		n += 1
	return n


func _raw(p: Vector3i) -> int:
	return world.get_raw(p.x, p.y, p.z)


func _put(p: Vector3i, raw: int) -> void:
	world.set_raw(p.x, p.y, p.z, raw)


## True when liquid of type `id` sitting at `p` would pour downward instead
## of spreading sideways.
func _can_fall(p: Vector3i, id: int) -> bool:
	if p.y <= 0:
		return false
	var below := _raw(p + Vector3i.DOWN)
	if below < 0:
		return false
	var bid := below & 0xFFFF
	if can_replace(bid):
		return true
	if bid == id:
		return not is_source(below)
	# A different liquid below (lava under water or the reverse) reacts.
	return BlockRegistry.render_tbl[bid] == BlockDef.Render.LIQUID


## Level a horizontal neighbour feeds into its sides, or -1 if it does not.
func _feed_level(p: Vector3i, id: int) -> int:
	var raw := _raw(p)
	if raw < 0 or (raw & 0xFFFF) != id:
		return -1
	if _can_fall(p, id):
		return -1
	var st := level_of(raw)
	var lvl := 0 if (st & FALLING) != 0 else st & 7
	return lvl


func _update_block(p: Vector3i) -> void:
	var raw := _raw(p)
	if raw < 0:
		return
	var id := raw & 0xFFFF
	if BlockRegistry.render_tbl[id] != BlockDef.Render.LIQUID:
		return
	var is_lava := id == BlockRegistry.LAVA
	var st := level_of(raw)
	var step_n := step_for(id)

	# Lava next to water hardens.
	if is_lava:
		for d in ALL_DIRS:
			if d == Vector3i.DOWN:
				continue
			var n := _raw(p + d)
			if n > 0 and (n & 0xFFFF) == BlockRegistry.WATER:
				_put(p, _obsidian if st == 0 else _cobble)
				return
	elif _touches_lava(p):
		# Let the neighbouring lava react on its own update.
		for d in ALL_DIRS:
			var q := p + d
			var n := _raw(q)
			if n > 0 and (n & 0xFFFF) == BlockRegistry.LAVA:
				schedule(q, 1)

	# 1. Re-evaluate a flowing block.
	if st != 0:
		var new_st := -1
		var above := _raw(p + Vector3i.UP)
		if above < 0:
			return
		if (above & 0xFFFF) == id:
			new_st = FALLING
		else:
			var best := 99
			var sources := 0
			var unknown := false
			for d in SIDES:
				var q := p + d
				var nr := _raw(q)
				if nr < 0:
					unknown = true
					continue
				if (nr & 0xFFFF) == id and is_source(nr):
					sources += 1
				var fl := _feed_level(q, id)
				if fl >= 0:
					best = mini(best, fl)
			if unknown:
				return  # never dry up next to unloaded terrain
			if not is_lava and sources >= 2:
				var below := _raw(p + Vector3i.DOWN)
				var bid := below & 0xFFFF if below >= 0 else 0
				if below >= 0 and ((bid == id and is_source(below)) or BlockRegistry.solid_tbl[bid] == 1):
					new_st = 0
			if new_st < 0:
				var lvl := best + step_n
				new_st = lvl if (best < 99 and lvl <= MAX_LEVEL) else -2
		if new_st == -2:
			_put(p, 0)
			return
		if new_st != st:
			_put(p, id | (new_st << 16))
			return  # the change re-schedules this block
	# 2. Flow.
	var down := p + Vector3i.DOWN
	if p.y > 0:
		var below := _raw(down)
		if below >= 0:
			var bid := below & 0xFFFF
			if is_lava and bid == BlockRegistry.WATER:
				_put(down, _stone)
				return
			if can_replace(bid):
				_put(down, make(id, 0, true))
				return
			if bid == id:
				if not is_source(below) and (level_of(below) & FALLING) == 0:
					_put(down, make(id, 0, true))
				if not is_source(below):
					return
	var lvl_here := 0 if (st & FALLING) != 0 else st & 7
	var next := lvl_here + step_n
	if next > MAX_LEVEL:
		return
	for d in SIDES:
		var q := p + d
		var nr := _raw(q)
		if nr < 0:
			continue
		var nid := nr & 0xFFFF
		if can_replace(nid):
			_put(q, make(id, next, false))
		elif nid == id:
			var nst := level_of(nr)
			if nst != 0 and (nst & FALLING) == 0 and (nst & 7) > next:
				_put(q, make(id, next, false))
		elif not is_lava and nid == BlockRegistry.LAVA:
			schedule(q, 1)


func _touches_lava(p: Vector3i) -> bool:
	for d in ALL_DIRS:
		var n := _raw(p + d)
		if n > 0 and (n & 0xFFFF) == BlockRegistry.LAVA:
			return true
	return false
