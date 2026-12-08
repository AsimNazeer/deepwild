class_name ItemContent
extends RefCounted
## Phase 4 items: crafting materials, tools, armour and food.
## Every name and stat here is original to Deepwild.

## Tool materials: key, display name, tier, mining speed, durability, sword
## damage (half hearts), head colour.
## Tiers: 1 opens stone and coal, 2 copper/iron/lapis, 3 gold/diamond/
## glowdust, 4 emerald ore/obsidian/abyssal debris, 5 = emerald tools.
const TOOL_MATERIALS := [
	["wooden", "Wooden", 1, 2.0, 60, 4, "a07a48"],
	["stone", "Stone", 2, 4.0, 132, 5, "8a8a8c"],
	["copper", "Copper", 2, 5.0, 190, 5, "d0845a"],
	["iron", "Iron", 3, 6.0, 250, 6, "d8d8dc"],
	["gold", "Gold", 1, 12.0, 33, 4, "f2cf4a"],
	["diamond", "Diamond", 4, 8.0, 1561, 7, "5ee0d8"],
	["emerald", "Emerald", 5, 9.5, 2400, 8, "3ccf6a"],
	["abyssite", "Abyssite", 6, 10.5, 3200, 9, "5a4a78"],
]
const TOOL_TYPES := [["pickaxe", "Pickaxe"], ["axe", "Axe"], ["shovel", "Shovel"], ["sword", "Sword"], ["hoe", "Hoe"]]

## Armour materials: key, display name, points [head, chest, legs, feet],
## durability factor, colour, toughness per piece (extra damage blocked on top
## of the normal armour cap).
const ARMOR_MATERIALS := [
	["copper", "Copper", [1, 3, 2, 1], 10, "d0845a"],
	["iron", "Iron", [2, 6, 5, 2], 15, "d8d8dc"],
	["gold", "Gold", [2, 5, 3, 1], 7, "f2cf4a"],
	["diamond", "Diamond", [3, 8, 6, 3], 33, "5ee0d8"],
	["emerald", "Emerald", [3, 8, 6, 3], 45, "3ccf6a", 0.025],
	["abyssite", "Abyssite", [3, 8, 6, 3], 50, "5a4a78", 0.04],
]
const ARMOR_PIECES := [["helmet", "Helmet", 11], ["chestplate", "Chestplate", 16],
		["leggings", "Leggings", 15], ["boots", "Boots", 13]]

## Plain materials: key, name, icon shape, colour.
const MATERIALS := [
	["stick", "Stick", "stick", "8a6a44"],
	["coal", "Coal", "coal", "2c2c30"],
	["charcoal", "Charcoal", "coal", "4a3a30"],
	["copper_ingot", "Copper Ingot", "ingot", "d0845a"],
	["iron_ingot", "Iron Ingot", "ingot", "d8d8dc"],
	["gold_ingot", "Gold Ingot", "ingot", "f2cf4a"],
	["diamond", "Diamond", "gem", "5ee0d8"],
	["emerald", "Emerald", "gem", "3ccf6a"],
	["lapis", "Lapis", "gem", "2c4fc8"],
	["glowdust", "Glowdust", "dust", "e0403a"],
	["ember_quartz", "Ember Quartz", "gem", "f0e2d8"],
	["skyshard", "Skyshard", "gem", "a8d8ff"],
	["brick", "Brick", "brick", "b0573e"],
	["sungrain_seeds", "Sungrain Seeds", "seeds", "c8b060"],
	["sungrain", "Sungrain", "grain", "e0c050"],
	["abyssite_scrap", "Abyssite Scrap", "scrap", "4a3a5a"],
	["abyssite_ingot", "Abyssite Ingot", "ingot", "5a4a78"],
	["gloom_shard", "Gloom Shard", "gem", "7a4ac8"],
	["umbral_beacon", "Umbral Beacon", "beacon", "c070ff"],
	["builder_wand", "Builder's Wand", "wand", "40d8ff"],
	# Phase 15: exploration.
	["paper", "Paper", "paper", "f0ead6"],
	["compass", "Compass", "compass", "c8c8d0"],
	["map", "Map", "map", "e8dcb0"],
	["boat", "Wooden Boat", "boat", "a8743c"],
	# Phase 17: companions.
	["saddle", "Saddle", "saddle", "8a5430"],
	# Phase 20: the sea.
	["drift_gel", "Drift Gel", "gel", "c8b8f8"],
	["murk_scale", "Murk Scale", "scale", "3a6a64"],
	# Phase 22: treasure hunts.
	["treasure_map", "Treasure Map", "map", "d8b070"],
]

## Food: key, name, hunger points (20 = full bar), icon shape, colour.
const FOODS := [
	["apple", "Apple", 4, "apple", "d8302c"],
	["cooked_mossback", "Cooked Mossback", 8, "meat", "8a4a2a"],
	["roasted_mushroom", "Roasted Mushroom", 5, "mushroom", "a8643c"],
	["bread", "Sungrain Loaf", 5, "bread", "c88a40"],
	["cooked_woolhorn", "Cooked Woolhorn", 7, "meat", "8a4a2a"],
	["cooked_boar", "Cooked Bristleboar", 8, "meat", "9a5a32"],
	["cooked_hopkit", "Cooked Hopkit", 5, "meat", "8a5030"],
	["cooked_pebblehen", "Cooked Pebblehen", 6, "meat", "b07a40"],
	["cooked_egg", "Cooked Egg", 4, "egg", "f4f0e0"],
	["cooked_silverfin", "Cooked Silverfin", 5, "fish", "c89a6a"],
	["cooked_ember_carp", "Cooked Ember Carp", 6, "fish", "a8502a"],
	["sweetroot", "Sweetroot", 3, "root", "d8642a"],
	["roasted_sweetroot", "Roasted Sweetroot", 6, "root", "9a4a1e"],
	["roasted_tidewrack", "Roasted Tidewrack", 2, "grain", "4a5a22"],
]
## Bows (Phase 16): key, name, tier, power (arrow damage x), seconds to
## fully draw, durability, limb colour, grip colour. Emerald is strongest.
const BOWS := [
	["overworld_bow", "Overworld Bow", 1, 1.0, 1.0, 240, "9a6a38", "e8e2d0"],
	["skylands_bow", "Skylands Bow", 2, 1.3, 0.85, 420, "8cc8f0", "f4f8ff"],
	["diamond_bow", "Diamond Bow", 3, 1.6, 0.75, 700, "5ee0d8", "e0fffc"],
	["emerald_bow", "Emerald Bow", 4, 2.0, 0.6, 1100, "3ccf6a", "eaffea"],
]
## Arrows the bows shoot: key, name, tip colour, cause (what a hit does).
const ARROWS := [
	["arrow", "Arrow", "9aa0a8", "arrow"],
	["ember_arrow", "Ember Arrow", "f08a2a", "ember"],
	["frost_arrow", "Frost Arrow", "8ad8ff", "frost"],
]
## Existing creature drops that become edible.
const EDIBLE_DROPS := {"raw_mossback": 3, "rot_flesh": 2, "raw_woolhorn": 2, "raw_boar": 3, "raw_hopkit": 2, "raw_pebblehen": 2, "silverfin": 2, "ember_carp": 2}


static func register_all() -> void:
	for m in MATERIALS:
		var it := ItemDef.new()
		it.key = m[0]
		it.display_name = m[1]
		it.kind = ItemDef.Kind.MATERIAL
		it.icon_shape = m[2]
		it.icon_color = Color(m[3])
		ItemRegistry.register(it)
	for mat in TOOL_MATERIALS:
		for t in TOOL_TYPES:
			var it := ItemDef.new()
			it.key = "%s_%s" % [mat[0], t[0]]
			it.display_name = "%s %s" % [mat[1], t[1]]
			it.kind = ItemDef.Kind.TOOL
			it.max_stack = 1
			it.tool_type = t[0]
			it.tool_tier = mat[2]
			it.tool_speed = mat[3]
			it.durability = mat[4]
			var sword: int = mat[5]
			match t[0]:
				"sword":
					it.attack_damage = sword
					it.tool_speed = 1.0
				"axe":
					it.attack_damage = sword - 1
				_:
					it.attack_damage = maxi(3, sword - 2)
			it.icon_shape = t[0]
			it.icon_color = Color(mat[6])
			it.icon_color2 = Color("6e4e2c")
			ItemRegistry.register(it)
	for mat in ARMOR_MATERIALS:
		for i in ARMOR_PIECES.size():
			var piece: Array = ARMOR_PIECES[i]
			var it := ItemDef.new()
			it.key = "%s_%s" % [mat[0], piece[0]]
			it.display_name = "%s %s" % [mat[1], piece[1]]
			it.kind = ItemDef.Kind.ARMOR
			it.max_stack = 1
			it.armor_slot = i
			it.armor_points = mat[2][i]
			it.durability = int(mat[3]) * int(piece[2])
			it.icon_shape = piece[0]
			it.icon_color = Color(mat[4])
			if mat.size() > 5:
				it.armor_toughness = float(mat[5])
			ItemRegistry.register(it)
	for f in FOODS:
		var it := ItemDef.new()
		it.key = f[0]
		it.display_name = f[1]
		it.kind = ItemDef.Kind.FOOD
		it.food = f[2]
		it.icon_shape = f[3]
		it.icon_color = Color(f[4])
		ItemRegistry.register(it)
	var rod := ItemDef.new()
	rod.key = "fishing_rod"
	rod.display_name = "Fishing Rod"
	rod.kind = ItemDef.Kind.TOOL
	rod.max_stack = 1
	rod.tool_type = "rod"
	rod.durability = 64
	rod.icon_shape = "rod"
	rod.icon_color = Color("d0d0d0")
	rod.icon_color2 = Color("8a6a44")
	ItemRegistry.register(rod)
	var st := ItemDef.new()
	st.key = "rift_striker"
	st.display_name = "Rift Striker"
	st.kind = ItemDef.Kind.TOOL
	st.max_stack = 1
	st.tool_type = "striker"
	st.durability = 64
	st.icon_shape = "striker"
	st.icon_color = Color("d8d8dc")
	ItemRegistry.register(st)
	# The Hollow King's crown: a helmet that gives Night Sight while worn.
	var crown := ItemDef.new()
	crown.key = "hollow_crown"
	crown.display_name = "Hollow Crown"
	crown.kind = ItemDef.Kind.ARMOR
	crown.max_stack = 1
	crown.armor_slot = 0
	crown.armor_points = 4
	crown.armor_toughness = 0.05
	crown.durability = 1200
	crown.icon_shape = "crown"
	crown.icon_color = Color("c8a040")
	ItemRegistry.register(crown)
	# Phase 20 sea gear: the Tide Helm makes air last three times as long and
	# clears the view under water; Swimfins make you swim faster.
	for g in [["tide_helm", "Tide Helm", 0, 2, 330, "helmet", "3a6a64"], ["swimfins", "Swimfins", 3, 1, 300, "boots", "2a9a8a"]]:
		var gear := ItemDef.new()
		gear.key = g[0]
		gear.display_name = g[1]
		gear.kind = ItemDef.Kind.ARMOR
		gear.max_stack = 1
		gear.armor_slot = g[2]
		gear.armor_points = g[3]
		gear.durability = g[4]
		gear.icon_shape = g[5]
		gear.icon_color = Color(g[6])
		ItemRegistry.register(gear)
	ItemRegistry.get_item("umbral_beacon").max_stack = 1
	ItemRegistry.get_item("builder_wand").max_stack = 1
	for k in ["compass", "map", "boat", "saddle", "treasure_map"]:
		ItemRegistry.get_item(k).max_stack = 1
	for bw in BOWS:
		var bow := ItemDef.new()
		bow.key = bw[0]
		bow.display_name = bw[1]
		bow.kind = ItemDef.Kind.TOOL
		bow.max_stack = 1
		bow.tool_type = "bow"
		bow.tool_tier = bw[2]
		bow.bow_power = bw[3]
		bow.draw_time = bw[4]
		bow.durability = bw[5]
		bow.icon_shape = "bow"
		bow.icon_color = Color(bw[6])
		bow.icon_color2 = Color(bw[7])
		ItemRegistry.register(bow)
	for ar in ARROWS:
		var it: ItemDef = ItemRegistry.get_item(ar[0])
		if it == null:
			it = ItemDef.new()
			it.key = ar[0]
			it.display_name = ar[1]
			it.kind = ItemDef.Kind.MATERIAL
			ItemRegistry.register(it)
		it.icon_shape = "arrow_tip"
		it.icon_color = Color(ar[2])
	# Bottles and potions.
	for b in [["glass_bottle", "Glass Bottle", Color(0, 0, 0, 0)], ["water_bottle", "Water Bottle", Color("3a6ad8")]]:
		var bt := ItemDef.new()
		bt.key = b[0]
		bt.display_name = b[1]
		bt.kind = ItemDef.Kind.MATERIAL
		bt.max_stack = 16 if b[0] == "glass_bottle" else 1
		bt.icon_shape = "bottle"
		bt.icon_color = b[2]
		ItemRegistry.register(bt)
	for pk in Brewing.POTIONS:
		var pd: Array = Brewing.POTIONS[pk]
		var po := ItemDef.new()
		po.key = pk
		po.display_name = pd[2]
		po.kind = ItemDef.Kind.MATERIAL
		po.max_stack = 1
		po.icon_shape = "bottle"
		po.icon_color = Color(pd[3])
		ItemRegistry.register(po)
	for k in EDIBLE_DROPS:
		var it := ItemRegistry.get_item(k)
		if it != null:
			it.kind = ItemDef.Kind.FOOD
			it.food = EDIBLE_DROPS[k]
