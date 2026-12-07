class_name Sfx
extends Node
## Plays Deepwild's sounds (made by SoundSynth): 3D sounds in the world,
## flat sounds for menus, a looping ambience that follows where the player
## is (wind, birds, night insects, water, caves, lava), and calm generated
## music now and then. Lives under GameState as "Audio"; the static helpers
## do nothing when it is missing (tests, tools).
##
## Buses: Master > Music, Sounds, Ambience. Volumes come from the settings
## (0..1): master_volume, music_volume, sound_volume, ambience_volume.

const POOL_3D := 24
const POOL_2D := 6
const BUSES := ["Music", "Sounds", "Ambience"]
const AMB_FADE := 1.5

static var inst: Sfx

var _p3: Array[AudioStreamPlayer3D] = []
var _p2: Array[AudioStreamPlayer] = []
var _i3 := 0
var _i2 := 0
var _amb: Array[AudioStreamPlayer] = []
var _amb_key := ""
var _amb_active := 0
var _amb_t := 0.0
var _music: AudioStreamPlayer
var _music_wait := 25.0
var _music_task := -1
var _music_result: AudioStreamWAV = null
var _music_mutex := Mutex.new()
var _menu_music_done := false
var music_enabled := true
## Last ambience chosen (for tests).
var ambience := ""


func _ready() -> void:
	inst = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bn in BUSES:
		if AudioServer.get_bus_index(bn) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bn)
			AudioServer.set_bus_send(idx, "Master")
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = "Sounds"
		p.unit_size = 6.0
		p.max_distance = 48.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_p3.append(p)
	for i in POOL_2D:
		var p2 := AudioStreamPlayer.new()
		p2.bus = "Sounds"
		add_child(p2)
		_p2.append(p2)
	for i in 2:
		var a := AudioStreamPlayer.new()
		a.bus = "Ambience"
		a.volume_db = -80.0
		add_child(a)
		_amb.append(a)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	apply_volumes()


func _exit_tree() -> void:
	if inst == self:
		inst = null
	if _music_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_music_task)
		_music_task = -1


## Volumes from the settings (0..1 each).
func apply_volumes() -> void:
	var gs := get_parent()
	var s: Dictionary = gs.settings if gs != null and "settings" in gs else {}
	_set_bus("Master", float(s.get("master_volume", 1.0)))
	_set_bus("Music", float(s.get("music_volume", 0.6)))
	_set_bus("Sounds", float(s.get("sound_volume", 1.0)))
	_set_bus("Ambience", float(s.get("ambience_volume", 0.7)))


func _set_bus(bn: String, v: float) -> void:
	var idx := AudioServer.get_bus_index(bn)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, v <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.001)))


# ------------------------------------------------------------------ one-shots

## Plays `key` at `pos` (or without position when pos is INF).
static func play(key: String, pos: Vector3 = Vector3.INF, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if inst == null or not is_instance_valid(inst):
		return
	inst._play(key, pos, volume_db, pitch)


## Footstep / mining / breaking / placing sound for a block.
static func block(kind: String, block_id: int, pos: Vector3, volume_db: float = 0.0) -> void:
	if inst == null or block_id <= 0:
		return
	var mat := BlockRegistry.get_def(block_id).sound
	if not SoundSynth.MATERIALS.has(mat):
		mat = "stone"
	play("%s_%s" % [kind, mat], pos, volume_db, randf_range(0.88, 1.12))


static func ui_click() -> void:
	play("click", Vector3.INF, -6.0, randf_range(0.95, 1.05))


func _play(key: String, pos: Vector3, volume_db: float, pitch: float) -> void:
	var stream := SoundSynth.get_sound(key)
	if pos == Vector3.INF:
		var p := _p2[_i2]
		_i2 = (_i2 + 1) % _p2.size()
		p.stream = stream
		p.volume_db = volume_db
		p.pitch_scale = pitch
		p.play()
		return
	# Skip sounds far away from the listener.
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null and cam.global_position.distance_to(pos) > 48.0:
		return
	var q := _p3[_i3]
	_i3 = (_i3 + 1) % _p3.size()
	q.stream = stream
	q.global_position = pos
	q.volume_db = volume_db
	q.pitch_scale = pitch
	q.play()


# ------------------------------------------------------------------ ambience and music

func _process(dt: float) -> void:
	_amb_t += dt
	if _amb_t >= 1.0:
		_amb_t = 0.0
		_set_ambience(_pick_ambience())
	_fade_ambience(dt)
	_update_music(dt)


func _game() -> Node:
	var g := get_tree().current_scene if is_inside_tree() else null
	if g != null and g.get("player") != null and g.get("world") != null:
		return g
	return null


## Which ambience fits where the player stands now ("" = none).
func _pick_ambience() -> String:
	var g := _game()
	if g == null or g.spawn_pending or g.player == null:
		return ""
	var p: Vector3 = g.player.body.position
	var w: VoxelWorld = g.world
	match String(g.dimension):
		"emberdeep":
			return "amb_lava"
		"hollow_reach":
			return "amb_cave"
		"skylands":
			return "amb_breeze"
	var sy := w.surface_y(floori(p.x), floori(p.z))
	if sy >= 0 and p.y < sy - 6:
		var l := w.light_at(floori(p.x), floori(p.y + 1.0), floori(p.z))
		if l.x < 8:
			return "amb_cave"
	var wx := Weather.current
	if wx != null and wx.rain > 0.4:
		if wx.local_kind == "rain":
			return "amb_rain"
		if wx.local_kind == "snow":
			return "amb_wind"
	var night: bool = g.time_of_day < 0.22 or g.time_of_day > 0.78
	var amb := _biome_ambience(w, floori(p.x), floori(p.z))
	if amb in ["ocean", "ocean_deep", "river", "swamp"]:
		return "amb_water"
	if amb.begins_with("cave"):
		return "amb_cave"
	if amb == "volcano":
		return "amb_lava"
	if amb in ["birds", "forest_ancient", "forest_dark", "jungle", "calm", "savanna"]:
		return "amb_night" if night else "amb_birds"
	if amb == "breeze":
		return "amb_breeze"
	return "amb_wind"


func _biome_ambience(w: VoxelWorld, x: int, z: int) -> String:
	var col = w.get_column(Vector2i(x >> 4, z >> 4))
	if col == null or col.biomes.size() < 256:
		return ""
	var b := BiomeRegistry.get_biome(col.biomes[(z & 15) * 16 + (x & 15)])
	return b.ambience if b != null else ""


func _set_ambience(key: String) -> void:
	ambience = key
	if key == _amb_key:
		return
	_amb_key = key
	_amb_active = 1 - _amb_active
	var a := _amb[_amb_active]
	if key != "":
		a.stream = SoundSynth.get_sound(key)
		a.volume_db = -40.0
		a.play()


func _fade_ambience(dt: float) -> void:
	for i in 2:
		var a := _amb[i]
		if not a.playing:
			continue
		var want := 0.0 if (i == _amb_active and _amb_key != "") else -60.0
		a.volume_db = move_toward(a.volume_db, want, dt * 40.0 / AMB_FADE)
		if a.volume_db <= -59.0 and i != _amb_active:
			a.stop()


func _update_music(dt: float) -> void:
	if not music_enabled:
		return
	_music_mutex.lock()
	var got := _music_result
	_music_result = null
	_music_mutex.unlock()
	if got != null:
		if _music_task >= 0:
			WorkerThreadPool.wait_for_task_completion(_music_task)
			_music_task = -1
		_music.stream = got
		_music.play()
		return
	if _music.playing or _music_task >= 0:
		return
	var g := _game()
	var mood := ""
	if g == null:
		var cs := get_tree().current_scene if is_inside_tree() else null
		if cs != null and cs.name == "MainMenu" and not _menu_music_done:
			mood = "menu"
	else:
		_music_wait -= dt
		if _music_wait > 0.0:
			return
		_music_wait = randf_range(90.0, 240.0)
		mood = String(g.dimension)
		if mood == "overworld" and (g.time_of_day < 0.22 or g.time_of_day > 0.78):
			mood = "night"
	if mood == "":
		return
	if mood == "menu":
		_menu_music_done = true
	var seed_v := randi()
	_music_task = WorkerThreadPool.add_task(_make_music.bind(mood, seed_v), false, "music")


func _make_music(mood: String, seed_v: int) -> void:
	var s := SoundSynth.make_music(mood, seed_v)
	_music_mutex.lock()
	_music_result = s
	_music_mutex.unlock()


## Stops music now (e.g. when leaving a world) and waits a while for the next.
func reset_music(wait: float = 25.0) -> void:
	_music.stop()
	_music_wait = wait
