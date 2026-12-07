class_name Graphics
extends RefCounted
## Graphics presets (Phase 5). A preset sets render distance and shadows
## once when chosen (the player can still change them afterwards) and
## controls the rest every time a world loads: wind, water waves and
## reflections, particles, anti-aliasing, glow and shadow quality.

const PRESETS := ["low", "medium", "high", "ultra"]
const NAMES := {"low": "Low", "medium": "Medium", "high": "High", "ultra": "Ultra"}

const TABLE := {
	"low":    {"render_distance": 4,  "shadows": false, "wind": 0.0, "waves": 0.0, "particles": 0.5, "ambient_fx": false, "msaa": 0, "glow": false, "shadow_splits": 2, "scale_3d": 0.75},
	"medium": {"render_distance": 6,  "shadows": false, "wind": 1.0, "waves": 0.6, "particles": 1.0, "ambient_fx": true,  "msaa": 0, "glow": false, "shadow_splits": 2, "scale_3d": 0.9},
	"high":   {"render_distance": 8,  "shadows": true,  "wind": 1.0, "waves": 1.0, "particles": 1.0, "ambient_fx": true,  "msaa": 2, "glow": true,  "shadow_splits": 2, "scale_3d": 1.0},
	"ultra":  {"render_distance": 12, "shadows": true,  "wind": 1.0, "waves": 1.0, "particles": 1.5, "ambient_fx": true,  "msaa": 4, "glow": true,  "shadow_splits": 4, "scale_3d": 1.0},
}


## The GameState autoload, looked up at run time so this class also loads
## in tools and tests that run without autoload names.
static func _gs() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("GameState")


static func current() -> String:
	var p := String(_gs().settings.get("graphics", "high"))
	return p if TABLE.has(p) else "high"


static func values(preset: String = "") -> Dictionary:
	return TABLE[preset if TABLE.has(preset) else current()]


static func next_preset(p: String) -> String:
	var i := PRESETS.find(p)
	return PRESETS[(i + 1) % PRESETS.size()]


## Chooses a preset: stores it and its render distance and shadows.
static func choose(preset: String) -> void:
	var v := values(preset)
	_gs().settings["graphics"] = preset
	_gs().settings["render_distance"] = v.render_distance
	_gs().settings["shadows"] = v.shadows
	_gs().save_settings()


## Applies the preset to a running game (world, sun, environment, viewport).
## `game` needs: world, sun, env, ambient (any may be null).
static func apply(game: Node) -> void:
	var v := values()
	Fx.amount_scale = v.particles
	var world: VoxelWorld = game.get("world")
	if world != null:
		world.set_shader_quality(v.wind, v.waves)
		world.set_render_distance(int(_gs().settings.render_distance))
	var sun: DirectionalLight3D = game.get("sun")
	if sun != null:
		sun.shadow_enabled = bool(_gs().settings.shadows)
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if v.shadow_splits == 4 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 128.0 if v.shadow_splits == 4 else 96.0
	var env: Environment = game.get("env")
	if env != null:
		env.glow_enabled = v.glow
		env.glow_intensity = 0.6
		env.glow_bloom = 0.05
		env.glow_hdr_threshold = 0.9
	var amb = game.get("ambient")
	if amb != null:
		amb.enabled = v.ambient_fx
	var vp: Viewport = game.get_viewport() if game.is_inside_tree() else null
	if vp != null:
		match int(v.msaa):
			4: vp.msaa_3d = Viewport.MSAA_4X
			2: vp.msaa_3d = Viewport.MSAA_2X
			_: vp.msaa_3d = Viewport.MSAA_DISABLED
		# Draw the 3D world at a lower resolution on low/medium (big saving
		# on phones); menus and the HUD stay sharp.
		vp.scaling_3d_scale = float(v.get("scale_3d", 1.0))
	apply_fps_limit()


## Frame cap from settings ("fps_limit": 0 = none, 30 or 60).
static func apply_fps_limit() -> void:
	Engine.max_fps = int(_gs().settings.get("fps_limit", 0))
