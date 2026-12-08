class_name MapScreen
extends Control
## The big map (Phase 15), opened with M while carrying a Map (always in
## creative). Shows the land around you as far as it is loaded, your
## waypoints and home; lets you mark this spot, and lists every waypoint
## in this place with how far away it is.

signal closed

const ZOOMS := [96, 192, 384]

var player: Player
var world: VoxelWorld
var render := MapRender.new()
var zoom := 1
var _tex: ImageTexture
var _view: Control
var _coords: Label
var _name_edit: LineEdit
var _list: VBoxContainer
var _t := 0.0
var _center := Vector2i.ZERO
var _village_btn: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.75)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.add_theme_stylebox_override("panel", UiStyle.panel(14))
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 24
	panel.offset_right = -24
	panel.offset_top = 18
	panel.offset_bottom = -18
	add_child(panel)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	panel.add_child(h)
	_view = Control.new()
	_view.name = "View"
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.draw.connect(_draw_view)
	h.add_child(_view)
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(300, 0)
	side.add_theme_constant_override("separation", 8)
	h.add_child(side)
	side.add_child(UiStyle.label("Map", 26))
	_coords = UiStyle.label("", 15, UiStyle.TEXT_DIM)
	side.add_child(_coords)
	var zr := HBoxContainer.new()
	for z in [["Zoom in", -1], ["Zoom out", 1]]:
		var b := Button.new()
		b.text = z[0]
		UiStyle.button(b)
		b.pressed.connect(set_zoom.bind(z[1]))
		zr.add_child(b)
	side.add_child(zr)
	_village_btn = Button.new()
	_village_btn.text = "Go to nearest village"
	_village_btn.tooltip_text = "Creative mode: teleport to the nearest village"
	UiStyle.button(_village_btn)
	_village_btn.pressed.connect(go_to_village)
	side.add_child(_village_btn)
	side.add_child(UiStyle.label("Mark this spot", 18))
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Name (e.g. Home, Village)"
	_name_edit.max_length = 24
	_name_edit.text_submitted.connect(func(_t): mark_here())
	side.add_child(_name_edit)
	var mark := Button.new()
	mark.text = "Add waypoint here"
	UiStyle.button(mark)
	mark.pressed.connect(mark_here)
	side.add_child(mark)
	side.add_child(UiStyle.label("Waypoints", 18))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(sc)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	var done := Button.new()
	done.text = "Done"
	UiStyle.button(done)
	done.pressed.connect(close)
	side.add_child(done)


func open() -> void:
	visible = true
	var g := player.get_parent()
	_village_btn.visible = player.is_creative() and g != null and g.get("dimension") == "overworld"
	_t = 0.0
	_name_edit.text = ""
	_refresh_list()


func go_to_village() -> void:
	var g := player.get_parent()
	if g == null or not g.has_method("teleport_to_village"):
		return
	var msg: String = g.teleport_to_village()
	close()
	player.notice.emit(msg)


func close() -> void:
	if not visible:
		return
	visible = false
	_name_edit.release_focus()
	closed.emit()


func is_typing() -> bool:
	return _name_edit.has_focus()


func set_zoom(step: int) -> void:
	zoom = clampi(zoom + step, 0, ZOOMS.size() - 1)
	_t = 0.0


func mark_here() -> void:
	var n := _name_edit.text.strip_edges()
	if n == "":
		n = Lang.f("Waypoint %d", [player.waypoints.size() + 1])
	if player.add_waypoint(n, player.body.position):
		player.notice.emit(Lang.f("Waypoint \"%s\" added", [n]))
	else:
		player.notice.emit(Lang.f("You can keep up to %d waypoints", [Player.MAX_WAYPOINTS]))
	_name_edit.text = ""
	_refresh_list()


func _refresh_list() -> void:
	for c in _list.get_children():
		c.queue_free()
	var here := player.waypoints_here()
	if here.is_empty():
		_list.add_child(UiStyle.label("No waypoints here yet.", 14, UiStyle.TEXT_DIM))
	for w in here:
		var r := HBoxContainer.new()
		var dot := ColorRect.new()
		dot.color = Minimap.waypoint_color(String(w["name"]))
		dot.custom_minimum_size = Vector2(12, 12)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(dot)
		var l := UiStyle.label("%s  %d m" % [String(w["name"]), roundi(Player.waypoint_pos(w).distance_to(player.body.position))], 15)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		r.add_child(l)
		var del := Button.new()
		del.text = "Remove"
		del.pressed.connect(func():
			player.remove_waypoint(String(w["name"]))
			_refresh_list())
		r.add_child(del)
		_list.add_child(r)


func _process(dt: float) -> void:
	if not visible or player == null or world == null:
		return
	_t -= dt
	if _t <= 0.0:
		_t = 0.3
		var p := player.body.position
		_center = Vector2i(floori(p.x), floori(p.z))
		var img := render.area(world, _center.x, _center.y, ZOOMS[zoom], 16)
		if _tex == null or _tex.get_size() != Vector2(img.get_size()):
			_tex = ImageTexture.create_from_image(img)
		else:
			_tex.update(img)
		_coords.text = "X %d   Y %d   Z %d" % [floori(p.x), floori(p.y), floori(p.z)]
	_view.queue_redraw()


func _map_rect() -> Rect2:
	var s := minf(_view.size.x, _view.size.y)
	return Rect2((_view.size - Vector2(s, s)) * 0.5, Vector2(s, s))


## Point in the map view of world x/z.
func view_point(wx: float, wz: float) -> Vector2:
	var r := _map_rect()
	var k := r.size.x / float(ZOOMS[zoom])
	return r.position + r.size * 0.5 + Vector2(wx - _center.x, wz - _center.y) * k


func _draw_view() -> void:
	var r := _map_rect()
	_view.draw_rect(r.grow(3), Color(0.05, 0.06, 0.08))
	if _tex != null:
		_view.draw_texture_rect(_tex, r, false)
	_view.draw_rect(r, Color(0.8, 0.85, 0.9, 0.7), false, 2.0)
	if player == null:
		return
	var font := ThemeDB.fallback_font
	var home := player.home_position()
	if home != Vector3.INF:
		var hp := view_point(home.x, home.z).clamp(r.position, r.end)
		_view.draw_rect(Rect2(hp - Vector2(6, 3), Vector2(12, 9)), Color(0.95, 0.85, 0.4))
		_view.draw_colored_polygon(PackedVector2Array([hp + Vector2(-8, -3), hp + Vector2(0, -11), hp + Vector2(8, -3)]), Color(0.85, 0.3, 0.25))
	for w in player.waypoints_here():
		var wp := Player.waypoint_pos(w)
		var at := view_point(wp.x, wp.z).clamp(r.position + Vector2(6, 6), r.end - Vector2(6, 6))
		_view.draw_circle(at, 6.0, Color(0.05, 0.05, 0.05))
		_view.draw_circle(at, 4.5, Minimap.waypoint_color(String(w["name"])))
		_view.draw_string_outline(font, at + Vector2(9, 5), String(w["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color(0, 0, 0, 0.8))
		_view.draw_string(font, at + Vector2(9, 5), String(w["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1))
	var c := view_point(player.body.position.x, player.body.position.z)
	var f := Vector2(-sin(player.yaw), -cos(player.yaw))
	var s := Vector2(-f.y, f.x)
	var pts := PackedVector2Array([c + f * 11.0, c - f * 8.0 + s * 8.0, c - f * 4.0, c - f * 8.0 - s * 8.0])
	_view.draw_colored_polygon(pts, Color(1, 1, 1))
	_view.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0, 0, 0), 1.5)
	_view.draw_string(font, Vector2(r.position.x + r.size.x * 0.5 - 6, r.position.y + 20), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 0.35, 0.3))
