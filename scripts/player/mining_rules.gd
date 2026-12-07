class_name MiningRules
extends RefCounted
## Break-time and harvest rules. Blocks with a min_tier only drop when broken
## with the right tool of that tier or better (stone needs a pickaxe).

static var enforce_tool_tiers := true

const HAND_FACTOR := 1.5
const WRONG_TOOL_FACTOR := 5.0


static func can_break(def: BlockDef) -> bool:
	return def.hardness >= 0.0 and def.targetable


static func can_harvest(def: BlockDef, tool: ItemDef) -> bool:
	if not enforce_tool_tiers or def.min_tier == 0:
		return true
	if tool == null or tool.tool_type != def.tool:
		return false
	# A gold pickaxe is weak, but it can dig out gold ore.
	if def.key.ends_with("gold_ore") and tool.key.begins_with("gold_"):
		return true
	return tool.tool_tier >= def.min_tier


const TIER_NAMES := {1: "any", 2: "a stone, copper or better", 3: "an iron or better", 4: "a diamond or better", 5: "an emerald"}


## What a player needs to get this block, e.g. "Iron Ore needs a stone,
## copper or better pickaxe". Empty when any tool (or a hand) will do.
static func requirement_text(def: BlockDef) -> String:
	if not enforce_tool_tiers or def.min_tier == 0 or def.tool == "":
		return ""
	if def.key.ends_with("gold_ore"):
		return "%s needs an iron, gold or better %s" % [def.display_name, def.tool]
	return "%s needs %s %s" % [def.display_name, TIER_NAMES.get(def.min_tier, "a better"), def.tool]


## Seconds needed to break `def` with `tool` (null = bare hand).
static func break_time(def: BlockDef, tool: ItemDef) -> float:
	if def.hardness < 0.0:
		return INF
	if def.hardness == 0.0:
		return 0.05
	var speed := 1.0
	if tool != null and tool.tool_type != "" and tool.tool_type == def.tool:
		speed = tool.tool_speed
	var factor := HAND_FACTOR if can_harvest(def, tool) else WRONG_TOOL_FACTOR
	return maxf(0.05, def.hardness * factor / speed)
