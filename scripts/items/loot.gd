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


static func has_loot(raw: int) -> bool:
	return raw >= 0 and (raw & OverworldGen.LOOT_BIT) != 0


## Fills `chest` with 4-8 stacks chosen by `seed_v`.
static func fill(chest: Chest, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var total := 0
	var table := []
	for e in TABLE:
		if ItemRegistry.exists(e[0]):
			table.append(e)
			total += int(e[3])
	var n := rng.randi_range(4, 8)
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
