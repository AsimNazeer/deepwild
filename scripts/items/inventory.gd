class_name Inventory
extends RefCounted
## Player inventory: slots 0-8 are the hotbar, 9-35 the main grid, plus four
## armour slots (0 head, 1 chest, 2 legs, 3 feet) kept apart in `armor`.

signal changed

const HOTBAR_SIZE := 9
const SIZE := 36

var slots: Array = []
var armor: Array = [null, null, null, null]
var selected: int = 0:
	set(v):
		selected = posmod(v, HOTBAR_SIZE)
		changed.emit()


func _init() -> void:
	slots.resize(SIZE)


func get_slot(i: int) -> ItemStack:
	return slots[i]


func set_slot(i: int, s: ItemStack) -> void:
	slots[i] = s if (s != null and not s.is_empty()) else null
	changed.emit()


func get_selected() -> ItemStack:
	return slots[selected]


## Adds items, filling existing stacks first (hotbar before main grid), then
## empty slots. Returns how many could NOT be added.
func add_item(key: String, count: int, meta: Dictionary = {}) -> int:
	if count <= 0 or not ItemRegistry.exists(key):
		return count
	var probe := ItemStack.new(key, 1)
	probe.meta = meta
	var max_s := probe.max_stack()
	var left := count
	for i in SIZE:
		var s: ItemStack = slots[i]
		if s != null and s.can_merge(probe) and s.count < max_s:
			var n := mini(max_s - s.count, left)
			s.count += n
			left -= n
			if left == 0:
				break
	if left > 0:
		for i in SIZE:
			if slots[i] == null:
				var n := mini(max_s, left)
				var ns := ItemStack.new(key, n)
				ns.meta = meta.duplicate(true)
				slots[i] = ns
				left -= n
				if left == 0:
					break
	if left != count:
		changed.emit()
	return left


func count_of(key: String) -> int:
	var total := 0
	for s in slots:
		if s != null and s.key == key:
			total += s.count
	return total


## Removes up to `count` from slot i; returns the number removed.
func remove_from_slot(i: int, count: int) -> int:
	var s: ItemStack = slots[i]
	if s == null:
		return 0
	var n := mini(count, s.count)
	s.count -= n
	if s.count <= 0:
		slots[i] = null
	changed.emit()
	return n


## Removes up to `count` items of `key` anywhere; returns the number removed.
func remove_item(key: String, count: int) -> int:
	var left := count
	for i in range(SIZE - 1, -1, -1):
		var s: ItemStack = slots[i]
		if s != null and s.key == key and left > 0:
			var n := mini(s.count, left)
			s.count -= n
			left -= n
			if s.count <= 0:
				slots[i] = null
	if left != count:
		changed.emit()
	return count - left


## Total defence points from worn armour.
func armor_points() -> int:
	var total := 0
	for s in armor:
		if s != null:
			var it := ItemRegistry.get_item(s.key)
			if it != null:
				total += it.armor_points
	return total


## Extra damage fraction blocked by tough armour (emerald), summed.
func armor_toughness() -> float:
	var total := 0.0
	for s in armor:
		if s != null:
			var it := ItemRegistry.get_item(s.key)
			if it != null:
				total += it.armor_toughness
	return total


func set_armor(i: int, s: ItemStack) -> void:
	armor[i] = s if (s != null and not s.is_empty()) else null
	changed.emit()


func clear() -> void:
	for i in SIZE:
		slots[i] = null
	for i in 4:
		armor[i] = null
	changed.emit()


func to_data() -> Dictionary:
	var arr := []
	for s in slots:
		arr.append(s.to_data() if s != null else {})
	var arm := []
	for s in armor:
		arm.append(s.to_data() if s != null else {})
	return {"slots": arr, "selected": selected, "armor": arm}


func from_data(d: Dictionary) -> void:
	var arr: Array = d.get("slots", [])
	for i in SIZE:
		slots[i] = ItemStack.from_data(arr[i]) if i < arr.size() and arr[i] is Dictionary else null
	var arm: Array = d.get("armor", [])
	for i in 4:
		armor[i] = ItemStack.from_data(arm[i]) if i < arm.size() and arm[i] is Dictionary else null
	selected = int(d.get("selected", 0))
	changed.emit()
