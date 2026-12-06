class_name ItemStack
extends RefCounted
## A quantity of one item. Extra data (durability, enchantments, names) goes
## in `meta` so the format stays forward compatible.

var key: String = ""
var count: int = 0
var meta: Dictionary = {}


func _init(p_key: String = "", p_count: int = 0) -> void:
	key = p_key
	count = p_count


func max_stack() -> int:
	var it := ItemRegistry.get_item(key)
	return it.max_stack if it != null else 64


func is_empty() -> bool:
	return key == "" or count <= 0


func can_merge(other: ItemStack) -> bool:
	return other != null and other.key == key and other.meta == meta


func copy() -> ItemStack:
	var s := ItemStack.new(key, count)
	s.meta = meta.duplicate(true)
	return s


func to_data() -> Dictionary:
	var d := {"k": key, "c": count}
	if not meta.is_empty():
		d["m"] = meta
	return d


static func from_data(d: Dictionary) -> ItemStack:
	if d.is_empty():
		return null
	var s := ItemStack.new(String(d.get("k", "")), int(d.get("c", 0)))
	s.meta = d.get("m", {})
	if s.is_empty() or not ItemRegistry.exists(s.key):
		return null
	return s
