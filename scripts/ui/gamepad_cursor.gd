class_name GamepadCursor
extends CanvasLayer
## Lets a game controller work every menu and the inventory (Phase 11).
## While the mouse pointer is visible (a menu or screen is open) the left
## stick or d-pad moves an on-screen pointer, A clicks, X right-clicks,
## the right stick scrolls and B goes back (same as Esc). In play the
## pointer hides and the normal gamepad bindings apply.

const SPEED := 900.0
const DEADZONE := 0.22

## Tests set this to run without a real mouse mode.
var force_active := false
## Tests: stands in for the world's HUD.
var test_hud: Object = null
var pos := Vector2(640, 360)
var _arrow: Control
var _scroll_acc := 0.0
var _seen_pad := false
## The controller last used (not always device 0: on Android TV the remote
## can take that id).
var pad_device := 0
var last_button_ms := -100000


func _ready() -> void:
	layer = 128
	_arrow = Control.new()
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.size = Vector2(24, 24)
	_arrow.draw.connect(_draw_arrow)
	_arrow.visible = false
	add_child(_arrow)


func _draw_arrow() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 26), Vector2(7, 20), Vector2(12, 30), Vector2(16, 28), Vector2(11, 18), Vector2(20, 18)])
	_arrow.draw_colored_polygon(pts, Color(1, 0.95, 0.6))
	pts.append(Vector2(0, 0))
	_arrow.draw_polyline(pts, Color(0, 0, 0), 2.0)


func active() -> bool:
	if force_active:
		return true
	if not _seen_pad:
		return false
	# In a world the pointer is only for open screens (bag, pause, map...).
	# Phones and TVs may not capture the mouse, so the mouse mode alone
	# can't tell play from menus.
	var hud = test_hud
	if hud == null:
		var scene := get_tree().current_scene if is_inside_tree() else null
		hud = scene.get("hud") if scene != null and "hud" in scene else null
	if hud != null and is_instance_valid(hud) and hud.has_method("is_overlay_open"):
		return bool(hud.is_overlay_open())
	return Input.mouse_mode == Input.MOUSE_MODE_VISIBLE


func _process(dt: float) -> void:
	if not _seen_pad:
		for d in Input.get_connected_joypads():
			if absf(Input.get_joy_axis(d, JOY_AXIS_LEFT_X)) > DEADZONE or absf(Input.get_joy_axis(d, JOY_AXIS_LEFT_Y)) > DEADZONE:
				_seen_pad = true
				pad_device = d
	if not active():
		_arrow.visible = false
		return
	var dev := pad_device
	var stick := Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y))
	if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_LEFT): stick.x = -0.6
	if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_RIGHT): stick.x = 0.6
	if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_UP): stick.y = -0.6
	if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_DOWN): stick.y = 0.6
	step(dt, stick, Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y))


## Moves the pointer by a stick value; `scroll` (-1..1) scrolls lists.
func step(dt: float, stick: Vector2, scroll: float = 0.0) -> void:
	_arrow.visible = true
	if stick.length() > DEADZONE:
		var v := stick * stick.length()  # finer control near the centre
		var rect := get_viewport().get_visible_rect()
		pos = (pos + v * SPEED * dt).clamp(rect.position, rect.end - Vector2.ONE)
		var mm := InputEventMouseMotion.new()
		mm.position = pos
		mm.global_position = pos
		mm.relative = v * SPEED * dt
		get_viewport().push_input(mm, true)
		if not force_active:
			get_viewport().warp_mouse(pos)
	_arrow.position = pos
	if absf(scroll) > DEADZONE:
		_scroll_acc += scroll * dt * 12.0
		while absf(_scroll_acc) >= 1.0:
			_click(MOUSE_BUTTON_WHEEL_DOWN if _scroll_acc > 0 else MOUSE_BUTTON_WHEEL_UP, true)
			_click(MOUSE_BUTTON_WHEEL_DOWN if _scroll_acc > 0 else MOUSE_BUTTON_WHEEL_UP, false)
			_scroll_acc -= signf(_scroll_acc)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion and absf(event.axis_value) > DEADZONE:
		_seen_pad = true
		pad_device = event.device
	if not event is InputEventJoypadButton:
		return
	_seen_pad = true
	pad_device = event.device
	last_button_ms = Time.get_ticks_msec()
	if not active():
		return
	match event.button_index:
		JOY_BUTTON_A:
			_click(MOUSE_BUTTON_LEFT, event.pressed)
		JOY_BUTTON_X:
			_click(MOUSE_BUTTON_RIGHT, event.pressed)
		JOY_BUTTON_B:
			if event.pressed:
				var ev := InputEventAction.new()
				ev.action = "pause"
				ev.pressed = true
				Input.parse_input_event(ev)
		JOY_BUTTON_Y, JOY_BUTTON_START:
			return  # inventory / pause toggles stay as they are
		_:
			pass
	get_viewport().set_input_as_handled()


## Sends a mouse button press or release at the pointer.
func _click(button: MouseButton, pressed: bool) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = button
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	get_viewport().push_input(mb, true)
