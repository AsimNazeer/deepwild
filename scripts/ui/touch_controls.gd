class_name TouchControls
extends Control
## On-screen controls for phones and tablets.
##
## * Left half: a floating joystick appears where the thumb lands (move).
##   Pushing it to the edge sprints.
## * Right half: drag to look around.
## * Buttons (right side): Jump, Mine (hold), Use/Place (tap or hold), Sneak
##   (toggle), and at the top Inventory, Drop and Pause.
## * Tapping a hotbar slot selects it.
##
## Buttons feed the same input actions as keyboard/gamepad (via parsed
## InputEventAction), so the player code needs no touch-specific paths.
## While the game view is active, mouse emulation from touch is turned off so
## fingers do not also count as mouse clicks (which would mine or place).

const STICK_RADIUS := 90.0
const LOOK_SENSITIVITY := 0.006
const BUTTON_ALPHA := 0.42

var player: Player
var hud: Node
var hotbar_slots: Array = []

## finger index -> "stick" | "look" | button name | "hotbar"
var _fingers: Dictionary = {}
var _stick_center := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _stick_finger := -1
var _sneak_on := false
var _buttons: Dictionary = {}   # name -> {rect, label, action, hold}
var _pressed: Dictionary = {}   # name -> true while held
var _font: Font


static func wanted() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var gs: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	if gs != null and bool(gs.settings.get("force_touch_controls", false)):
		return true
	var on_phone := OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	# A TV (Android TV / Google TV, like a Sony Bravia) has no touch screen: play with a controller.
	return on_phone and DisplayServer.is_touchscreen_available()


func setup(p_player: Player, p_hud: Node, slots: Array) -> void:
	player = p_player
	hud = p_hud
	hotbar_slots = slots


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	get_viewport().size_changed.connect(_layout)
	_layout()


## Height of the top row of buttons (the minimap goes below it).
func top_row_bottom() -> float:
	var s := get_viewport_rect().size
	return clampf(minf(s.x, s.y) / 720.0, 0.7, 2.0) * 92.0 * 1.0


func _layout() -> void:
	var s := get_viewport_rect().size
	var u := clampf(minf(s.x, s.y) / 720.0, 0.7, 2.0) * 92.0   # button size
	var right := s.x - u * 0.35
	var bottom := s.y - u * 0.4
	_buttons = {
		"jump": {"rect": Rect2(right - u * 1.15, bottom - u * 1.15, u * 1.15, u * 1.15), "label": "Jump", "action": "jump"},
		"attack": {"rect": Rect2(right - u * 2.45, bottom - u * 1.0, u, u), "label": "Mine", "action": "attack"},
		"use": {"rect": Rect2(right - u * 1.1, bottom - u * 2.45, u, u), "label": "Use", "action": "use"},
		"sneak": {"rect": Rect2(right - u * 2.3, bottom - u * 2.3, u * 0.8, u * 0.8), "label": "Sneak", "action": "sneak", "toggle": true},
		"inventory": {"rect": Rect2(s.x - u * 0.85, u * 0.3, u * 0.7, u * 0.6), "label": "Bag", "action": "inventory"},
		"drop": {"rect": Rect2(s.x - u * 1.65, u * 0.3, u * 0.7, u * 0.6), "label": "Drop", "action": "drop_item"},
		"map": {"rect": Rect2(s.x - u * 2.45, u * 0.3, u * 0.7, u * 0.6), "label": "Map", "action": "map"},
		"pause": {"rect": Rect2(u * 0.3, u * 0.3, u * 0.7, u * 0.6), "label": "II", "action": "pause"},
	}
	queue_redraw()


func _game_view_active() -> bool:
	return visible and player != null and hud != null and not hud.is_overlay_open() and not player.dead


func _process(_dt: float) -> void:
	# Fingers count as mouse clicks only in menus/overlays.
	var active := _game_view_active()
	Input.emulate_mouse_from_touch = not active
	if not active and not _fingers.is_empty():
		_release_all()
	queue_redraw()


func _exit_tree() -> void:
	Input.emulate_mouse_from_touch = true
	_release_all()


func _input(event: InputEvent) -> void:
	if not _game_view_active():
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_touch_drag(event.index, event.position, event.relative)
		get_viewport().set_input_as_handled()


func _touch_down(idx: int, pos: Vector2) -> void:
	for name in _buttons:
		var b: Dictionary = _buttons[name]
		if (b.rect as Rect2).grow(8.0).has_point(pos):
			_fingers[idx] = name
			if b.get("toggle", false):
				_sneak_on = not _sneak_on
				_send(b.action, _sneak_on)
			else:
				_pressed[name] = true
				_send(b.action, true)
			return
	for i in hotbar_slots.size():
		var slot: Control = hotbar_slots[i]
		if slot.get_global_rect().has_point(pos):
			player.inventory.selected = i
			_fingers[idx] = "hotbar"
			return
	if pos.x < get_viewport_rect().size.x * 0.45 and _stick_finger < 0:
		_fingers[idx] = "stick"
		_stick_finger = idx
		_stick_center = pos
		_stick_pos = pos
		_update_stick()
	else:
		_fingers[idx] = "look"


func _touch_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	var role: String = _fingers.get(idx, "")
	if role == "stick":
		_stick_pos = pos
		_update_stick()
	elif role == "look":
		player.yaw -= rel.x * LOOK_SENSITIVITY
		player.pitch = clampf(player.pitch - rel.y * LOOK_SENSITIVITY, -1.55, 1.55)


func _touch_up(idx: int) -> void:
	var role: String = _fingers.get(idx, "")
	_fingers.erase(idx)
	if role == "stick":
		_stick_finger = -1
		_stick_pos = _stick_center
		_update_stick()
	elif _buttons.has(role) and not _buttons[role].get("toggle", false):
		_pressed.erase(role)
		_send(_buttons[role].action, false)


func _update_stick() -> void:
	var d := _stick_pos - _stick_center
	if d.length() > STICK_RADIUS:
		d = d.normalized() * STICK_RADIUS
	var v := d / STICK_RADIUS
	if _stick_finger < 0:
		v = Vector2.ZERO
	_axis("move_right", maxf(v.x, 0.0))
	_axis("move_left", maxf(-v.x, 0.0))
	_axis("move_back", maxf(v.y, 0.0))
	_axis("move_forward", maxf(-v.y, 0.0))
	var sprint := v.y < -0.95
	if sprint != Input.is_action_pressed("sprint"):
		_send("sprint", sprint)


func _axis(action: String, strength: float) -> void:
	if strength > 0.05:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


## Parsed action events reach both is_action_pressed() polling and the
## _unhandled_input handlers (double-tap flight, inventory, pause...).
func _send(action: String, pressed: bool) -> void:
	# Immediate state for polling, plus an event for input handlers.
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)


func _release_all() -> void:
	for name in _pressed.keys():
		_send(_buttons[name].action, false)
	_pressed.clear()
	_fingers.clear()
	_stick_finger = -1
	_stick_pos = _stick_center
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)
	if Input.is_action_pressed("sprint"):
		_send("sprint", false)


func _draw() -> void:
	if not _game_view_active():
		return
	for name in _buttons:
		var b: Dictionary = _buttons[name]
		var r: Rect2 = b.rect
		var on: bool = _pressed.has(name) or (name == "sneak" and _sneak_on)
		var bg := Color(0.08, 0.1, 0.13, BUTTON_ALPHA + (0.25 if on else 0.0))
		var c := r.get_center()
		var rad := minf(r.size.x, r.size.y) * 0.5
		draw_circle(c, rad, bg)
		draw_arc(c, rad, 0.0, TAU, 40, Color(UiStyle.ACCENT, 0.9 if on else 0.55), 2.5)
		var fs := int(clampf(rad * 0.42, 12.0, 30.0))
		var tw := _font.get_string_size(b.label, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		draw_string(_font, c + Vector2(-tw * 0.5, fs * 0.35), b.label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.9))
	if _stick_finger >= 0:
		draw_circle(_stick_center, STICK_RADIUS, Color(0.08, 0.1, 0.13, 0.35))
		draw_arc(_stick_center, STICK_RADIUS, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 2.0)
		var d := _stick_pos - _stick_center
		if d.length() > STICK_RADIUS:
			d = d.normalized() * STICK_RADIUS
		draw_circle(_stick_center + d, STICK_RADIUS * 0.42, Color(1, 1, 1, 0.45))
	else:
		# Hint where the joystick lives.
		var s := get_viewport_rect().size
		var hint := Vector2(s.x * 0.16, s.y * 0.72)
		draw_arc(hint, STICK_RADIUS, 0.0, TAU, 48, Color(1, 1, 1, 0.18), 2.0)
		draw_circle(hint, STICK_RADIUS * 0.42, Color(1, 1, 1, 0.14))
