class_name Inventory
extends RefCounted
## Player inventory: slots 0-8 are the hotbar, 9-35 the main grid.
## Armour and off-hand slots are added with the combat systems in Phase 4.

signal changed

const HOTBAR_SIZE := 9
const SIZE := 36

var slots: Array = []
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


func clear() -> void:
	for i in SIZE:
		slots[i] = null
	changed.emit()


func to_data() -> Dictionary:
	var arr := []
	for s in slots:
		arr.append(s.to_data() if s != null else {})
	return {"slots": arr, "selected": selected}


func from_data(d: Dictionary) -> void:
	var arr: Array = d.get("slots", [])
	for i in SIZE:
		slots[i] = ItemStack.from_data(arr[i]) if i < arr.size() and arr[i] is Dictionary else null
	selected = int(d.get("selected", 0))
	changed.emit()
