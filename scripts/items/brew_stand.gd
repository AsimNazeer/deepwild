class_name BrewStand
extends RefCounted
## One Brewing Stand's contents (Phase 13): three bottle slots and an
## ingredient slot. Brewing keeps going with the screen closed (the
## StandManager ticks every stand in the dimension) and is saved.

signal finished

## 0-2 bottles, 3 ingredient. The inventory screen edits this array directly.
var slots: Array = [null, null, null, null]
## Seconds brewed so far (-1 = not brewing).
var brew_time := -1.0


func get_slot(i: int) -> ItemStack:
	return slots[i]


func is_empty() -> bool:
	for s in slots:
		if s != null:
			return false
	return true


func ready() -> bool:
	if slots[3] == null:
		return false
	for i in 3:
		var s: ItemStack = slots[i]
		if s != null and Brewing.result(s.key, slots[3].key) != "":
			return true
	return false


func start() -> bool:
	if brew_time < 0.0 and ready():
		brew_time = 0.0
		return true
	return false


## Advances brewing; returns true when a batch finishes.
func tick(dt: float) -> bool:
	if brew_time < 0.0:
		return false
	if not ready():
		brew_time = -1.0
		return false
	brew_time += dt
	if brew_time < Brewing.BREW_TIME:
		return false
	brew_time = -1.0
	for i in 3:
		var s: ItemStack = slots[i]
		if s != null:
			var out := Brewing.result(s.key, slots[3].key)
			if out != "":
				slots[i] = ItemStack.new(out, 1)
	slots[3].count -= 1
	if slots[3].count <= 0:
		slots[3] = null
	finished.emit()
	return true


func to_data() -> Dictionary:
	var arr := []
	for s in slots:
		arr.append(s.to_data() if s != null else {})
	return {"slots": arr, "t": brew_time}


static func from_data(d: Dictionary) -> BrewStand:
	var b := BrewStand.new()
	var arr: Array = d.get("slots", [])
	for i in mini(4, arr.size()):
		var sd: Dictionary = arr[i]
		b.slots[i] = ItemStack.from_data(sd) if not sd.is_empty() else null
	b.brew_time = float(d.get("t", -1.0))
	return b
