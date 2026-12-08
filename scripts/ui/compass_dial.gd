class_name CompassDial
extends Control
## The compass (Phase 15): while a Compass is held, a dial beside the
## hotbar points home (your bed, or the world spawn) and says how far it is.
## Outside the Overworld (without a bed there) the needle spins.

const R := 30.0

var player: Player
var _spin := 0.0
## Angle of the needle on screen (0 = straight up), for tests.
var needle := 0.0
var distance := -1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(R * 2 + 70, R * 2)
	size = custom_minimum_size


func _process(dt: float) -> void:
	if not visible or player == null:
		return
	var home := player.home_position()
	if home == Vector3.INF:
		_spin += dt * 7.0
		needle = _spin
		distance = -1.0
	else:
		var d := home - player.body.position
		distance = Vector2(d.x, d.z).length()
		# Direction to home relative to where you look; 0 = ahead.
		var world_ang := atan2(d.x, -d.z)
		var look_ang := -player.yaw
		needle = wrapf(world_ang - look_ang, -PI, PI)
	queue_redraw()


func _draw() -> void:
	var c := Vector2(R, R)
	draw_circle(c, R, Color(0.1, 0.1, 0.12, 0.85))
	draw_circle(c, R - 3, Color(0.93, 0.9, 0.82))
	var dir := Vector2(sin(needle), -cos(needle))
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([c + dir * (R - 7), c + side * 4.0, c - side * 4.0]), Color(0.85, 0.15, 0.15))
	draw_colored_polygon(PackedVector2Array([c - dir * (R - 9), c + side * 4.0, c - side * 4.0]), Color(0.3, 0.3, 0.34))
	draw_circle(c, 2.5, Color(0.15, 0.15, 0.15))
	var text := Lang.t("Home") + (" %d m" % roundi(distance) if distance >= 0.0 else " ?")
	draw_string(ThemeDB.fallback_font, Vector2(R * 2 + 6, R + 6), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1))
