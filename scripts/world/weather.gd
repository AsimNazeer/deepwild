class_name Weather
extends Node3D
## Overworld weather: clear spells, rain (snow in cold biomes, none in dry
## ones) and thunderstorms. The host or single player rolls the weather and
## saves it with the world; joiners get the state from the host.
##
## What players see: rain or snow falling around them (not under a roof),
## a darker, greyer sky, rain/thunder sounds and lightning flashes. What it
## changes in play: rain puts out creatures that burn in daylight, crops
## grow a little faster, and hostile creatures may come out in a storm.

const CLEAR := "clear"
const RAIN := "rain"
const THUNDER := "thunder"

## How long each kind of spell lasts (seconds, min..max).
const CLEAR_TIME := Vector2(600.0, 1500.0)
const RAIN_TIME := Vector2(240.0, 600.0)
const THUNDER_CHANCE := 0.3

var game: Node
var state := CLEAR
var time_left := 900.0
## Eased 0..1 strength of the current rain and of the storm.
var rain := 0.0
var storm := 0.0
## Lightning flash brightness (0..1), read by the game's sky.
var flash := 0.0
## What falls where the player is: "rain", "snow", "ash" or "none".
var local_kind := "none"
## The player is out under the open sky.
var outdoors := true
var _rng := RandomNumberGenerator.new()
var _bolt_t := 6.0
var _check_t := 0.0
var _rain_fx: CPUParticles3D
var _snow_fx: CPUParticles3D
var _bolt: Node3D
var _bolt_life := 0.0
var _thunder_queue: Array = []   # [[seconds left, distance], ...]

## The weather of the open world (null when no world is open).
static var current: Weather


func _enter_tree() -> void:
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


func _ready() -> void:
	_rng.randomize()
	_rain_fx = _make_particles(true)
	_snow_fx = _make_particles(false)


func _make_particles(is_rain: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "RainFx" if is_rain else "SnowFx"
	var q := QuadMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	if is_rain:
		q.size = Vector2(0.03, 0.7)
		m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		p.color = Color(0.72, 0.8, 0.95, 0.45)
		p.amount = 700
		p.lifetime = 1.1
		p.gravity = Vector3(0, -2.0, 0)
		p.direction = Vector3(0.08, -1, 0)
		p.spread = 2.0
		p.initial_velocity_min = 20.0
		p.initial_velocity_max = 24.0
	else:
		q.size = Vector2(0.09, 0.09)
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		p.color = Color(1, 1, 1, 0.9)
		p.amount = 500
		p.lifetime = 7.0
		p.gravity = Vector3(0, -0.4, 0)
		p.direction = Vector3(0, -1, 0)
		p.spread = 25.0
		p.initial_velocity_min = 1.2
		p.initial_velocity_max = 2.2
	q.material = m
	p.mesh = q
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(16, 1, 16)
	p.local_coords = false
	p.emitting = false
	add_child(p)
	return p


# ------------------------------------------------------------------ state

## Starts a weather spell. `secs` <= 0 picks a random length.
func set_state(s: String, secs: float = -1.0) -> void:
	if not s in [CLEAR, RAIN, THUNDER]:
		return
	state = s
	if secs > 0.0:
		time_left = secs
	else:
		var r := CLEAR_TIME if s == CLEAR else RAIN_TIME
		time_left = _rng.randf_range(r.x, r.y)


func is_raining() -> bool:
	return state != CLEAR


## Rain is actually falling on this spot (raining, rainy biome, open sky).
func rain_at(world: VoxelWorld, p: Vector3) -> bool:
	if rain < 0.5 or world == null or not _has_weather():
		return false
	if _kind_at(world, floori(p.x), floori(p.z)) != "rain":
		return false
	var top := world.surface_y(floori(p.x), floori(p.z))
	return top < 0 or p.y >= top


func to_data() -> Dictionary:
	return {"state": state, "time_left": time_left}


func from_data(d: Dictionary) -> void:
	state = String(d.get("state", CLEAR))
	if not state in [CLEAR, RAIN, THUNDER]:
		state = CLEAR
	time_left = float(d.get("time_left", 900.0))
	rain = 1.0 if state != CLEAR else 0.0
	storm = 1.0 if state == THUNDER else 0.0


func _authority() -> bool:
	return game == null or not game.net.is_client()


func _has_weather() -> bool:
	return game == null or String(game.dimension) == "overworld"


func _kind_at(world: VoxelWorld, x: int, z: int) -> String:
	var col = world.get_column(Vector2i(x >> 4, z >> 4))
	if col == null or col.biomes.size() < 256:
		return "rain"
	var b := BiomeRegistry.get_biome(col.biomes[(z & 15) * 16 + (x & 15)])
	return b.weather if b != null else "rain"


# ------------------------------------------------------------------ frame

func _process(dt: float) -> void:
	var _perf_t := Time.get_ticks_usec()
	_process_body(dt)
	Perf.add("weather", _perf_t)


func _process_body(dt: float) -> void:
	step(dt)


## One frame of weather (also called directly by tests).
func step(dt: float) -> void:
	if _authority():
		time_left -= dt
		if time_left <= 0.0:
			if state == CLEAR:
				set_state(THUNDER if _rng.randf() < THUNDER_CHANCE else RAIN)
			else:
				set_state(CLEAR)
	var active := _has_weather()
	var want_rain := 1.0 if (state != CLEAR and active) else 0.0
	var want_storm := 1.0 if (state == THUNDER and active) else 0.0
	rain = move_toward(rain, want_rain, dt / 20.0)
	storm = move_toward(storm, want_storm, dt / 20.0)
	flash = maxf(0.0, flash - dt * 4.0)
	_check_t -= dt
	var world: VoxelWorld = game.world if game != null else null
	var player: Player = game.player if game != null else null
	if world == null or player == null:
		return
	var pp := player.body.position
	if _check_t <= 0.0:
		_check_t = 0.5
		local_kind = _kind_at(world, floori(pp.x), floori(pp.z)) if active else "none"
		var head := Vector3i(floori(pp.x), floori(pp.y + 1.6), floori(pp.z))
		outdoors = world.light_at(head.x, head.y, head.z).x >= 15
	var show := rain > 0.3 and outdoors and Fx.amount_scale > 0.0
	_rain_fx.emitting = show and local_kind == "rain"
	_snow_fx.emitting = show and local_kind == "snow"
	var top := Vector3(pp.x, pp.y + 14.0, pp.z)
	_rain_fx.global_position = top
	_snow_fx.global_position = Vector3(pp.x, pp.y + 10.0, pp.z)
	_update_lightning(dt, world, pp)
	_update_snowfall(dt, world)


var _snow_t := 0.0


## Snow settles and water freezes in snowy biomes while it snows.
func _update_snowfall(dt: float, world: VoxelWorld) -> void:
	_snow_t -= dt
	if _snow_t > 0.0 or not _authority():
		return
	_snow_t = 0.25
	var snowing := _has_weather() and state != CLEAR and rain >= 0.5
	for pl in get_tree().get_nodes_in_group("player"):
		if "body" in pl and pl.body != null:
			if snowing:
				Snowfall.step(world, _rng, pl.body.position, 6)
			# Snow and ice melt in warm places and next to lights (Phase 15).
			Snowfall.melt_step(world, _rng, pl.body.position, 10)


func _update_lightning(dt: float, world: VoxelWorld, pp: Vector3) -> void:
	if _bolt != null:
		_bolt_life -= dt
		if _bolt_life <= 0.0:
			_bolt.queue_free()
			_bolt = null
	for i in range(_thunder_queue.size() - 1, -1, -1):
		_thunder_queue[i][0] -= dt
		if _thunder_queue[i][0] <= 0.0:
			Sfx.play("thunder", Vector3.INF, -2.0 - _thunder_queue[i][1] * 0.06, _rng.randf_range(0.85, 1.1))
			_thunder_queue.remove_at(i)
	if storm < 0.6 or local_kind != "rain":
		return
	_bolt_t -= dt
	if _bolt_t > 0.0:
		return
	_bolt_t = _rng.randf_range(7.0, 22.0)
	var ang := _rng.randf() * TAU
	var dist := _rng.randf_range(24.0, 90.0)
	var x := floori(pp.x + cos(ang) * dist)
	var z := floori(pp.z + sin(ang) * dist)
	var y := world.surface_y(x, z)
	if y < 0:
		y = int(pp.y)
	strike(Vector3(x + 0.5, y + 1, z + 0.5), dist)


## A lightning bolt down to `at`: flash, bolt, thunder after a delay.
func strike(at: Vector3, dist: float = 40.0) -> void:
	flash = 1.0 if outdoors else 0.4
	_bolt = _make_bolt(at)
	_bolt_life = 0.25
	_thunder_queue.append([dist / 120.0, dist])


func _make_bolt(at: Vector3) -> Node3D:
	if _bolt != null:
		_bolt.queue_free()
	var root := Node3D.new()
	root.name = "Bolt"
	add_child(root)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.85, 0.9, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.7, 0.8, 1.0)
	m.emission_energy_multiplier = 4.0
	var p := at + Vector3(0, 70, 0)
	while p.y > at.y:
		var next := Vector3(p.x + _rng.randf_range(-2.5, 2.5), maxf(at.y, p.y - _rng.randf_range(4.0, 9.0)), p.z + _rng.randf_range(-2.5, 2.5))
		if next.y <= at.y + 0.1:
			next = Vector3(at.x, at.y, at.z)
		var seg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var seg_len := p.distance_to(next)
		bm.size = Vector3(0.25, seg_len, 0.25)
		seg.mesh = bm
		seg.material_override = m
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(seg)
		seg.global_position = (p + next) * 0.5
		var dir := (next - p).normalized()
		if absf(dir.dot(Vector3.UP)) < 0.999:
			seg.global_basis = Basis(Quaternion(Vector3.DOWN, dir))
		p = next
	return root
