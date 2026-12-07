class_name Farming
extends Node
## Farming: hoes turn grass or dirt into Tilled Soil, seeds are planted on
## it, and crops grow through their stages while their area is loaded.
##
## Crops (original to Deepwild):
## * Sungrain: 4 stages, planted from Sungrain Seeds (found in tall grass).
##   Ripe: 1 Sungrain + 1-3 seeds. Three Sungrain make a Sungrain Loaf.
## * Sweetroot: 3 stages, planted from a Sweetroot (found in tall grass
##   rarely). Ripe: 2-4 Sweetroots. Edible raw or roasted in a furnace.
##
## The node keeps the crop list of the open dimension (saved with the
## world), grows crops on the host / in single player, and the world edit
## sync shows the growth to joiners. Growth needs light (daylight or a torch)
## and soil underneath; water within 4 blocks and rain make it faster.

const CROPS := {
	"sungrain": {"stages": 4, "seed": "sungrain_seeds"},
	"sweetroot": {"stages": 3, "seed": "sweetroot"},
}
## Seconds per stage on watered soil in good light (about 5 min for a ripe
## Sungrain). Dry soil takes twice as long.
const STAGE_TIME := 75.0
const TICK := 1.0
const SEED_CHANCE := 0.12
const ROOT_CHANCE := 0.025

static var _crop_of: Dictionary = {}    # block id -> [crop key, stage]
static var _stage_ids: Dictionary = {}  # crop key -> [block ids by stage]
static var _soil := -1
static var _ready_tables := false

var world  # VoxelWorld
## Vector3i -> true for every crop block we know of in this dimension.
var crops: Dictionary = {}
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _wet_cache: Dictionary = {}       # Vector3i -> [bool, seconds left]


static func _tables() -> void:
	if _ready_tables:
		return
	_ready_tables = true
	_soil = BlockRegistry.id_of("tilled_soil")
	for k in CROPS:
		var ids := []
		for i in int(CROPS[k].stages):
			var id := BlockRegistry.id_of("%s_%d" % [k, i])
			ids.append(id)
			_crop_of[id] = [k, i]
		_stage_ids[k] = ids


static func soil_id() -> int:
	_tables()
	return _soil


static func is_crop(id: int) -> bool:
	_tables()
	return _crop_of.has(id)


## [crop key, stage] of a crop block, or [] for anything else.
static func crop_info(id: int) -> Array:
	_tables()
	return _crop_of.get(id, [])


static func is_ripe(id: int) -> bool:
	var info := crop_info(id)
	return not info.is_empty() and int(info[1]) == int(CROPS[info[0]].stages) - 1


static func stage_id(crop: String, stage: int) -> int:
	_tables()
	return int(_stage_ids[crop][stage])


## The crop an item plants ("" if it plants nothing).
static func crop_for_seed(item_key: String) -> String:
	for k in CROPS:
		if CROPS[k].seed == item_key:
			return k
	return ""


## Hoe on grass, dirt and similar ground with air above: makes Tilled Soil.
static func till(w, p: Vector3i) -> bool:
	_tables()
	var id: int = w.get_block(p.x, p.y, p.z)
	if id < 0 or not BlockRegistry.get_def(id).key in ["grass", "dirt", "coarse_dirt", "snowy_grass", "podzol", "mycelium", "sky_grass"]:
		return false
	var above: int = w.get_block(p.x, p.y + 1, p.z)
	if above != 0 and not (above > 0 and BlockRegistry.get_def(above).replaceable):
		return false
	if above > 0:
		w.set_block(p.x, p.y + 1, p.z, 0)
	return w.set_block(p.x, p.y, p.z, _soil)


## Plants `item_key` on the tilled soil at `soil`. Returns true if planted.
static func plant(w, soil: Vector3i, item_key: String) -> bool:
	_tables()
	var crop := crop_for_seed(item_key)
	if crop == "" or w.get_block(soil.x, soil.y, soil.z) != _soil:
		return false
	if w.get_block(soil.x, soil.y + 1, soil.z) != 0:
		return false
	return w.set_block(soil.x, soil.y + 1, soil.z, stage_id(crop, 0))


## What a broken crop drops: [[item, count], ...].
static func harvest(id: int, rng: RandomNumberGenerator) -> Array:
	var info := crop_info(id)
	if info.is_empty():
		return []
	var crop: String = info[0]
	var ripe := is_ripe(id)
	match crop:
		"sungrain":
			if ripe:
				return [["sungrain", 1], ["sungrain_seeds", rng.randi_range(1, 3)]]
			return [["sungrain_seeds", 1]]
		"sweetroot":
			return [["sweetroot", rng.randi_range(2, 4) if ripe else 1]]
	return []


## Extra drops from wild plants: seeds and the odd sweetroot in tall grass.
static func wild_drops(block_key: String, rng: RandomNumberGenerator) -> Array:
	if block_key in ["tall_grass", "fern"]:
		if rng.randf() < SEED_CHANCE:
			return [["sungrain_seeds", 1]]
		if rng.randf() < ROOT_CHANCE:
			return [["sweetroot", 1]]
	return []


# ------------------------------------------------------------------ growth

func setup(p_world) -> void:
	world = p_world
	_tables()
	_rng.randomize()
	crops.clear()
	_wet_cache.clear()
	if world != null and world.has_signal("block_changed"):
		world.block_changed.connect(_on_block_changed)


func _on_block_changed(p: Vector3i, _old: int, new_id: int) -> void:
	if is_crop(new_id):
		crops[p] = true
	else:
		crops.erase(p)


func _process(dt: float) -> void:
	if world == null:
		return
	var g := get_parent()
	if g != null and g.get("net") != null and g.net.is_client():
		return  # the host grows crops; edits reach us through the sync
	tick(dt)


## Grows crops by `dt` seconds (chance based, like real plants).
func tick(dt: float) -> void:
	_t += dt
	if _t < TICK:
		return
	var step := _t
	_t = 0.0
	var raining := Weather.current != null and Weather.current.rain > 0.5
	for p: Vector3i in crops.keys():
		var id: int = world.get_block(p.x, p.y, p.z)
		if id < 0:
			continue  # not loaded: waits
		if not is_crop(id):
			crops.erase(p)
			continue
		if world.get_block(p.x, p.y - 1, p.z) != _soil:
			# Soil gone: the crop pops off.
			world.set_block(p.x, p.y, p.z, 0)
			crops.erase(p)
			continue
		if is_ripe(id):
			continue
		var l: Vector2i = world.light_at(p.x, p.y, p.z)
		if maxi(l.x, l.y) < 9:
			continue
		var speed := 1.0 if _is_wet(p) else 0.5
		if raining and l.x >= 15:
			speed *= 1.25
		if _rng.randf() < step * speed / STAGE_TIME:
			var info := crop_info(id)
			world.set_block(p.x, p.y, p.z, stage_id(info[0], int(info[1]) + 1))


## Water within 4 blocks of the soil (checked every 10 s per crop).
func _is_wet(p: Vector3i) -> bool:
	var c: Array = _wet_cache.get(p, [])
	var now := Time.get_ticks_msec()
	if not c.is_empty() and now < int(c[1]):
		return bool(c[0])
	var wet := false
	var water := BlockRegistry.WATER
	for dz in range(-4, 5):
		for dx in range(-4, 5):
			for dy in [-1, 0]:
				if (world.get_block(p.x + dx, p.y - 1 + dy, p.z + dz) & 0xFFFF) == water:
					wet = true
					break
			if wet:
				break
		if wet:
			break
	_wet_cache[p] = [wet, now + 10000]
	return wet


func to_data() -> Array:
	var out := []
	for p: Vector3i in crops:
		out.append([p.x, p.y, p.z])
	return out


func from_data(arr: Array) -> void:
	crops.clear()
	for e in arr:
		if e is Array and e.size() == 3:
			crops[Vector3i(int(e[0]), int(e[1]), int(e[2]))] = true
