class_name ItemDef
extends RefCounted
## Description of an inventory item. Blocks register a matching item
## automatically; tools, food, armour etc. are added in Phase 4.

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
