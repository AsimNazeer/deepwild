class_name InventoryScreen
extends Control
## Inventory with a crafting station on the left:
##  * E opens it with a 2x2 crafting grid,
##  * a Crafting Table opens it with a 3x3 grid,
##  * a Furnace opens it with input / fuel / output slots.
## Also: 27 main slots + hotbar, 4 armour slots, a "You can make" recipe list
## (click to craft, works on touch screens), and in creative mode a
## searchable palette of every item.
## Mouse: left = take / place / swap / merge, right = split / place one,
## shift = quick move (or craft as many as possible from the output slot).

signal closed

enum Station { CRAFT, TABLE, FURNACE, CHEST, ANVIL, ENCHANT, BREW, TRADE }
const STATION_TITLES := ["Crafting", "Crafting Table", "Furnace", "Chest", "Anvil", "Enchanting Table", "Brewing Stand", "Trading"]

const ARMOR_NAMES := ["Head", "Body", "Legs", "Feet"]

var player: Player
var inv: Inventory
var held: ItemStack
var station := Station.CRAFT
var furnace: Furnace
var chest: Chest
var _chest_box: VBoxContainer
var _chest_slots: Array[ItemSlot] = []
## Crafting grid contents (ItemStack or null), size*size cells.
var grid: Array = []
var grid_size := 2

var _slots: Array[ItemSlot] = []
var _armor_slots: Array[ItemSlot] = []
var _grid_slots: Array[ItemSlot] = []
var _out_slot: ItemSlot
var _f_slots: Array[ItemSlot] = []
var _palette: GridContainer
var _palette_panel: PanelContainer
var _search: LineEdit
var _held_icon: TextureRect
var _held_count: Label
var _title: Label
## Phase 26: closes the screen on touch screens (and with the mouse).
var close_button: Button
var _station_panel: PanelContainer
var _craft_box: VBoxContainer
var _grid_box: GridContainer
var _furnace_box: VBoxContainer
var _fire_bar: ProgressBar
var _cook_bar: ProgressBar
var _station_title: Label
var _recipe_list: VBoxContainer
var _recipe_note: Label
## Anvil / Enchanting Table / Brewing Stand slots. Like the crafting grid,
## what is left in them goes back to the inventory when the screen closes.
var work: Array = [null, null, null, null]
var _work_box: VBoxContainer
var _work_row: HBoxContainer
var _work_slots: Array[ItemSlot] = []
var _work_out: ItemSlot
var _work_note: Label
var _offer_list: VBoxContainer
var _brew_bar: ProgressBar
var _brew_button: Button
## The open Brewing Stand (its slots are `work`). A stand from the world
## keeps brewing after the screen closes; a temporary one (joiners, tests)
## hands its items back on close.
var stand: BrewStand
var _stand_temp := false
## Seconds brewed so far (-1 = not brewing).
var brew_time: float:
	get:
		return stand.brew_time if stand != null else -1.0
	set(v):
		if stand != null:
			stand.brew_time = v
## The villager being traded with.
var trader: Node3D


func setup(p: Player) -> void:
	player = p
	inv = p.inventory
	Recipes.init()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(row)
	_row = row

	_build_station(row)

	var main := PanelContainer.new()
	main.add_theme_stylebox_override("panel", UiStyle.panel(12))
	row.add_child(main)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	main.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	v.add_child(top)
	_title = UiStyle.label("Inventory", 22)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title)
	top.add_child(UiStyle.label("Armour", 15, UiStyle.TEXT_DIM))
	for i in 4:
		var a := _new_slot("armor", i)
		a.tooltip_text = ARMOR_NAMES[i]
		_armor_slots.append(a)
		top.add_child(a)
	# Phase 26: a close button (phones have no E or Esc key).
	close_button = Button.new()
	close_button.text = "X"
	close_button.tooltip_text = "Close"
	close_button.custom_minimum_size = Vector2(52, 52)
	UiStyle.button(close_button)
	close_button.add_theme_font_size_override("font_size", 24)
	close_button.pressed.connect(close)
	top.add_child(close_button)
	var g := GridContainer.new()
	g.columns = 9
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	v.add_child(g)
	_slots.resize(Inventory.SIZE)
	for i in range(Inventory.HOTBAR_SIZE, Inventory.SIZE):
		_slots[i] = _new_slot("inv", i)
		g.add_child(_slots[i])
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 10)
	v.add_child(sep)
	var hot := HBoxContainer.new()
	hot.add_theme_constant_override("separation", 4)
	v.add_child(hot)
	for i in Inventory.HOTBAR_SIZE:
		_slots[i] = _new_slot("inv", i)
		hot.add_child(_slots[i])
	v.add_child(UiStyle.label("Left click: take / place   Right click: split / place one   Shift+click: quick move", 13, UiStyle.TEXT_DIM))

	_build_palette(row)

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


func _build_station(row: HBoxContainer) -> void:
	_station_panel = PanelContainer.new()
	_station_panel.add_theme_stylebox_override("panel", UiStyle.panel(12))
	row.add_child(_station_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_station_panel.add_child(v)
	_station_title = UiStyle.label("Crafting", 22)
	v.add_child(_station_title)

	# Crafting grid -> output.
	_craft_box = VBoxContainer.new()
	_craft_box.add_theme_constant_override("separation", 8)
	v.add_child(_craft_box)
	var gr := HBoxContainer.new()
	gr.add_theme_constant_override("separation", 10)
	gr.alignment = BoxContainer.ALIGNMENT_CENTER
	_craft_box.add_child(gr)
	_grid_box = GridContainer.new()
	_grid_box.add_theme_constant_override("h_separation", 4)
	_grid_box.add_theme_constant_override("v_separation", 4)
	gr.add_child(_grid_box)
	var arrow := UiStyle.label("➜", 30)
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gr.add_child(arrow)
	_out_slot = _new_slot("craft_out", 0)
	_out_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gr.add_child(_out_slot)
	_craft_box.add_child(UiStyle.label("You can make (click to craft, Shift = as many as possible):", 13, UiStyle.TEXT_DIM))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(300, 250)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_craft_box.add_child(scroll)
	_recipe_list = VBoxContainer.new()
	_recipe_list.add_theme_constant_override("separation", 2)
	_recipe_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_recipe_list)
	_recipe_note = UiStyle.label("", 13, UiStyle.TEXT_DIM)
	_recipe_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	_recipe_note.custom_minimum_size = Vector2(300, 0)
	_craft_box.add_child(_recipe_note)

	# Furnace.
	_furnace_box = VBoxContainer.new()
	_furnace_box.add_theme_constant_override("separation", 8)
	v.add_child(_furnace_box)
	var fr := HBoxContainer.new()
	fr.add_theme_constant_override("separation", 12)
	fr.alignment = BoxContainer.ALIGNMENT_CENTER
	_furnace_box.add_child(fr)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 6)
	fr.add_child(left)
	_f_slots.resize(3)
	_f_slots[0] = _new_slot("furnace", Furnace.INPUT)
	_f_slots[0].tooltip_text = "Ore, sand or raw food"
	left.add_child(_f_slots[0])
	_fire_bar = ProgressBar.new()
	_fire_bar.show_percentage = false
	_fire_bar.max_value = 1.0
	_fire_bar.custom_minimum_size = Vector2(ItemSlot.SIZE, 10)
	_fire_bar.add_theme_stylebox_override("fill", _flat(Color(0.95, 0.5, 0.15)))
	_fire_bar.add_theme_stylebox_override("background", _flat(Color(0.25, 0.27, 0.3)))
	left.add_child(_fire_bar)
	_f_slots[1] = _new_slot("furnace", Furnace.FUEL)
	_f_slots[1].tooltip_text = "Fuel: coal, charcoal, wood, sticks, lava bucket"
	left.add_child(_f_slots[1])
	_cook_bar = ProgressBar.new()
	_cook_bar.show_percentage = false
	_cook_bar.max_value = 1.0
	_cook_bar.custom_minimum_size = Vector2(80, 14)
	_cook_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_cook_bar.add_theme_stylebox_override("fill", _flat(Color(0.95, 0.95, 0.95)))
	_cook_bar.add_theme_stylebox_override("background", _flat(Color(0.25, 0.27, 0.3)))
	fr.add_child(_cook_bar)
	_f_slots[2] = _new_slot("furnace", Furnace.OUTPUT)
	_f_slots[2].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fr.add_child(_f_slots[2])
	_chest_box = VBoxContainer.new()
	v.add_child(_chest_box)
	var cg := GridContainer.new()
	cg.columns = 9
	cg.add_theme_constant_override("h_separation", 4)
	cg.add_theme_constant_override("v_separation", 4)
	_chest_box.add_child(cg)
	for i in Chest.SIZE:
		var cs := _new_slot("chest", i)
		_chest_slots.append(cs)
		cg.add_child(cs)
	_chest_box.add_child(UiStyle.label("Shift+click moves stacks between the chest and your inventory.", 13, UiStyle.TEXT_DIM))
	_build_work(v)
	var hint := UiStyle.label("Top: what to cook or smelt (ore, sand, raw food).\nBottom: fuel (coal, charcoal, wood, sticks).\nThe furnace keeps working when you close this.", 13, UiStyle.TEXT_DIM)
	_furnace_box.add_child(hint)


func _build_work(v: VBoxContainer) -> void:
	_work_box = VBoxContainer.new()
	_work_box.add_theme_constant_override("separation", 10)
	v.add_child(_work_box)
	_work_row = HBoxContainer.new()
	_work_row.add_theme_constant_override("separation", 8)
	_work_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_work_box.add_child(_work_row)
	for i in 4:
		_work_slots.append(_new_slot("work", i))
	_work_out = _new_slot("work_out", 0)
	_offer_list = VBoxContainer.new()
	_offer_list.add_theme_constant_override("separation", 4)
	_work_box.add_child(_offer_list)
	_brew_bar = ProgressBar.new()
	_brew_bar.show_percentage = false
	_brew_bar.max_value = 1.0
	_brew_bar.custom_minimum_size = Vector2(300, 14)
	_brew_bar.add_theme_stylebox_override("fill", _flat(Color(0.85, 0.5, 0.95)))
	_brew_bar.add_theme_stylebox_override("background", _flat(Color(0.25, 0.27, 0.3)))
	_work_box.add_child(_brew_bar)
	_brew_button = Button.new()
	_brew_button.text = "Brew"
	UiStyle.button(_brew_button)
	_brew_button.custom_minimum_size = Vector2(300, 40)
	_brew_button.pressed.connect(start_brew)
	_work_box.add_child(_brew_button)
	_work_note = UiStyle.label("", 13, UiStyle.TEXT_DIM)
	_work_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	_work_note.custom_minimum_size = Vector2(300, 0)
	_work_box.add_child(_work_note)


## Lays out the work slots for the open station.
func _layout_work() -> void:
	for c in _work_row.get_children():
		_work_row.remove_child(c)
	var parts: Array = []
	match station:
		Station.ANVIL:
			parts = [_work_slots[0], "+", _work_slots[1], "➜", _work_out]
			_work_note.text = "Left: a worn or enchanted tool or armour. Right: its material to mend it, the same item to join them, or an Abyssite Ingot to upgrade diamond gear."
		Station.ENCHANT:
			parts = [_work_slots[0], _work_slots[1]]
			_work_note.text = "Left: a tool, weapon, armour piece or fishing rod (not yet enchanted). Right: Lapis. Pick one of the three offers; it costs 1, 2 or 3 Lapis."
		Station.TRADE:
			var prof: int = maxi(0, int(trader.profession)) if trader != null else 0
			_station_title.text = "Wayfolk %s" % Trading.PROFESSIONS[prof]["name"]
			_work_note.text = "Click a trade to make it. Emeralds are the villagers' coin: sell them goods for emeralds, then buy what you need."
		Station.BREW:
			parts = [_work_slots[0], _work_slots[1], _work_slots[2], "+", _work_slots[3]]
			_work_note.text = "Up to three Water Bottles (fill a Glass Bottle at water) and one ingredient, then press Brew. Ingredients: Glimmer Crystal, Speckled Egg, Skyshard, Blast Spores, Ember Quartz, Glowgill, Silverfin."
	for p in parts:
		if p is String:
			var l := UiStyle.label(p, 26)
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_work_row.add_child(l)
		else:
			_work_row.add_child(p)
	_work_slots[1].tooltip_text = ""
	_offer_list.visible = station == Station.ENCHANT or station == Station.TRADE
	_brew_bar.visible = station == Station.BREW
	_brew_button.visible = station == Station.BREW


func _return_work() -> void:
	if stand != null and not _stand_temp:
		# A real stand keeps its bottles (and keeps brewing).
		stand = null
		work = [null, null, null, null]
		return
	brew_time = -1.0
	stand = null
	for i in work.size():
		if work[i] != null:
			_give_back(work[i])
			work[i] = null


## Anvil: the result of the two work slots, or [] ([stack, right used]).
func anvil_result() -> Array:
	if station != Station.ANVIL:
		return []
	return Anvil.combine(work[0], work[1])


func _take_anvil() -> void:
	var r := anvil_result()
	if r.is_empty() or held != null:
		return
	held = r[0]
	work[0] = null
	var b: ItemStack = work[1]
	b.count -= int(r[1])
	if b.count <= 0:
		work[1] = null
	Sfx.play("anvil", player.eye_position(), -4.0)
	inv.changed.emit()


## Enchanting Table: the three offers for the item in the left slot.
func enchant_offers() -> Array:
	if station != Station.ENCHANT:
		return []
	return Enchanting.offers(work[0], player.enchant_seed)


## Takes offer `i` if there is enough Lapis. Returns true when done.
func choose_offer(i: int) -> bool:
	var offers := enchant_offers()
	if i < 0 or i >= offers.size():
		return false
	var cost := int(offers[i]["cost"])
	var lapis: ItemStack = work[1]
	if not player.is_creative():
		if lapis == null or lapis.key != "lapis" or lapis.count < cost:
			player.notice.emit(Lang.f("You need %d Lapis for that", [cost]))
			return false
		lapis.count -= cost
		if lapis.count <= 0:
			work[1] = null
	Enchanting.apply(work[0], offers[i]["ench"])
	player.enchant_seed = randi() % 1000000 + 1
	Sfx.play("enchant", player.eye_position(), -4.0)
	player.notice.emit(Lang.f("Enchanted: %s", [Enchanting.describe(offers[i]["ench"])]))
	inv.changed.emit()
	return true


func _fill_offers() -> void:
	for c in _offer_list.get_children():
		c.queue_free()
	var offers := enchant_offers()
	if offers.is_empty():
		var l := UiStyle.label("Put an item in the left slot to see what it can get.", 14, UiStyle.TEXT_DIM)
		_offer_list.add_child(l)
		return
	var lapis: ItemStack = work[1]
	var have := lapis.count if lapis != null and lapis.key == "lapis" else 0
	for i in offers.size():
		var b := Button.new()
		var o: Dictionary = offers[i]
		b.text = "%s   (%d Lapis)" % [Enchanting.describe(o["ench"]), o["cost"]]
		var tips := []
		for k in o["ench"]:
			tips.append(Enchanting.ENCHANTS[k]["name"] + ": " + Enchanting.ENCHANTS[k]["text"])
		b.tooltip_text = "\n".join(tips)
		UiStyle.button(b)
		b.custom_minimum_size = Vector2(300, 40)
		b.disabled = have < int(o["cost"]) and not player.is_creative()
		b.pressed.connect(choose_offer.bind(i))
		_offer_list.add_child(b)


## Opens the trade list of a villager.
func open_trade(t: Node3D) -> void:
	trader = t
	open(Station.TRADE)


func trade_list() -> Array:
	if trader == null:
		return []
	return Trading.trades(maxi(0, int(trader.profession)))


## Makes trade `i`. Returns true when done.
func do_trade(i: int) -> bool:
	var list := trade_list()
	if i < 0 or i >= list.size():
		return false
	var left := Trading.trade(inv, list[i])
	if left < 0:
		player.notice.emit("You don't have enough for that")
		return false
	if left > 0:
		_give_back(ItemStack.new(String(list[i][2]), left))
	Sfx.play("pickup", player.eye_position(), -2.0, 1.2)
	return true


func _fill_trades() -> void:
	for c in _offer_list.get_children():
		c.queue_free()
	var list := trade_list()
	for i in list.size():
		var t: Array = list[i]
		var b := Button.new()
		b.text = "  " + Trading.describe(t)
		b.icon = ItemRegistry.get_icon(String(t[2]))
		b.add_theme_constant_override("icon_max_width", 26)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UiStyle.button(b)
		b.custom_minimum_size = Vector2(340, 38)
		b.disabled = not Trading.can_trade(inv, t)
		b.pressed.connect(do_trade.bind(i))
		_offer_list.add_child(b)


## Brewing Stand: what the stand would make, or "" if nothing.
func brew_ready() -> bool:
	return station == Station.BREW and stand != null and stand.ready()


func start_brew() -> void:
	if stand != null and stand.start():
		Sfx.play("brew", player.eye_position(), -6.0)


## Advances a temporary stand (a real one is ticked by the StandManager).
func step_brew(dt: float) -> void:
	if stand != null and _stand_temp and stand.tick(dt):
		Sfx.play("pickup", player.eye_position(), -4.0)
		inv.changed.emit()


func _build_palette(row: HBoxContainer) -> void:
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


static func _flat(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	return sb


func _new_slot(role: String, i: int) -> ItemSlot:
	var s := ItemSlot.new()
	s.index = i
	s.role = role
	s.slot_clicked.connect(_on_slot_clicked)
	return s


# ------------------------------------------------------------------ open / close

## Opens the screen. `which` picks the station; `f` is the furnace to show.
func open(which: int = Station.CRAFT, f: Furnace = null, box: Chest = null, brew: BrewStand = null) -> void:
	_return_grid()
	_return_work()
	station = which
	if which == Station.BREW:
		stand = brew if brew != null else BrewStand.new()
		_stand_temp = brew == null
		work = stand.slots
		if not stand.finished.is_connected(_on_stand_finished):
			stand.finished.connect(_on_stand_finished)
	furnace = f if which == Station.FURNACE else null
	chest = box if which == Station.CHEST else null
	if furnace != null and not furnace.changed.is_connected(_refresh):
		furnace.changed.connect(_refresh)
	if chest != null and not chest.changed.is_connected(_refresh):
		chest.changed.connect(_refresh)
	grid_size = 3 if which == Station.TABLE else 2
	grid.clear()
	grid.resize(grid_size * grid_size)
	for c in _grid_box.get_children():
		c.queue_free()
	_grid_slots.clear()
	_grid_box.columns = grid_size
	for i in grid_size * grid_size:
		var s := _new_slot("grid", i)
		_grid_slots.append(s)
		_grid_box.add_child(s)
	_craft_box.visible = which == Station.CRAFT or which == Station.TABLE
	_furnace_box.visible = which == Station.FURNACE
	_chest_box.visible = which == Station.CHEST
	_station_title.text = STATION_TITLES[which]
	if which != Station.TRADE:
		trader = null
	_work_box.visible = which >= Station.ANVIL
	if which >= Station.ANVIL:
		_layout_work()
	visible = true
	_palette_panel.visible = player.is_creative()
	if player.is_creative():
		_fill_palette()
	_refresh()


func close() -> void:
	_return_grid()
	_return_work()
	if held != null:
		_give_back(held)
		held = null
	if furnace != null and furnace.changed.is_connected(_refresh):
		furnace.changed.disconnect(_refresh)
	furnace = null
	if chest != null and chest.changed.is_connected(_refresh):
		chest.changed.disconnect(_refresh)
	chest = null
	_search.release_focus()
	visible = false
	closed.emit()


## Puts items from the crafting grid back into the inventory.
func _return_grid() -> void:
	for i in grid.size():
		if grid[i] != null:
			_give_back(grid[i])
			grid[i] = null


func _give_back(s: ItemStack) -> void:
	var left := inv.add_item(s.key, s.count, s.meta)
	if left > 0 and player.drops_root != null:
		var rest := s.copy()
		rest.count = left
		var d := DroppedItem.spawn(player.drops_root, player.world, player.eye_position(), rest, player.look_direction() * 4.0)
		d.age = -1.0


func is_typing() -> bool:
	return _search.has_focus()


# ------------------------------------------------------------------ containers

func _stack_of(slot: ItemSlot) -> ItemStack:
	match slot.role:
		"inv": return inv.get_slot(slot.index)
		"armor": return inv.armor[slot.index]
		"grid": return grid[slot.index]
		"furnace": return furnace.get_slot(slot.index) if furnace != null else null
		"chest": return chest.get_slot(slot.index) if chest != null else null
		"work": return work[slot.index]
		"work_out":
			var ar := anvil_result()
			return ar[0] if not ar.is_empty() else null
		"craft_out":
			var r := current_recipe()
			return ItemStack.new(r.output, r.count) if r != null else null
	return null


func _store(slot: ItemSlot, s: ItemStack) -> void:
	if s != null and s.is_empty():
		s = null
	match slot.role:
		"inv": inv.slots[slot.index] = s
		"armor": inv.armor[slot.index] = s
		"grid": grid[slot.index] = s
		"furnace":
			if furnace != null:
				furnace.slots[slot.index] = s
		"chest":
			if chest != null:
				chest.slots[slot.index] = s
		"work":
			work[slot.index] = s
	inv.changed.emit()


func _accepts(slot: ItemSlot, s: ItemStack) -> bool:
	if s == null:
		return true
	match slot.role:
		"armor":
			var it := ItemRegistry.get_item(s.key)
			return it != null and it.armor_slot == slot.index
		"furnace":
			if slot.index == Furnace.OUTPUT:
				return false
			if slot.index == Furnace.FUEL:
				return Recipes.fuel_time(s.key) > 0.0
			return true
		"craft_out", "work_out":
			return false
		"work":
			return _work_accepts(slot.index, s)
	return true


func _work_accepts(i: int, s: ItemStack) -> bool:
	match station:
		Station.ENCHANT:
			return s.key == "lapis" if i == 1 else Enchanting.can_enchant(s.key)
		Station.BREW:
			if i == 3:
				return Brewing.RECIPES.has(s.key)
			return s.key == "water_bottle" or Brewing.is_potion(s.key)
	return true


func _limit(slot: ItemSlot, s: ItemStack) -> int:
	if slot.role == "armor":
		return 1
	if slot.role == "work" and (station == Station.ENCHANT and slot.index == 0 or station == Station.BREW and slot.index < 3):
		return 1
	return s.max_stack()


## The recipe matching the crafting grid, or null.
func current_recipe() -> Recipes.Recipe:
	if (station != Station.CRAFT and station != Station.TABLE) or grid.is_empty():
		return null
	var keys: Array = []
	for s in grid:
		keys.append(s.key if s != null else "")
	return Recipes.find(keys, grid_size)


# ------------------------------------------------------------------ refresh

func _fill_palette() -> void:
	for c in _palette.get_children():
		c.queue_free()
	var q := _search.text.strip_edges().to_lower()
	for key in ItemRegistry.order:
		var it := ItemRegistry.get_item(key)
		if q != "" and not it.display_name.to_lower().contains(q) and not key.contains(q) and not Lang.t(it.display_name).to_lower().contains(q):
			continue
		var s := ItemSlot.new()
		s.index = -1
		s.role = "palette"
		s.set_stack(ItemStack.new(key, 1))
		s.slot_clicked.connect(_on_slot_clicked)
		_palette.add_child(s)


func _refresh() -> void:
	if not visible:
		return
	for i in Inventory.SIZE:
		_slots[i].set_stack(inv.get_slot(i))
		_slots[i].set_selected(i == inv.selected)
	for i in 4:
		_armor_slots[i].set_stack(inv.armor[i])
	for i in _grid_slots.size():
		_grid_slots[i].set_stack(grid[i])
	_out_slot.set_stack(_stack_of(_out_slot))
	if furnace != null:
		for i in 3:
			_f_slots[i].set_stack(furnace.get_slot(i))
	if chest != null:
		for i in Chest.SIZE:
			_chest_slots[i].set_stack(chest.get_slot(i))
	if station == Station.CRAFT or station == Station.TABLE:
		_fill_recipes()
	if station >= Station.ANVIL:
		for i in 4:
			_work_slots[i].set_stack(work[i])
		_work_out.set_stack(_stack_of(_work_out))
	if station == Station.ENCHANT:
		_fill_offers()
	elif station == Station.TRADE:
		_fill_trades()
	_update_held()


func _fill_recipes() -> void:
	for c in _recipe_list.get_children():
		c.queue_free()
	var table := station == Station.TABLE
	var list := Recipes.available(inv, table)
	var seen := {}
	for r in list:
		if seen.has(r.output):
			continue
		seen[r.output] = true
		var b := Button.new()
		var it := ItemRegistry.get_item(r.output)
		b.text = "  %s%s" % [Lang.t(it.display_name), (" x%d" % r.count) if r.count > 1 else ""]
		b.icon = ItemRegistry.get_icon(r.output)
		b.expand_icon = false
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_constant_override("icon_max_width", 28)
		b.tooltip_text = _describe(r)
		UiStyle.button(b)
		b.custom_minimum_size = Vector2(280, 36)
		b.gui_input.connect(_on_recipe_input.bind(r))
		_recipe_list.add_child(b)
	if list.is_empty():
		_recipe_note.text = "Nothing yet. Punch a tree for logs, then make planks here." if not table else "Nothing you can make with what you carry."
	elif not table:
		_recipe_note.text = "Tools, armour and the furnace need a Crafting Table (make one from 4 planks, place it, then use it)."
	else:
		_recipe_note.text = ""


func _describe(r: Recipes.Recipe) -> String:
	var parts: Array = []
	var req := r.requirements()
	for ing in req:
		var name := "any planks" if ing == "#planks" else ("any log" if ing == "#logs" else ("cobblestone" if ing == "#cobble" else ItemRegistry.get_item(ing).display_name))
		parts.append("%d %s" % [req[ing], name])
	return "Uses " + ", ".join(parts)


func _on_recipe_input(event: InputEvent, r: Recipes.Recipe) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var times := 64 if event.shift_pressed else 1
		var made := 0
		for i in times:
			if not Recipes.craft_from_inventory(r, inv, station == Station.TABLE):
				break
			made += 1
			if made * r.count >= 64:
				break
		if made > 0:
			player.notice.emit(Lang.f("Crafted %d %s", [made * r.count, ItemRegistry.get_item(r.output).display_name]))
		accept_event()


func _update_held() -> void:
	if held == null:
		_held_icon.texture = null
		_held_count.text = ""
	else:
		_held_icon.texture = ItemRegistry.get_icon(held.key)
		_held_count.text = str(held.count) if held.count > 1 else ""


var _row: HBoxContainer


## Shrinks the panels to fit small or narrow screens (creative mode with
## the item list is wider than 1280 pixels).
func fit_to_screen() -> void:
	if _row != null:
		UiStyle.fit(_row)


func _process(_d: float) -> void:
	if visible:
		fit_to_screen()
		var m := get_viewport().get_mouse_position()
		_held_icon.position = m - Vector2(22, 22)
		_held_count.position = m + Vector2(4, 2)
		if station == Station.TRADE and (trader == null or not is_instance_valid(trader) or trader.vitals.dead \
				or trader.body.position.distance_to(player.body.position) > 8.0):
			close()
			return
		if station == Station.BREW:
			step_brew(_d)
			_brew_bar.value = maxf(0.0, brew_time) / Brewing.BREW_TIME
			_brew_button.disabled = brew_time >= 0.0 or not brew_ready()
		if furnace != null:
			_fire_bar.value = furnace.burn_left / furnace.burn_total if furnace.burn_total > 0.0 else 0.0
			_cook_bar.value = furnace.progress


func _on_stand_finished() -> void:
	if visible and station == Station.BREW:
		_refresh()


# ------------------------------------------------------------------ clicks

func _on_slot_clicked(slot: ItemSlot, button: int, shift: bool) -> void:
	match slot.role:
		"palette":
			if held != null:
				held = null
			elif slot.stack != null:
				var max_s := slot.stack.max_stack()
				held = ItemStack.new(slot.stack.key, max_s if button == MOUSE_BUTTON_LEFT else 1)
			_update_held()
			return
		"craft_out":
			_take_output(shift)
			return
		"work_out":
			_take_anvil()
			_update_held()
			_refresh()
			return
	var s := _stack_of(slot)
	if shift and held == null and s != null:
		_quick_move(slot)
		return
	if button == MOUSE_BUTTON_LEFT:
		if held == null:
			if s != null:
				held = s
				_store(slot, null)
		elif s == null:
			if _accepts(slot, held):
				var lim := _limit(slot, held)
				if held.count > lim:
					var part := held.copy()
					part.count = lim
					held.count -= lim
					_store(slot, part)
				else:
					_store(slot, held)
					held = null
		elif s.can_merge(held):
			if _accepts(slot, held):
				var n := mini(_limit(slot, s) - s.count, held.count)
				s.count += n
				held.count -= n
				if held.count <= 0:
					held = null
				inv.changed.emit()
			elif slot.role == "furnace" and slot.index == Furnace.OUTPUT:
				# Collect from the output onto the held stack.
				var n2 := mini(held.max_stack() - held.count, s.count)
				held.count += n2
				s.count -= n2
				_store(slot, s if s.count > 0 else null)
		elif _accepts(slot, held) and held.count <= _limit(slot, held):
			_store(slot, held)
			held = s
	else:
		if held == null and s != null:
			var half := ceili(s.count / 2.0)
			held = s.copy()
			held.count = half
			s.count -= half
			_store(slot, s if s.count > 0 else null)
		elif held != null and _accepts(slot, held):
			if s == null:
				var one := held.copy()
				one.count = 1
				_store(slot, one)
				held.count -= 1
			elif s.can_merge(held) and s.count < _limit(slot, s):
				s.count += 1
				held.count -= 1
				inv.changed.emit()
			if held.count <= 0:
				held = null
	_update_held()
	_refresh()


## Takes the crafting result: one batch onto the cursor, or with Shift as
## many batches as the grid allows straight into the inventory.
func _take_output(shift: bool) -> void:
	var batches := 0
	while true:
		var r := current_recipe()
		if r == null:
			break
		if shift:
			if inv.add_item(r.output, r.count) > 0:
				break
		else:
			if held == null:
				held = ItemStack.new(r.output, r.count)
			elif held.key == r.output and held.meta.is_empty() and held.count + r.count <= held.max_stack():
				held.count += r.count
			else:
				break
		for i in grid.size():
			var g: ItemStack = grid[i]
			if g != null:
				g.count -= 1
				if g.count <= 0:
					grid[i] = null
		batches += 1
		if not shift or batches >= 64:
			break
	_update_held()
	inv.changed.emit()


## Shift-click: sends a stack to where it most likely belongs.
func _quick_move(slot: ItemSlot) -> void:
	var s := _stack_of(slot)
	if slot.role != "inv":
		var left := inv.add_item(s.key, s.count, s.meta)
		if left > 0:
			s.count = left
			_store(slot, s)
		else:
			_store(slot, null)
		return
	var it := ItemRegistry.get_item(s.key)
	if it != null and it.is_armor() and inv.armor[it.armor_slot] == null:
		inv.armor[it.armor_slot] = s
		_store(slot, null)
		return
	if station >= Station.ANVIL:
		for wi in 4:
			if station != Station.BREW and wi > 1:
				break
			if work[wi] == null and _work_accepts(wi, s):
				var lim := _limit(_work_slots[wi], s)
				if s.count > lim:
					var part := s.copy()
					part.count = lim
					s.count -= lim
					work[wi] = part
					_store(slot, s)
				else:
					work[wi] = s
					_store(slot, null)
				return
	if chest != null:
		var left_c := chest.add_item(s.key, s.count, s.meta)
		if left_c > 0:
			s.count = left_c
			_store(slot, s)
		else:
			_store(slot, null)
		return
	if furnace != null:
		var target := -1
		if Recipes.smelt_result(s.key) != "":
			target = Furnace.INPUT
		elif Recipes.fuel_time(s.key) > 0.0:
			target = Furnace.FUEL
		if target >= 0:
			var cur := furnace.get_slot(target)
			if cur == null:
				furnace.slots[target] = s
				_store(slot, null)
				return
			if cur.can_merge(s):
				var n := mini(cur.max_stack() - cur.count, s.count)
				cur.count += n
				s.count -= n
				_store(slot, s if s.count > 0 else null)
				return
	var i := slot.index
	var range_to: Array = range(Inventory.HOTBAR_SIZE, Inventory.SIZE) if i < Inventory.HOTBAR_SIZE else range(0, Inventory.HOTBAR_SIZE)
	var left2 := s.count
	for j in range_to:
		var t := inv.get_slot(j)
		if t != null and t.can_merge(s) and t.count < t.max_stack():
			var n2 := mini(t.max_stack() - t.count, left2)
			t.count += n2
			left2 -= n2
			if left2 == 0:
				break
	if left2 > 0:
		for j in range_to:
			if inv.get_slot(j) == null:
				var ns := s.copy()
				ns.count = left2
				inv.slots[j] = ns
				left2 = 0
				break
	if left2 == 0:
		inv.slots[i] = null
	else:
		s.count = left2
	inv.changed.emit()
