extends Control
## Title screen: world list (play / duplicate / delete) and world creation.

var _list: ItemList
var _worlds: Array[Dictionary] = []
var _name: LineEdit
var _seed: LineEdit
var _mode: OptionButton
var _type: OptionButton
var _biome_size: OptionButton
var _terrain: OptionButton
var _caves: CheckBox
var _structures: CheckBox
var _play_btn: Button
var _del_btn: Button
var _restore_btn: Button
var _dup_btn: Button
var _confirm: ConfirmationDialog
var _info: Label
var _host_btn: Button
var _pname: LineEdit
var _addr: LineEdit
var _join_btn: Button
var _net_status: Label


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nvoid fragment(){ vec2 uv = UV; float g = uv.y; vec3 top = vec3(0.07,0.13,0.2); vec3 bot = vec3(0.02,0.04,0.06); vec3 c = mix(top, bot, g); float grid = step(0.97, fract(uv.x*24.0)) + step(0.97, fract(uv.y*13.5)); c += grid*0.015; COLOR = vec4(c,1.0);}"
	var m := ShaderMaterial.new()
	m.shader = sh
	bg.material = m
	add_child(bg)

	var outer := VBoxContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 18)
	outer.offset_left = 60
	outer.offset_right = -60
	outer.offset_top = 24
	outer.offset_bottom = -20
	add_child(outer)
	var title := UiStyle.label("DEEPWILD", 54, UiStyle.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(title)
	var sub := UiStyle.label("Explore. Dig. Build. Survive.", 20, UiStyle.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(sub)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 20)
	outer.add_child(row)

	# --- world list
	var lp := PanelContainer.new()
	lp.add_theme_stylebox_override("panel", UiStyle.panel(12))
	lp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lp.size_flags_stretch_ratio = 1.4
	row.add_child(lp)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	lp.add_child(lv)
	lv.add_child(UiStyle.label("Your worlds", 24))
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.add_theme_font_size_override("font_size", 18)
	_list.item_selected.connect(func(_i): _update_buttons())
	_list.item_activated.connect(func(_i): _play_selected())
	lv.add_child(_list)
	_info = UiStyle.label("", 14, UiStyle.TEXT_DIM)
	lv.add_child(_info)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 10)
	lv.add_child(bh)
	_play_btn = _button("Play", _play_selected, bh)
	_host_btn = _button("Host", _host_selected, bh)
	_host_btn.tooltip_text = "Play this world and let others on your network join"
	_dup_btn = _button("Duplicate", _duplicate_selected, bh)
	_del_btn = _button("Delete", _ask_delete, bh)
	_restore_btn = _button("Restore backup", _restore_selected, bh)
	_restore_btn.tooltip_text = "Opens the newest automatic backup of this world as a new world"

	# --- create world
	var rp := PanelContainer.new()
	rp.add_theme_stylebox_override("panel", UiStyle.panel(12))
	rp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(rp)
	# Scrolls on small windows so the multiplayer row and footer stay visible.
	var rscroll := ScrollContainer.new()
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rp.add_child(rscroll)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rscroll.add_child(rv)
	rv.add_child(UiStyle.label("Create a new world", 24))
	rv.add_child(UiStyle.label("World name", 15, UiStyle.TEXT_DIM))
	_name = LineEdit.new()
	_name.text = "New World"
	rv.add_child(_name)
	rv.add_child(UiStyle.label("Seed (leave empty for random)", 15, UiStyle.TEXT_DIM))
	_seed = LineEdit.new()
	_seed.placeholder_text = "e.g. 12345 or any text"
	rv.add_child(_seed)
	rv.add_child(UiStyle.label("Game mode", 15, UiStyle.TEXT_DIM))
	_mode = OptionButton.new()
	_mode.add_item("Survival")
	_mode.add_item("Creative")
	rv.add_child(_mode)
	rv.add_child(UiStyle.label("World type", 15, UiStyle.TEXT_DIM))
	_type = OptionButton.new()
	_type.add_item("Default terrain")
	_type.add_item("Flat")
	_type.add_item("Empty (void)")
	rv.add_child(_type)
	var opts := GridContainer.new()
	opts.columns = 2
	opts.add_theme_constant_override("h_separation", 10)
	rv.add_child(opts)
	opts.add_child(UiStyle.label("Biome size", 15, UiStyle.TEXT_DIM))
	opts.add_child(UiStyle.label("Terrain", 15, UiStyle.TEXT_DIM))
	_biome_size = OptionButton.new()
	for t in ["Small", "Normal", "Large", "Huge"]:
		_biome_size.add_item(t)
	_biome_size.selected = 1
	opts.add_child(_biome_size)
	_terrain = OptionButton.new()
	for t in ["Gentle", "Normal", "Amplified"]:
		_terrain.add_item(t)
	_terrain.selected = 1
	opts.add_child(_terrain)
	_caves = CheckBox.new()
	_caves.add_theme_icon_override("unchecked", UiStyle.unchecked_icon())
	_caves.text = "Caves"
	_caves.button_pressed = true
	opts.add_child(_caves)
	_structures = CheckBox.new()
	_structures.add_theme_icon_override("unchecked", UiStyle.unchecked_icon())
	_structures.text = "Structures"
	_structures.button_pressed = true
	opts.add_child(_structures)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(spacer)
	_button("Create and play", _create_world, rv)

	# --- multiplayer: join someone's world
	var mp := PanelContainer.new()
	mp.add_theme_stylebox_override("panel", UiStyle.panel(10))
	outer.add_child(mp)
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 10)
	mp.add_child(mrow)
	mrow.add_child(UiStyle.label("Multiplayer   Your name", 16, UiStyle.TEXT_DIM))
	_pname = LineEdit.new()
	_pname.text = String(GameState.settings.get("player_name", "Player"))
	_pname.max_length = 16
	_pname.custom_minimum_size = Vector2(170, 0)
	_pname.text_changed.connect(_on_name_changed)
	mrow.add_child(_pname)
	mrow.add_child(UiStyle.label("Join code or address", 16, UiStyle.TEXT_DIM))
	_addr = LineEdit.new()
	_addr.text = String(GameState.settings.get("join_address", "127.0.0.1"))
	_addr.placeholder_text = "K7Q2MX or 192.168.1.20"
	_addr.custom_minimum_size = Vector2(240, 0)
	_addr.text_submitted.connect(func(_t): _join())
	mrow.add_child(_addr)
	_join_btn = _button("Join", _join, mrow)
	_net_status = UiStyle.label(GameState.menu_message, 15, UiStyle.ACCENT)
	_net_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mrow.add_child(_net_status)
	GameState.menu_message = ""
	GameState.net.join_failed.connect(_on_join_failed)

	var foot := HBoxContainer.new()
	outer.add_child(foot)
	var ver := UiStyle.label("v%s  ·  Godot %s" % [ProjectSettings.get_setting("application/config/version"), Engine.get_version_info().string], 13, UiStyle.TEXT_DIM)
	ver.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(ver)
	_button("Settings", _open_settings, foot)
	_button("Quit", func(): get_tree().quit(), foot)

	_confirm = ConfirmationDialog.new()
	_confirm.dialog_text = "Delete this world permanently?"
	_confirm.confirmed.connect(_delete_selected)
	add_child(_confirm)
	_reload()


func _button(text: String, cb: Callable, parent: Node) -> Button:
	var b := Button.new()
	b.text = text
	UiStyle.button(b)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _reload() -> void:
	_worlds = WorldStorage.list_worlds()
	_list.clear()
	for w in _worlds:
		var when := Time.get_datetime_string_from_unix_time(int(w.get("last_played", 0)), true)
		_list.add_item("%s   —   %s · %s · %s" % [w.get("name", w.folder), String(w.get("game_mode", "survival")).capitalize(), String(w.get("world_type", "default")).capitalize(), when])
	if not _worlds.is_empty():
		_list.select(0)
	_update_buttons()


func _selected() -> Dictionary:
	var sel := _list.get_selected_items()
	if sel.is_empty():
		return {}
	return _worlds[sel[0]]


func _update_buttons() -> void:
	var w := _selected()
	_play_btn.disabled = w.is_empty()
	_host_btn.disabled = w.is_empty()
	_dup_btn.disabled = w.is_empty()
	_del_btn.disabled = w.is_empty()
	var nb := 0 if w.is_empty() else WorldStorage.backups_of(w.folder).size()
	_restore_btn.disabled = nb == 0
	_info.text = "" if w.is_empty() else "Seed %s  ·  folder %s  ·  %d backup(s)" % [str(WorldStorage.seed_of(w)), w.folder, nb]


func _host_selected() -> void:
	var w := _selected()
	if not w.is_empty():
		GameState.host_world(w.folder)


func _on_name_changed(t: String) -> void:
	GameState.settings["player_name"] = NetSession.clean_name(t)
	GameState.net.player_name = GameState.settings["player_name"]
	GameState.save_settings()


func _join() -> void:
	var text := _addr.text.strip_edges()
	if text == "":
		text = "127.0.0.1"
	if RelayLink.looks_like_code(text):
		GameState.settings["join_address"] = RelayLink.clean_code(text)
		GameState.save_settings()
		_net_status.text = "Joining game %s..." % RelayLink.clean_code(text)
		_join_btn.disabled = true
		if GameState.net.join_code(text, _pname.text) != OK:
			_on_join_failed(GameState.net.last_error)
		return
	var host := text
	var port := NetSession.DEFAULT_PORT
	if text.count(":") == 1:
		host = text.get_slice(":", 0)
		port = text.get_slice(":", 1).to_int()
	GameState.settings["join_address"] = text
	GameState.save_settings()
	_net_status.text = "Connecting to %s..." % text
	_join_btn.disabled = true
	if GameState.net.join(host, port, _pname.text) != OK:
		_on_join_failed(GameState.net.last_error)


func _on_join_failed(reason: String) -> void:
	if is_instance_valid(_net_status):
		_net_status.text = reason
		_join_btn.disabled = false


func _play_selected() -> void:
	var w := _selected()
	if not w.is_empty():
		GameState.play_world(w.folder)


func _create_world() -> void:
	var n := _name.text.strip_edges()
	if n == "":
		n = "New World"
	var mode := "creative" if _mode.selected == 1 else "survival"
	var wtype: String = ["default", "flat", "empty"][_type.selected]
	var gen := {
		"biome_scale": [0.5, 1.0, 1.8, 3.0][_biome_size.selected],
		"terrain_scale": [0.55, 1.0, 1.6][_terrain.selected],
		"caves": _caves.button_pressed,
		"structures": _structures.button_pressed,
	}
	var folder := WorldStorage.create_world(n, GameState.seed_from_text(_seed.text), mode, wtype, gen)
	GameState.play_world(folder)


func _ask_delete() -> void:
	if not _selected().is_empty():
		_confirm.popup_centered()


func _delete_selected() -> void:
	var w := _selected()
	if not w.is_empty():
		WorldStorage.delete_world(w.folder)
		_reload()


func _restore_selected() -> void:
	var w := _selected()
	if w.is_empty():
		return
	var list := WorldStorage.backups_of(w.folder)
	if list.is_empty():
		return
	var folder := WorldStorage.restore_backup(list[-1])
	_reload()
	_info.text = "Backup restored as a new world: %s" % folder if folder != "" else "That backup could not be read"


func _duplicate_selected() -> void:
	var w := _selected()
	if w.is_empty():
		return
	var folder := WorldStorage.duplicate_world(w.folder, "%s (copy)" % w.get("name", w.folder))
	if folder != "":
		_reload()


var _settings: SettingsScreen


func _open_settings() -> void:
	if _settings == null:
		_settings = SettingsScreen.new()
		_settings.name = "Settings"
		add_child(_settings)
	_settings.open(null)


func _unhandled_input(event: InputEvent) -> void:
	if _settings != null and _settings.visible and event.is_action_pressed("pause"):
		_settings.close()
		get_viewport().set_input_as_handled()
