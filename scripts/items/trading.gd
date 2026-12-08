class_name Trading
extends RefCounted
## Villager (Wayfolk) trades. Emeralds are the coin: villagers pay them for
## everyday goods and sell useful things for them. Each trade is
## [give item, give count, get item, get count].

const PROFESSIONS := [
	{"name": "Farmer", "color": Color("5aa83a"), "trades": [
		["sungrain", 20, "emerald", 1],
		["sweetroot", 14, "emerald", 1],
		["emerald", 1, "bread", 6],
		["emerald", 1, "apple", 4],
		["emerald", 2, "cooked_boar", 6],
	]},
	{"name": "Smith", "color": Color("9aa0a8"), "trades": [
		["coal", 16, "emerald", 1],
		["iron_ingot", 6, "emerald", 1],
		["emerald", 3, "iron_pickaxe", 1],
		["emerald", 4, "iron_chestplate", 1],
		["emerald", 2, "diamond", 1],
	]},
	{"name": "Scholar", "color": Color("9a5ad8"), "trades": [
		["silk_thread", 12, "emerald", 1],
		["bone", 16, "emerald", 1],
		["emerald", 1, "lapis", 6],
		["emerald", 1, "glass_bottle", 6],
		["emerald", 3, "potion_healing", 1],
		["emerald", 4, "potion_night_sight", 1],
		["emerald", 8, "treasure_map", 1],
	]},
]


static func trades(profession: int) -> Array:
	return PROFESSIONS[clampi(profession, 0, PROFESSIONS.size() - 1)]["trades"]


static func can_trade(inv: Inventory, t: Array) -> bool:
	return inv.count_of(String(t[0])) >= int(t[1])


## Does one trade from the inventory. Returns false when the items are
## missing. What does not fit in the bag is returned in the leftover count
## for the caller to drop.
static func trade(inv: Inventory, t: Array) -> int:
	if not can_trade(inv, t):
		return -1
	inv.remove_item(String(t[0]), int(t[1]))
	return inv.add_item(String(t[2]), int(t[3]))


static func describe(t: Array) -> String:
	var a := ItemRegistry.get_item(String(t[0]))
	var b := ItemRegistry.get_item(String(t[2]))
	return "%d %s  ➜  %d %s" % [t[1], Lang.t(a.display_name) if a != null else t[0], t[3], Lang.t(b.display_name) if b != null else t[2]]
