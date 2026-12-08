class_name WaypointMarkers
extends Control
## Waypoint signs floating in the view (Phase 15): a coloured diamond over
## each waypoint in this place, with its name and distance. Hidden when
## behind you; within 2 km.

const MAX_DIST := 2000.0

var player: Player
## Names drawn last frame (tests).
var shown: PackedStringArray = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	shown.clear()
	if player == null or player.camera == null or not player.camera.is_inside_tree():
		return
	var cam := player.camera
	var font := ThemeDB.fallback_font
	for w in player.waypoints_here():
		var p := Player.waypoint_pos(w) + Vector3(0, 1.5, 0)
		var dist := p.distance_to(player.body.position)
		if dist > MAX_DIST or dist < 2.0 or cam.is_position_behind(p):
			continue
		var at := cam.unproject_position(p)
		if not get_viewport_rect().has_point(at):
			continue
		var col := Minimap.waypoint_color(String(w["name"]))
		draw_colored_polygon(PackedVector2Array([at + Vector2(0, -8), at + Vector2(6, 0), at + Vector2(0, 8), at + Vector2(-6, 0)]), col)
		var text := "%s  %d m" % [String(w["name"]), roundi(dist)]
		var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string_outline(font, at + Vector2(-tw * 0.5, -14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color(0, 0, 0, 0.8))
		draw_string(font, at + Vector2(-tw * 0.5, -14), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1))
		shown.append(String(w["name"]))
