class_name InputSetup
extends RefCounted
## Registers every input action in code (keyboard/mouse + gamepad) so the
## bindings live in one place and can be remapped from settings later.
## Touch controls (Phase 7) feed the same actions through Input.action_press.

## InputMap matches an event with device -1 to every device.
const ALL_DEVICES := -1

const KEYS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"jump": [KEY_SPACE],
	"sneak": [KEY_SHIFT],
	"sprint": [KEY_CTRL],
	"inventory": [KEY_E, KEY_TAB],
	"pause": [KEY_ESCAPE],
	"toggle_debug": [KEY_F3],
	"toggle_mode": [KEY_F4],
	"drop_item": [KEY_Q],
	"eat": [KEY_L],
	"chat": [KEY_T, KEY_ENTER],
	"map": [KEY_M],
	"hotbar_1": [KEY_1], "hotbar_2": [KEY_2], "hotbar_3": [KEY_3],
	"hotbar_4": [KEY_4], "hotbar_5": [KEY_5], "hotbar_6": [KEY_6],
	"hotbar_7": [KEY_7], "hotbar_8": [KEY_8], "hotbar_9": [KEY_9],
}

const MOUSE := {
	"attack": [MOUSE_BUTTON_LEFT],
	"use": [MOUSE_BUTTON_RIGHT],
	"pick_block": [MOUSE_BUTTON_MIDDLE],
	"hotbar_prev": [MOUSE_BUTTON_WHEEL_UP],
	"hotbar_next": [MOUSE_BUTTON_WHEEL_DOWN],
}

const JOY_BUTTONS := {
	"jump": [JOY_BUTTON_A],
	"sneak": [JOY_BUTTON_RIGHT_STICK],
	"sprint": [JOY_BUTTON_LEFT_STICK],
	"inventory": [JOY_BUTTON_Y],
	"pause": [JOY_BUTTON_START],
	"drop_item": [JOY_BUTTON_B],
	"pick_block": [JOY_BUTTON_X],
	"hotbar_prev": [JOY_BUTTON_LEFT_SHOULDER],
	"hotbar_next": [JOY_BUTTON_RIGHT_SHOULDER],
	"eat": [JOY_BUTTON_DPAD_DOWN],
	"map": [JOY_BUTTON_DPAD_UP],
	"toggle_debug": [JOY_BUTTON_BACK],
}

# action: [axis, direction]
const JOY_AXES := {
	"move_forward": [JOY_AXIS_LEFT_Y, -1.0],
	"move_back": [JOY_AXIS_LEFT_Y, 1.0],
	"move_left": [JOY_AXIS_LEFT_X, -1.0],
	"move_right": [JOY_AXIS_LEFT_X, 1.0],
	"look_left": [JOY_AXIS_RIGHT_X, -1.0],
	"look_right": [JOY_AXIS_RIGHT_X, 1.0],
	"look_up": [JOY_AXIS_RIGHT_Y, -1.0],
	"look_down": [JOY_AXIS_RIGHT_Y, 1.0],
	"attack": [JOY_AXIS_TRIGGER_RIGHT, 1.0],
	"use": [JOY_AXIS_TRIGGER_LEFT, 1.0],
}


static func ensure_actions() -> void:
	var done := {}
	for dict in [KEYS, MOUSE, JOY_BUTTONS, JOY_AXES]:
		for action in dict:
			if not done.has(action):
				done[action] = true
				_ensure(action)
	for action in KEYS:
		for k in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			ev.device = ALL_DEVICES
			InputMap.action_add_event(action, ev)
	for action in MOUSE:
		for b in MOUSE[action]:
			var ev := InputEventMouseButton.new()
			ev.button_index = b
			ev.device = ALL_DEVICES
			InputMap.action_add_event(action, ev)
	for action in JOY_BUTTONS:
		for b in JOY_BUTTONS[action]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = b
			# Any controller: on Android TV the remote often takes device 0
			# and the game pad (e.g. a PlayStation controller) gets another id.
			ev.device = ALL_DEVICES
			InputMap.action_add_event(action, ev)
	for action in JOY_AXES:
		var ev := InputEventJoypadMotion.new()
		ev.axis = JOY_AXES[action][0]
		ev.axis_value = JOY_AXES[action][1]
		ev.device = ALL_DEVICES
		InputMap.action_add_event(action, ev)


## Actions the player may rebind in Settings > Controls, with labels.
const REBINDABLE := [
	["move_forward", "Forward"], ["move_back", "Back"], ["move_left", "Left"], ["move_right", "Right"],
	["jump", "Jump / swim up"], ["sneak", "Sneak / fly down"], ["sprint", "Sprint"],
	["attack", "Mine / attack"], ["use", "Use / place"], ["pick_block", "Pick block"],
	["inventory", "Inventory"], ["drop_item", "Drop item"], ["eat", "Eat"], ["chat", "Chat"], ["map", "Map"],
	["toggle_debug", "Show FPS / info"],
]


## Replaces the keyboard/mouse keys of rebound actions (gamepad keeps its
## buttons). `custom`: action -> [codes]; a code is a physical key code, or
## a mouse button as -1 - button index.
static func apply_custom(custom: Dictionary) -> void:
	for action in custom:
		if not InputMap.has_action(action):
			continue
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey or ev is InputEventMouseButton:
				InputMap.action_erase_event(action, ev)
		for code in custom[action]:
			InputMap.action_add_event(action, event_for(int(code)))


static func event_for(code: int) -> InputEvent:
	if code < 0:
		var mb := InputEventMouseButton.new()
		mb.button_index = -1 - code
		mb.device = ALL_DEVICES
		return mb
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.device = ALL_DEVICES
	return ev


## The code for a key or mouse event (see apply_custom), or 0.
static func code_of(ev: InputEvent) -> int:
	if ev is InputEventKey:
		return int(ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode)
	if ev is InputEventMouseButton:
		return -1 - int(ev.button_index)
	return 0


static func code_name(code: int) -> String:
	if code < 0:
		match -1 - code:
			MOUSE_BUTTON_LEFT: return "Left mouse"
			MOUSE_BUTTON_RIGHT: return "Right mouse"
			MOUSE_BUTTON_MIDDLE: return "Middle mouse"
			MOUSE_BUTTON_WHEEL_UP: return "Wheel up"
			MOUSE_BUTTON_WHEEL_DOWN: return "Wheel down"
		return "Mouse %d" % (-1 - code)
	return OS.get_keycode_string(code)


## Current keyboard/mouse codes of an action.
static func codes(action: String) -> Array:
	var out := []
	if InputMap.has_action(action):
		for ev in InputMap.action_get_events(action):
			var c := code_of(ev)
			if c != 0:
				out.append(c)
	return out


static func _ensure(action: String) -> void:
	if InputMap.has_action(action):
		InputMap.action_erase_events(action)
	else:
		InputMap.add_action(action, 0.2)
