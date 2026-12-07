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
}
var current_world := ""


func _ready() -> void:
	InputSetup.ensure_actions()
	ItemRegistry.init()
	if OS.has_feature("mobile"):
		# Phones: shorter view distance and no shadows by default.
		settings["render_distance"] = 5
		settings["shadows"] = false
		settings["fov"] = 80.0
		settings["graphics"] = "low"
	load_settings()
	# Command-line shortcut used by automated tests: -- --dw-world=<folder>
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dw-world="):
			current_world = a.substr(11)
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


func play_world(folder: String) -> void:
	current_world = folder
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func to_main_menu() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	current_world = ""
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


static func seed_from_text(text: String) -> int:
	text = text.strip_edges()
	if text == "":
		return randi() ^ (randi() << 31)
	if text.is_valid_int():
		return text.to_int()
	return hash(text)
