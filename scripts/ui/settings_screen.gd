class_name SettingsScreen
extends Control
## Settings (Phase 7), opened from the title screen and the pause menu.
## Tabs: Graphics, Sound, Controls. Every change is saved at once and, in a
## running game, applied straight away.

signal closed

## The running game (null on the title screen).
var game: Node = null
var _waiting_action := ""
var _bind_buttons := {}
var _rd_label: Label
var _rd_slider: HSlider
var _preset: OptionButton
var _shadows: CheckBox
var _tabs: TabContainer


func _gs() -> Node:
	return get_tree().root.get_node("GameState")


func _s() -> Dictionary:
	return _gs().settings


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.9)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel(14))
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 40
	panel.offset_right = -40
	panel.offset_top = 24
	panel.offset_bottom = -24
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var title := UiStyle.label("Settings", 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_tabs)
	_build_graphics(_page("Graphics"))
	_build_sound(_page("Sound"))
	_build_controls(_page("Controls"))
	if Lang.CHOICE_ENABLED:
		_build_language(_page("Language"))
	_build_access(_page("Accessibility"))
	_build_multiplayer(_page("Multiplayer"))
	var back := Button.new()
	back.text = "Done"
	UiStyle.button(back)
	back.pressed.connect(close)
	v.add_child(back)


func _page(name_: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = name_
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(sc)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	sc.add_child(box)
	return box


func open(p_game: Node = null) -> void:
	game = p_game
	visible = true
	_refresh_bindings()


func close() -> void:
	_waiting_action = ""
	_gs().save_settings()
	visible = false
	closed.emit()


# ------------------------------------------------------------------ helpers

func _row(parent: Node, text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var l := UiStyle.label(text, 17)
	l.custom_minimum_size = Vector2(280, 0)
	h.add_child(l)
	parent.add_child(h)
	return h


func _slider(parent: Node, text: String, lo: float, hi: float, step: float, value: float, fmt: String, cb: Callable) -> HSlider:
	var h := _row(parent, text)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(200, 28)
	var val := UiStyle.label(fmt % value, 16, UiStyle.TEXT_DIM)
	val.custom_minimum_size = Vector2(70, 0)
	s.value_changed.connect(func(x: float):
		val.text = fmt % x
		cb.call(x))
	h.add_child(s)
	h.add_child(val)
	return s


func _check(parent: Node, text: String, on: bool, cb: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.add_theme_font_size_override("font_size", 17)
	c.add_theme_icon_override("unchecked", UiStyle.unchecked_icon())
	c.toggled.connect(func(x: bool): cb.call(x))
	parent.add_child(c)
	return c


func _changed() -> void:
	_gs().save_settings()


# ------------------------------------------------------------------ graphics

func _build_graphics(box: VBoxContainer) -> void:
	var h := _row(box, "Quality preset")
	_preset = OptionButton.new()
	for p in Graphics.PRESETS:
		_preset.add_item(Graphics.NAMES[p])
	_preset.selected = Graphics.PRESETS.find(Graphics.current())
	_preset.item_selected.connect(_on_preset)
	h.add_child(_preset)
	box.add_child(UiStyle.label("A preset sets everything below; you can then change single options.", 14, UiStyle.TEXT_DIM))
	_rd_slider = _slider(box, "Render distance (chunks)", 2, 16, 1, float(_s().render_distance), "%d", func(x: float):
		_s().render_distance = int(x)
		if game != null:
			game.world.set_render_distance(int(x))
		_changed())
	_slider(box, "Field of view", 60, 110, 1, float(_s().fov), "%d°", func(x: float):
		_s().fov = x
		if game != null:
			game.player.base_fov = x
		_changed())
	_shadows = _check(box, "Shadows", bool(_s().shadows), func(on: bool):
		_s().shadows = on
		if game != null and game.get("sun") != null:
			game.sun.shadow_enabled = on
		_changed())
	var fh := _row(box, "Frame limit")
	var fo := OptionButton.new()
	for f in [["No limit", 0], ["60 FPS", 60], ["30 FPS (battery saver)", 30]]:
		fo.add_item(f[0], f[1])
	fo.selected = maxi(0, fo.get_item_index(int(_s().get("fps_limit", 0))))
	fo.item_selected.connect(func(i: int):
		_s().fps_limit = fo.get_item_id(i)
		Graphics.apply_fps_limit()
		_changed())
	fh.add_child(fo)
	_check(box, "Show FPS and position (F3)", bool(_s().get("show_fps", false)), func(on: bool):
		_s().show_fps = on
		if game != null and game.hud != null:
			game.hud.set_debug_visible(on)
		_changed())
	_check(box, "On-screen touch controls on a PC", bool(_s().get("force_touch_controls", false)), func(on: bool):
		_s().force_touch_controls = on
		_changed())
	box.add_child(UiStyle.label("(touch controls change when a world is opened)", 14, UiStyle.TEXT_DIM))


func _build_language(box: VBoxContainer) -> void:
	box.add_child(UiStyle.label("Choose the language of menus and screens.", 16, UiStyle.TEXT_DIM))
	for l in Lang.LANGS:
		var b := Button.new()
		b.text = l[1]
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		b.toggle_mode = true
		b.button_pressed = Lang.current() == l[0]
		b.custom_minimum_size = Vector2(260, 44)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		UiStyle.button(b)
		b.pressed.connect(choose_language.bind(String(l[0])))
		box.add_child(b)
	box.add_child(UiStyle.label("Item, creature and place names change too.", 14, UiStyle.TEXT_DIM))


# ------------------------------------------------------------------ accessibility

var _text_opt: OptionButton
var _filter_opt: OptionButton


func _build_access(box: VBoxContainer) -> void:
	var h := _row(box, "Text and screen size")
	_text_opt = OptionButton.new()
	for t in Access.TEXT_SIZES:
		_text_opt.add_item("%s (%d%%)" % [Lang.t(t[1]), roundi(float(t[0]) * 100.0)])
	var k := float(_s().get("text_size", 1.0))
	for i in Access.TEXT_SIZES.size():
		if absf(float(Access.TEXT_SIZES[i][0]) - k) < 0.01:
			_text_opt.selected = i
	_text_opt.item_selected.connect(func(i: int): set_text_size(float(Access.TEXT_SIZES[i][0])))
	h.add_child(_text_opt)
	box.add_child(UiStyle.label("Makes every word, button and the game screen bigger.", 14, UiStyle.TEXT_DIM))
	var fh := _row(box, "Colour-blind help")
	_filter_opt = OptionButton.new()
	for f in Access.FILTERS:
		_filter_opt.add_item(f[1])
	_filter_opt.selected = Access.filter_mode(String(_s().get("colour_filter", "off")))
	_filter_opt.item_selected.connect(func(i: int): set_colour_filter(String(Access.FILTERS[i][0])))
	fh.add_child(_filter_opt)
	box.add_child(UiStyle.label("Shifts colours you find hard to tell apart (like red and green) into ones you can see.", 14, UiStyle.TEXT_DIM))
	var sw := HBoxContainer.new()
	sw.add_theme_constant_override("separation", 6)
	for c in [Color(0.85, 0.15, 0.15), Color(0.2, 0.7, 0.2), Color(0.95, 0.6, 0.1), Color(0.2, 0.4, 0.9), Color(0.6, 0.3, 0.8)]:
		var r := ColorRect.new()
		r.color = c
		r.custom_minimum_size = Vector2(48, 24)
		sw.add_child(r)
	box.add_child(sw)


func set_text_size(k: float) -> void:
	Access.apply_text_size(_gs(), k)
	_changed()


func set_colour_filter(key: String) -> void:
	Access.apply_filter(_gs(), key)
	_changed()


func choose_language(code: String) -> void:
	_s().language = code
	Lang.apply(code)
	if not _tabs.has_node("Language"):
		_changed()
		return
	var i := 0
	var page := _tabs.get_node("Language").get_child(0)
	for c in page.get_children():
		if c is Button:
			c.set_pressed_no_signal(Lang.LANGS[i][0] == code)
			i += 1
	_changed()


func _on_preset(i: int) -> void:
	Graphics.choose(Graphics.PRESETS[i])
	_rd_slider.value = float(_s().render_distance)
	_shadows.set_pressed_no_signal(bool(_s().shadows))
	if game != null:
		Graphics.apply(game)


# ------------------------------------------------------------------ sound

func _build_sound(box: VBoxContainer) -> void:
	for spec in [["master_volume", "Main volume"], ["music_volume", "Music"], ["sound_volume", "Sounds"], ["ambience_volume", "Ambience (wind, birds, caves)"]]:
		var key: String = spec[0]
		_slider(box, spec[1], 0, 100, 5, float(_s().get(key, 1.0)) * 100.0, "%d%%", func(x: float):
			_s()[key] = x / 100.0
			_gs().audio.apply_volumes()
			_changed())
	var test := Button.new()
	test.text = "Play a test sound"
	UiStyle.button(test)
	test.pressed.connect(func(): Sfx.play("pickup"))
	box.add_child(test)


# ------------------------------------------------------------------ controls

func _build_controls(box: VBoxContainer) -> void:
	_slider(box, "Mouse sensitivity", 5, 100, 1, float(_s().mouse_sensitivity) / 0.0001, "%d", func(x: float):
		_s().mouse_sensitivity = x * 0.0001
		if game != null:
			game.player.mouse_sensitivity = x * 0.0001
		_changed())
	_check(box, "Invert up/down look", bool(_s().get("invert_y", false)), func(on: bool):
		_s().invert_y = on
		if game != null:
			game.player.invert_y = on
		_changed())
	box.add_child(UiStyle.label("Controller: left stick moves the pointer in menus, A clicks, X right-clicks, B goes back.", 14, UiStyle.TEXT_DIM))
	box.add_child(UiStyle.label("Keys: click a key, then press the new key or mouse button (Esc cancels).", 14, UiStyle.TEXT_DIM))
	for spec in InputSetup.REBINDABLE:
		var h := _row(box, spec[1])
		var b := Button.new()
		b.custom_minimum_size = Vector2(220, 0)
		UiStyle.button(b)
		b.pressed.connect(_start_bind.bind(spec[0]))
		h.add_child(b)
		_bind_buttons[spec[0]] = b
	var reset := Button.new()
	reset.text = "Reset all keys"
	UiStyle.button(reset)
	reset.pressed.connect(_reset_keys)
	box.add_child(reset)
	_refresh_bindings()


func _refresh_bindings() -> void:
	for action in _bind_buttons:
		var b: Button = _bind_buttons[action]
		if action == _waiting_action:
			b.text = "Press a key..."
			continue
		var names := []
		for c in InputSetup.codes(action):
			names.append(InputSetup.code_name(c))
		b.text = ", ".join(names) if not names.is_empty() else "(none)"


func _start_bind(action: String) -> void:
	_waiting_action = action
	_refresh_bindings()


func _input(event: InputEvent) -> void:
	if not visible or _waiting_action == "":
		return
	var code := 0
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			_waiting_action = ""
			_refresh_bindings()
			get_viewport().set_input_as_handled()
			return
		code = InputSetup.code_of(event)
	elif event is InputEventMouseButton and event.pressed:
		code = InputSetup.code_of(event)
	if code == 0:
		return
	get_viewport().set_input_as_handled()
	bind_action(_waiting_action, code)
	_waiting_action = ""
	_refresh_bindings()


## Gives `action` the single key `code` (and saves it).
func bind_action(action: String, code: int) -> void:
	var keys: Dictionary = _s().get("keys", {})
	keys[action] = [code]
	_s()["keys"] = keys
	InputSetup.apply_custom({action: [code]})
	_changed()


func _reset_keys() -> void:
	_s()["keys"] = {}
	InputSetup.ensure_actions()
	_changed()
	_refresh_bindings()


# ------------------------------------------------------------------ multiplayer (Phase 27)

func _build_multiplayer(box: VBoxContainer) -> void:
	var h := _row(box, "Join-code server")
	var e := LineEdit.new()
	e.text = String(_s().get("relay_server", ""))
	e.placeholder_text = RelayLink.DEFAULT_SERVER if RelayLink.DEFAULT_SERVER != "" else "server address, e.g. 203.0.113.7"
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.custom_minimum_size = Vector2(260, 0)
	e.text_changed.connect(func(t: String):
		_s()["relay_server"] = t.strip_edges()
		_changed())
	h.add_child(e)
	var note := UiStyle.label("Friends anywhere can join your world with a short code. The server passes the game along, so no router settings are needed. Leave empty to use the built-in server.", 14, UiStyle.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	_check(box, "Get a join code when opening a world to others", bool(_s().get("relay_hosting", true)), func(on: bool):
		_s()["relay_hosting"] = on
		_changed())
	_check(box, "Ask the home router to open a port (UPnP)", bool(_s().get("internet_hosting", true)), func(on: bool):
		_s()["internet_hosting"] = on
		_changed())
