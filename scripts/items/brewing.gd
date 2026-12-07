class_name Brewing
extends RefCounted
## Potions. Fill a Glass Bottle at water, put up to three Water Bottles and
## one ingredient in a Brewing Stand, and brew (5 seconds). Drinking a
## potion gives its effect and the empty bottle back.

const BREW_TIME := 5.0

## Ingredient -> potion.
const RECIPES := {
	"glimmer_crystal": "potion_healing",
	"speckled_egg": "potion_regeneration",
	"skyshard": "potion_swiftness",
	"blast_spores": "potion_strength",
	"ember_quartz": "potion_fire_guard",
	"glowgill": "potion_night_sight",
	"silverfin": "potion_water_breath",
}

## Potion -> [effect, seconds (0 = instant), display name, colour].
const POTIONS := {
	"potion_healing": ["healing", 0.0, "Potion of Healing", "e8405a"],
	"potion_regeneration": ["regeneration", 45.0, "Potion of Regeneration", "e080c0"],
	"potion_swiftness": ["swiftness", 180.0, "Potion of Swiftness", "80c8f0"],
	"potion_strength": ["strength", 180.0, "Potion of Strength", "c84a2a"],
	"potion_fire_guard": ["fire_guard", 180.0, "Potion of Fire Guard", "f0a040"],
	"potion_night_sight": ["night_sight", 180.0, "Potion of Night Sight", "3a5ad8"],
	"potion_water_breath": ["water_breath", 180.0, "Potion of Water Breathing", "40a8a8"],
}

## Effect -> display name.
const EFFECT_NAMES := {
	"regeneration": "Regeneration", "swiftness": "Swiftness", "strength": "Strength",
	"fire_guard": "Fire Guard", "night_sight": "Night Sight", "water_breath": "Water Breathing",
	"slowness": "Slowness",
}


static func result(bottle: String, ingredient: String) -> String:
	if bottle != "water_bottle":
		return ""
	return String(RECIPES.get(ingredient, ""))


static func is_potion(key: String) -> bool:
	return POTIONS.has(key)


## Applies a potion to vitals. Returns true if drunk.
static func drink(key: String, vitals: Vitals) -> bool:
	if not POTIONS.has(key):
		return false
	var p: Array = POTIONS[key]
	if p[0] == "healing":
		vitals.heal(8)
	else:
		vitals.add_effect(p[0], float(p[1]))
	return true
