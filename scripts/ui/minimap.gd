class_name Minimap
extends Control
## Small map in the top-right corner (Phase 15), shown while the player
## carries a Map (always in creative). North is up; the arrow is you,
## coloured dots are your waypoints, the house is home.

const SIZE := 150.0
const BLOCKS := 96
const REFRESH := 0.5

var player: Player
var world: VoxelWorld
var render := MapRender.new()
var tex: ImageTexture
var _t := 0.0
## Block the picture is centred on.
var center := Vector2i.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = Vector2(SIZE, SIZE)


func refresh_now() -> void:
	_t = 0.0


func _process(dt: float) -> void:
	if not visible or player == null or world == null:
		return
	_t -= dt
	if _t <= 0.0:
		_t = REFRESH
		var p := player.body.position
		center = Vector2i(floori(p.x), floori(p.z))
		var img := render.area(world, center.x, center.y, BLOCKS, 4)
		if tex == null:
			tex = ImageTexture.create_from_image(img)
		else:
			tex.update(img)
	queue_redraw()


## Screen point (inside this control) of a world x/z, clamped to the edge.
func to_local_point(wx: float, wz: float) -> Vector2:
	var k := SIZE / BLOCKS
	var v := Vector2((wx - center.x) * k, (wz - center.y) * k) + Vector2(SIZE, SIZE) * 0.5
	return v.clamp(Vector2(4, 4), Vector2(SIZE - 4, SIZE - 4))


func _draw() -> void:
	draw_rect(Rect2(Vector2(-3, -3), Vector2(SIZE + 6, SIZE + 6)), Color(0.05, 0.06, 0.08, 0.85))
	if tex != null:
		draw_texture_rect(tex, Rect2(Vector2.ZERO, Vector2(SIZE, SIZE)), false)
	draw_rect(Rect2(Vector2.ZERO, Vector2(SIZE, SIZE)), Color(0.8, 0.85, 0.9, 0.7), false, 1.5)
	if player == null:
		return
	var home := player.home_position()
	if home != Vector3.INF:
		_house(to_local_point(home.x, home.z))
	for w in player.waypoints_here():
		var wp := Player.waypoint_pos(w)
		var at := to_local_point(wp.x, wp.z)
		draw_circle(at, 4.0, Color(0.1, 0.1, 0.1))
		draw_circle(at, 3.0, waypoint_color(String(w["name"])))
	# You: an arrow pointing where you look (yaw 0 = north, -Z).
	var c := to_local_point(player.body.position.x, player.body.position.z)
	var f := Vector2(-sin(player.yaw), -cos(player.yaw))
	var r := Vector2(-f.y, f.x)
	var pts := PackedVector2Array([c + f * 7.0, c - f * 5.0 + r * 5.0, c - f * 2.5, c - f * 5.0 - r * 5.0])
	draw_colored_polygon(pts, Color(1, 1, 1))
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0, 0, 0), 1.0)
	draw_string(ThemeDB.fallback_font, Vector2(SIZE * 0.5 - 4, 13), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 0.35, 0.3))


func _house(at: Vector2) -> void:
	draw_rect(Rect2(at - Vector2(4, 2), Vector2(8, 6)), Color(0.95, 0.85, 0.4))
	draw_colored_polygon(PackedVector2Array([at + Vector2(-5, -2), at + Vector2(0, -7), at + Vector2(5, -2)]), Color(0.85, 0.3, 0.25))


## A steady colour per waypoint name.
static func waypoint_color(wname: String) -> Color:
	return Color.from_hsv(float(absi(wname.hash()) % 360) / 360.0, 0.75, 1.0)
