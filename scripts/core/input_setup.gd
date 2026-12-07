class_name InputSetup
extends RefCounted
## Registers every input action in code (keyboard/mouse + gamepad) so the
## bindings live in one place and can be remapped from settings later.
## Touch controls (Phase 7) feed the same actions through Input.action_press.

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
			InputMap.action_add_event(action, ev)
	for action in MOUSE:
		for b in MOUSE[action]:
			var ev := InputEventMouseButton.new()
			ev.button_index = b
			InputMap.action_add_event(action, ev)
	for action in JOY_BUTTONS:
		for b in JOY_BUTTONS[action]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = b
			InputMap.action_add_event(action, ev)
	for action in JOY_AXES:
		var ev := InputEventJoypadMotion.new()
		ev.axis = JOY_AXES[action][0]
		ev.axis_value = JOY_AXES[action][1]
		InputMap.action_add_event(action, ev)


static func _ensure(action: String) -> void:
	if InputMap.has_action(action):
		InputMap.action_erase_events(action)
	else:
		InputMap.add_action(action, 0.2)
