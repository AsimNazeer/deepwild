class_name Loot
extends RefCounted
## Dungeon chest loot (Phase 13). A generated chest carries a state bit
## (OverworldGen.LOOT_BIT) until someone opens it; the first opening fills
## it from this table, the same for the same chest in the same world.

## [item, min, max, weight]
const TABLE := [
	["bread", 1, 4, 10], ["apple", 1, 3, 8], ["bone", 2, 6, 10], ["silk_thread", 1, 4, 8],
	["coal", 3, 10, 10], ["iron_ingot", 1, 5, 10], ["gold_ingot", 1, 4, 6],
	["lapis", 2, 8, 6], ["glowdust", 2, 8, 6], ["diamond", 1, 2, 3], ["emerald", 1, 3, 4],
	["sungrain_seeds", 2, 6, 6], ["glass_bottle", 1, 3, 4], ["iron_pickaxe", 1, 1, 3],
	["iron_sword", 1, 1, 3], ["iron_helmet", 1, 1, 2], ["rift_striker", 1, 1, 2],
	["abyssite_scrap", 1, 1, 1], ["arrow", 4, 12, 6], ["overworld_bow", 1, 1, 3], ["ember_arrow", 2, 6, 2],
]


## Phase 22 tables: shipwrecks (supplies and a Treasure Map), ruins (old
## gear and Glowdust) and buried treasure (riches).
const SHIPWRECK := [
	["bread", 1, 4, 10], ["apple", 1, 4, 8], ["cooked_silverfin", 1, 4, 8], ["coal", 2, 8, 8],
	["iron_ingot", 1, 5, 10], ["gold_ingot", 1, 3, 5], ["emerald", 1, 4, 6], ["paper", 1, 6, 6],
	["compass", 1, 1, 3], ["boat", 1, 1, 3], ["drift_gel", 1, 3, 5], ["murk_scale", 1, 2, 3],
	["arrow", 4, 12, 5], ["white_wool", 1, 4, 4],
]
const RUIN := [
	["gold_ingot", 1, 4, 8], ["lapis", 2, 8, 8], ["glowdust", 3, 10, 10], ["emerald", 1, 3, 6],
	["saddle", 1, 1, 4], ["overworld_bow", 1, 1, 4], ["arrow", 4, 16, 8], ["iron_helmet", 1, 1, 3],
	["iron_boots", 1, 1, 3], ["bone", 2, 6, 8], ["glass_bottle", 1, 3, 4], ["glowdust_relay", 1, 2, 3],
	["treasure_map", 1, 1, 3], ["diamond", 1, 1, 2],
]
const TREASURE := [
	["emerald", 4, 10, 12], ["diamond", 1, 4, 8], ["gold_ingot", 3, 8, 10], ["iron_ingot", 4, 10, 8],
	["tide_helm", 1, 1, 3], ["swimfins", 1, 1, 3], ["saddle", 1, 1, 1], ["emerald_sword", 1, 1, 2],
	["diamond_pickaxe", 1, 1, 2], ["lapis", 4, 12, 6], ["abyssite_scrap", 1, 2, 2], ["skyshard", 1, 3, 3],
]


static func table_for(kind: int) -> Array:
	match kind:
		OverworldGen.LOOT_SHIPWRECK: return SHIPWRECK
		OverworldGen.LOOT_RUIN: return RUIN
		OverworldGen.LOOT_TREASURE: return TREASURE
	return TABLE


static func has_loot(raw: int) -> bool:
	return raw >= 0 and (raw & OverworldGen.LOOT_BIT) != 0


## Fills `chest` with 4-8 stacks chosen by `seed_v` (treasure 5-9) from the
## table for `kind`. A shipwreck chest always holds a Treasure Map.
static func fill(chest: Chest, seed_v: int, kind: int = 0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var total := 0
	var table := []
	for e in table_for(kind):
		if ItemRegistry.exists(e[0]):
			table.append(e)
			total += int(e[3])
	var n := rng.randi_range(5, 9) if kind == OverworldGen.LOOT_TREASURE else rng.randi_range(4, 8)
	if kind == OverworldGen.LOOT_SHIPWRECK and ItemRegistry.exists("treasure_map"):
		chest.set_slot(rng.randi_range(0, Chest.SIZE - 1), ItemStack.new("treasure_map", 1))
	if kind == OverworldGen.LOOT_TREASURE:
		chest.set_slot(rng.randi_range(0, Chest.SIZE - 1), ItemStack.new("emerald", rng.randi_range(6, 12)))
	for i in n:
		var r := rng.randi_range(1, total)
		for e in table:
			r -= int(e[3])
			if r <= 0:
				var st := ItemStack.new(e[0], rng.randi_range(e[1], e[2]))
				# Scatter stacks over the chest like a real stash.
				for t in 8:
					var slot := rng.randi_range(0, Chest.SIZE - 1)
					if chest.get_slot(slot) == null:
						chest.set_slot(slot, st)
						break
				break


static func seed_for(world_seed: int, pos: Vector3i) -> int:
	return hash([world_seed, pos.x, pos.y, pos.z])
