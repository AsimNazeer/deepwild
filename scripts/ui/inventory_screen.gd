class_name InventoryScreen
extends Control
## Full inventory: 27 main slots + hotbar, click/drag-style stack handling
## (left = pick/place/swap/merge, right = split/place one, shift = quick move)
## and, in creative mode, a searchable palette of every item.

signal closed

var player: Player
var inv: Inventory
var held: ItemStack
var _slots: Array[ItemSlot] = []
var _palette: GridContainer
var _palette_panel: PanelContainer
var _search: LineEdit
var _held_icon: TextureRect
var _held_count: Label
var _title: Label


func setup(p: Player) -> void:
	player = p
	inv = p.inventory
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(row)

	var main := PanelContainer.new()
	main.add_theme_stylebox_override("panel", UiStyle.panel(12))
	row.add_child(main)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	main.add_child(v)
	_title = UiStyle.label("Inventory", 22)
	v.add_child(_title)
	var grid := GridContainer.new()
	grid.columns = 9
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	v.add_child(grid)
	_slots.resize(Inventory.SIZE)
	for i in range(Inventory.HOTBAR_SIZE, Inventory.SIZE):
		grid.add_child(_make_slot(i))
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 10)
	v.add_child(sep)
	var hot := HBoxContainer.new()
	hot.add_theme_constant_override("separation", 4)
	v.add_child(hot)
	for i in Inventory.HOTBAR_SIZE:
		hot.add_child(_make_slot(i))
	v.add_child(UiStyle.label("Left click: take / place   Right click: split / place one   Shift+click: quick move", 13, UiStyle.TEXT_DIM))

	_palette_panel = PanelContainer.new()
	_palette_panel.add_theme_stylebox_override("panel", UiStyle.panel(12))
	row.add_child(_palette_panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	_palette_panel.add_child(pv)
	pv.add_child(UiStyle.label("All items", 22))
	_search = LineEdit.new()
	_search.placeholder_text = "Search..."
	_search.text_changed.connect(func(_t): _fill_palette())
	pv.add_child(_search)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(6 * 60, 4 * 60 + 40)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pv.add_child(scroll)
	_palette = GridContainer.new()
	_palette.columns = 6
	_palette.add_theme_constant_override("h_separation", 4)
	_palette.add_theme_constant_override("v_separation", 4)
	scroll.add_child(_palette)
	pv.add_child(UiStyle.label("Click an item to take a stack. Click here while holding to delete.", 13, UiStyle.TEXT_DIM))

	_held_icon = TextureRect.new()
	_held_icon.size = Vector2(44, 44)
	_held_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_held_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_held_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_held_icon.top_level = true
	add_child(_held_icon)
	_held_count = UiStyle.label("", 15)
	_held_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_held_count.top_level = true
	add_child(_held_count)
	inv.changed.connect(_refresh)


func _make_slot(i: int) -> ItemSlot:
	var s := ItemSlot.new()
	s.index = i
	s.slot_clicked.connect(_on_slot_clicked)
	_slots[i] = s
	return s


func open() -> void:
	visible = true
	_palette_panel.visible = player.is_creative()
	if player.is_creative():
		_fill_palette()
	_refresh()


func close() -> void:
	if held != null:
		var left := inv.add_item(held.key, held.count, held.meta)
		if left > 0:
			held.count = left
			var d := DroppedItem.spawn(player.drops_root, player.world, player.eye_position(), held, player.look_direction() * 4.0)
			d.age = -1.0
		held = null
	_search.release_focus()
	visible = false
	closed.emit()


func is_typing() -> bool:
	return _search.has_focus()


func _fill_palette() -> void:
	for c in _palette.get_children():
		c.queue_free()
	var q := _search.text.strip_edges().to_lower()
	for key in ItemRegistry.order:
		var it := ItemRegistry.get_item(key)
		if q != "" and not it.display_name.to_lower().contains(q) and not key.contains(q):
			continue
		var s := ItemSlot.new()
		s.index = -1
		s.set_stack(ItemStack.new(key, 1))
		s.slot_clicked.connect(_on_slot_clicked)
		_palette.add_child(s)


func _refresh() -> void:
	if not visible:
		return
	for i in Inventory.SIZE:
		_slots[i].set_stack(inv.get_slot(i))
		_slots[i].set_selected(i == inv.selected)
	_update_held()


func _update_held() -> void:
	if held == null:
		_held_icon.texture = null
		_held_count.text = ""
	else:
		_held_icon.texture = ItemRegistry.get_icon(held.key)
		_held_count.text = str(held.count) if held.count > 1 else ""


func _process(_d: float) -> void:
	if visible:
		var m := get_viewport().get_mouse_position()
		_held_icon.position = m - Vector2(22, 22)
		_held_count.position = m + Vector2(4, 2)


func _on_slot_clicked(slot: ItemSlot, button: int, shift: bool) -> void:
	if slot.index < 0:
		if held != null:
			held = null
		elif slot.stack != null:
			var max_s := slot.stack.max_stack()
			held = ItemStack.new(slot.stack.key, max_s if button == MOUSE_BUTTON_LEFT else 1)
		_update_held()
		return
	var i := slot.index
	var s := inv.get_slot(i)
	if shift and held == null and s != null:
		_quick_move(i)
		return
	if button == MOUSE_BUTTON_LEFT:
		if held == null:
			if s != null:
				held = s
				inv.set_slot(i, null)
		elif s == null:
			inv.set_slot(i, held)
			held = null
		elif s.can_merge(held):
			var n := mini(s.max_stack() - s.count, held.count)
			s.count += n
			held.count -= n
			if held.count <= 0:
				held = null
			inv.changed.emit()
		else:
			inv.set_slot(i, held)
			held = s
	else:
		if held == null and s != null:
			var half := ceili(s.count / 2.0)
			held = ItemStack.new(s.key, half)
			held.meta = s.meta.duplicate(true)
			inv.remove_from_slot(i, half)
		elif held != null:
			if s == null:
				inv.set_slot(i, ItemStack.new(held.key, 1))
				held.count -= 1
			elif s.can_merge(held) and s.count < s.max_stack():
				s.count += 1
				held.count -= 1
				inv.changed.emit()
			if held.count <= 0:
				held = null
	_update_held()
	_refresh()


## Shift-click: hotbar <-> main grid.
func _quick_move(i: int) -> void:
	var s := inv.get_slot(i)
	var range_to: Array = range(Inventory.HOTBAR_SIZE, Inventory.SIZE) if i < Inventory.HOTBAR_SIZE else range(0, Inventory.HOTBAR_SIZE)
	var left := s.count
	for j in range_to:
		var t := inv.get_slot(j)
		if t != null and t.can_merge(s) and t.count < t.max_stack():
			var n := mini(t.max_stack() - t.count, left)
			t.count += n
			left -= n
			if left == 0:
				break
	if left > 0:
		for j in range_to:
			if inv.get_slot(j) == null:
				var ns := s.copy()
				ns.count = left
				inv.slots[j] = ns
				left = 0
				break
	if left == 0:
		inv.slots[i] = null
	else:
		s.count = left
	inv.changed.emit()
