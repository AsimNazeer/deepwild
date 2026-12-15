extends Node
## Autoload "GameState": boots the content registries, owns user settings
## and switches between the main menu and a running world.

const SETTINGS_PATH := "user://settings.json"
const GAME_TITLE := "Deepwild"

var settings := {
	"render_distance": 8,
	"mouse_sensitivity": 0.0025,
	"fov": 75.0,
	"shadows": true,
	## Graphics preset: low, medium, high or ultra (see Graphics).
	"graphics": "high",
	"show_fps": false,
	## "normal" or "peaceful" (no hostile creatures).
	"difficulty": "normal",
	## Show on-screen touch controls even on desktop (testing).
	"force_touch_controls": false,
	## Multiplayer name and the last address joined.
	"player_name": "",
	"join_address": "127.0.0.1",
	## Join codes (Phase 27): the relay server ("" = the built-in one) and
	## whether hosting asks it for a code; internet_hosting = try UPnP.
	"relay_server": "",
	"relay_hosting": true,
	"internet_hosting": true,
	## Sound (0..1).
	"master_volume": 1.0,
	"music_volume": 0.6,
	"sound_volume": 1.0,
	"ambience_volume": 0.7,
	"invert_y": false,
	## Frame cap: 0 = none, 30 (battery saver) or 60.
	"fps_limit": 0,
	## Menu language: en, ur or es (see Lang).
	"language": "en",
	## Accessibility (see Access): screen and text scale 1.0-1.5, and the
	## colour-blind filter (off, protanopia, deuteranopia, tritanopia).
	"text_size": 1.0,
	"colour_filter": "off",
	## Rebound keys: action -> [codes] (see InputSetup.apply_custom).
	"keys": {},
}
## Sounds, ambience and music (child "Audio").
var audio: Sfx
var current_world := ""
## Multiplayer session (Phase 6), always present at /root/GameState/Net.
var net: NetSession
## Host the next world that opens (set by the menu or --dw-server).
var host_on_start := false
var host_port := NetSession.DEFAULT_PORT
var dedicated_server := false
## Shown on the title screen after a multiplayer game ends.
var menu_message := ""


func _ready() -> void:
	InputSetup.ensure_actions()
	ItemRegistry.init()
	net = NetSession.new()
	net.name = "Net"
	add_child(net)
	net.joined.connect(_on_net_joined)
	net.disconnected.connect(_on_net_disconnected)
	if OS.has_feature("mobile"):
		# Phones: shorter view distance and no shadows by default.
		settings["render_distance"] = 5
		settings["shadows"] = false
		settings["fov"] = 80.0
		settings["graphics"] = "low"
		# Phones: 60 FPS at most (saves battery and heat).
		settings["fps_limit"] = 60
	load_settings()
	Graphics.apply_fps_limit()
	InputSetup.apply_custom(settings.get("keys", {}))
	if not Lang.CHOICE_ENABLED:
		settings["language"] = "en"
	Lang.apply(String(settings.get("language", "en")))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dw-lang="):
			Lang.apply(a.substr(10))
		elif a.begins_with("--dw-text="):
			settings["text_size"] = float(a.substr(10))
		elif a.begins_with("--dw-filter="):
			settings["colour_filter"] = a.substr(12)
	Access.apply(self)
	audio = Sfx.new()
	audio.name = "Audio"
	add_child(audio)
	var pad := GamepadCursor.new()
	pad.name = "Pad"
	add_child(pad)
	if String(settings.player_name) == "":
		settings.player_name = "Player%d" % (randi() % 900 + 100)
	net.player_name = NetSession.clean_name(settings.player_name)
	# Command-line shortcut used by automated tests: -- --dw-world=<folder>
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dw-world="):
			current_world = a.substr(11)
		elif a.begins_with("--dw-port="):
			host_port = a.substr(10).to_int()
		elif a.begins_with("--dw-server"):
			# Dedicated server: -- --dw-server=<world folder> [--dw-port=24680]
			var wname := a.substr(12) if a.length() > 12 else "Server World"
			dedicated_server = true
			host_on_start = true
			var folder := WorldStorage.sanitize(wname)
			if WorldStorage.new(folder).load_level().is_empty():
				folder = WorldStorage.create_world(wname, seed_from_text(""), "survival")
			current_world = folder
			_start_dedicated.call_deferred(folder)
		elif a.begins_with("--dw-nettest="):
			# Two-copy multiplayer check (tools/net_test_driver.gd).
			var nt: Node = load("res://tools/net_test_driver.gd").new()
			nt.name = "NetTestDriver"
			add_child(nt)
		elif a.begins_with("--dw-ui-shot="):
			var shots: Node = load("res://tools/ui_shot_driver.gd").new()
			shots.name = "UiShotDriver"
			add_child(shots)
		elif a.begins_with("--dw-demo="):
			# Automated visual play-through (tools/demo_driver.gd).
			var demo: Node = load("res://tools/demo_driver.gd").new()
			demo.name = "DemoDriver"
			add_child(demo)


func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
	if typeof(data) == TYPE_DICTIONARY:
		for k in data:
			if settings.has(k):
				settings[k] = data[k]


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings, "\t"))


func _start_dedicated(folder: String) -> void:
	print("[net] Dedicated server: world '%s'" % folder)
	play_world(folder)


## Opens a world and hosts it for other players.
func host_world(folder: String) -> void:
	host_on_start = true
	play_world(folder)


## Joined someone else's world: open the game scene in client mode.
func _on_net_joined(_welcome: Dictionary) -> void:
	current_world = ""
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _on_net_disconnected(reason: String) -> void:
	menu_message = reason
	to_main_menu()


func play_world(folder: String) -> void:
	current_world = folder
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func to_main_menu() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	current_world = ""
	host_on_start = false
	if net.is_active():
		net.stop()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


static func seed_from_text(text: String) -> int:
	text = text.strip_edges()
	if text == "":
		return randi() ^ (randi() << 31)
	if text.is_valid_int():
		return text.to_int()
	return hash(text)


## Android Back (phone back gesture, TV remote Back): in a world it opens or
## closes the pause menu instead of closing the app; on the main menu it quits.
## A controller's Circle/B can also arrive as Back on some TVs, so a Back right
## after a controller button is ignored (the button already did its job).
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	var pad := get_node_or_null("Pad") as GamepadCursor
	if pad != null and Time.get_ticks_msec() - pad.last_button_ms < 400:
		return
	var scene := get_tree().current_scene
	if scene != null and "hud" in scene and scene.get("hud") != null:
		var ev := InputEventAction.new()
		ev.action = "pause"
		ev.pressed = true
		Input.parse_input_event(ev)
		var up := InputEventAction.new()
		up.action = "pause"
		Input.parse_input_event(up)
	else:
		get_tree().quit()
