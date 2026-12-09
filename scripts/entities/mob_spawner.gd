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
## Fish, Driftbells and Murkfangs together (Phase 20).
const SEA_CAP := 10
## Phones keep fewer monsters around at once.
var hostile_cap := 16 if OS.has_feature("mobile") else HOSTILE_CAP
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
## Villages that already got their villagers ("x,z" of the village cell).
var populated: Dictionary = {}
var _village_t := 0.0
var _vgen: OverworldGen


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
		if not m.vitals.dead and m.def.hostile == hostile and not m.def.trader and not m.def.boss and not m.def.aquatic:
			n += 1
	return n


## Living sea creatures.
func count_sea() -> int:
	var n := 0
	for m in mobs():
		if not m.vitals.dead and m.def.aquatic:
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
	var _perf_t := Time.get_ticks_usec()
	_process_body(dt)
	Perf.add("spawner", _perf_t)


func _process_body(dt: float) -> void:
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
	_village_t -= TRY_INTERVAL  # (this runs every TRY_INTERVAL, not every frame)
	if _village_t <= 0.0:
		_village_t = 2.0
		populate_villages()
		populate_temples()
		update_raid()
	for i in 3:
		try_spawn()


func _despawn() -> void:
	var list := players()
	for m in mobs():
		var bp: Vector3 = m.body.position
		if not world.is_loaded_at(floori(bp.x), floori(bp.z)):
			if (not m.def.hostile or m.def.boss) and not m.def.aquatic and not m.vitals.dead:
				_stash(mob_data(m))
			m.queue_free()
			continue
		if (not m.def.hostile and not m.def.aquatic) or m.def.boss or m.tamer != "":
			continue
		if peaceful and m.def.hostile:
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
	if not world.is_meshed_at(x, z):
		return []
	var sy := world.surface_y(x, z)
	if sy < 0:
		return []
	var night := is_night()
	var rule := ""
	var y := -1
	var roll := _rng.randf()
	if not peaceful and count(true) < hostile_cap and (dimension == "emberdeep" or dimension == "hollow_reach"):
		# Their own creatures, day and night, on open ground or in caves.
		var r2 := "ember" if dimension == "emberdeep" else "hollow"
		if _surface_ok(x, sy, z) and roll < 0.5:
			y = sy + 1
		else:
			y = _find_cave_spot(x, z, sy)
		if y >= 0:
			rule = r2
	elif not peaceful and count(true) < hostile_cap:
		if dimension == "overworld" or dimension == "skylands":
			pass
		else:
			night = false
		if night and roll < 0.6 and _surface_ok(x, sy, z):
			rule = "surface_night"
			y = sy + 1
			# Cold lands: often a Frostling instead.
			if dimension == "overworld" and _biome_category(x, z) == "cold" and _rng.randf() < 0.5:
				rule = "cold_night"
		elif roll >= 0.6 or not night:
			y = _find_cave_spot(x, z, sy)
			if y >= 0:
				rule = "dark"
	# Phase 20: open water gets fish and Driftbells; deep water Murkfangs.
	if rule == "" and dimension == "overworld" and count_sea() < SEA_CAP and BlockRegistry.is_watery(world.get_block(x, sy + 1, z)):
		var depth := 0
		while depth < 48 and BlockRegistry.is_watery(world.get_block(x, sy + 1 + depth, z)):
			depth += 1
		if depth >= 3:
			rule = "deep_sea" if (depth >= 12 and not peaceful and count(true) < hostile_cap and _rng.randf() < 0.3) else "sea"
			y = sy + 1 + _rng.randi_range(0, depth - 2)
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
	var cap := hostile_cap if def.hostile else PASSIVE_CAP
	for i in n:
		if (count_sea() >= SEA_CAP) if def.aquatic else (count(def.hostile) >= cap):
			break
		var px := x + (0 if i == 0 else _rng.randi_range(-2, 2))
		var pz := z + (0 if i == 0 else _rng.randi_range(-2, 2))
		if not (_clear_water_at(px, y, pz) if def.aquatic else _clear_at(px, y, pz, def)):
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
	if m.tamer != "":
		d["tm"] = m.tamer
		if m.sitting:
			d["st"] = true
	if m.saddled:
		d["sd"] = true
	if m.def.trader:
		d["pr"] = m.profession
		if m.home != Vector3.INF:
			d["hm"] = [m.home.x, m.home.y, m.home.z]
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
	if m.def.trader:
		m.set_profession(int(d.get("pr", 0)))
		var hm: Array = d.get("hm", [])
		if hm.size() == 3:
			m.home = Vector3(float(hm[0]), float(hm[1]), float(hm[2]))
	m.tamer = String(d.get("tm", ""))
	m.sitting = bool(d.get("st", false))
	m.saddled = bool(d.get("sd", false))
	m.refresh_gear()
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


# ------------------------------------------------------------------ raids
## Phase 13: some nights a band of monsters marches on a village while a
## player is there. Beat every raider and the Wayfolk reward you.

const RAID_CHANCE := 0.35
const RAID_REWARD := 5
## {"center": Vector3, "raiders": Array[Mob]} while a raid is on.
var raid := {}
## Villages already checked this night ("cell" keys), cleared at day.
var _raid_checked := {}


func update_raid() -> void:
	if not raid.is_empty():
		_raid_progress()
		return
	if not is_night():
		_raid_checked.clear()
		return
	if peaceful or dimension != "overworld" or _vgen == null:
		return
	for p in players():
		var pp: Vector3 = p.body.position
		for v in _vgen.villages_near(floori(pp.x), floori(pp.z), 40.0):
			var cell: Vector2i = v["cell"]
			var key := "%d,%d" % [cell.x, cell.y]
			if _raid_checked.has(key):
				continue
			_raid_checked[key] = true
			if _rng.randf() < RAID_CHANCE:
				var c: Vector2i = v["center"]
				start_raid(Vector3(c.x * 16 + 8, pp.y, c.y * 16 + 8), pp)
				return


## Sends a raiding party at the village centred on `center`, from the side
## away from `from`.
func start_raid(center: Vector3, from: Vector3) -> Array:
	var dir := Vector3(center.x - from.x, 0, center.z - from.z)
	if dir.length() < 1.0:
		dir = Vector3(1, 0, 0)
	dir = dir.normalized()
	# One raid per village per night, also when a raid is started by hand.
	if _vgen != null:
		for v in _vgen.villages_near(floori(center.x), floori(center.z), 40.0):
			var cell: Vector2i = v["cell"]
			_raid_checked["%d,%d" % [cell.x, cell.y]] = true
	var raiders := []
	var kinds := ["rotwalker", "rotwalker", "rotwalker", "rotwalker", "bonecaster", "bonecaster"]
	for i in kinds.size():
		var side := Vector3(-dir.z, 0, dir.x) * (float(i) - 2.5) * 2.0
		var at := center + dir * 30.0 + side
		var sy := world.surface_y(floori(at.x), floori(at.z))
		if sy < 0:
			continue
		var m := spawn(kinds[i], Vector3(floori(at.x) + 0.5, sy + 1.01, floori(at.z) + 0.5))
		m.raider = true
		m.raid_center = Vector3(center.x, sy + 1, center.z)
		raiders.append(m)
	if raiders.is_empty():
		return raiders
	raid = {"center": center, "raiders": raiders}
	for p in players():
		if p.has_signal("notice"):
			p.notice.emit("A raid is coming! Defend the village!")
	Sfx.play("raid_horn", from, -2.0)
	return raiders


func _raid_progress() -> void:
	var alive := 0
	for m in raid["raiders"]:
		if is_instance_valid(m) and not m.vitals.dead:
			alive += 1
	if alive > 0:
		return
	var center: Vector3 = raid["center"]
	raid = {}
	var best: Node3D = null
	var bd := 64.0
	for p in players():
		var d: float = p.body.position.distance_to(center)
		if d < bd:
			bd = d
			best = p
	if best == null:
		return
	if best.has_signal("notice"):
		best.notice.emit(Lang.f("The village is safe! The Wayfolk give you %d emeralds", [RAID_REWARD]))
	if drops_root != null:
		DroppedItem.spawn(drops_root, world, best.body.position + Vector3(0, 0.5, 0), ItemStack.new("emerald", RAID_REWARD))


## Gives each village near a player its villagers, once (they are then
## saved like animals).
## Phase 23: Murkfangs guard each Tide Temple, once, when a player first
## comes near it (not in Peaceful).
func populate_temples() -> Array:
	var out := []
	if dimension != "overworld" or world == null or peaceful:
		return out
	if _vgen == null:
		var g = WorldGen.make(world.world_seed, world.world_type, world.gen_version, "overworld", world.gen_settings)
		if not (g is OverworldGen):
			return out
		_vgen = g
	for p in players():
		var pp: Vector3 = p.body.position
		for t: Vector3i in _vgen.temples_near(floori(pp.x), floori(pp.z), 48.0):
			var key := "t%d,%d" % [t.x, t.z]
			if populated.has(key) or not world.is_meshed_at(t.x, t.z):
				continue
			populated[key] = true
			for k in 3:
				var a := TAU * k / 3.0
				var at := Vector3(t.x + 0.5 + cos(a) * 4.0, t.y + 2.5, t.z + 0.5 + sin(a) * 4.0)
				var m := spawn("murkfang", at)
				if m != null:
					out.append(m)
	return out


func populate_villages() -> Array:
	var out := []
	if dimension != "overworld" or world == null:
		return out
	if _vgen == null:
		var g = WorldGen.make(world.world_seed, world.world_type, world.gen_version, "overworld", world.gen_settings)
		if not (g is OverworldGen):
			return out
		_vgen = g
	for p in players():
		var pp: Vector3 = p.body.position
		for v in _vgen.villages_near(floori(pp.x), floori(pp.z), 56.0):
			var cell: Vector2i = v["cell"]
			var key := "%d,%d" % [cell.x, cell.y]
			if populated.has(key):
				continue
			var c: Vector2i = v["center"]
			var ready := true
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if not world.is_meshed_at((c.x + dx) * 16 + 8, (c.y + dz) * 16 + 8):
						ready = false
			if not ready:
				continue
			populated[key] = true
			var n := 0
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if (dx + dz) % 2 != 0 and n < 6 or (dx == 0 and dz == 0):
						var wx := (c.x + dx) * 16 + 7
						var wz := (c.y + dz) * 16 + 4 + (n % 3) * 4
						var sy := world.surface_y(wx, wz)
						if sy < 0:
							continue
						var m := spawn("wayfolk", Vector3(wx + 0.5, sy + 1.01, wz + 0.5))
						m.set_profession(n % Trading.PROFESSIONS.size())
						m.home = Vector3(c.x * 16 + 8, sy + 1, c.y * 16 + 8)
						out.append(m)
						n += 1
	return out


func _biome_category(x: int, z: int) -> String:
	var col = world.get_column(Vector2i(x >> 4, z >> 4))
	if col == null or col.biomes.size() < 256:
		return ""
	var b := BiomeRegistry.get_biome(col.biomes[(z & 15) * 16 + (x & 15)])
	return b.category if b != null else ""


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


func _clear_water_at(x: int, y: int, z: int) -> bool:
	return BlockRegistry.is_watery(world.get_block(x, y, z)) and BlockRegistry.is_watery(world.get_block(x, y + 1, z))


func _clear_at(x: int, y: int, z: int, def: MobRegistry.MobDef) -> bool:
	if not world.is_solid(x, y - 1, z):
		return false
	var h := ceili(def.height)
	for dy in h:
		var id := world.get_block(x, y + dy, z)
		if id != 0 and (BlockRegistry.solid_tbl[id] == 1 or BlockRegistry.is_liquid(id)):
			return false
	return true
