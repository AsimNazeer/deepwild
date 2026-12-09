class_name Recipes
extends RefCounted
## Crafting, smelting and fuel data.
##
## Shaped recipes use rows of characters; each character maps to an
## ingredient: an item key, or a tag such as "#planks". A space is an empty
## cell. Recipes also match mirrored left-to-right. Anything wider or taller
## than 2 needs the Crafting Table (3x3); the inventory has a 2x2 grid.

class Recipe:
	var id: String = ""
	var pattern: PackedStringArray = PackedStringArray()
	var key: Dictionary = {}
	## Shapeless ingredients (pattern empty).
	var shapeless: Array = []
	var output: String = ""
	var count: int = 1

	func width() -> int:
		var w := 0
		for row in pattern:
			w = maxi(w, row.length())
		return w if not pattern.is_empty() else 0

	func height() -> int:
		return pattern.size()

	func needs_table() -> bool:
		if pattern.is_empty():
			return shapeless.size() > 4
		return width() > 2 or height() > 2

	## Ingredient spec -> how many are used per craft.
	func requirements() -> Dictionary:
		var out := {}
		if pattern.is_empty():
			for ing in shapeless:
				out[ing] = int(out.get(ing, 0)) + 1
			return out
		for row in pattern:
			for ch in row:
				if ch != " ":
					var ing: String = key[ch]
					out[ing] = int(out.get(ing, 0)) + 1
		return out


const WOODS := ["oak", "birch", "spruce", "jungle", "acacia", "dark_oak", "cherry", "mangrove"]
const TAGS := {
	"#cobble": ["cobblestone", "mossy_cobblestone"],
	"#wool": ["white_wool", "red_wool", "blue_wool", "yellow_wool"],
}

static var recipes: Array[Recipe] = []
static var smelting: Dictionary = {}
static var fuel: Dictionary = {}
static var _tags: Dictionary = {}
static var initialized := false


static func init() -> void:
	if initialized:
		return
	ItemRegistry.init()
	recipes.clear()
	_tags = TAGS.duplicate(true)
	var planks: Array = []
	var logs: Array = []
	for w in WOODS:
		planks.append("%s_planks" % w)
		logs.append("%s_log" % w)
		shapeless_recipe("%s_planks" % w, 4, ["%s_log" % w])
	logs.append("skywood_log")
	shapeless_recipe("birch_planks", 4, ["skywood_log"])
	_tags["#planks"] = planks
	_tags["#logs"] = logs

	shaped("stick", 4, ["P", "P"], {"P": "#planks"})
	shaped("workbench", 1, ["PP", "PP"], {"P": "#planks"})
	shaped("furnace", 1, ["CCC", "C C", "CCC"], {"C": "#cobble"})
	shaped("chest", 1, ["PPP", "P P", "PPP"], {"P": "#planks"})
	shapeless_recipe("rift_striker", 1, ["iron_ingot", "coal"])
	shaped("torch", 4, ["C", "S"], {"C": "coal", "S": "stick"})
	shaped("torch", 4, ["C", "S"], {"C": "charcoal", "S": "stick"})
	shaped("bucket", 1, ["I I", " I "], {"I": "iron_ingot"})
	# Building blocks.
	shaped("stone_bricks", 4, ["SS", "SS"], {"S": "stone"})
	shaped("bricks", 1, ["BB", "BB"], {"B": "brick"})
	shaped("sandstone", 1, ["SS", "SS"], {"S": "sand"})
	shaped("red_sandstone", 1, ["SS", "SS"], {"S": "red_sand"})
	shaped("glowstone_lamp", 1, ["GG", "GG"], {"G": "glowdust"})
	shaped("white_wool", 1, ["TT", "TT"], {"T": "silk_thread"})
	shapeless_recipe("mossy_cobblestone", 1, ["cobblestone", "moss_block"])
	shaped("dark_bricks", 4, ["BB", "BB"], {"B": "basalt"})
	shaped("bread", 1, ["GGG"], {"G": "sungrain"})
	# Exploration (Phase 15).
	shaped("paper", 3, ["BBB"], {"B": "bamboo"})
	shaped("compass", 1, [" I ", "IGI", " I "], {"I": "iron_ingot", "G": "glowdust"})
	shaped("map", 1, ["PPP", "PCP", "PPP"], {"P": "paper", "C": "compass"})
	shaped("boat", 1, ["P P", "PPP"], {"P": "#planks"})
	shaped("saddle", 1, ["WWW", "WIW", "I I"], {"W": "#wool", "I": "iron_ingot"})
	# Phase 20: the sea.
	shaped("tide_helm", 1, ["SSS", "SGS"], {"S": "murk_scale", "G": "glass"})
	shaped("swimfins", 1, ["S S", "D D"], {"S": "murk_scale", "D": "drift_gel"})
	shaped("driftlamp", 1, [" D ", "DGD", " D "], {"D": "drift_gel", "G": "glass"})
	# Phase 23: sunken temples.
	shaped("tidestone_bricks", 4, ["TT", "TT"], {"T": "tidestone"})
	shaped("tide_lantern", 1, [" B ", "BPB", " B "], {"B": "tidestone_bricks", "P": "glowpolyp"})
	# Phase 22: a Treasure Map can also be drawn from a Map and an Emerald.
	shapeless_recipe("treasure_map", 1, ["map", "emerald", "compass"])
	# Phase 21: more circuit parts.
	shaped("glowdust_relay", 1, ["GSG", "TTT"], {"G": "glowdust", "S": "stick", "T": "stone"})
	shaped("glowdust_inverter", 1, ["SGS", "TTT"], {"G": "glowdust", "S": "stick", "T": "stone"})
	shapeless_recipe("clinging_pusher", 1, ["pusher", "drift_gel"])
	# Phase 18: Glowdust circuits.
	shaped("lever", 1, ["S", "C"], {"S": "stick", "C": "#cobble"})
	shaped("stone_button", 1, ["T"], {"T": "stone"})
	shaped("stone_plate", 1, ["TT"], {"T": "stone"})
	shaped("glowdust_block", 1, ["GGG", "GGG", "GGG"], {"G": "glowdust"})
	shapeless_recipe("glowdust", 9, ["glowdust_block"])
	shaped("signal_lamp", 1, [" G ", "GXG", " G "], {"G": "glowdust", "X": "glass"})
	shaped("pusher", 1, ["PPP", "CIC", "CGC"], {"P": "#planks", "C": "#cobble", "I": "iron_ingot", "G": "glowdust"})
	# Bows and arrows (Phase 16). Each better bow is made from the one before.
	shaped("overworld_bow", 1, [" ST", "S T", " ST"], {"S": "stick", "T": "silk_thread"})
	shaped("skylands_bow", 1, [" X ", "XBX", " X "], {"X": "skyshard", "B": "overworld_bow"})
	shaped("diamond_bow", 1, [" X ", "XBX", " X "], {"X": "diamond", "B": "skylands_bow"})
	shaped("emerald_bow", 1, [" X ", "XBX", " X "], {"X": "emerald", "B": "diamond_bow"})
	shaped("arrow", 4, ["C", "S", "F"], {"C": "cobblestone", "S": "stick", "F": "feather"})
	shaped("ember_arrow", 8, ["AAA", "AEA", "AAA"], {"A": "arrow", "E": "ember_quartz"})
	shaped("frost_arrow", 8, ["AAA", "AIA", "AAA"], {"A": "arrow", "I": "ice"})
	# Building shapes.
	for w in WOODS:
		var pk := "%s_planks" % w
		shaped("%s_stairs" % w, 4, ["P  ", "PP ", "PPP"], {"P": pk})
		shaped("%s_slab" % w, 6, ["PPP"], {"P": pk})
		shaped("%s_fence" % w, 3, ["PSP", "PSP"], {"P": pk, "S": "stick"})
		shaped("%s_door" % w, 3, ["PP", "PP", "PP"], {"P": pk})
	for st in ["cobblestone", "stone", "stone_bricks", "bricks", "sandstone", "dark_bricks", "mossy_cobblestone"]:
		shaped("%s_stairs" % st, 4, ["P  ", "PP ", "PPP"], {"P": st})
		shaped("%s_slab" % st, 6, ["PPP"], {"P": st})
	shaped("bed", 1, ["WWW", "PPP"], {"W": "#wool", "P": "#planks"})
	shaped("fishing_rod", 1, ["  S", " ST", "S T"], {"S": "stick", "T": "silk_thread"})
	shapeless_recipe("sungrain_seeds", 1, ["sungrain"])
	# Phase 9: stations, bottles and Abyssite.
	shaped("anvil", 1, ["III", " I ", "III"], {"I": "iron_ingot"})
	shaped("enchanting_table", 1, [" L ", "DOD", "OOO"], {"L": "lapis", "D": "diamond", "O": "obsidian"})
	shaped("brewing_stand", 1, [" Q ", "CCC"], {"Q": "ember_quartz", "C": "#cobble"})
	shaped("glass_bottle", 3, ["G G", " G "], {"G": "glass"})
	shaped("umbral_beacon", 1, ["SOS", "OLO", "SOS"], {"S": "gloom_shard", "O": "obsidian", "L": "glowstone_lamp"})
	shapeless_recipe("abyssite_ingot", 1, ["abyssite_scrap", "abyssite_scrap", "abyssite_scrap", "abyssite_scrap",
			"gold_ingot", "gold_ingot", "gold_ingot", "gold_ingot"])
	shaped("ember_lantern", 1, [" Q ", "QGQ", " Q "], {"Q": "ember_quartz", "G": "glowdust"})
	# Tools.
	var mats := {"wooden": "#planks", "stone": "#cobble", "copper": "copper_ingot", "iron": "iron_ingot",
			"gold": "gold_ingot", "diamond": "diamond", "emerald": "emerald"}
	for m in mats:
		var M: String = mats[m]
		shaped("%s_pickaxe" % m, 1, ["MMM", " S ", " S "], {"M": M, "S": "stick"})
		shaped("%s_axe" % m, 1, ["MM", "MS", " S"], {"M": M, "S": "stick"})
		shaped("%s_shovel" % m, 1, ["M", "S", "S"], {"M": M, "S": "stick"})
		shaped("%s_sword" % m, 1, ["M", "M", "S"], {"M": M, "S": "stick"})
		shaped("%s_hoe" % m, 1, ["MM", " S", " S"], {"M": M, "S": "stick"})
	# Armour.
	for m in ["copper", "iron", "gold", "diamond", "emerald"]:
		var M2: String = mats[m]
		shaped("%s_helmet" % m, 1, ["MMM", "M M"], {"M": M2})
		shaped("%s_chestplate" % m, 1, ["M M", "MMM", "MMM"], {"M": M2})
		shaped("%s_leggings" % m, 1, ["MMM", "M M", "M M"], {"M": M2})
		shaped("%s_boots" % m, 1, ["M M", "M M"], {"M": M2})

	smelting = {
		"iron_ore": "iron_ingot", "deep_iron_ore": "iron_ingot",
		"gold_ore": "gold_ingot", "deep_gold_ore": "gold_ingot",
		"copper_ore": "copper_ingot",
		"sand": "glass", "red_sand": "glass",
		"cobblestone": "stone",
		"clay": "brick",
		"raw_mossback": "cooked_mossback",
		"red_mushroom": "roasted_mushroom", "brown_mushroom": "roasted_mushroom",
		"sweetroot": "roasted_sweetroot",
		"raw_woolhorn": "cooked_woolhorn", "raw_boar": "cooked_boar", "raw_hopkit": "cooked_hopkit",
		"raw_pebblehen": "cooked_pebblehen", "speckled_egg": "cooked_egg",
		"silverfin": "cooked_silverfin", "ember_carp": "cooked_ember_carp",
		"abyssal_debris": "abyssite_scrap",
		"tidewrack": "roasted_tidewrack",
	}
	for l in logs:
		smelting[l] = "charcoal"
	for k in smelting.keys():
		if smelting[k] == "" or not ItemRegistry.exists(smelting[k]) or not ItemRegistry.exists(k):
			smelting.erase(k)

	fuel = {"coal": 80.0, "charcoal": 80.0, "stick": 5.0, "workbench": 15.0, "chest": 15.0, "lava_bucket": 1000.0,
			"bamboo": 2.5, "dead_bush": 2.5}
	for p in planks:
		fuel[p] = 15.0
	for l in logs:
		fuel[l] = 15.0
	for t in ["pickaxe", "axe", "shovel", "sword", "hoe"]:
		fuel["wooden_%s" % t] = 10.0
	for w in WOODS:
		for part in ["stairs", "slab", "fence", "door"]:
			fuel["%s_%s" % [w, part]] = 7.5 if part == "slab" else 15.0
	initialized = true


static func shaped(output: String, count: int, pattern: Array, key: Dictionary) -> void:
	if not ItemRegistry.exists(output):
		return
	var r := Recipe.new()
	r.output = output
	r.count = count
	r.pattern = PackedStringArray(pattern)
	r.key = key
	r.id = "%s#%d" % [output, recipes.size()]
	recipes.append(r)


static func shapeless_recipe(output: String, count: int, ingredients: Array) -> void:
	if not ItemRegistry.exists(output):
		return
	for ing in ingredients:
		if not String(ing).begins_with("#") and not ItemRegistry.exists(ing):
			return
	var r := Recipe.new()
	r.output = output
	r.count = count
	r.shapeless = ingredients
	r.id = "%s#%d" % [output, recipes.size()]
	recipes.append(r)


## True if item `key` satisfies ingredient `ing` (item key or #tag).
static func matches(ing: String, key: String) -> bool:
	if key == "":
		return false
	if ing.begins_with("#"):
		return key in _tags.get(ing, [])
	return ing == key


## Items an ingredient can be (for display).
## Every item key in a tag such as "#planks".
static func tag_items(tag: String) -> Array:
	init()
	return _tags.get(tag, [])


static func options(ing: String) -> Array:
	if ing.begins_with("#"):
		return _tags.get(ing, [])
	return [ing]


## Finds the recipe for a square crafting grid of item keys ("" = empty),
## `size` cells wide. Returns null when nothing matches.
static func find(grid: Array, size: int) -> Recipe:
	init()
	var minx := size
	var miny := size
	var maxx := -1
	var maxy := -1
	var items: Array = []
	for y in size:
		for x in size:
			var k: String = grid[y * size + x]
			if k != "":
				minx = mini(minx, x)
				miny = mini(miny, y)
				maxx = maxi(maxx, x)
				maxy = maxi(maxy, y)
				items.append(k)
	if maxx < 0:
		return null
	var w := maxx - minx + 1
	var h := maxy - miny + 1
	for r in recipes:
		if r.pattern.is_empty():
			if _shapeless_ok(r, items):
				return r
			continue
		if r.width() != w or r.height() != h:
			continue
		for mirror in [false, true]:
			var ok := true
			for y in h:
				var row: String = r.pattern[y]
				for x in w:
					var px := (w - 1 - x) if mirror else x
					var ch := row[px] if px < row.length() else " "
					var k: String = grid[(miny + y) * size + minx + x]
					if ch == " ":
						if k != "":
							ok = false
					elif not matches(r.key[ch], k):
						ok = false
					if not ok:
						break
				if not ok:
					break
			if ok:
				return r
	return null


static func _shapeless_ok(r: Recipe, items: Array) -> bool:
	if items.size() != r.shapeless.size():
		return false
	var left := items.duplicate()
	for ing in r.shapeless:
		var found := -1
		for i in left.size():
			if matches(ing, left[i]):
				found = i
				break
		if found < 0:
			return false
		left.remove_at(found)
	return true


## How many of each ingredient spec the inventory can supply (by item).
## Returns the item keys to take for one craft, or [] if not possible.
static func plan_from_inventory(r: Recipe, inv: Inventory) -> Array:
	var counts := {}
	for s in inv.slots:
		if s != null:
			counts[s.key] = int(counts.get(s.key, 0)) + s.count
	var take: Array = []
	var req := r.requirements()
	for ing in req:
		var need: int = req[ing]
		for k in options(ing):
			var have: int = counts.get(k, 0)
			var n := mini(have, need)
			if n > 0:
				counts[k] = have - n
				need -= n
				for i in n:
					take.append(k)
			if need == 0:
				break
		if need > 0:
			return []
	return take


## Crafts one batch of `r` straight from the inventory (the recipe list).
## Returns true on success.
static func craft_from_inventory(r: Recipe, inv: Inventory, has_table: bool) -> bool:
	if r.needs_table() and not has_table:
		return false
	var take := plan_from_inventory(r, inv)
	if take.is_empty():
		return false
	# Room check: the output must fit after the ingredients are removed.
	for k in take:
		_remove_one(inv, k)
	var left := inv.add_item(r.output, r.count)
	if left > 0:
		# Roll back.
		inv.remove_item(r.output, r.count - left)
		for k in take:
			inv.add_item(k, 1)
		return false
	return true


static func _remove_one(inv: Inventory, key: String) -> void:
	for i in Inventory.SIZE:
		var s := inv.get_slot(i)
		if s != null and s.key == key:
			inv.remove_from_slot(i, 1)
			return


## Recipes that can be made right now (for the recipe list).
static func available(inv: Inventory, has_table: bool) -> Array[Recipe]:
	init()
	var out: Array[Recipe] = []
	for r in recipes:
		if r.needs_table() and not has_table:
			continue
		if not plan_from_inventory(r, inv).is_empty():
			out.append(r)
	return out


static func fuel_time(key: String) -> float:
	init()
	return float(fuel.get(key, 0.0))


static func smelt_result(key: String) -> String:
	init()
	return String(smelting.get(key, ""))
