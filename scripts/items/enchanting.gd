class_name Enchanting
extends RefCounted
## Enchantments (original names), stored on a stack as meta["ench"] =
## {key: level}. The Enchanting Table offers three choices for the item in
## it, paid with Lapis (1, 2 or 3); the choices stay the same until you
## enchant something (the player's enchant seed changes then).

const ENCHANTS := {
	"swiftcut": {"name": "Swiftcut", "max": 3, "for": ["pickaxe", "axe", "shovel", "hoe"],
			"text": "Mines 25% faster per level"},
	"steadfast": {"name": "Steadfast", "max": 3, "for": ["pickaxe", "axe", "shovel", "hoe", "sword", "rod", "bow", "armor"],
			"text": "Wears out slower"},
	"bounty": {"name": "Bounty", "max": 3, "for": ["pickaxe"],
			"text": "Ores sometimes drop extra"},
	"keen": {"name": "Keen", "max": 4, "for": ["sword", "axe"],
			"text": "+1.5 damage per level"},
	"flame_edge": {"name": "Flame Edge", "max": 2, "for": ["sword"],
			"text": "Sets what you hit on fire"},
	"warding": {"name": "Warding", "max": 4, "for": ["armor"],
			"text": "4% less damage per level (all pieces add up)"},
	"featherfall": {"name": "Featherfall", "max": 3, "for": ["boots"],
			"text": "Less fall damage"},
	"lure": {"name": "Lure", "max": 3, "for": ["rod"],
			"text": "Fish bite sooner"},
	"farshot": {"name": "Farshot", "max": 4, "for": ["bow"],
			"text": "+20% arrow damage per level"},
	"quickdraw": {"name": "Quickdraw", "max": 3, "for": ["bow"],
			"text": "Draws 15% faster per level"},
}
const ROMAN := ["", "I", "II", "III", "IV", "V"]


static func level(s: ItemStack, key: String) -> int:
	if s == null:
		return 0
	var e: Dictionary = s.meta.get("ench", {})
	return int(e.get(key, 0))


static func enchants_of(s: ItemStack) -> Dictionary:
	return s.meta.get("ench", {}) if s != null else {}


## Kinds an item counts as for enchantments ("pickaxe", "armor", "boots"...).
static func categories(key: String) -> Array:
	var it := ItemRegistry.get_item(key)
	if it == null:
		return []
	var out := []
	if it.tool_type != "" and it.bucket == "":
		out.append(it.tool_type)
	if it.armor_slot >= 0:
		out.append("armor")
		if it.armor_slot == 3:
			out.append("boots")
	return out


static func can_enchant(key: String) -> bool:
	for k in ENCHANTS:
		if _fits(k, key):
			return true
	return false


static func _fits(ench: String, item_key: String) -> bool:
	var cats := categories(item_key)
	for c in ENCHANTS[ench]["for"]:
		if c in cats:
			return true
	return false


## Three offers for an item: [{"cost": lapis, "ench": {key: level}}].
static func offers(s: ItemStack, seed_v: int) -> Array:
	if s == null or s.count != 1 or not can_enchant(s.key) or not enchants_of(s).is_empty():
		return []
	var pool := []
	for k in ENCHANTS:
		if _fits(k, s.key):
			pool.append(k)
	var out := []
	for cost in [1, 2, 3]:
		var r := RandomNumberGenerator.new()
		r.seed = hash([s.key, seed_v, cost])
		var e := {}
		var first: String = pool[r.randi() % pool.size()]
		var mx := int(ENCHANTS[first]["max"])
		var drop := 1 if cost < 3 and r.randf() < 0.3 else 0
		e[first] = clampi(int(ceil(mx * cost / 3.0)) - drop, 1, mx)
		if cost >= 2 and pool.size() > 1 and r.randf() < 0.3 * cost:
			var second: String = pool[r.randi() % pool.size()]
			if second == first:
				second = pool[(pool.find(first) + 1) % pool.size()]
			if second != first:
				e[second] = maxi(1, int(ENCHANTS[second]["max"]) * (cost - 1) / 3)
		out.append({"cost": cost, "ench": e})
	return out


static func apply(s: ItemStack, ench: Dictionary) -> void:
	var cur: Dictionary = s.meta.get("ench", {}).duplicate()
	for k in ench:
		cur[k] = maxi(int(cur.get(k, 0)), int(ench[k]))
	s.meta["ench"] = cur


static func describe(ench: Dictionary) -> String:
	var parts := []
	for k in ench:
		if ENCHANTS.has(k):
			parts.append("%s %s" % [Lang.t(ENCHANTS[k]["name"]), ROMAN[clampi(int(ench[k]), 0, 5)]])
	return ", ".join(parts)


## Steadfast: chance that a use does not wear the item.
static func skips_wear(s: ItemStack, rng: RandomNumberGenerator) -> bool:
	var l := level(s, "steadfast")
	return l > 0 and rng.randf() < float(l) / (l + 1)
