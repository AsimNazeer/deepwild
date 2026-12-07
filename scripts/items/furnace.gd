class_name Furnace
extends RefCounted
## One furnace's contents and fire. Slot 0 = input (ore, raw food, sand...),
## slot 1 = fuel, slot 2 = output. Burns one fuel item at a time and cooks
## one input every COOK_TIME seconds while lit. Exposes the same
## get_slot / set_slot / changed API as Inventory so the UI can share code.

signal changed

const INPUT := 0
const FUEL := 1
const OUTPUT := 2
const COOK_TIME := 8.0

var slots: Array = [null, null, null]
var burn_left := 0.0
var burn_total := 0.0
var progress := 0.0


func get_slot(i: int) -> ItemStack:
	return slots[i]


func set_slot(i: int, s: ItemStack) -> void:
	slots[i] = s if (s != null and not s.is_empty()) else null
	changed.emit()


func is_lit() -> bool:
	return burn_left > 0.0


func is_empty() -> bool:
	return slots[0] == null and slots[1] == null and slots[2] == null


func _can_cook() -> bool:
	var inp: ItemStack = slots[INPUT]
	if inp == null:
		return false
	var res := Recipes.smelt_result(inp.key)
	if res == "":
		return false
	var out: ItemStack = slots[OUTPUT]
	if out == null:
		return true
	return out.key == res and out.meta.is_empty() and out.count < out.max_stack()


## Advances the fire. Returns true when the furnace lit up or went out.
func tick(dt: float) -> bool:
	var was_lit := is_lit()
	var cook := _can_cook()
	if burn_left <= 0.0 and cook:
		var f: ItemStack = slots[FUEL]
		if f != null:
			var t := Recipes.fuel_time(f.key)
			if t > 0.0:
				burn_total = t
				burn_left = t
				if f.key == "lava_bucket":
					slots[FUEL] = ItemStack.new("bucket", 1)
				else:
					f.count -= 1
					if f.count <= 0:
						slots[FUEL] = null
				changed.emit()
	if burn_left > 0.0:
		burn_left = maxf(0.0, burn_left - dt)
		if cook:
			progress += dt / COOK_TIME
			if progress >= 1.0:
				progress = 0.0
				_finish_one()
		else:
			progress = 0.0
	else:
		progress = maxf(0.0, progress - dt / COOK_TIME * 2.0)
	return was_lit != is_lit()


func _finish_one() -> void:
	var inp: ItemStack = slots[INPUT]
	var res := Recipes.smelt_result(inp.key)
	inp.count -= 1
	if inp.count <= 0:
		slots[INPUT] = null
	var out: ItemStack = slots[OUTPUT]
	if out == null:
		slots[OUTPUT] = ItemStack.new(res, 1)
	else:
		out.count += 1
	changed.emit()


func to_data() -> Dictionary:
	var arr := []
	for s in slots:
		arr.append(s.to_data() if s != null else {})
	return {"slots": arr, "burn": burn_left, "burn_total": burn_total, "progress": progress}


static func from_data(d: Dictionary) -> Furnace:
	var f := Furnace.new()
	var arr: Array = d.get("slots", [])
	for i in 3:
		f.slots[i] = ItemStack.from_data(arr[i]) if i < arr.size() and arr[i] is Dictionary else null
	f.burn_left = float(d.get("burn", 0.0))
	f.burn_total = float(d.get("burn_total", 0.0))
	f.progress = float(d.get("progress", 0.0))
	return f


## Replaces the contents in place (multiplayer). With slots_only the fire
## and progress are kept (a joiner moved items; the host runs the fire).
func apply_data(d: Dictionary, slots_only: bool = false) -> void:
	var arr: Array = d.get("slots", [])
	for i in 3:
		slots[i] = ItemStack.from_data(arr[i]) if i < arr.size() and arr[i] is Dictionary and not arr[i].is_empty() else null
	if not slots_only:
		burn_left = float(d.get("burn", 0.0))
		burn_total = float(d.get("burn_total", 0.0))
		progress = float(d.get("progress", 0.0))
	changed.emit()
