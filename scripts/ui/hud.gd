class_name Hud
extends CanvasLayer
## In-game interface: crosshair, hotbar, item name, toasts, F3 debug overlay,
## inventory screen and pause menu.

var player: Player
var world: VoxelWorld
var game: Node

var _hot_slots: Array[ItemSlot] = []
var _name_label: Label
var _name_timer := 0.0
var _toast: Label
var _toast_timer := 0.0
var _debug: Label
var _mode_label: Label
var _help: Label
var _help_timer := 14.0
var _loading: Label
var _mine_bar: ProgressBar
var inventory_screen: InventoryScreen
var settings_screen: SettingsScreen
var _pause: Control
var _rd_label: Label
var _rd_slider: HSlider
var _gfx_button: Button
var _last_selected := -1
var _hotbar: PanelContainer
var status: StatusBars
var _travel_label: Label
var _travel_row: HBoxContainer
var _rift_overlay: ColorRect
var _hurt_overlay: ColorRect
var _death: Control
var _death_msg: Label
var _diff_button: Button
var _pvp_button: Button
var touch: TouchControls
## Multiplayer chat (Phase 6).
var chat_log: Label
var chat_input: LineEdit
var _chat_lines: Array = []
var _host_button: Button
var _players_label: Label
## Exploration (Phase 15).
var minimap: Minimap
var compass: CompassDial
var markers: WaypointMarkers
var map_screen: MapScreen
var _map_world: VoxelWorld


func bind(p: Player, w: VoxelWorld, g: Node) -> void:
	player = p
	world = w
	game = g
	_build()
	player.hotbar_changed.connect(_refresh_hotbar)
	player.mode_changed.connect(func(_m): _refresh_mode())
	player.item_picked.connect(func(k, c): _flash_name("+%d %s" % [c, Lang.t(ItemRegistry.get_item(k).display_name)]))
	player.hurt.connect(func(_a, _c): _hurt_overlay.color.a = 0.35)
	player.died.connect(_on_player_died)
	player.respawned.connect(_on_player_respawned)
	player.notice.connect(toast)
	player.station_opened.connect(_on_station_opened)
	player.trade_opened.connect(_on_trade_opened)
	_refresh_hotbar()
	_refresh_mode()
	var net: NetSession = GameState.net
	if not net.chat.is_connected(add_chat):
		net.chat.connect(add_chat)
	if not net.players_changed.is_connected(_update_players):
		net.players_changed.connect(_update_players)
	_update_players()


func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	# The play screen keeps its left-to-right layout in every language (the
	# hotbar must match keys 1-9); menus follow the language.
	root.layout_direction = Control.LAYOUT_DIRECTION_LTR
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Crosshair
	var ch := Control.new()
	ch.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(ch)
	for r in [Rect2(-10, -1, 20, 2), Rect2(-1, -10, 2, 20)]:
		var c := ColorRect.new()
		c.color = Color(1, 1, 1, 0.85)
		c.position = r.position
		c.size = r.size
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ch.add_child(c)

	# Mining progress bar under the crosshair
	_mine_bar = ProgressBar.new()
	_mine_bar.show_percentage = false
	_mine_bar.max_value = 1.0
	_mine_bar.custom_minimum_size = Vector2(80, 6)
	_mine_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_mine_bar.position += Vector2(-40, 18)
	_mine_bar.size = Vector2(80, 6)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiStyle.ACCENT
	fill.set_corner_radius_all(3)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	bg.set_corner_radius_all(3)
	_mine_bar.add_theme_stylebox_override("fill", fill)
	_mine_bar.add_theme_stylebox_override("background", bg)
	_mine_bar.visible = false
	root.add_child(_mine_bar)

	# Hotbar
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UiStyle.panel(10))
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.position.y -= 14
	root.add_child(bar)
	_hotbar = bar

	status = StatusBars.new()
	status.name = "Status"
	status.bind(player.vitals)
	root.add_child(status)

	_hurt_overlay = ColorRect.new()
	_hurt_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hurt_overlay.color = Color(0.8, 0.0, 0.0, 0.0)
	_hurt_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hurt_overlay)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	bar.add_child(hb)
	for i in Inventory.HOTBAR_SIZE:
		var s := ItemSlot.new()
		s.index = i
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(s)
		_hot_slots.append(s)

	_name_label = UiStyle.label("", 18)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_name_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_name_label.position.y -= 110
	root.add_child(_name_label)

	_toast = UiStyle.label("", 18, UiStyle.ACCENT)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.position.y += 16
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_toast)

	_mode_label = UiStyle.label("", 15, UiStyle.TEXT_DIM)
	_mode_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_mode_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mode_label.position += Vector2(-14, 10)
	root.add_child(_mode_label)

	chat_log = UiStyle.label("", 16)
	chat_log.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	chat_log.grow_vertical = Control.GROW_DIRECTION_BEGIN
	chat_log.position += Vector2(14, -150)
	chat_log.custom_minimum_size = Vector2(520, 0)
	chat_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chat_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	chat_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chat_log.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	chat_log.add_theme_constant_override("outline_size", 5)
	root.add_child(chat_log)
	chat_input = LineEdit.new()
	chat_input.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	chat_input.position += Vector2(14, -140)
	chat_input.custom_minimum_size = Vector2(520, 36)
	chat_input.size = Vector2(520, 36)
	chat_input.placeholder_text = "Say something (Enter to send, Esc to cancel)"
	chat_input.max_length = 200
	chat_input.visible = false
	chat_input.text_submitted.connect(_on_chat_submitted)
	root.add_child(chat_input)

	_debug = UiStyle.label("", 14)
	_debug.position = Vector2(12, 10)
	_debug.visible = bool(GameState.settings.get("show_fps", false))
	root.add_child(_debug)

	_help = UiStyle.label("WASD move · Space jump · Ctrl or double-tap W sprint · Shift sneak · LMB mine · RMB place / open · hold L eat · E inventory & crafting · Q drop · Esc menu", 14, UiStyle.TEXT_DIM)
	_help.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_help.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.position.y -= 140
	root.add_child(_help)

	_loading = UiStyle.label("Generating terrain...", 26)
	_loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_loading.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading.position.y -= 60
	root.add_child(_loading)

	if TouchControls.wanted():
		touch = TouchControls.new()
		touch.name = "Touch"
		touch.setup(player, self, _hot_slots)
		add_child(touch)
		_help.text = "Left side: move · Right side: drag to look · Mine / Use / Jump buttons · tap the hotbar to pick a block"

	inventory_screen = InventoryScreen.new()
	inventory_screen.name = "Inventory"
	inventory_screen.setup(player)
	inventory_screen.visible = false
	inventory_screen.closed.connect(_on_overlay_closed)
	inventory_screen.layout_direction = Control.LAYOUT_DIRECTION_LTR
	add_child(inventory_screen)

	_build_pause()
	_build_death()


func _build_death() -> void:
	_death = Control.new()
	_death.name = "DeathScreen"
	_death.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death.visible = false
	add_child(_death)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.45, 0.0, 0.0, 0.45)
	_death.add_child(dim)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	_death.add_child(v)
	var t := UiStyle.label("You died!", 44)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	_death_msg = UiStyle.label("", 20, UiStyle.TEXT_DIM)
	_death_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_death_msg)
	for spec in [["Respawn", _on_respawn], ["Save and quit to title", _on_quit]]:
		var b := Button.new()
		b.text = spec[0]
		b.custom_minimum_size = Vector2(320, 0)
		UiStyle.button(b)
		b.pressed.connect(spec[1])
		v.add_child(b)


func _on_player_died(message: String) -> void:
	if inventory_screen.visible:
		inventory_screen.close()
	_pause.visible = false
	_death_msg.text = Lang.t(message)
	_open_overlay(_death)


func _on_respawn() -> void:
	player.respawn()


func _on_player_respawned() -> void:
	_death.visible = false
	_on_overlay_closed()


func _build_pause() -> void:
	_pause = Control.new()
	_pause.name = "Pause"
	_pause.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause.visible = false
	add_child(_pause)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause.add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel(14))
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(380, 0)
	_pause.add_child(panel)
	_pause_panel = panel
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var t := UiStyle.label("Game paused", 28)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	for spec in [["Resume", _close_pause], ["Settings (graphics, sound, controls)", _open_settings], ["Save world", _on_save], ["Toggle survival / creative", _on_toggle_mode], ["", _on_toggle_difficulty], ["Save and quit to title", _on_quit]]:
		var b := Button.new()
		b.text = spec[0]
		UiStyle.button(b)
		b.pressed.connect(spec[1])
		v.add_child(b)
		if spec[0] == "":
			_diff_button = b
	_update_diff_button()
	_travel_label = UiStyle.label("Travel (creative only; in survival build a rift)", 14, UiStyle.TEXT_DIM)
	v.add_child(_travel_label)
	var trow := HBoxContainer.new()
	_travel_row = trow
	trow.add_theme_constant_override("separation", 6)
	v.add_child(trow)
	for dname in WorldGen.DIMENSIONS:
		var tb := Button.new()
		tb.text = Lang.t(WorldGen.display_name(dname))
		tb.add_theme_font_size_override("font_size", 13)
		UiStyle.button(tb)
		tb.pressed.connect(_travel.bind(dname))
		trow.add_child(tb)
	_gfx_button = Button.new()
	UiStyle.button(_gfx_button)
	_gfx_button.pressed.connect(_on_graphics)
	v.add_child(_gfx_button)
	_update_gfx_button()
	_players_label = UiStyle.label("", 14, UiStyle.TEXT_DIM)
	_players_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_players_label)
	_host_button = Button.new()
	_host_button.text = "Open to others (multiplayer)"
	UiStyle.button(_host_button)
	_host_button.pressed.connect(_on_host_pressed)
	v.add_child(_host_button)
	_pvp_button = Button.new()
	UiStyle.button(_pvp_button)
	_pvp_button.pressed.connect(_on_toggle_pvp)
	v.add_child(_pvp_button)
	_update_pvp_button()
	_rd_label = UiStyle.label("", 16)
	v.add_child(_rd_label)
	var slider := HSlider.new()
	_rd_slider = slider
	slider.min_value = 2
	slider.max_value = 16
	slider.step = 1
	slider.value = world.render_distance
	slider.value_changed.connect(_on_render_distance)
	v.add_child(slider)
	_update_rd_label()


func _open_settings() -> void:
	if settings_screen == null:
		settings_screen = SettingsScreen.new()
		settings_screen.name = "Settings"
		add_child(settings_screen)
		settings_screen.closed.connect(_on_settings_closed)
	_pause.visible = false
	settings_screen.open(game)


func _on_settings_closed() -> void:
	_update_gfx_button()
	_rd_slider.set_value_no_signal(world.render_distance)
	_update_rd_label()
	_open_overlay(_pause)


func set_debug_visible(on: bool) -> void:
	_debug.visible = on


func _update_gfx_button() -> void:
	_gfx_button.text = "Graphics: %s" % Graphics.NAMES[Graphics.current()]


## Cycles Low -> Medium -> High -> Ultra.
func _on_graphics() -> void:
	Graphics.choose(Graphics.next_preset(Graphics.current()))
	Graphics.apply(game)
	_rd_slider.set_value_no_signal(world.render_distance)
	_update_rd_label()
	_update_gfx_button()
	toast("Graphics: %s" % Graphics.NAMES[Graphics.current()])


func _update_rd_label() -> void:
	_rd_label.text = "Render distance: %d chunks" % world.render_distance


func _on_render_distance(v: float) -> void:
	world.set_render_distance(int(v))
	GameState.settings.render_distance = int(v)
	GameState.save_settings()
	_update_rd_label()


func _on_save() -> void:
	game.save_game()
	toast("World saved")


func _travel(dim: String) -> void:
	_close_pause()
	game.travel_to(dim)


func _update_diff_button() -> void:
	_diff_button.text = "Difficulty: %s" % String(GameState.settings.get("difficulty", "normal")).capitalize()


func _on_toggle_difficulty() -> void:
	var d := "peaceful" if GameState.settings.get("difficulty", "normal") == "normal" else "normal"
	GameState.settings["difficulty"] = d
	GameState.save_settings()
	if game.get("mobs") != null:
		game.mobs.peaceful = d == "peaceful"
	player.vitals.hunger_paused = d == "peaceful"
	_update_diff_button()


## Phase 26: may players hurt each other? (The host's world setting.)
func _update_pvp_button() -> void:
	if _pvp_button == null:
		return
	_pvp_button.text = "Players can hurt each other: %s" % ("On" if bool(game.get("pvp")) else "Off")
	_pvp_button.visible = not GameState.net.is_client()


func _on_toggle_pvp() -> void:
	if GameState.net.is_client():
		toast("Only the host can change this")
		return
	game.pvp = not bool(game.pvp)
	_update_pvp_button()
	if GameState.net.is_host():
		GameState.net.broadcast_notice("Players can hurt each other: %s" % ("on" if game.pvp else "off"))


func _on_toggle_mode() -> void:
	if GameState.net.is_client():
		toast("Only the host can change game modes")
		return
	game.set_game_mode("survival" if player.is_creative() else "creative")


func _on_quit() -> void:
	game.save_and_quit()


## Use on a Crafting Table / Furnace opens the inventory with that station.
func _on_station_opened(kind: String, pos: Vector3i) -> void:
	if is_overlay_open() or game.spawn_pending:
		return
	if GameState.net.is_client() and kind in ["furnace", "lit_furnace", "chest"]:
		# The host keeps the contents; the screen opens when they arrive.
		GameState.net.sync.client_open("chest" if kind == "chest" else "furnace", pos)
		return
	_open_overlay(inventory_screen)
	if kind == "anvil":
		inventory_screen.open(InventoryScreen.Station.ANVIL)
	elif kind == "enchanting_table":
		inventory_screen.open(InventoryScreen.Station.ENCHANT)
	elif kind == "brewing_stand":
		var st: BrewStand = null
		if not GameState.net.is_client() and game.get("stands") != null:
			st = game.stands.get_stand(pos)
		inventory_screen.open(InventoryScreen.Station.BREW, null, null, st)
	elif kind == "furnace":
		inventory_screen.open(InventoryScreen.Station.FURNACE, game.furnaces.get_furnace(pos))
	elif kind == "chest":
		inventory_screen.open(InventoryScreen.Station.CHEST, null, game.chests.get_chest(pos))
	else:
		inventory_screen.open(InventoryScreen.Station.TABLE)


func toast(text: String) -> void:
	_toast.text = Lang.t(text)
	_toast_timer = 2.5


func _flash_name(text: String) -> void:
	_name_label.text = text
	_name_timer = 2.0


func _refresh_hotbar() -> void:
	for i in Inventory.HOTBAR_SIZE:
		_hot_slots[i].set_stack(player.inventory.get_slot(i))
		_hot_slots[i].set_selected(i == player.inventory.selected)
	if player.inventory.selected != _last_selected:
		_last_selected = player.inventory.selected
		var s := player.inventory.get_selected()
		if s != null:
			_flash_name(Lang.t(ItemRegistry.get_item(s.key).display_name))


func _refresh_mode() -> void:
	_mode_label.text = Lang.f("%s mode", [player.game_mode.capitalize()]) + ("  ·  " + Lang.t("double-tap Space to fly") if player.is_creative() else "")


func is_overlay_open() -> bool:
	return (map_screen != null and map_screen.visible) or inventory_screen.visible or _pause.visible or (settings_screen != null and settings_screen.visible) or (_death != null and _death.visible) \
			or (chat_input != null and chat_input.visible)


# ------------------------------------------------------------------ chat & multiplayer

func add_chat(from: String, text: String) -> void:
	var line := ("<%s> %s" % [from, text]) if from != "" else "* " + text
	_chat_lines.append([line, 12.0])
	if _chat_lines.size() > 8:
		_chat_lines.pop_front()
	_refresh_chat()


func _refresh_chat() -> void:
	var shown := []
	for l in _chat_lines:
		if l[1] > 0.0 or chat_input.visible:
			shown.append(l[0])
	chat_log.text = "\n".join(shown)


func open_chat() -> void:
	if is_overlay_open():
		return
	chat_input.text = ""
	_open_overlay(chat_input)
	chat_input.grab_focus()
	_refresh_chat()


func _close_chat() -> void:
	chat_input.visible = false
	chat_input.release_focus()
	_on_overlay_closed()
	_refresh_chat()


func _on_chat_submitted(text: String) -> void:
	GameState.net.send_chat(text)
	_close_chat()


func _on_host_pressed() -> void:
	var net: NetSession = GameState.net
	if net.is_active():
		return
	if game.start_hosting() == OK:
		_update_players()


func _update_players() -> void:
	if _players_label == null:
		return
	_update_pvp_button()
	var net: NetSession = GameState.net
	_host_button.visible = not net.is_active()
	if not net.is_active():
		_players_label.text = "Single player. Open to others to play together."
		return
	var who := ", ".join(net.names.values())
	if net.is_host():
		var inet := "" if net.internet_status == "" else "\n" + net.internet_status
		if net.relay_status() != "":
			inet = "\n" + net.relay_status() + inet
		_players_label.text = "Hosting on port %d. On your network, others join with: %s%s\nPlaying: %s" % [GameState.host_port, ", ".join(lan_addresses()), inet, who]
	else:
		_players_label.text = "Playing: %s" % who


static func lan_addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	if out.is_empty():
		out.append("127.0.0.1")
	return out


func _unhandled_input(event: InputEvent) -> void:
	if chat_input != null and chat_input.visible:
		if event.is_action_pressed("pause"):
			_close_chat()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_debug"):
		_debug.visible = not _debug.visible
	elif _death.visible:
		return
	elif event.is_action_pressed("chat") and not is_overlay_open():
		open_chat()
		get_viewport().set_input_as_handled()
	elif map_screen != null and map_screen.visible and (event.is_action_pressed("pause") or event.is_action_pressed("map")):
		if not (map_screen.is_typing() and event.is_action_pressed("map")):
			map_screen.close()
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("map") and not is_overlay_open() and not game.spawn_pending:
		open_map()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause"):
		if settings_screen != null and settings_screen.visible:
			settings_screen.close()
		elif inventory_screen.visible:
			inventory_screen.close()
		elif _pause.visible:
			_close_pause()
		else:
			_open_overlay(_pause)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory"):
		if inventory_screen.visible:
			if not inventory_screen.is_typing():
				inventory_screen.close()
		elif not _pause.visible and not game.spawn_pending:
			_open_overlay(inventory_screen)
			inventory_screen.open()
	elif event is InputEventMouseButton and event.pressed and not is_overlay_open() \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _open_overlay(c: Control) -> void:
	if c == _pause:
		_update_players()
	c.visible = true
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


var _pause_panel: PanelContainer


func _close_pause() -> void:
	_pause.visible = false
	_on_overlay_closed()


## Joiner: the host sent the contents of the chest/furnace being opened.
func open_shared_container(kind: String, obj) -> void:
	if is_overlay_open() or game.spawn_pending:
		GameState.net.sync.client_close()
		return
	_open_overlay(inventory_screen)
	if kind == "furnace":
		inventory_screen.open(InventoryScreen.Station.FURNACE, obj)
	else:
		inventory_screen.open(InventoryScreen.Station.CHEST, null, obj)


## Joiner: the shared chest/furnace went away (broken) or we travelled.
func close_shared_container() -> void:
	if inventory_screen != null and inventory_screen.visible:
		inventory_screen.close()


func _on_overlay_closed() -> void:
	if GameState.net.is_client() and not inventory_screen.visible:
		GameState.net.sync.client_close()
	if not is_overlay_open():
		player.input_enabled = not game.spawn_pending
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(dt: float) -> void:
	var _perf_t := Time.get_ticks_usec()
	_process_body(dt)
	Perf.add("hud", _perf_t)


func _process_body(dt: float) -> void:
	if player == null:
		return
	if _pause.visible and _pause_panel != null:
		UiStyle.fit(_pause_panel)
	_loading.visible = game.spawn_pending
	if _name_timer > 0.0:
		_name_timer -= dt
		_name_label.modulate.a = clampf(_name_timer, 0.0, 1.0)
	var faded := false
	for l in _chat_lines:
		if l[1] > 0.0:
			l[1] -= dt
			faded = faded or l[1] <= 0.0
	if faded:
		_refresh_chat()
	if _toast_timer > 0.0:
		_toast_timer -= dt
		_toast.modulate.a = clampf(_toast_timer, 0.0, 1.0)
	if _help_timer > 0.0:
		_help_timer -= dt
		_help.modulate.a = clampf(_help_timer / 3.0, 0.0, 1.0)
	status.visible = not player.is_creative()
	_update_exploration()
	_update_effects()
	_update_boss_bar()
	var hr := _hotbar.get_rect()
	status.position = Vector2(hr.position.x + 4.0, hr.position.y - 44.0)
	_travel_label.visible = player.is_creative()
	_travel_row.visible = player.is_creative()
	if _rift_overlay == null:
		_rift_overlay = ColorRect.new()
		_rift_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_rift_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rift_overlay.color = Color(0.55, 0.25, 0.85, 0.0)
		add_child(_rift_overlay)
		move_child(_rift_overlay, 0)
	var rt: float = game.get("rift_timer") if game.get("rift_timer") != null else 0.0
	_rift_overlay.color.a = clampf(rt / Rifts.TRAVEL_TIME, 0.0, 1.0) * 0.6
	status.span = hr.size.x - 8.0
	_hurt_overlay.color.a = maxf(0.0, _hurt_overlay.color.a - dt * 0.8)
	_mine_bar.visible = player.mine_progress > 0.0 or player.eat_progress > 0.0 or player.bow_draw > 0.0
	_mine_bar.value = maxf(maxf(player.mine_progress, player.eat_progress), player.bow_draw)
	if _debug.visible:
		_update_debug()


func _update_debug() -> void:
	var p := player.body.position
	var c := VC.chunk_of_pos(p)
	var st := world.debug_stats()
	var tgt := "-"
	if player.target != null:
		var b := player.target.block
		tgt = "%s @ %d %d %d" % [BlockRegistry.get_def(player.target.id).display_name, b.x, b.y, b.z]
	var deg := fposmod(rad_to_deg(-player.yaw), 360.0)
	var facing: String = ["north (-Z)", "east (+X)", "south (+Z)", "west (-X)"][int(fposmod(deg + 45.0, 360.0) / 90.0)]
	_debug.text = "Deepwild %s  |  %d FPS\nXYZ %.2f / %.2f / %.2f   chunk %d, %d\nfacing %s   %s\ntarget: %s\ncolumns %d  meshes %d  gen queue %d  mesh queue %d  tasks %d\ntime %.3f   seed %s" % [
		ProjectSettings.get_setting("application/config/version"), Engine.get_frames_per_second(),
		p.x, p.y, p.z, c.x, c.y, facing,
		("flying" if player.flying else ("swimming" if player.body.in_water else ("on ground" if player.body.on_ground else "airborne"))),
		tgt, st.columns, st.meshes, st.gen_queue, st.mesh_queue, st.tasks,
		game.time_of_day, str(world.world_seed)]
	_debug.text += "\n%s  draw calls %d" % [Perf.summary(4), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)]
	if Perf.frames >= 120:
		Perf.reset()


var _effects_label: Label


## Active potion effects, top right, with time left.
func _update_effects() -> void:
	if _effects_label == null:
		_effects_label = UiStyle.label("", 16)
		_effects_label.layout_direction = Control.LAYOUT_DIRECTION_LTR
		_effects_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_effects_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_effects_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		_effects_label.add_theme_constant_override("outline_size", 4)
		add_child(_effects_label)
	var vp := _effects_label.get_viewport_rect().size
	_effects_label.size = Vector2(260, 120)
	_effects_label.position = Vector2(vp.x - 272, 12 + (Minimap.SIZE + 30.0 if minimap != null and minimap.visible else 0.0))
	var lines := []
	for e in player.vitals.effects:
		var t := int(ceil(float(player.vitals.effects[e])))
		lines.append("%s  %d:%02d" % [Lang.t(Brewing.EFFECT_NAMES.get(e, e)), t / 60, t % 60])
	_effects_label.text = "\n".join(lines)


func _on_trade_opened(t: Node3D) -> void:
	if is_overlay_open() or game.spawn_pending:
		return
	_open_overlay(inventory_screen)
	inventory_screen.open_trade(t)


var _boss_box: VBoxContainer
var _boss_name: Label
var _boss_bar: ProgressBar


## The Hollow King's health bar across the top while it is near.
func _update_boss_bar() -> void:
	if _boss_box == null:
		_boss_box = VBoxContainer.new()
		_boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_boss_name = UiStyle.label("The Hollow King", 18)
		_boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_boss_name.add_theme_color_override("font_outline_color", Color(0, 0, 0))
		_boss_name.add_theme_constant_override("outline_size", 4)
		_boss_box.add_child(_boss_name)
		_boss_bar = ProgressBar.new()
		_boss_bar.show_percentage = false
		_boss_bar.custom_minimum_size = Vector2(480, 14)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.75, 0.3, 1.0)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.1, 0.06, 0.14, 0.85)
		_boss_bar.add_theme_stylebox_override("fill", fill)
		_boss_bar.add_theme_stylebox_override("background", bg)
		_boss_box.add_child(_boss_bar)
		add_child(_boss_box)
	var boss: Node3D = null
	for root_name in ["mobs", "puppets"]:
		for n in get_tree().get_nodes_in_group(root_name):
			if "def" in n and n.def != null and n.def.boss and not n.vitals.dead \
					and n.body.position.distance_to(player.body.position) < 64.0:
				boss = n
	_boss_box.visible = boss != null
	if boss != null:
		var vp := _boss_box.get_viewport_rect().size
		_boss_box.position = Vector2((vp.x - 480.0) / 2.0, 44)
		_boss_bar.max_value = boss.vitals.max_health
		_boss_bar.value = boss.vitals.health


# ------------------------------------------------------------------ exploration (Phase 15)

## A Map in your bag shows the minimap; holding a Compass shows the dial.
func can_use_map() -> bool:
	return player.is_creative() or player.has_item("map")


func open_map() -> bool:
	_ensure_exploration()
	if not can_use_map():
		toast("You need a Map (8 Paper around a Compass)")
		return false
	_open_overlay(map_screen)
	map_screen.open()
	return true


func _ensure_exploration() -> void:
	if minimap != null:
		return
	var root := get_node("Root")
	markers = WaypointMarkers.new()
	markers.player = player
	root.add_child(markers)
	root.move_child(markers, 0)
	minimap = Minimap.new()
	minimap.player = player
	root.add_child(minimap)
	compass = CompassDial.new()
	compass.player = player
	root.add_child(compass)
	map_screen = MapScreen.new()
	map_screen.player = player
	add_child(map_screen)
	map_screen.closed.connect(_on_overlay_closed)


func _update_exploration() -> void:
	_ensure_exploration()
	if _map_world != world:
		_map_world = world
		minimap.render.clear()
		map_screen.render.clear()
	minimap.world = world
	map_screen.world = world
	var vp := get_viewport().get_visible_rect().size
	minimap.visible = can_use_map() and bool(GameState.settings.get("minimap", true)) and not game.spawn_pending
	minimap.position = Vector2(vp.x - Minimap.SIZE - 14.0, 34.0)
	if touch != null and touch.visible:
		minimap.position.y = touch.top_row_bottom() + 8.0
	compass.visible = held_compass() and not game.spawn_pending
	var hr := _hotbar.get_rect()
	compass.position = Vector2(hr.end.x + 12.0, hr.end.y - compass.size.y)
	if compass.position.x + compass.size.x > vp.x:
		compass.position = Vector2(hr.end.x - compass.size.x, hr.position.y - compass.size.y - 52.0)
	markers.visible = not game.spawn_pending


func held_compass() -> bool:
	return player.held_key() == "compass"

