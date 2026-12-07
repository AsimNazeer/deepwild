class_name Anvil
extends RefCounted
## Anvil rules. Left slot: the item to work on; right slot: what to add.
## * Two of the same worn tool or armour: their wear adds up (plus a 12%
##   bonus) and their enchantments merge (equal levels go one higher).
## * A worn item and its material (ingot, gem, planks, cobblestone): each
##   unit mends a quarter.
## * Diamond gear and an Abyssite Ingot: becomes Abyssite gear, keeping its
##   wear and enchantments.

const MATERIAL_ITEMS := {
	"wooden": "#planks", "stone": "#cobble", "copper": "copper_ingot", "iron": "iron_ingot",
	"gold": "gold_ingot", "diamond": "diamond", "emerald": "emerald", "abyssite": "abyssite_ingot",
}


static func _material_of(key: String) -> String:
	for m in MATERIAL_ITEMS:
		if key.begins_with(m + "_"):
			return m
	return ""


static func _is_material(m: String, key: String) -> bool:
	var want: String = MATERIAL_ITEMS.get(m, "")
	if want == "":
		return false
	if want.begins_with("#"):
		return key in Recipes.tag_items(want)
	return key == want


static func _durability(key: String) -> int:
	var it := ItemRegistry.get_item(key)
	return it.durability if it != null else 0


## Returns [result: ItemStack, right items used: int], or [] if nothing fits.
static func combine(a: ItemStack, b: ItemStack) -> Array:
	if a == null or b == null or a.count != 1:
		return []
	var dur := _durability(a.key)
	if dur <= 0:
		return []
	var dmg := int(a.meta.get("dmg", 0))
	# Upgrade diamond gear.
	if a.key.begins_with("diamond_") and b.key == "abyssite_ingot":
		var up := "abyssite_" + a.key.substr(8)
		if ItemRegistry.exists(up):
			var r := ItemStack.new(up, 1)
			r.meta = a.meta.duplicate(true)
			return [r, 1]
	# Same item: merge.
	if b.key == a.key and b.count == 1:
		var rem := (dur - dmg) + (dur - int(b.meta.get("dmg", 0))) + int(dur * 0.12)
		var r2 := ItemStack.new(a.key, 1)
		r2.meta = a.meta.duplicate(true)
		r2.meta["dmg"] = maxi(0, dur - rem)
		var ea: Dictionary = a.meta.get("ench", {})
		var eb: Dictionary = b.meta.get("ench", {})
		if not eb.is_empty():
			var merged := ea.duplicate()
			for k in eb:
				if not Enchanting.ENCHANTS.has(k) or not Enchanting._fits(k, a.key):
					continue
				var la := int(merged.get(k, 0))
				var lb := int(eb[k])
				var mx := int(Enchanting.ENCHANTS[k]["max"])
				merged[k] = mini(mx, la + 1) if la == lb else maxi(la, lb)
			r2.meta["ench"] = merged
		if int(r2.meta["dmg"]) == 0:
			r2.meta.erase("dmg")
		if r2.meta.get("dmg", 0) == dmg and eb.is_empty():
			return []
		return [r2, 1]
	# Repair with the material.
	var m := _material_of(a.key)
	if m != "" and _is_material(m, b.key) and dmg > 0:
		var per := maxi(1, dur / 4)
		var used := mini(b.count, ceili(float(dmg) / per))
		var r3 := ItemStack.new(a.key, 1)
		r3.meta = a.meta.duplicate(true)
		var nd := maxi(0, dmg - per * used)
		if nd == 0:
			r3.meta.erase("dmg")
		else:
			r3.meta["dmg"] = nd
		return [r3, used]
	return []
