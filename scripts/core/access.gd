class_name Access
extends RefCounted
## Accessibility (Phase 14): bigger text and colour-blind help.
## "text_size" scales every screen and the HUD (the window's content scale);
## "colour_filter" puts a full-screen daltonize filter on top of everything
## (shaders/colour_filter.gdshader), so red/green or blue/yellow differences
## the player cannot see are shown as differences they can.

const TEXT_SIZES := [[1.0, "Normal"], [1.15, "Large"], [1.3, "Larger"], [1.5, "Largest"]]
const FILTERS := [["off", "Off"], ["protanopia", "Red-weak (protanopia)"],
		["deuteranopia", "Green-weak (deuteranopia)"], ["tritanopia", "Blue-weak (tritanopia)"]]
const FILTER_SHADER := "res://shaders/colour_filter.gdshader"
const LAYER_NAME := "ColourFilter"


## Applies both settings from GameState.settings.
static func apply(gs: Node) -> void:
	apply_text_size(gs, float(gs.settings.get("text_size", 1.0)))
	apply_filter(gs, String(gs.settings.get("colour_filter", "off")))


static func apply_text_size(gs: Node, k: float) -> void:
	k = clampf(k, 1.0, 1.5)
	gs.settings["text_size"] = k
	var win: Window = gs.get_tree().root
	win.content_scale_factor = k


static func filter_mode(key: String) -> int:
	for i in FILTERS.size():
		if FILTERS[i][0] == key:
			return i
	return 0


## Adds, changes or removes the filter layer (a child of GameState, so it
## stays over the menu, the game and every screen).
static func apply_filter(gs: Node, key: String) -> void:
	var mode := filter_mode(key)
	gs.settings["colour_filter"] = FILTERS[mode][0]
	var layer: CanvasLayer = gs.get_node_or_null(LAYER_NAME)
	if mode == 0:
		if layer != null:
			layer.queue_free()
			layer.name = "_gone"
		return
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = LAYER_NAME
		layer.layer = 120
		var rect := ColorRect.new()
		rect.name = "Rect"
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var mat := ShaderMaterial.new()
		mat.shader = load(FILTER_SHADER)
		rect.material = mat
		layer.add_child(rect)
		gs.add_child(layer)
	var m: ShaderMaterial = layer.get_node("Rect").material
	m.set_shader_parameter("mode", mode)


## The filter's colour change for one colour, worked out the same way as the
## shader (used by tests).
static func daltonize(c: Color, mode: int) -> Color:
	var L := 17.8824 * c.r + 43.5161 * c.g + 4.11935 * c.b
	var M := 3.45565 * c.r + 27.1554 * c.g + 3.86714 * c.b
	var S := 0.0299566 * c.r + 0.184309 * c.g + 1.46709 * c.b
	if mode == 1:
		L = 2.02344 * M - 2.52581 * S
	elif mode == 2:
		M = 0.494207 * L + 1.24827 * S
	elif mode == 3:
		S = -0.395913 * L + 0.801109 * M
	var sim := Vector3(0.0809444479 * L - 0.130504409 * M + 0.116721066 * S,
		-0.0102485335 * L + 0.0540193266 * M - 0.113614708 * S,
		-0.000365296938 * L - 0.00412161469 * M + 0.693511405 * S)
	var err := Vector3(c.r, c.g, c.b) - sim
	var fixed := Vector3(c.r, c.g + 0.7 * err.x + err.y, c.b + 0.7 * err.x + err.z)
	return Color(clampf(fixed.x, 0, 1), clampf(fixed.y, 0, 1), clampf(fixed.z, 0, 1))


## How a colour looks to a viewer with this colour blindness (no fix).
static func simulate(c: Color, mode: int) -> Color:
	var L := 17.8824 * c.r + 43.5161 * c.g + 4.11935 * c.b
	var M := 3.45565 * c.r + 27.1554 * c.g + 3.86714 * c.b
	var S := 0.0299566 * c.r + 0.184309 * c.g + 1.46709 * c.b
	if mode == 1:
		L = 2.02344 * M - 2.52581 * S
	elif mode == 2:
		M = 0.494207 * L + 1.24827 * S
	elif mode == 3:
		S = -0.395913 * L + 0.801109 * M
	return Color(clampf(0.0809444479 * L - 0.130504409 * M + 0.116721066 * S, 0, 1),
		clampf(-0.0102485335 * L + 0.0540193266 * M - 0.113614708 * S, 0, 1),
		clampf(-0.000365296938 * L - 0.00412161469 * M + 0.693511405 * S, 0, 1))
