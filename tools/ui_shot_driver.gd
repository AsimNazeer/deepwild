extends Node
## Screenshots of the main menu and the settings screen tabs:
## godot --path . -- --dw-ui-shot=DIR

var out_dir := "/tmp/ui"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dw-ui-shot="):
			out_dir = a.substr(13)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(n + ".png"))
	print("UI shot ", n)


func _run() -> void:
	await _wait(2.0)
	await _shot("menu")
	var menu := get_tree().current_scene
	menu.call("_open_settings")
	await _wait(0.5)
	var ss: SettingsScreen = menu.find_child("Settings", true, false)
	var tabs: TabContainer = ss.get("_tabs")
	for i in tabs.get_tab_count():
		tabs.current_tab = i
		await _wait(0.4)
		await _shot("settings_%d" % i)
	print("UI SHOTS DONE")
	get_tree().quit()
