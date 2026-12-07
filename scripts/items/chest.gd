class_name Chest
extends RefCounted
## 27 storage slots inside a Chest block. Same get_slot / set_slot / changed
## API as Inventory and Furnace so the inventory screen can show it.

signal changed

const SIZE := 27

var slots: Array = []


func _init() -> void:
	slots.resize(SIZE)


func get_slot(i: int) -> ItemStack:
	return slots[i]


func set_slot(i: int, s: ItemStack) -> void:
	slots[i] = s if (s != null and not s.is_empty()) else null
	changed.emit()


func is_empty() -> bool:
	for s in slots:
		if s != null:
			return false
	return true


## Adds items to the chest; returns how many did not fit.
func add_item(key: String, count: int, meta: Dictionary = {}) -> int:
	var probe := ItemStack.new(key, 1)
	probe.meta = meta
	var left := count
	for i in SIZE:
		var s: ItemStack = slots[i]
		if s != null and s.can_merge(probe) and s.count < s.max_stack():
			var n := mini(s.max_stack() - s.count, left)
			s.count += n
			left -= n
	for i in SIZE:
		if left <= 0:
			break
		if slots[i] == null:
			var n := mini(probe.max_stack(), left)
			var ns := ItemStack.new(key, n)
			ns.meta = meta.duplicate(true)
			slots[i] = ns
			left -= n
	changed.emit()
	return left


func to_data() -> Dictionary:
	var arr := []
	for s in slots:
		arr.append(s.to_data() if s != null else {})
	return {"slots": arr}


static func from_data(d: Dictionary) -> Chest:
	var c := Chest.new()
	var arr: Array = d.get("slots", [])
	for i in SIZE:
		c.slots[i] = ItemStack.from_data(arr[i]) if i < arr.size() and arr[i] is Dictionary else null
	return c


## Replaces the contents in place (multiplayer: the host sent new contents).
func apply_data(d: Dictionary) -> void:
	var arr: Array = d.get("slots", [])
	for i in SIZE:
		slots[i] = ItemStack.from_data(arr[i]) if i < arr.size() and arr[i] is Dictionary and not arr[i].is_empty() else null
	changed.emit()
