extends Node3D
## Root of an in-game session: environment + day/night, world, player, HUD,
## autosave and the save/quit flow.

const DAY_LENGTH := 1200.0     # seconds for a full day
const AUTOSAVE_INTERVAL := 60.0

var storage: WorldStorage
var level: Dictionary
var world: VoxelWorld
var player: Player
## The camera is under water this frame (blue-green fog).
var underwater := false
var hud: Hud
var drops: Node3D
var mobs: MobSpawner
var furnaces: FurnaceManager
var stands: StandManager
var chests: ChestManager
var ambient: AmbientFx
var net: NetSession
var dimension := "overworld"
var chunk_storage: WorldStorage
var env: Environment
var sun: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var time_of_day := 0.3         # 0 = midnight, 0.25 sunrise, 0.5 noon
var time_frozen := false
## Phase 26: may players hurt each other (host's world setting)?
var pvp := true
var spawn_pending := false
var _autosave_timer := 0.0
## Seconds spent standing in a rift; travel happens at Rifts.TRAVEL_TIME.
var rift_timer := 0.0
## After arriving you must step out of the rift before it works again.
var _rift_lock := false
## Dimension that still needs a return portal once the player has landed.
var _pending_return := ""
var _saved_once := false
var _backup_task := -1
var weather: Weather
var farming: Farming
## Creative teleport waiting for its land to load: [x, z, seconds left].
var _tp_pending: Array = []
## Boats in this place (Phase 15).
var boats: Node3D
const SLEEP_TIME := 2.5
var _sleep_t := 0.0
var _sleep_fade: ColorRect


func _ready() -> void:
	net = GameState.net
	if net.is_client():
		# Joined someone else's world: everything comes from the host.
		level = Dictionary(net.welcome.get("level", {})).duplicate(true)
		storage = null
	else:
		var folder := GameState.current_world
		if folder == "":
			folder = WorldStorage.create_world("Quick World", GameState.seed_from_text(""), "survival")
			GameState.current_world = folder
		storage = WorldStorage.new(folder)
		level = storage.load_level()
		if level.is_empty():
			push_error("Game: world '%s' could not be loaded" % folder)
			GameState.to_main_menu()
			return
		storage.prepare_palette(level)
		# Rolling backup of the world as it was when opened (in the background).
		_backup_task = WorkerThreadPool.add_task(WorldStorage.make_backup.bind(folder), false, "world backup")
	time_of_day = float(level.get("time_of_day", 0.3))
	pvp = bool(level.get("pvp", true))
	_setup_environment()

	dimension = String(level.get("dimension", "overworld"))
	_make_world()

	drops = Node3D.new()
	drops.name = "Drops"
	add_child(drops)
	boats = Node3D.new()
	boats.name = "Boats"
	add_child(boats)

	player = Player.new()
	player.name = "Player"
	player.setup(world, drops, String(level.get("game_mode", "survival")))
	player.mouse_sensitivity = float(GameState.settings.mouse_sensitivity)
	player.invert_y = bool(GameState.settings.get("invert_y", false))
	if net != null and String(net.player_name) != "":
		player.player_name = String(net.player_name)
	add_child(player)
	player.base_fov = float(GameState.settings.fov)
	player.camera.fov = player.base_fov
	_load_spawn_point()
	if not player.from_data(level.get("player", {})):
		_begin_spawn_search()
		if player.is_creative():
			_fill_creative_hotbar()
	world.focus_position = player.body.position
	if net.is_client():
		net.attach_client_game(self)

	mobs = MobSpawner.new()
	mobs.name = "Mobs"
	add_child(mobs)
	mobs.setup(world, player, drops, self)
	mobs.peaceful = GameState.settings.get("difficulty", "normal") == "peaceful"
	mobs.dimension = dimension
	player.vitals.hunger_paused = mobs.peaceful
	mobs.from_data(level.get("mobs", {}).get(dimension, []))
	for k in level.get("villages", []):
		mobs.populated[String(k)] = true

	furnaces = FurnaceManager.new()
	furnaces.name = "Furnaces"
	add_child(furnaces)
	furnaces.setup(world, drops)
	furnaces.from_data(level.get("furnaces", {}).get(dimension, {}))
	stands = StandManager.new()
	stands.name = "Stands"
	add_child(stands)
	stands.setup(world, drops)
	stands.from_data(level.get("stands", {}).get(dimension, {}))
	chests = ChestManager.new()
	chests.name = "Chests"
	add_child(chests)
	chests.setup(world, drops)
	chests.from_data(level.get("chests", {}).get(dimension, {}))
	farming = Farming.new()
	farming.name = "Farming"
	add_child(farming)
	farming.setup(world)
	farming.from_data(level.get("crops", {}).get(dimension, []))
	boats_from_data(level.get("boats", {}).get(dimension, []))
	if world.circuits != null:
		world.circuits.from_data(level.get("circuits", {}).get(dimension, {}))
	ambient = AmbientFx.new()
	ambient.name = "AmbientFx"
	ambient.world = world
	ambient.player = player
	drops.add_child(ambient)
	weather = Weather.new()
	weather.name = "Weather"
	weather.game = self
	weather.from_data(level.get("weather", {}))
	add_child(weather)
	Graphics.apply(self)
	if net.is_client():
		# The host decides how far terrain is shared.
		world.set_render_distance(mini(world.render_distance, int(net.welcome.get("view", 8))))

	hud = Hud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.bind(player, world, self)
	player.bed_used.connect(_on_bed_used)
	player.boss_summoned.connect(summon_boss)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if net.is_active():
		_multiplayer_limits()
	if GameState.host_on_start and not net.is_client():
		GameState.host_on_start = false
		start_hosting(GameState.host_port, GameState.dedicated_server)


## Opens this world to other players. Returns OK or an error code.
func start_hosting(port: int = NetSession.DEFAULT_PORT, dedicated: bool = false) -> int:
	var err := net.host_game(self, port, dedicated)
	if err != OK:
		hud.toast(net.last_error)
		return err
	_multiplayer_limits()
	if dedicated:
		_hide_dedicated_player()
	hud.toast(Lang.f("Hosting: others can join on port %d", [port]))
	return OK


## A dedicated server has no player: its placeholder must not be chased,
## hurt or handed items.
func _hide_dedicated_player() -> void:
	player.frozen = true
	player.input_enabled = false
	player.visible = false
	player.remove_from_group("player")
	player.remove_from_group("living")
	player.vitals.vulnerable = false


## Joined someone else's world: the host runs creatures, furnaces and chest
## spills; this game only shows them (see NetSync).
func _multiplayer_limits() -> void:
	if not net.is_client():
		return
	if mobs != null:
		for m in mobs.get_children():
			m.queue_free()
		mobs.enabled = false
		mobs.process_mode = Node.PROCESS_MODE_DISABLED
	if furnaces != null:
		furnaces.process_mode = Node.PROCESS_MODE_DISABLED
	if stands != null:
		stands.process_mode = Node.PROCESS_MODE_DISABLED
	if chests != null:
		chests.process_mode = Node.PROCESS_MODE_DISABLED


## Joiner: where copies of the host's creatures, arrows and blasts go.
func puppet_root() -> Node3D:
	var r := get_node_or_null("Puppets") as Node3D
	if r == null:
		r = Node3D.new()
		r.name = "Puppets"
		add_child(r)
	return r


func _load_spawn_point() -> void:
	var spawns: Dictionary = level.get("spawns", {})
	var lsp: Array = spawns.get(dimension, level.get("spawn", []) if dimension == "overworld" else [])
	if lsp.size() == 3:
		player.spawn_point = Vector3(lsp[0], lsp[1], lsp[2])


func _world_type() -> int:
	match String(level.get("world_type", "default")):
		"flat": return TerrainGenerator.WorldType.FLAT
		"empty": return TerrainGenerator.WorldType.EMPTY
	return TerrainGenerator.WorldType.DEFAULT


func _make_world() -> void:
	chunk_storage = null
	if storage != null:
		chunk_storage = WorldStorage.new(storage.folder, dimension)
		chunk_storage.prepare_palette(level)
	world = VoxelWorld.new()
	world.name = "World"
	add_child(world)
	world.setup(WorldStorage.seed_of(level), _world_type(), chunk_storage, int(GameState.settings.render_distance),
			int(level.get("gen_version", 1)), dimension, GenSettings.from_dict(level.get("gen", {})))


func _begin_spawn_search() -> void:
	spawn_pending = true
	if net != null and net.is_client():
		# Wait above the host's chosen spot so its terrain is what loads.
		player.spawn_at(Vector3(player.spawn_point.x, 120.0, player.spawn_point.z))
	else:
		player.spawn_at(Vector3(0.5, 120.0, 0.5))
	player.input_enabled = false
	player.frozen = true


func _update_rifts(delta: float) -> void:
	if _pending_return != "" and world.is_loaded_at(floori(player.body.position.x), floori(player.body.position.z)):
		var b := Vector3i(floori(player.body.position.x) + 2, floori(player.body.position.y), floori(player.body.position.z))
		Rifts.build_portal(world, b, _pending_return)
		var homes: Dictionary = level.get("rift_home", {})
		homes[dimension] = [b.x, b.y, b.z]
		level["rift_home"] = homes
		_pending_return = ""
		hud.toast("A rift home stands beside you")
	var rk := Rifts.rift_at(world, player.body)
	if rk == "" or player.dead:
		rift_timer = 0.0
		_rift_lock = false
		return
	if _rift_lock:
		return
	rift_timer += delta
	var need := Rifts.TRAVEL_TIME_CREATIVE if player.is_creative() else Rifts.TRAVEL_TIME
	if rift_timer >= need:
		rift_timer = 0.0
		_rift_lock = true
		if net.is_client():
			# The host takes the whole group through.
			net.sync.client_rift()
			hud.toast("Travelling with the group...")
		else:
			take_rift(rk)


## Goes through a rift of kind `rk` (when playing together, everyone goes).
func take_rift(rk: String) -> void:
	var dest := Rifts.destination(rk, dimension)
	travel_to(dest)
	# First visit through a rift: build a way back where you land.
	var homes2: Dictionary = level.get("rift_home", {})
	if dest != "overworld" and not homes2.has(dest):
		_pending_return = dest


## Moves the player to another dimension (rifts, or the creative menu).
## Hosting: every joiner follows. Joined: only the host can move the group.
func travel_to(dim: String) -> void:
	if dim == dimension or not WorldGen.DIMENSIONS.has(dim) or spawn_pending:
		return
	if net.is_client():
		if Rifts.rift_at(world, player.body) != "":
			net.sync.client_rift()
		else:
			hud.toast("Only the host can move the group")
		return
	var dims: Dictionary = level.get("dims", {})
	dims[dimension] = [player.body.position.x, player.body.position.y, player.body.position.z]
	level["dims"] = dims
	save_game()
	world.wait_all_tasks()
	furnaces.furnaces.clear()
	stands.stands.clear()
	chests.chests.clear()
	player.dismount()
	_clear_boats()
	for m in mobs.get_children():
		m.queue_free()
	for d in drops.get_children():
		if d is DroppedItem:  # (AmbientFx lives here too and must stay)
			d.queue_free()
	remove_child(world)
	world.queue_free()
	dimension = dim
	level["dimension"] = dim
	_make_world()
	move_child(world, 0)
	player.world = world
	player.body.world = world
	player.flying = false
	player.body.velocity = Vector3.ZERO
	mobs.set_world(world)
	mobs.dimension = dim
	mobs.from_data(level.get("mobs", {}).get(dim, []))
	furnaces.world = world
	furnaces.from_data(level.get("furnaces", {}).get(dim, {}))
	stands.world = world
	stands.from_data(level.get("stands", {}).get(dim, {}))
	chests.world = world
	chests.from_data(level.get("chests", {}).get(dim, {}))
	farming.setup(world)
	farming.from_data(level.get("crops", {}).get(dim, []))
	boats_from_data(level.get("boats", {}).get(dim, []))
	if world.circuits != null:
		world.circuits.from_data(level.get("circuits", {}).get(dim, {}))
	hud.world = world
	ambient.world = world
	Graphics.apply(self)
	_load_spawn_point()
	var back: Array = dims.get(dim, [])
	if back.size() == 3:
		player.spawn_at(Vector3(back[0], back[1], back[2]))
	else:
		_begin_spawn_search()
	world.focus_position = player.body.position
	_update_daylight()
	hud.toast(Lang.f("Entered %s", [WorldGen.display_name(dim)]))
	Sfx.play("rift")
	if GameState.audio != null:
		GameState.audio.reset_music(40.0)
	if net.is_host():
		if net.dedicated:
			_hide_dedicated_player()
		net.sync.host_travelled()


## Joiner: the host's world moved to `dim`; rebuild ours and land near `at`.
func client_travel(dim: String, at: Vector3) -> void:
	world.wait_all_tasks()
	player.dismount()
	_clear_boats()
	furnaces.furnaces.clear()
	chests.chests.clear()
	for d in drops.get_children():
		if d is DroppedItem:  # (AmbientFx lives here too and must stay)
			d.queue_free()
	for p in puppet_root().get_children():
		p.queue_free()
	if hud.inventory_screen != null and hud.inventory_screen.visible:
		hud.close_shared_container()
	remove_child(world)
	world.queue_free()
	dimension = dim
	level["dimension"] = dim
	_make_world()
	move_child(world, 0)
	world.set_render_distance(mini(world.render_distance, int(net.welcome.get("view", 8))))
	net.attach_client_game(self)
	player.world = world
	player.body.world = world
	player.flying = false
	player.body.velocity = Vector3.ZERO
	mobs.set_world(world)
	furnaces.world = world
	stands.world = world
	chests.world = world
	farming.setup(world)
	hud.world = world
	ambient.world = world
	Graphics.apply(self)
	player.spawn_point = at
	level["spawn"] = [at.x, at.y, at.z]
	_rift_lock = true
	_begin_spawn_search()
	world.focus_position = player.body.position
	_update_daylight()
	hud.toast(Lang.f("Entered %s with the group", [WorldGen.display_name(dim)]))
	Sfx.play("rift")


func _fill_creative_hotbar() -> void:
	var keys := ["grass", "dirt", "stone", "cobblestone", "oak_planks", "oak_log", "glass", "torch", "glowstone_lamp"]
	for i in keys.size():
		player.inventory.set_slot(i, ItemStack.new(keys[i], 64))


func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	we.name = "Env"
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# Distance fog is done per-pixel in the terrain shaders (VoxelWorld.set_fog)
	# so it looks the same on Forward+, Mobile and Compatibility renderers.
	env.fog_enabled = false
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = bool(GameState.settings.shadows)
	sun.directional_shadow_max_distance = 96.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.rotation.y = deg_to_rad(30.0)
	add_child(sun)
	_update_daylight()


func _update_daylight() -> void:
	var ang := (time_of_day - 0.25) * TAU
	var elev := sin(ang)                     # 1 at noon, -1 at midnight
	sun.rotation.x = -ang if elev >= 0.0 else -(ang - PI)
	var day := clampf(elev * 3.0 + 0.3, 0.0, 1.0)
	sun.light_energy = lerpf(0.05, 0.9, day)
	sun.light_color = Color(1.0, 0.78, 0.55).lerp(Color(1.0, 0.98, 0.93), clampf(elev * 3.0, 0.0, 1.0)) if elev >= 0.0 else Color(0.55, 0.62, 0.85)
	sky_mat.sky_top_color = Color(0.02, 0.03, 0.08).lerp(Color(0.24, 0.47, 0.85), day)
	sky_mat.sky_horizon_color = Color(0.05, 0.06, 0.12).lerp(Color(0.66, 0.78, 0.92), day)
	sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
	sky_mat.ground_bottom_color = Color(0.05, 0.05, 0.07).lerp(Color(0.32, 0.36, 0.42), day)
	env.ambient_light_energy = lerpf(0.12, 0.5, day)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	var fog_near := 0.7
	# Rain and storms: grey, darker sky, nearer fog, lightning flashes.
	var wr := weather.rain if weather != null and dimension == "overworld" else 0.0
	var ws := weather.storm if weather != null and dimension == "overworld" else 0.0
	var wf := weather.flash if weather != null and dimension == "overworld" else 0.0
	if wr > 0.0 or wf > 0.0:
		var grey := Color(0.46, 0.49, 0.54) * lerpf(0.12, 1.0, day)
		grey.a = 1.0
		sky_mat.sky_top_color = sky_mat.sky_top_color.lerp(grey * 0.85, wr * (0.88 + 0.1 * ws))
		sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(grey, wr * (0.88 + 0.1 * ws))
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
		sun.light_energy *= 1.0 - 0.6 * wr - 0.25 * ws
		env.ambient_light_energy *= 1.0 - 0.25 * wr - 0.2 * ws
		day = clampf(day * (1.0 - 0.3 * wr - 0.25 * ws) + wf * 0.7, 0.0, 1.0)
		env.ambient_light_energy += wf * 0.8
		fog_near = lerpf(0.7, 0.3, wr)
	# Other dimensions have their own fixed skies.
	if dimension == "emberdeep":
		sun.light_energy = 0.0
		sky_mat.sky_top_color = Color(0.16, 0.03, 0.02)
		sky_mat.sky_horizon_color = Color(0.42, 0.12, 0.05)
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
		sky_mat.ground_bottom_color = Color(0.2, 0.04, 0.02)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(1.0, 0.62, 0.42)
		env.ambient_light_energy = 0.95
		fog_near = 0.25
	elif dimension == "hollow_reach":
		sun.light_energy = 0.15
		sun.light_color = Color(0.7, 0.6, 0.95)
		sky_mat.sky_top_color = Color(0.04, 0.02, 0.07)
		sky_mat.sky_horizon_color = Color(0.13, 0.08, 0.2)
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
		sky_mat.ground_bottom_color = Color(0.02, 0.01, 0.04)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.78, 0.7, 0.95)
		env.ambient_light_energy = 0.8
	elif dimension == "skylands":
		sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(Color(0.85, 0.9, 1.0), 0.4 * day)
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
		sky_mat.ground_bottom_color = sky_mat.sky_horizon_color
	if world != null:
		var rd := float(world.render_distance) * 16.0
		world.set_fog(sky_mat.sky_horizon_color, rd * fog_near, rd * 1.0)
		underwater = player != null and player.head_under_water()
		if underwater:
			var sea := Color(0.06, 0.25, 0.34) * lerpf(0.2, 1.0, day)
			sea.a = 1.0
			world.set_fog(sea, 0.5, player.underwater_sight())
			sky_mat.sky_top_color = sea
			sky_mat.sky_horizon_color = sea
			sky_mat.ground_horizon_color = sea
			sky_mat.ground_bottom_color = sea
		# Emberdeep has no sky light at all, so its rock needs a floor.
		var min_light := 0.0
		var daylight := day
		if dimension == "emberdeep":
			min_light = 0.5
			daylight = 0.0
		elif dimension == "hollow_reach":
			min_light = 0.12
			daylight = 0.2
		world.set_daylight(daylight, min_light)
		# Night Sight potion: everything is lit well enough to see (fades
		# out over the last 5 seconds).
		var nv := 0.0
		if player != null and player.vitals.has_effect("night_sight"):
			nv = clampf(float(player.vitals.effects["night_sight"]) / 5.0, 0.0, 1.0)
		world.set_night_vision(nv)
		world.set_sky_colors(sky_mat.sky_top_color, sky_mat.sky_horizon_color)


func _process(delta: float) -> void:
	var _perf_t := Time.get_ticks_usec()
	_process_body(delta)
	Perf.add("game", _perf_t)
	Perf.frame()


func _process_body(delta: float) -> void:
	if world == null:
		return
	if not time_frozen:
		time_of_day = fposmod(time_of_day + delta / DAY_LENGTH, 1.0)
	_update_daylight()
	if spawn_pending:
		_try_spawn()
	else:
		_update_rifts(delta)
	_update_teleport(delta)
	_update_sleep(delta)
	_autosave_timer += delta
	if _autosave_timer >= AUTOSAVE_INTERVAL:
		_autosave_timer = 0.0
		save_game()
		hud.toast("World saved")


# ------------------------------------------------------------------ beds

func is_night_time() -> bool:
	return time_of_day < 0.22 or time_of_day > 0.78


## Why the player can't sleep now ("" = they can).
func sleep_refusal() -> String:
	if dimension != "overworld":
		return "Beds only let you sleep in the Overworld"
	var storm := weather != null and weather.state == Weather.THUNDER
	if not is_night_time() and not storm:
		return "You can only sleep at night or in a thunderstorm"
	for m in get_tree().get_nodes_in_group("mobs"):
		if m is Mob and m.def.hostile and not m.vitals.dead and m.body.position.distance_to(player.body.position) < 8.0:
			return "You can't rest now, creatures are nearby"
	return ""


## Umbral Beacon: the Hollow King rises near `pos` (on the host; a joiner's
## beacon is not used up and asks them to let the host summon it).
func summon_boss(pos: Vector3) -> Mob:
	if GameState.net.is_client():
		player.notice.emit("Only the host can summon the Hollow King")
		player.inventory.add_item("umbral_beacon", 1)
		return null
	var x := floori(pos.x)
	var z := floori(pos.z)
	var y := floori(pos.y)
	# Stand it on the ground near the spot.
	for dy in range(4, -8, -1):
		if world.is_solid(x, y + dy - 1, z) and not world.is_solid(x, y + dy, z) and not world.is_solid(x, y + dy + 1, z):
			y += dy
			break
	var m := mobs.spawn("hollow_king", Vector3(x + 0.5, y + 0.01, z + 0.5))
	m.provoked = true
	Sfx.play("rift", m.body.position, 4.0, 0.5)
	Sfx.play("thunder", m.body.position, 0.0, 0.7)
	return m


func _on_bed_used(_pos: Vector3i) -> void:
	var why := sleep_refusal()
	if why != "":
		hud.toast(why)
		return
	player.sleeping = true
	_sleep_t = 0.0
	if net.is_client():
		net.sync.client_sleep()


## Everyone (host player and every joiner) is in bed.
func all_asleep() -> bool:
	if not (player.sleeping or net.dedicated):
		return false
	if net.is_host():
		return net.sync.joiners_asleep()
	return true


## Morning: skips the night and clears a storm, wakes everyone.
func skip_night() -> void:
	if is_night_time():
		time_of_day = 0.25
	if weather != null and weather.is_raining():
		weather.set_state(Weather.CLEAR)
	wake_up()
	hud.toast("Good morning")
	if net.is_host():
		net.sync.everyone_wake(time_of_day)


func wake_up() -> void:
	player.sleeping = false
	_sleep_t = 0.0


func _update_sleep(delta: float) -> void:
	if player == null:
		return
	if _sleep_fade == null and hud != null:
		_sleep_fade = ColorRect.new()
		_sleep_fade.color = Color(0, 0, 0, 0)
		_sleep_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sleep_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hud.add_child(_sleep_fade)
	if player.sleeping:
		_sleep_t += delta
		if not net.is_client() and _sleep_t >= SLEEP_TIME and all_asleep():
			skip_night()
		elif _sleep_t > 10.0:
			wake_up()
			hud.toast("Not everyone is in bed")
	if _sleep_fade != null:
		var want := clampf(_sleep_t / SLEEP_TIME, 0.0, 1.0) * 0.92 if player.sleeping else 0.0
		_sleep_fade.color.a = move_toward(_sleep_fade.color.a, want, delta * 1.5)


func _try_spawn() -> void:
	if net.is_client() and Array(level.get("spawn", [])).size() == 3:
		# Joining: land at the host's spawn point once its terrain arrives.
		var sp := player.spawn_point
		if not world.is_loaded_at(floori(sp.x), floori(sp.z)):
			return
		var y := _stand_y(floori(sp.x), floori(sp.z))
		_finish_spawn(Vector3(sp.x, y + 1.01, sp.z) if y >= 0 else sp)
		return
	# Look for dry, low-lying land near the origin among loaded columns; fall
	# back to any standable spot, then to a small platform.
	var fallback := Vector3.INF
	for r in range(0, 48, 4):
		for dz in range(-r, r + 1, 4):
			for dx in range(-r, r + 1, 4):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				if not world.is_loaded_at(dx, dz):
					return  # wait for more terrain
				var y := _stand_y(dx, dz)
				if y < 0:
					continue
				var p := Vector3(dx + 0.5, y + 1.01, dz + 0.5)
				if dimension != "overworld" or y <= VC.SEA_LEVEL + 20:
					_finish_spawn(p)
					return
				if fallback == Vector3.INF:
					fallback = p
	if fallback != Vector3.INF:
		_finish_spawn(fallback)
		return
	# Nothing standable nearby: build a small platform.
	var py := maxi(world.surface_y(0, 0), VC.SEA_LEVEL) if dimension == "overworld" else 70
	var floor_id := BlockRegistry.id_of({"emberdeep": "cinderstone", "skylands": "skystone", "hollow_reach": "pale_stone"}.get(dimension, "stone"))
	for z in range(-2, 3):
		for x in range(-2, 3):
			world.set_block(x, py, z, floor_id)
			for y in range(py + 1, py + 4):
				world.set_block(x, y, z, 0)
	_finish_spawn(Vector3(0.5, py + 1.01, 0.5))


## Height of a safe floor (solid, not lava, two air blocks above) or -1.
func _stand_y(x: int, z: int) -> int:
	var start := 100 if dimension == "emberdeep" else VC.WORLD_HEIGHT - 3
	var stop := DimensionGen.EMBER_LAVA_Y + 1 if dimension == "emberdeep" else 1
	for y in range(start, stop, -1):
		var id := world.get_block(x, y, z)
		if id <= 0 or BlockRegistry.solid_tbl[id] == 0:
			continue
		var a1 := world.get_block(x, y + 1, z)
		var a2 := world.get_block(x, y + 2, z)
		if a1 != 0 or a2 != 0:
			if dimension == "emberdeep":
				continue
			return -1
		if dimension == "overworld" and y < VC.SEA_LEVEL:
			return -1
		return y
	return -1


func _finish_spawn(p: Vector3) -> void:
	player.spawn_at(p)
	player.input_enabled = true
	player.frozen = false
	spawn_pending = false
	if net != null and net.is_host() and net.dedicated:
		player.frozen = true
		player.input_enabled = false
	var spawns: Dictionary = level.get("spawns", {})
	spawns[dimension] = [p.x, p.y, p.z]
	level["spawns"] = spawns
	if dimension == "overworld":
		level["spawn"] = [p.x, p.y, p.z]
	player.spawn_point = p


func save_game() -> bool:
	if world == null or player == null:
		return false
	if net.is_client():
		net.send_player_data()
		return true
	level["player"] = player.to_data()
	level["time_of_day"] = time_of_day
	level["pvp"] = pvp
	if weather != null:
		level["weather"] = weather.to_data()
	level["game_mode"] = player.game_mode
	level["dimension"] = dimension
	if furnaces != null:
		var fd: Dictionary = level.get("furnaces", {})
		fd[dimension] = furnaces.to_data()
		level["furnaces"] = fd
	if stands != null:
		var sd: Dictionary = level.get("stands", {})
		sd[dimension] = stands.to_data()
		level["stands"] = sd
	if mobs != null:
		var md: Dictionary = level.get("mobs", {})
		md[dimension] = mobs.to_data()
		level["mobs"] = md
		level["villages"] = mobs.populated.keys()
	if farming != null:
		var crd: Dictionary = level.get("crops", {})
		crd[dimension] = farming.to_data()
		level["crops"] = crd
	if chests != null:
		var cd: Dictionary = level.get("chests", {})
		cd[dimension] = chests.to_data()
		level["chests"] = cd
	if world != null and world.circuits != null:
		var cid: Dictionary = level.get("circuits", {})
		cid[dimension] = world.circuits.to_data()
		level["circuits"] = cid
	if boats != null:
		var bd: Dictionary = level.get("boats", {})
		bd[dimension] = boats_to_data()
		level["boats"] = bd
	level["last_played"] = Time.get_unix_time_from_system()
	if net.is_host():
		level["bans"] = net.bans
		net.save_all_players()
	var ok := storage.save_level(level)
	world.save_modified()
	_saved_once = true
	return ok


func save_and_quit() -> void:
	save_game()
	world.wait_all_tasks()
	if net.is_client():
		await net.leave()
	GameState.to_main_menu()


func set_game_mode(mode: String) -> void:
	player.set_game_mode(mode)
	hud.toast(Lang.f("Game mode: %s", [mode.capitalize()]))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and world != null:
		save_game()


func _exit_tree() -> void:
	if _backup_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_backup_task)
		_backup_task = -1


# ------------------------------------------------------------------ boats (Phase 15)

func spawn_boat(pos: Vector3, p_yaw: float = 0.0) -> Boat:
	var b := Boat.new()
	boats.add_child(b)
	b.setup(world, pos, p_yaw)
	return b


func boats_to_data() -> Array:
	var out := []
	for b in boats.get_children():
		if b is Boat and not b.is_queued_for_deletion():
			out.append(b.to_data())
	return out


func boats_from_data(list: Array) -> void:
	_clear_boats()
	for e in list:
		if e is Array and e.size() >= 4:
			spawn_boat(Vector3(float(e[0]), float(e[1]), float(e[2])), float(e[3]))


func _clear_boats() -> void:
	if boats == null:
		return
	for b in boats.get_children():
		b.remove_from_group("boats")
		b.queue_free()


# ------------------------------------------------------------------ teleports (Phase 15)

## Overworld generator used to find villages, or null (other places,
## flat or old worlds).
func village_finder() -> OverworldGen:
	if dimension != "overworld" or world == null:
		return null
	var g = WorldGen.make(world.world_seed, world.world_type, world.gen_version, "overworld", world.gen_settings)
	return g if g is OverworldGen else null


## Creative: jumps to the nearest village (not the one you stand in).
## Returns a message for the player.
func teleport_to_village() -> String:
	if not player.is_creative():
		return "Teleporting to villages needs creative mode"
	var f := village_finder()
	if f == null:
		return "There are no villages here"
	var p := player.body.position
	var at := f.nearest_village(floori(p.x), floori(p.z), 64.0)
	if at == Vector2i.MAX:
		return "No village found nearby"
	teleport_to_xz(at.x + 2, at.y + 2)
	return Lang.f("Going to the village at %d, %d", [at.x, at.y])


## Moves the player to block column (x, z) and lands them on the ground
## once it has loaded (they wait in the air until then).
func teleport_to_xz(x: int, z: int) -> void:
	player.dismount()
	player.spawn_at(Vector3(x + 0.5, 150.0, z + 0.5))
	player.frozen = true
	_tp_pending = [x, z, 40.0]


func _update_teleport(dt: float) -> void:
	if _tp_pending.is_empty():
		return
	var x: int = _tp_pending[0]
	var z: int = _tp_pending[1]
	_tp_pending[2] = float(_tp_pending[2]) - dt
	if world.is_meshed_at(x, z) or float(_tp_pending[2]) <= 0.0:
		var y := _stand_y(x, z)
		if y < 0:
			y = maxi(world.surface_y(x, z), VC.SEA_LEVEL)
			player.flying = player.is_creative()
		player.spawn_at(Vector3(x + 0.5, y + 1.01, z + 0.5))
		player.frozen = false
		_tp_pending.clear()


func is_teleporting() -> bool:
	return not _tp_pending.is_empty()

