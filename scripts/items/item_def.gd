class_name ItemDef
extends RefCounted
## Description of an inventory item. Blocks register a matching item
## automatically; tools, materials, food and armour come from ItemContent.

enum Kind { BLOCK, TOOL, MATERIAL, FOOD, ARMOR }

var key: String = ""
var display_name: String = ""
var kind: int = Kind.BLOCK
var max_stack: int = 64
## Block placed when this item is used (-1 = not placeable).
var block_id: int = -1
## Tool data (Phase 4): category, tier, mining speed multiplier, durability.
var tool_type: String = ""
var tool_tier: int = 0
var tool_speed: float = 1.0
var durability: int = 0
## Buckets: "empty", or the liquid block key they carry ("water", "lava").
var bucket: String = ""
## Flat icon colours for generated non-block item icons.
var icon_color := Color(0.7, 0.7, 0.7)
## Procedural icon style for non-block items ("bone", "arrow", "meat"...).
var icon_shape: String = ""
## Melee damage in half hearts when hitting with this item (0 = hand).
var attack_damage: int = 0
## Food: hunger points restored (20 = full bar). 0 = not edible.
var food: int = 0
## Armour: slot 0 head, 1 chest, 2 legs, 3 feet (-1 = not armour) and the
## defence points it gives (each point blocks 4% of damage).
var armor_slot: int = -1
var armor_points: int = 0
## Extra fraction of damage blocked per piece, above the normal armour cap.
var armor_toughness: float = 0.0
## Bows (Phase 16): arrow damage multiplier and seconds for a full draw.
var bow_power: float = 0.0
var draw_time: float = 1.0
## Second icon colour (tool heads use icon_color, handles this one).
var icon_color2 := Color(0.45, 0.32, 0.18)


func is_tool() -> bool:
	return tool_type != ""


func is_food() -> bool:
	return food > 0


func is_armor() -> bool:
	return armor_slot >= 0
