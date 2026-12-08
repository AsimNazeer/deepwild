class_name ItemSlot
extends Panel
## One inventory slot widget: icon + stack count. Emits clicks to its owner.

signal slot_clicked(slot: ItemSlot, button: int, shift: bool)

const SIZE := 56

var index := -1
## What the slot shows: "inv", "armor", "grid", "craft_out", "furnace",
## "palette" or "" (HUD hotbar).
var role := ""
var stack: ItemStack
var _icon: TextureRect
var _count: Label
var _selected := false


func _init() -> void:
	custom_minimum_size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", UiStyle.slot(false))
	_icon = TextureRect.new()
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_icon.offset_left = 8
	_icon.offset_top = 8
	_icon.offset_right = -8
	_icon.offset_bottom = -8
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)
	_count = UiStyle.label("", 15)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_count.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_count.offset_right = -5
	_count.offset_bottom = -2
	_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_count)


func set_stack(s: ItemStack) -> void:
	stack = s
	if s == null or s.is_empty():
		_icon.texture = null
		_count.text = ""
		tooltip_text = ""
		queue_redraw()
		return
	_icon.texture = ItemRegistry.get_icon(s.key)
	_count.text = str(s.count) if s.count > 1 else ""
	var it := ItemRegistry.get_item(s.key)
	tooltip_text = Lang.t(it.display_name) if it != null else s.key
	if it != null and it.is_food():
		tooltip_text += "\n" + Lang.f("Food: +%d", [it.food])
	elif it != null and it.is_armor():
		tooltip_text += "\n" + Lang.f("Armour: %d", [it.armor_points])
		if it.armor_toughness > 0.0:
			tooltip_text += "\n" + Lang.f("Toughness: +%d%%", [roundi(it.armor_toughness * 100.0)])
	elif it != null and it.attack_damage > 0:
		tooltip_text += "\n" + Lang.f("Damage: %d", [it.attack_damage])
	var ench := Enchanting.enchants_of(s)
	if not ench.is_empty():
		tooltip_text += "\n" + Enchanting.describe(ench)
	if Brewing.is_potion(s.key):
		var pd: Array = Brewing.POTIONS[s.key]
		tooltip_text += "\n" + (Lang.t("Instant: heals 4 hearts") if float(pd[1]) == 0.0 else "%s (%d:%02d)" % [Lang.t(Brewing.EFFECT_NAMES.get(pd[0], pd[0])), int(pd[1]) / 60, int(pd[1]) % 60])
	if s.meta.has("dmg") and it != null and it.durability > 0:
		tooltip_text += "\n" + Lang.f("Durability: %d / %d", [it.durability - int(s.meta["dmg"]), it.durability])
	queue_redraw()


## Durability bar under worn tools and armour.
func _draw() -> void:
	if stack != null and not stack.is_empty() and stack.meta.has("ench"):
		# Enchanted: a violet glow frame.
		draw_rect(Rect2(Vector2(3, 3), size - Vector2(6, 6)), Color(0.7, 0.45, 1.0, 0.85), false, 2.0)
	if stack == null or stack.is_empty() or not stack.meta.has("dmg"):
		return
	var it := ItemRegistry.get_item(stack.key)
	if it == null or it.durability <= 0:
		return
	var f := clampf(1.0 - float(stack.meta["dmg"]) / it.durability, 0.0, 1.0)
	var r := Rect2(8, size.y - 9, size.x - 16, 4)
	draw_rect(r, Color(0.05, 0.05, 0.05))
	draw_rect(Rect2(r.position, Vector2(r.size.x * f, r.size.y)), Color.from_hsv(f * 0.33, 0.9, 0.9))


func set_selected(v: bool) -> void:
	if v == _selected:
		return
	_selected = v
	add_theme_stylebox_override("panel", UiStyle.slot(v))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			slot_clicked.emit(self, event.button_index, event.shift_pressed)
			accept_event()
