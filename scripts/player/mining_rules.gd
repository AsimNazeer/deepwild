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
	return tool != null and tool.tool_type == def.tool and tool.tool_tier >= def.min_tier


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
