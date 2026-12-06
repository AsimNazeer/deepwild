extends Node3D
## Root of an in-game session: environment + day/night, world, player, HUD,
## autosave and the save/quit flow.

const DAY_LENGTH := 1200.0     # seconds for a full day
const AUTOSAVE_INTERVAL := 60.0

var storage: WorldStorage
var level: Dictionary
var world: VoxelWorld
var player: Player
var hud: Hud
var drops: Node3D
var mobs: MobSpawner
var env: Environment
var sun: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var time_of_day := 0.3         # 0 = midnight, 0.25 sunrise, 0.5 noon
var time_frozen := false
var spawn_pending := false
var _autosave_timer := 0.0
var _saved_once := false


func _ready() -> void:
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
	time_of_day = float(level.get("time_of_day", 0.3))
	_setup_environment()

	world = VoxelWorld.new()
	world.name = "World"
	add_child(world)
	var wtype := TerrainGenerator.WorldType.DEFAULT
	match String(level.get("world_type", "default")):
		"flat": wtype = TerrainGenerator.WorldType.FLAT
		"empty": wtype = TerrainGenerator.WorldType.EMPTY
	world.setup(WorldStorage.seed_of(level), wtype, storage, int(GameState.settings.render_distance))

	drops = Node3D.new()
	drops.name = "Drops"
	add_child(drops)

	player = Player.new()
	player.name = "Player"
	player.setup(world, drops, String(level.get("game_mode", "survival")))
	player.mouse_sensitivity = float(GameState.settings.mouse_sensitivity)
	add_child(player)
	player.camera.fov = float(GameState.settings.fov)
	var lsp: Array = level.get("spawn", [])
	if lsp.size() == 3:
		player.spawn_point = Vector3(lsp[0], lsp[1], lsp[2])
	if not player.from_data(level.get("player", {})):
		spawn_pending = true
		player.spawn_at(Vector3(0.5, 120.0, 0.5))
		player.input_enabled = false
		player.frozen = true
		if player.is_creative():
			_fill_creative_hotbar()
	world.focus_position = player.body.position

	mobs = MobSpawner.new()
	mobs.name = "Mobs"
	add_child(mobs)
	mobs.setup(world, player, drops, self)
	mobs.peaceful = GameState.settings.get("difficulty", "normal") == "peaceful"

	hud = Hud.new()
	hud.name = "Hud"
	add_child(hud)
	hud.bind(player, world, self)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _fill_creative_hotbar() -> void:
	var keys := ["grass", "dirt", "stone", "cobblestone", "oak_planks", "oak_log", "glass", "bricks", "glowstone_lamp"]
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
	if world != null:
		var rd := float(world.render_distance) * 16.0
		world.set_fog(sky_mat.sky_horizon_color, rd * 0.7, rd * 1.0)


func _process(delta: float) -> void:
	if world == null:
		return
	if not time_frozen:
		time_of_day = fposmod(time_of_day + delta / DAY_LENGTH, 1.0)
	_update_daylight()
	if spawn_pending:
		_try_spawn()
	_autosave_timer += delta
	if _autosave_timer >= AUTOSAVE_INTERVAL:
		_autosave_timer = 0.0
		save_game()
		hud.toast("World saved")


func _try_spawn() -> void:
	# Look for dry, low-lying land near the origin among loaded columns; fall
	# back to any dry land, then to the origin.
	var fallback := Vector3.INF
	for r in range(0, 48, 4):
		for dz in range(-r, r + 1, 4):
			for dx in range(-r, r + 1, 4):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				if not world.is_loaded_at(dx, dz):
					return  # wait for more terrain
				var y := world.surface_y(dx, dz)
				if y < 0:
					continue
				if world.get_block(dx, y + 1, dz) == BlockRegistry.AIR and y >= VC.SEA_LEVEL:
					var p := Vector3(dx + 0.5, y + 1.01, dz + 0.5)
					if y <= VC.SEA_LEVEL + 20:
						_finish_spawn(p)
						return
					if fallback == Vector3.INF:
						fallback = p
	if fallback != Vector3.INF:
		_finish_spawn(fallback)
		return
	var y0 := maxi(world.surface_y(0, 0), VC.SEA_LEVEL)
	_finish_spawn(Vector3(0.5, y0 + 1.01, 0.5))


func _finish_spawn(p: Vector3) -> void:
	player.spawn_at(p)
	player.input_enabled = true
	player.frozen = false
	spawn_pending = false
	level["spawn"] = [p.x, p.y, p.z]
	player.spawn_point = p


func save_game() -> bool:
	if world == null or player == null:
		return false
	level["player"] = player.to_data()
	level["time_of_day"] = time_of_day
	level["game_mode"] = player.game_mode
	level["last_played"] = Time.get_unix_time_from_system()
	var ok := storage.save_level(level)
	world.save_modified()
	_saved_once = true
	return ok


func save_and_quit() -> void:
	save_game()
	world.wait_all_tasks()
	GameState.to_main_menu()


func set_game_mode(mode: String) -> void:
	player.set_game_mode(mode)
	hud.toast("Game mode: %s" % mode.capitalize())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and world != null:
		save_game()
