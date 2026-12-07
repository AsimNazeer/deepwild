class_name MobSpawner
extends Node3D
## Spawns and despawns creatures around the player.
##
## Hostiles appear on the surface at night and in dark caves at any time
## (24 cap); grazers appear on grass in daylight (12 cap). Hostiles far from
## the player despawn. Grazers are kept: when their area unloads they are
## stored and come back when it loads again, and all creatures are saved with
## the world (level.json "mobs" per dimension).

const HOSTILE_CAP := 24
const PASSIVE_CAP := 12
const SPAWN_MIN := 24.0
const SPAWN_MAX := 56.0
const DESPAWN_FAR := 96.0
const DESPAWN_SOFT := 44.0
const TRY_INTERVAL := 0.5

var world: VoxelWorld
var player: Player
var drops_root: Node3D
var game: Node
var enabled := true
## Emberdeep only spawns cave creatures; Hollow Reach spawns none yet.
var dimension := "overworld"
var peaceful := false
var _timer := 0.0
var _rng := RandomNumberGenerator.new()
## Stored creatures waiting for their column to load: Vector2i -> [data].
var stash: Dictionary = {}


func setup(p_world: VoxelWorld, p_player: Player, p_drops: Node3D, p_game: Node) -> void:
	world = p_world
	player = p_player
	drops_root = p_drops
	game = p_game
	_rng.randomize()
	MobRegistry.init()
	if world != null and not world.column_loaded.is_connected(_on_column_loaded):
		world.column_loaded.connect(_on_column_loaded)


## Points the spawner at a new world (after travelling).
func set_world(w: VoxelWorld) -> void:
	world = w
	stash.clear()
	if world != null and not world.column_loaded.is_connected(_on_column_loaded):
		world.column_loaded.connect(_on_column_loaded)


func is_night() -> bool:
	if game == null:
		return false
	var t: float = game.time_of_day
	# Thunderstorms are dark enough for night creatures.
	if Weather.current != null and Weather.current.storm > 0.7 and String(game.dimension) == "overworld":
		return true
	return t < 0.22 or t > 0.78


func mobs() -> Array:
	return get_children().filter(func(n): return n is Mob)


func count(hostile: bool) -> int:
	var n := 0
	for m in mobs():
		if not m.vitals.dead and m.def.hostile == hostile:
			n += 1
	return n


## Everyone creatures can appear around: the local player and, when hosting,
## the joiners' stand-ins (all in the "player" group). Dead ones excluded.
func players() -> Array:
	if not is_inside_tree():
		return [player] if player != null and not player.dead else []
	return get_tree().get_nodes_in_group("player").filter(func(p): return not p.dead)


func _nearest_dist(at: Vector3, list: Array) -> float:
	var best := INF
	for p in list:
		best = minf(best, at.distance_to(p.body.position))
	return best


func _process(dt: float) -> void:
	if world == null:
		return
	var night := is_night()
	for m in mobs():
		m.is_night = night
	_timer += dt
	if _timer < TRY_INTERVAL:
		return
	_timer = 0.0
	_despawn()
	if not enabled or players().is_empty():
		return
	for i in 3:
		try_spawn()


func _despawn() -> void:
	var list := players()
	for m in mobs():
		var bp: Vector3 = m.body.position
		if not world.is_loaded_at(floori(bp.x), floori(bp.z)):
			if not m.def.hostile and not m.vitals.dead:
				_stash(mob_data(m))
			m.queue_free()
			continue
		if not m.def.hostile:
			continue
		if peaceful:
			m.queue_free()
			continue
		if list.is_empty():
			continue
		var d := _nearest_dist(bp, list)
		if d > DESPAWN_FAR or (d > DESPAWN_SOFT and m.age > 30.0 and _rng.randf() < 0.02):
			m.queue_free()


## One spawn attempt. Returns the spawned mobs (possibly empty).
func try_spawn() -> Array:
	var a := _rng.randf() * TAU
	var r := _rng.randf_range(SPAWN_MIN, SPAWN_MAX)
	var list := players()
	if list.is_empty():
		return []
	var pp: Vector3 = list[_rng.randi_range(0, list.size() - 1)].body.position
	var x := floori(pp.x + cos(a) * r)
	var z := floori(pp.z + sin(a) * r)
	if list.size() > 1 and _nearest_dist(Vector3(x, pp.y, z), list) < SPAWN_MIN * 0.75:
		return []  # too close to someone else
	if not world.is_meshed_at(x, z) or dimension == "hollow_reach":
		return []
	var sy := world.surface_y(x, z)
	if sy < 0:
		return []
	var night := is_night()
	var rule := ""
	var y := -1
	var roll := _rng.randf()
	if not peaceful and count(true) < HOSTILE_CAP:
		if dimension == "overworld" or dimension == "skylands":
			pass
		else:
			night = false
		if night and roll < 0.6 and _surface_ok(x, sy, z):
			rule = "surface_night"
			y = sy + 1
		elif roll >= 0.6 or not night:
			y = _find_cave_spot(x, z, sy)
			if y >= 0:
				rule = "dark"
	if rule == "" and not night and dimension == "overworld" and count(false) < PASSIVE_CAP and _rng.randf() < 0.25:
		if world.get_block(x, sy, z) == BlockRegistry.id_of("grass") and _surface_ok(x, sy, z):
			rule = "surface_day_grass"
			y = sy + 1
	if rule == "":
		return []
	var def := pick_def(rule)
	if def == null:
		return []
	var out := []
	var n := _rng.randi_range(def.group_size.x, def.group_size.y)
	var cap := HOSTILE_CAP if def.hostile else PASSIVE_CAP
	for i in n:
		if count(def.hostile) >= cap:
			break
		var px := x + (0 if i == 0 else _rng.randi_range(-2, 2))
		var pz := z + (0 if i == 0 else _rng.randi_range(-2, 2))
		if not _clear_at(px, y, pz, def):
			continue
		out.append(spawn(def.key, Vector3(px + 0.5, y + 0.01, pz + 0.5)))
	return out


## Save data for one creature.
static func mob_data(m: Mob) -> Dictionary:
	var d := {"k": m.def.key, "p": [m.body.position.x, m.body.position.y, m.body.position.z],
			"h": m.vitals.health, "y": m.yaw}
	if m.baby_left > 0.0:
		d["b"] = m.baby_left
	if m.breed_cd > 0.0:
		d["c"] = m.breed_cd
	return d


func _stash(d: Dictionary) -> void:
	var p: Array = d["p"]
	var cc := Vector2i(floori(float(p[0])) >> 4, floori(float(p[2])) >> 4)
	if not stash.has(cc):
		stash[cc] = []
	stash[cc].append(d)


func _restore(d: Dictionary) -> Mob:
	if MobRegistry.get_def(String(d.get("k", ""))) == null:
		return null
	var p: Array = d["p"]
	var m := spawn(String(d["k"]), Vector3(float(p[0]), float(p[1]), float(p[2])))
	m.vitals.health = clampi(int(d.get("h", m.vitals.max_health)), 1, m.vitals.max_health)
	m.yaw = float(d.get("y", 0.0))
	m.baby_left = float(d.get("b", 0.0))
	m.breed_cd = float(d.get("c", 0.0))
	m._apply_size()
	return m


func _on_column_loaded(cc: Vector2i) -> void:
	if not stash.has(cc):
		return
	var list: Array = stash[cc]
	stash.erase(cc)
	for d in list:
		_restore(d)


## Every creature (live and stored) for saving.
func to_data() -> Array:
	var out: Array = []
	for m in mobs():
		if not m.vitals.dead:
			out.append(mob_data(m))
	for cc in stash:
		out.append_array(stash[cc])
	return out


## Loads saved creatures: ones in loaded areas appear now, the rest when
## their area loads.
func from_data(arr: Array) -> void:
	stash.clear()
	for d in arr:
		if not (d is Dictionary) or not d.has("p"):
			continue
		var p: Array = d["p"]
		if world != null and world.is_loaded_at(floori(float(p[0])), floori(float(p[2]))):
			_restore(d)
		else:
			_stash(d)


func pick_def(rule: String) -> MobRegistry.MobDef:
	var total := 0
	var pool := []
	for k in MobRegistry.keys():
		var d := MobRegistry.get_def(k)
		if rule in d.spawn_rules:
			pool.append(d)
			total += d.spawn_weight
	if total == 0:
		return null
	var pick := _rng.randi_range(0, total - 1)
	for d in pool:
		pick -= d.spawn_weight
		if pick < 0:
			return d
	return pool[-1]


func spawn(key: String, pos: Vector3) -> Mob:
	var def := MobRegistry.get_def(key)
	var m := Mob.create(def, world, drops_root, pos)
	m.is_night = is_night()
	add_child(m)
	return m


func _surface_ok(x: int, sy: int, z: int) -> bool:
	var id := world.get_block(x, sy, z)
	if id <= 0 or BlockRegistry.is_liquid(id):
		return false
	var key := BlockRegistry.get_def(id).key
	return not key.ends_with("leaves") and world.get_block(x, sy + 1, z) == 0 and world.get_block(x, sy + 2, z) == 0


func _find_cave_spot(x: int, z: int, sy: int) -> int:
	var top := sy - 8
	if top < 6:
		return -1
	var y := _rng.randi_range(5, top)
	for i in 16:
		var yy := y - i
		if yy < 2:
			break
		if world.is_solid(x, yy - 1, z) and world.get_block(x, yy, z) == 0 and world.get_block(x, yy + 1, z) == 0:
			return yy
	return -1


func _clear_at(x: int, y: int, z: int, def: MobRegistry.MobDef) -> bool:
	if not world.is_solid(x, y - 1, z):
		return false
	var h := ceili(def.height)
	for dy in h:
		var id := world.get_block(x, y + dy, z)
		if id != 0 and (BlockRegistry.solid_tbl[id] == 1 or BlockRegistry.is_liquid(id)):
			return false
	return true
