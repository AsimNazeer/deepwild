class_name MobRegistry
extends RefCounted
## Definitions of every creature. All designs are original to Deepwild.
##
## Behaviours:
##   "melee"   walks up to the target and strikes
##   "ranged"  keeps its distance and fires arrows
##   "fuse"    creeps close, swells up and explodes
##   "leaper"  fast wall-climbing crawler that pounces
##   "passive" wanders, flees when hurt

class MobDef:
	var key := ""
	var display_name := ""
	var behaviour := "melee"
	var hostile := true
	var max_health := 20
	var walk_speed := 1.6
	var chase_speed := 2.6
	var damage := 3
	var attack_range := 1.5
	var attack_cooldown := 1.0
	var follow_range := 18.0
	var half_width := 0.3
	var height := 1.9
	var eye_height := 1.65
	var burns_in_sun := false
	## Only hostile at night / in the dark (otherwise neutral until hit).
	var day_neutral := false
	var climbs := false
	## [item_key, min, max]
	var drops: Array = []
	## Spawn: "surface_night", "dark", "surface_day_grass"
	var spawn_rules: PackedStringArray = PackedStringArray()
	var spawn_weight := 10
	var group_size := Vector2i(1, 1)
	## Model parts: see MobModel.
	var parts: Array = []
	## Animals: foods that tempt them and start breeding.
	var food: PackedStringArray = PackedStringArray()
	## Animals: item laid now and then (eggs), "" for none.
	var lays := ""
	## Skittish animals run from nearby players who are not holding food.
	var skittish := false
	## Lava and fire do not hurt it (Emberdeep creatures).
	var fire_immune := false
	## Ranged creatures: "arrow", "ember", "frost" or "shadow".
	var projectile := "arrow"
	## Villagers: trade on right-click, never despawn.
	var trader := false
	## The Hollow Reach boss: a health bar on screen, special attacks.
	var boss := false
	## Size multiplier of the model (boss).
	var model_scale := 1.0
	## Companions (Phase 17): a pet follows and defends its owner; a mount
	## can be saddled and ridden. Both are tamed with tame_item (a chance
	## each time) and healed with heal_foods once tamed.
	var pet := false
	var rideable := false
	var tame_item := ""
	var tame_chance := 0.34
	var heal_foods: PackedStringArray = PackedStringArray()
	## Riding speed (blocks/s) and jump speed of a mount.
	var ride_speed := 9.0
	var ride_jump := 9.6
	## Sea creatures (Phase 20): live in water, swim in any direction,
	## choke and flop on land.
	var aquatic := false


static var defs: Dictionary = {}
static var initialized := false


static func init() -> void:
	if initialized:
		return
	_register_all()
	initialized = true


static func get_def(key: String) -> MobDef:
	init()
	return defs.get(key)


static func keys() -> PackedStringArray:
	init()
	return PackedStringArray(defs.keys())


static func _animal(key: String, name: String, hp: int, hw: float, h: float, drops: Array, food: Array, weight: int, group: Vector2i) -> MobDef:
	var d := MobDef.new()
	d.key = key
	d.display_name = name
	d.behaviour = "passive"
	d.hostile = false
	d.max_health = hp
	d.walk_speed = 1.0
	d.chase_speed = 3.0
	d.damage = 0
	d.half_width = hw
	d.height = h
	d.eye_height = h * 0.85
	d.drops = drops
	d.food = PackedStringArray(food)
	d.spawn_rules = PackedStringArray(["surface_day_grass"])
	d.spawn_weight = weight
	d.group_size = group
	return d


static func _quad_legs(leg: Vector3, dx: float, dz: float, col: Color) -> Array:
	var half := leg.y * 0.5
	return [
		["leg_fl", leg, Vector3(-dx, half, -dz), col, Vector3(0, half, 0), "leg_l"],
		["leg_fr", leg, Vector3(dx, half, -dz), col, Vector3(0, half, 0), "leg_r"],
		["leg_bl", leg, Vector3(-dx, half, dz), col, Vector3(0, half, 0), "leg_r"],
		["leg_br", leg, Vector3(dx, half, dz), col, Vector3(0, half, 0), "leg_l"],
	]


static func _register_animals() -> void:
	# --- Woolhorn: a stocky cream-fleeced grazer with curled bronze horns.
	var d := _animal("woolhorn", "Woolhorn", 8, 0.42, 1.25, [["white_wool", 1, 2], ["raw_woolhorn", 1, 2]],
			["sungrain"], 8, Vector2i(2, 4))
	var fleece := Color("e8e0cc")
	var face := Color("4a3a32")
	d.parts = _quad_legs(Vector3(0.18, 0.5, 0.18), 0.2, 0.32, face) + [
		["body", Vector3(0.72, 0.62, 1.0), Vector3(0, 0.82, 0), fleece, Vector3.ZERO, "body"],
		["head", Vector3(0.36, 0.38, 0.42), Vector3(0, 1.0, -0.66), face, Vector3(0, 0, 0.2), "head"],
		["horn_l", Vector3(0.12, 0.22, 0.22), Vector3(-0.22, 1.12, -0.62), Color("b08a4a"), Vector3.ZERO, "head_fixed"],
		["horn_r", Vector3(0.12, 0.22, 0.22), Vector3(0.22, 1.12, -0.62), Color("b08a4a"), Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.06, 0.06, 0.02), Vector3(-0.11, 1.06, -0.875), Color("e8d040"), Vector3.ZERO, "eye_dark"],
		["eye_r", Vector3(0.06, 0.06, 0.02), Vector3(0.11, 1.06, -0.875), Color("e8d040"), Vector3.ZERO, "eye_dark"],
	]
	_add(d)
	# --- Bristleboar: a round russet forager with a pale bristle ridge and tusks.
	d = _animal("bristleboar", "Bristleboar", 10, 0.42, 0.95, [["raw_boar", 1, 3]], ["sweetroot"], 8, Vector2i(2, 3))
	var hide := Color("a0583a")
	d.parts = _quad_legs(Vector3(0.18, 0.32, 0.18), 0.22, 0.32, hide.darkened(0.3)) + [
		["body", Vector3(0.7, 0.55, 0.95), Vector3(0, 0.58, 0), hide, Vector3.ZERO, "body"],
		["ridge", Vector3(0.16, 0.12, 0.8), Vector3(0, 0.91, 0.02), Color("e0d0b0"), Vector3.ZERO, "fixed"],
		["head", Vector3(0.46, 0.42, 0.36), Vector3(0, 0.66, -0.6), hide.lightened(0.08), Vector3(0, 0, 0.15), "head"],
		["snout", Vector3(0.26, 0.2, 0.1), Vector3(0, 0.6, -0.82), Color("d89a88"), Vector3.ZERO, "head_fixed"],
		["tusk_l", Vector3(0.05, 0.14, 0.05), Vector3(-0.15, 0.56, -0.8), Color("f4f0e0"), Vector3.ZERO, "head_fixed"],
		["tusk_r", Vector3(0.05, 0.14, 0.05), Vector3(0.15, 0.56, -0.8), Color("f4f0e0"), Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.06, 0.06, 0.02), Vector3(-0.13, 0.76, -0.785), Color("1a1410"), Vector3.ZERO, "eye_dark"],
		["eye_r", Vector3(0.06, 0.06, 0.02), Vector3(0.13, 0.76, -0.785), Color("1a1410"), Vector3.ZERO, "eye_dark"],
	]
	_add(d)
	# --- Hopkit: a small quick long-eared hopper with a white tail tuft; shy.
	d = _animal("hopkit", "Hopkit", 4, 0.22, 0.55, [["raw_hopkit", 0, 1]], ["sweetroot"], 6, Vector2i(1, 3))
	d.walk_speed = 1.6
	d.chase_speed = 5.0
	d.skittish = true
	var furh := Color("9a8a70")
	d.parts = _quad_legs(Vector3(0.1, 0.16, 0.12), 0.1, 0.14, furh.darkened(0.2)) + [
		["body", Vector3(0.32, 0.28, 0.44), Vector3(0, 0.28, 0), furh, Vector3.ZERO, "body"],
		["tail", Vector3(0.12, 0.12, 0.08), Vector3(0, 0.34, 0.25), Color("f4f0e8"), Vector3.ZERO, "fixed"],
		["head", Vector3(0.24, 0.22, 0.24), Vector3(0, 0.44, -0.24), furh.lightened(0.08), Vector3(0, -0.05, 0.1), "head"],
		["ear_l", Vector3(0.06, 0.26, 0.04), Vector3(-0.06, 0.67, -0.22), furh, Vector3.ZERO, "head_fixed"],
		["ear_r", Vector3(0.06, 0.26, 0.04), Vector3(0.06, 0.67, -0.22), furh, Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.04, 0.04, 0.02), Vector3(-0.08, 0.48, -0.365), Color("1a1410"), Vector3.ZERO, "eye_dark"],
		["eye_r", Vector3(0.04, 0.04, 0.02), Vector3(0.08, 0.48, -0.365), Color("1a1410"), Vector3.ZERO, "eye_dark"],
	]
	_add(d)
	# --- Pebblehen: a plump grey-speckled ground bird with a teal crest; lays eggs.
	d = _animal("pebblehen", "Pebblehen", 4, 0.22, 0.7, [["feather", 0, 2], ["raw_pebblehen", 1, 1]],
			["sungrain_seeds"], 8, Vector2i(2, 4))
	d.lays = "speckled_egg"
	var plume := Color("9aa0a4")
	d.parts = [
		["leg_l", Vector3(0.05, 0.22, 0.05), Vector3(-0.08, 0.11, 0), Color("e0a030"), Vector3(0, 0.11, 0), "leg_l"],
		["leg_r", Vector3(0.05, 0.22, 0.05), Vector3(0.08, 0.11, 0), Color("e0a030"), Vector3(0, 0.11, 0), "leg_r"],
		["body", Vector3(0.34, 0.3, 0.46), Vector3(0, 0.36, 0.02), plume, Vector3.ZERO, "body"],
		["wing_l", Vector3(0.04, 0.2, 0.32), Vector3(-0.19, 0.38, 0.04), plume.darkened(0.2), Vector3.ZERO, "fixed"],
		["wing_r", Vector3(0.04, 0.2, 0.32), Vector3(0.19, 0.38, 0.04), plume.darkened(0.2), Vector3.ZERO, "fixed"],
		["head", Vector3(0.2, 0.22, 0.2), Vector3(0, 0.6, -0.2), plume.lightened(0.15), Vector3(0, -0.08, 0.05), "head"],
		["beak", Vector3(0.08, 0.06, 0.1), Vector3(0, 0.58, -0.34), Color("e0a030"), Vector3.ZERO, "head_fixed"],
		["crest", Vector3(0.05, 0.12, 0.14), Vector3(0, 0.76, -0.2), Color("3aa8a0"), Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.03, 0.04, 0.02), Vector3(-0.101, 0.64, -0.26), Color("1a1410"), Vector3.ZERO, "eye_dark"],
		["eye_r", Vector3(0.03, 0.04, 0.02), Vector3(0.101, 0.64, -0.26), Color("1a1410"), Vector3.ZERO, "eye_dark"],
	]
	_add(d)


## Phase 17 companions.
static func _register_companions() -> void:
	# --- Duskpaw: a lean slate-blue hunter with amber eyes, dark-tipped ears
	# and a violet tail tip. Wild ones keep their distance; a bone may win
	# one over. Tamed, it follows you, sits when told and bites what you fight.
	var d := _animal("duskpaw", "Duskpaw", 16, 0.28, 0.85, [], [], 3, Vector2i(1, 2))
	d.pet = true
	d.tame_item = "bone"
	d.heal_foods = PackedStringArray(["raw_mossback", "raw_woolhorn", "raw_boar", "raw_hopkit", "raw_pebblehen",
			"cooked_mossback", "cooked_woolhorn", "cooked_boar", "cooked_hopkit", "cooked_pebblehen", "rot_flesh"])
	d.walk_speed = 1.4
	d.chase_speed = 5.2
	d.damage = 4
	d.attack_range = 1.4
	d.attack_cooldown = 0.8
	var fur := Color("56627a")
	var dark := Color("2e3444")
	d.parts = _quad_legs(Vector3(0.1, 0.34, 0.1), 0.11, 0.22, dark) + [
		["body", Vector3(0.32, 0.3, 0.66), Vector3(0, 0.5, 0), fur, Vector3.ZERO, "body"],
		["belly", Vector3(0.26, 0.06, 0.5), Vector3(0, 0.34, 0), Color("a8b0c0"), Vector3.ZERO, "fixed"],
		["head", Vector3(0.3, 0.28, 0.3), Vector3(0, 0.68, -0.42), fur.lightened(0.06), Vector3(0, 0, 0.12), "head"],
		["snout", Vector3(0.14, 0.12, 0.16), Vector3(0, 0.62, -0.63), Color("a8b0c0"), Vector3.ZERO, "head_fixed"],
		["nose", Vector3(0.06, 0.05, 0.02), Vector3(0, 0.67, -0.72), Color("1a1820"), Vector3.ZERO, "head_fixed"],
		["ear_l", Vector3(0.08, 0.14, 0.06), Vector3(-0.09, 0.89, -0.4), dark, Vector3.ZERO, "head_fixed"],
		["ear_r", Vector3(0.08, 0.14, 0.06), Vector3(0.09, 0.89, -0.4), dark, Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.05, 0.05, 0.02), Vector3(-0.08, 0.72, -0.571), Color("f0a830"), Vector3.ZERO, "eye"],
		["eye_r", Vector3(0.05, 0.05, 0.02), Vector3(0.08, 0.72, -0.571), Color("f0a830"), Vector3.ZERO, "eye"],
		["tail", Vector3(0.1, 0.1, 0.4), Vector3(0, 0.6, 0.5), fur, Vector3.ZERO, "fixed"],
		["tail_tip", Vector3(0.11, 0.11, 0.12), Vector3(0, 0.6, 0.74), Color("8a5ad0"), Vector3.ZERO, "fixed"],
		["collar", Vector3(0.34, 0.08, 0.16), Vector3(0, 0.58, -0.3), Color("d83a3a"), Vector3.ZERO, "collar"],
		["tag", Vector3(0.06, 0.07, 0.02), Vector3(0, 0.51, -0.39), Color("f2cf4a"), Vector3.ZERO, "collar"],
	]
	_add(d)
	# --- Galloper: a tall, sand-coloured grassland strider with a dark
	# stripy back and a short bristle mane. Win it over with apples, put a
	# Saddle on it and ride it at a gallop.
	d = _animal("galloper", "Galloper", 24, 0.5, 1.6, [], ["sungrain"], 4, Vector2i(1, 3))
	d.rideable = true
	d.tame_item = "apple"
	d.heal_foods = PackedStringArray(["apple", "sungrain", "bread"])
	d.walk_speed = 1.3
	d.chase_speed = 6.0
	var coat := Color("a8804e")
	var mane := Color("4a3426")
	d.parts = _quad_legs(Vector3(0.16, 0.8, 0.16), 0.2, 0.42, coat.darkened(0.25)) + [
		["body", Vector3(0.6, 0.55, 1.2), Vector3(0, 1.06, 0), coat, Vector3.ZERO, "body"],
		["stripe_a", Vector3(0.62, 0.12, 0.1), Vector3(0, 1.28, 0.1), mane, Vector3.ZERO, "fixed"],
		["stripe_b", Vector3(0.62, 0.12, 0.1), Vector3(0, 1.28, 0.38), mane, Vector3.ZERO, "fixed"],
		["neck", Vector3(0.28, 0.62, 0.3), Vector3(0, 1.45, -0.56), coat, Vector3.ZERO, "fixed"],
		["mane", Vector3(0.1, 0.56, 0.14), Vector3(0, 1.52, -0.46), mane, Vector3.ZERO, "fixed"],
		["head", Vector3(0.3, 0.32, 0.56), Vector3(0, 1.74, -0.82), coat.lightened(0.05), Vector3(0, -0.04, 0.22), "head"],
		["muzzle", Vector3(0.24, 0.2, 0.12), Vector3(0, 1.66, -1.12), Color("6a5040"), Vector3.ZERO, "head_fixed"],
		["ear_l", Vector3(0.07, 0.16, 0.06), Vector3(-0.1, 1.97, -0.66), mane, Vector3.ZERO, "head_fixed"],
		["ear_r", Vector3(0.07, 0.16, 0.06), Vector3(0.1, 1.97, -0.66), mane, Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.02, 0.06, 0.06), Vector3(-0.151, 1.8, -0.86), Color("1a1410"), Vector3.ZERO, "eye_dark"],
		["eye_r", Vector3(0.02, 0.06, 0.06), Vector3(0.151, 1.8, -0.86), Color("1a1410"), Vector3.ZERO, "eye_dark"],
		["tail", Vector3(0.1, 0.55, 0.1), Vector3(0, 1.0, 0.64), mane, Vector3.ZERO, "fixed"],
		["saddle", Vector3(0.64, 0.1, 0.46), Vector3(0, 1.37, -0.08), Color("7a4a26"), Vector3.ZERO, "saddle"],
		["saddle_back", Vector3(0.5, 0.12, 0.08), Vector3(0, 1.45, 0.13), Color("5a3418"), Vector3.ZERO, "saddle"],
		["stirrup_l", Vector3(0.04, 0.3, 0.08), Vector3(-0.33, 1.2, -0.08), Color("c8c8d0"), Vector3.ZERO, "saddle"],
		["stirrup_r", Vector3(0.04, 0.3, 0.08), Vector3(0.33, 1.2, -0.08), Color("c8c8d0"), Vector3.ZERO, "saddle"],
	]
	_add(d)


## Phase 20: sea creatures. Behaviours "swim" (fish: wander in schools,
## dart away when hurt), "drift" (Driftbell: drifts, stings what touches
## it) and "swim_hunter" (Murkfang: hunts swimmers in deep water).
static func _register_sea() -> void:
	# --- Silverfin: a small silver-blue fish with a teal tail, in schools.
	var d := MobDef.new()
	d.key = "silverfin"
	d.display_name = "Silverfin"
	d.behaviour = "swim"
	d.hostile = false
	d.aquatic = true
	d.max_health = 3
	d.walk_speed = 1.8
	d.chase_speed = 4.5
	d.damage = 0
	d.half_width = 0.2
	d.height = 0.35
	d.eye_height = 0.2
	d.drops = [["silverfin", 1, 1]]
	d.spawn_rules = PackedStringArray(["sea"])
	d.spawn_weight = 12
	d.group_size = Vector2i(3, 6)
	var scale_c := Color("b8c8d8")
	d.parts = [
		["body", Vector3(0.16, 0.24, 0.46), Vector3(0, 0.17, 0), scale_c, Vector3.ZERO, "body"],
		["belly", Vector3(0.12, 0.06, 0.36), Vector3(0, 0.06, -0.02), Color("e8eef4"), Vector3.ZERO, "fixed"],
		["fin_top", Vector3(0.03, 0.1, 0.18), Vector3(0, 0.33, 0.02), Color("3aa8a0"), Vector3.ZERO, "fixed"],
		["tail", Vector3(0.03, 0.22, 0.16), Vector3(0, 0.17, 0.3), Color("3aa8a0"), Vector3(0, 0, -0.08), "tail"],
		["eye_l", Vector3(0.02, 0.05, 0.05), Vector3(-0.085, 0.21, -0.15), Color("101418"), Vector3.ZERO, "fixed"],
		["eye_r", Vector3(0.02, 0.05, 0.05), Vector3(0.085, 0.21, -0.15), Color("101418"), Vector3.ZERO, "fixed"],
	]
	_add(d)
	# --- Driftbell: a pale violet glowing bell that drifts and stings.
	d = MobDef.new()
	d.key = "driftbell"
	d.display_name = "Driftbell"
	d.behaviour = "drift"
	d.hostile = false
	d.aquatic = true
	d.max_health = 6
	d.walk_speed = 0.6
	d.chase_speed = 0.6
	d.damage = 2
	d.attack_cooldown = 1.5
	d.half_width = 0.32
	d.height = 0.8
	d.eye_height = 0.6
	d.drops = [["drift_gel", 1, 2]]
	d.spawn_rules = PackedStringArray(["sea"])
	d.spawn_weight = 5
	d.group_size = Vector2i(1, 3)
	var bell := Color("c8b0f4")
	d.parts = [
		["bell", Vector3(0.6, 0.34, 0.6), Vector3(0, 0.62, 0), bell, Vector3.ZERO, "glow"],
		["cap", Vector3(0.4, 0.12, 0.4), Vector3(0, 0.84, 0), bell.lightened(0.3), Vector3.ZERO, "glow"],
		["core", Vector3(0.22, 0.16, 0.22), Vector3(0, 0.58, 0), Color("f8e8ff"), Vector3.ZERO, "glow"],
	]
	for i in 4:
		var a := i * PI * 0.5 + PI * 0.25
		var at := Vector3(cos(a) * 0.18, 0.28, sin(a) * 0.18)
		d.parts.append(["tentacle_%d" % i, Vector3(0.05, 0.5, 0.05), at, Color("a890e0"), Vector3(0, 0.22, 0), "tentacle"])
	_add(d)
	# --- Murkfang: a long dark eel of the deep with glowing yellow eyes.
	d = MobDef.new()
	d.key = "murkfang"
	d.display_name = "Murkfang"
	d.behaviour = "swim_hunter"
	d.hostile = true
	d.aquatic = true
	d.max_health = 16
	d.walk_speed = 1.6
	d.chase_speed = 4.2
	d.damage = 4
	d.attack_range = 1.5
	d.attack_cooldown = 1.2
	d.follow_range = 14.0
	d.half_width = 0.28
	d.height = 0.45
	d.eye_height = 0.3
	d.drops = [["murk_scale", 1, 2]]
	d.spawn_rules = PackedStringArray(["deep_sea"])
	d.spawn_weight = 10
	d.group_size = Vector2i(1, 2)
	var murk := Color("2a3a3c")
	d.parts = [
		["head", Vector3(0.3, 0.3, 0.42), Vector3(0, 0.22, -0.6), murk, Vector3(0, 0, 0.2), "head"],
		["jaw", Vector3(0.26, 0.08, 0.36), Vector3(0, 0.06, -0.6), Color("4a2a2a"), Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.06, 0.06, 0.06), Vector3(-0.13, 0.3, -0.72), Color("f0d040"), Vector3.ZERO, "eye"],
		["eye_r", Vector3(0.06, 0.06, 0.06), Vector3(0.13, 0.3, -0.72), Color("f0d040"), Vector3.ZERO, "eye"],
		["body", Vector3(0.28, 0.28, 0.6), Vector3(0, 0.2, -0.1), murk, Vector3.ZERO, "body"],
		["ridge", Vector3(0.04, 0.1, 0.9), Vector3(0, 0.38, 0.0), Color("3a6a64"), Vector3.ZERO, "fixed"],
		["tail", Vector3(0.22, 0.22, 0.6), Vector3(0, 0.2, 0.48), murk.darkened(0.15), Vector3(0, 0, -0.28), "tail"],
		["tail_fin", Vector3(0.04, 0.3, 0.24), Vector3(0, 0.2, 0.86), Color("3a6a64"), Vector3(0, 0, -0.66), "tail"],
	]
	_add(d)


static func _add(d: MobDef) -> void:
	defs[d.key] = d


## Part: [name, size, centre(relative to feet), colour, pivot_offset, role]
## Roles drive the animation: "leg_l", "leg_r", "arm_l", "arm_r", "head",
## "body", "eye" (emissive), "fixed", "bulb" (swells), "leg_N" (crawler legs).
static func _register_all() -> void:
	_register_animals()
	_register_companions()
	_register_sea()
	_register_phase10()
	# --- Rotwalker: a mossy, shambling corpse with glowing green eyes.
	var d := MobDef.new()
	d.key = "rotwalker"
	d.display_name = "Rotwalker"
	d.behaviour = "melee"
	d.max_health = 20
	d.walk_speed = 1.2
	d.chase_speed = 2.5
	d.damage = 3
	d.burns_in_sun = true
	d.drops = [["rot_flesh", 0, 2]]
	d.spawn_rules = PackedStringArray(["surface_night", "dark"])
	d.spawn_weight = 40
	d.group_size = Vector2i(1, 3)
	var skin := Color("5f7a4e")
	var rag := Color("3d3650")
	d.parts = [
		["leg_l", Vector3(0.24, 0.75, 0.24), Vector3(-0.13, 0.375, 0), rag.darkened(0.2), Vector3(0, 0.375, 0), "leg_l"],
		["leg_r", Vector3(0.24, 0.75, 0.24), Vector3(0.13, 0.375, 0), rag.darkened(0.2), Vector3(0, 0.375, 0), "leg_r"],
		["body", Vector3(0.5, 0.7, 0.28), Vector3(0, 1.1, 0), rag, Vector3.ZERO, "body"],
		["moss", Vector3(0.52, 0.18, 0.3), Vector3(0, 1.38, 0), Color("4f7f2c"), Vector3.ZERO, "fixed"],
		["arm_l", Vector3(0.2, 0.7, 0.2), Vector3(-0.36, 1.1, 0), skin, Vector3(0, 0.3, 0), "arm_l"],
		["arm_r", Vector3(0.2, 0.7, 0.2), Vector3(0.36, 1.1, 0), skin, Vector3(0, 0.3, 0), "arm_r"],
		["head", Vector3(0.46, 0.46, 0.46), Vector3(0, 1.68, 0), skin, Vector3(0, -0.23, 0), "head"],
		["eye_l", Vector3(0.1, 0.06, 0.02), Vector3(-0.11, 1.72, -0.235), Color("c8ff6a"), Vector3.ZERO, "eye"],
		["eye_r", Vector3(0.1, 0.06, 0.02), Vector3(0.11, 1.72, -0.235), Color("c8ff6a"), Vector3.ZERO, "eye"],
		["jaw", Vector3(0.3, 0.06, 0.02), Vector3(0, 1.55, -0.235), Color("2a2a20"), Vector3.ZERO, "eye_dark"],
	]
	_add(d)

	# --- Bonecaster: a hooded skeletal archer with a horned skull.
	d = MobDef.new()
	d.key = "bonecaster"
	d.display_name = "Bonecaster"
	d.behaviour = "ranged"
	d.max_health = 20
	d.walk_speed = 1.3
	d.chase_speed = 2.4
	d.damage = 3
	d.attack_range = 15.0
	d.attack_cooldown = 2.2
	d.burns_in_sun = true
	d.drops = [["bone", 0, 2], ["arrow", 0, 2]]
	d.spawn_rules = PackedStringArray(["surface_night", "dark"])
	d.spawn_weight = 30
	d.group_size = Vector2i(1, 2)
	var bone := Color("ddd6c1")
	var hood := Color("2f3b45")
	d.parts = [
		["leg_l", Vector3(0.12, 0.78, 0.12), Vector3(-0.1, 0.39, 0), bone, Vector3(0, 0.39, 0), "leg_l"],
		["leg_r", Vector3(0.12, 0.78, 0.12), Vector3(0.1, 0.39, 0), bone, Vector3(0, 0.39, 0), "leg_r"],
		["spine", Vector3(0.12, 0.7, 0.12), Vector3(0, 1.13, 0), bone, Vector3.ZERO, "body"],
		["ribs", Vector3(0.42, 0.34, 0.2), Vector3(0, 1.26, 0), bone.darkened(0.08), Vector3.ZERO, "fixed"],
		["cloak", Vector3(0.46, 0.5, 0.06), Vector3(0, 1.2, 0.16), hood, Vector3.ZERO, "fixed"],
		["arm_l", Vector3(0.1, 0.72, 0.1), Vector3(-0.28, 1.13, 0), bone, Vector3(0, 0.32, 0), "arm_l"],
		["arm_r", Vector3(0.1, 0.72, 0.1), Vector3(0.28, 1.13, 0), bone, Vector3(0, 0.32, 0), "arm_r"],
		["bow", Vector3(0.05, 0.8, 0.08), Vector3(-0.28, 0.86, -0.22), Color("6b4a2a"), Vector3.ZERO, "fixed"],
		["head", Vector3(0.42, 0.42, 0.42), Vector3(0, 1.69, 0), bone, Vector3(0, -0.21, 0), "head"],
		["hood", Vector3(0.48, 0.2, 0.48), Vector3(0, 1.92, 0.02), hood, Vector3.ZERO, "head_fixed"],
		["horn_l", Vector3(0.07, 0.22, 0.07), Vector3(-0.2, 2.03, -0.05), Color("8f8670"), Vector3.ZERO, "head_fixed"],
		["horn_r", Vector3(0.07, 0.22, 0.07), Vector3(0.2, 2.03, -0.05), Color("8f8670"), Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.1, 0.09, 0.02), Vector3(-0.09, 1.72, -0.215), Color("ffb347"), Vector3.ZERO, "eye"],
		["eye_r", Vector3(0.1, 0.09, 0.02), Vector3(0.09, 1.72, -0.215), Color("ffb347"), Vector3.ZERO, "eye"],
	]
	_add(d)

	# --- Fusebloom: a walking flower bulb that swells and bursts.
	d = MobDef.new()
	d.key = "fusebloom"
	d.display_name = "Fusebloom"
	d.behaviour = "fuse"
	d.max_health = 16
	d.walk_speed = 1.1
	d.chase_speed = 2.2
	d.damage = 0
	d.attack_range = 2.6
	d.half_width = 0.32
	d.height = 1.5
	d.eye_height = 1.2
	d.drops = [["blast_spores", 0, 2]]
	d.spawn_rules = PackedStringArray(["surface_night", "dark"])
	d.spawn_weight = 20
	var stem := Color("3f7a35")
	d.parts = [
		["leg_l", Vector3(0.2, 0.4, 0.2), Vector3(-0.14, 0.2, 0), stem.darkened(0.25), Vector3(0, 0.2, 0), "leg_l"],
		["leg_r", Vector3(0.2, 0.4, 0.2), Vector3(0.14, 0.2, 0), stem.darkened(0.25), Vector3(0, 0.2, 0), "leg_r"],
		["stem", Vector3(0.42, 0.55, 0.42), Vector3(0, 0.67, 0), stem, Vector3.ZERO, "body"],
		["leaf_l", Vector3(0.35, 0.06, 0.18), Vector3(-0.35, 0.8, 0), Color("58a83e"), Vector3.ZERO, "fixed"],
		["leaf_r", Vector3(0.35, 0.06, 0.18), Vector3(0.35, 0.7, 0), Color("58a83e"), Vector3.ZERO, "fixed"],
		["bulb", Vector3(0.62, 0.5, 0.62), Vector3(0, 1.2, 0), Color("d9692f"), Vector3.ZERO, "bulb"],
		["petal_f", Vector3(0.5, 0.08, 0.2), Vector3(0, 1.0, -0.36), Color("f0a03c"), Vector3.ZERO, "bulb"],
		["petal_b", Vector3(0.5, 0.08, 0.2), Vector3(0, 1.0, 0.36), Color("f0a03c"), Vector3.ZERO, "bulb"],
		["petal_l", Vector3(0.2, 0.08, 0.5), Vector3(-0.36, 1.0, 0), Color("f0a03c"), Vector3.ZERO, "bulb"],
		["petal_r", Vector3(0.2, 0.08, 0.5), Vector3(0.36, 1.0, 0), Color("f0a03c"), Vector3.ZERO, "bulb"],
		["core", Vector3(0.26, 0.12, 0.26), Vector3(0, 1.48, 0), Color("ffe36b"), Vector3.ZERO, "bulb_eye"],
		["eye_l", Vector3(0.08, 0.08, 0.02), Vector3(-0.12, 1.24, -0.315), Color("1d1a14"), Vector3.ZERO, "eye_dark"],
		["eye_r", Vector3(0.08, 0.08, 0.02), Vector3(0.12, 1.24, -0.315), Color("1d1a14"), Vector3.ZERO, "eye_dark"],
	]
	_add(d)

	# --- Skitterling: a six-legged cave crawler that climbs walls and pounces.
	d = MobDef.new()
	d.key = "skitterling"
	d.display_name = "Skitterling"
	d.behaviour = "leaper"
	d.max_health = 16
	d.walk_speed = 1.8
	d.chase_speed = 3.4
	d.damage = 2
	d.attack_range = 1.6
	d.attack_cooldown = 0.9
	d.half_width = 0.6
	d.height = 0.8
	d.eye_height = 0.55
	d.day_neutral = true
	d.climbs = true
	d.drops = [["silk_thread", 0, 2]]
	d.spawn_rules = PackedStringArray(["surface_night", "dark"])
	d.spawn_weight = 25
	var shell := Color("2b2a3a")
	var legc := Color("1c1b26")
	d.parts = [
		["abdomen", Vector3(0.8, 0.5, 0.8), Vector3(0, 0.5, 0.35), shell, Vector3.ZERO, "body"],
		["stripe", Vector3(0.82, 0.1, 0.5), Vector3(0, 0.72, 0.4), Color("6c3a8a"), Vector3.ZERO, "fixed"],
		["thorax", Vector3(0.55, 0.4, 0.5), Vector3(0, 0.45, -0.25), shell.lightened(0.08), Vector3.ZERO, "fixed"],
		["head", Vector3(0.42, 0.34, 0.34), Vector3(0, 0.45, -0.62), shell.lightened(0.15), Vector3(0, 0, 0.17), "head"],
		["eye_1", Vector3(0.08, 0.08, 0.02), Vector3(-0.12, 0.52, -0.795), Color("ff3f6c"), Vector3.ZERO, "eye"],
		["eye_2", Vector3(0.08, 0.08, 0.02), Vector3(0.12, 0.52, -0.795), Color("ff3f6c"), Vector3.ZERO, "eye"],
		["eye_3", Vector3(0.06, 0.06, 0.02), Vector3(-0.05, 0.42, -0.795), Color("ff3f6c"), Vector3.ZERO, "eye"],
		["eye_4", Vector3(0.06, 0.06, 0.02), Vector3(0.05, 0.42, -0.795), Color("ff3f6c"), Vector3.ZERO, "eye"],
	]
	for i in 3:
		var z := -0.4 + i * 0.25
		d.parts.append(["leg_%dl" % i, Vector3(0.75, 0.08, 0.08), Vector3(-0.6, 0.42, z), legc, Vector3(0.33, 0, 0), "leg_%d" % (i * 2)])
		d.parts.append(["leg_%dr" % i, Vector3(0.75, 0.08, 0.08), Vector3(0.6, 0.42, z), legc, Vector3(-0.33, 0, 0), "leg_%d" % (i * 2 + 1)])
	_add(d)

	# --- Mossback: a docile grazer with a mossy hump.
	d = MobDef.new()
	d.key = "mossback"
	d.display_name = "Mossback"
	d.behaviour = "passive"
	d.hostile = false
	d.max_health = 10
	d.walk_speed = 1.0
	d.chase_speed = 3.0
	d.damage = 0
	d.half_width = 0.45
	d.height = 1.1
	d.eye_height = 0.95
	d.drops = [["raw_mossback", 1, 2]]
	d.food = PackedStringArray(["sungrain"])
	d.spawn_rules = PackedStringArray(["surface_day_grass"])
	d.spawn_weight = 10
	d.group_size = Vector2i(2, 4)
	var fur := Color("8a6a4a")
	d.parts = [
		["leg_fl", Vector3(0.2, 0.45, 0.2), Vector3(-0.22, 0.225, -0.35), fur.darkened(0.3), Vector3(0, 0.225, 0), "leg_l"],
		["leg_fr", Vector3(0.2, 0.45, 0.2), Vector3(0.22, 0.225, -0.35), fur.darkened(0.3), Vector3(0, 0.225, 0), "leg_r"],
		["leg_bl", Vector3(0.2, 0.45, 0.2), Vector3(-0.22, 0.225, 0.35), fur.darkened(0.3), Vector3(0, 0.225, 0), "leg_r"],
		["leg_br", Vector3(0.2, 0.45, 0.2), Vector3(0.22, 0.225, 0.35), fur.darkened(0.3), Vector3(0, 0.225, 0), "leg_l"],
		["body", Vector3(0.7, 0.5, 1.05), Vector3(0, 0.7, 0), fur, Vector3.ZERO, "body"],
		["hump", Vector3(0.6, 0.2, 0.75), Vector3(0, 1.03, 0.05), Color("5f8f3a"), Vector3.ZERO, "fixed"],
		["head", Vector3(0.42, 0.4, 0.4), Vector3(0, 0.88, -0.66), fur.lightened(0.1), Vector3(0, 0, 0.2), "head"],
		["snout", Vector3(0.24, 0.16, 0.08), Vector3(0, 0.8, -0.89), Color("c49a7a"), Vector3.ZERO, "head_fixed"],
		["eye_l", Vector3(0.06, 0.06, 0.02), Vector3(-0.13, 0.97, -0.865), Color("1a1410"), Vector3.ZERO, "eye_dark"],
		["eye_r", Vector3(0.06, 0.06, 0.02), Vector3(0.13, 0.97, -0.865), Color("1a1410"), Vector3.ZERO, "eye_dark"],
	]
	_add(d)


static func _humanoid(d: MobDef, skin: Color, cloth: Color, cloth2: Color, eye: Color, h: float = 1.0) -> void:
	d.parts = [
		["leg_l", Vector3(0.22, 0.75, 0.22) * h, Vector3(-0.12, 0.375, 0) * h, cloth2, Vector3(0, 0.375, 0) * h, "leg_l"],
		["leg_r", Vector3(0.22, 0.75, 0.22) * h, Vector3(0.12, 0.375, 0) * h, cloth2, Vector3(0, 0.375, 0) * h, "leg_r"],
		["body", Vector3(0.5, 0.7, 0.3) * h, Vector3(0, 1.1, 0) * h, cloth, Vector3.ZERO, "body"],
		["arm_l", Vector3(0.18, 0.68, 0.18) * h, Vector3(-0.35, 1.1, 0) * h, skin, Vector3(0, 0.3, 0) * h, "arm_l"],
		["arm_r", Vector3(0.18, 0.68, 0.18) * h, Vector3(0.35, 1.1, 0) * h, skin, Vector3(0, 0.3, 0) * h, "arm_r"],
		["head", Vector3(0.44, 0.44, 0.44) * h, Vector3(0, 1.67, 0) * h, skin, Vector3(0, -0.22, 0) * h, "head"],
		["eye_l", Vector3(0.08, 0.06, 0.02) * h, Vector3(-0.1, 1.71, -0.225) * h, eye, Vector3.ZERO, "eye"],
		["eye_r", Vector3(0.08, 0.06, 0.02) * h, Vector3(0.1, 1.71, -0.225) * h, eye, Vector3.ZERO, "eye"],
	]


## Phase 10: Emberdeep, cold-biome and Hollow Reach creatures, villagers and
## the Hollow King.
static func _register_phase10() -> void:
	# --- Slagbrute: a hunched hulk of cooled lava rock with a molten core.
	var d := MobDef.new()
	d.key = "slagbrute"
	d.display_name = "Slagbrute"
	d.behaviour = "melee"
	d.max_health = 40
	d.walk_speed = 0.9
	d.chase_speed = 2.0
	d.damage = 6
	d.attack_range = 1.9
	d.attack_cooldown = 1.6
	d.half_width = 0.5
	d.height = 2.1
	d.eye_height = 1.7
	d.fire_immune = true
	d.drops = [["ember_quartz", 1, 3], ["coal", 0, 2]]
	d.spawn_rules = PackedStringArray(["ember"])
	d.spawn_weight = 30
	var rock := Color("3a2e2a")
	var magma := Color("ff7a1a")
	d.parts = [
		["leg_l", Vector3(0.34, 0.7, 0.34), Vector3(-0.2, 0.35, 0), rock, Vector3(0, 0.35, 0), "leg_l"],
		["leg_r", Vector3(0.34, 0.7, 0.34), Vector3(0.2, 0.35, 0), rock, Vector3(0, 0.35, 0), "leg_r"],
		["body", Vector3(0.95, 0.8, 0.6), Vector3(0, 1.15, 0.05), rock, Vector3.ZERO, "body"],
		["core", Vector3(0.4, 0.4, 0.05), Vector3(0, 1.15, -0.26), magma, Vector3.ZERO, "eye"],
		["crack", Vector3(0.7, 0.06, 0.62), Vector3(0, 1.4, 0.05), magma.darkened(0.2), Vector3.ZERO, "eye"],
		["arm_l", Vector3(0.32, 0.95, 0.32), Vector3(-0.64, 1.0, 0), rock.lightened(0.08), Vector3(0, 0.4, 0), "arm_l"],
		["arm_r", Vector3(0.32, 0.95, 0.32), Vector3(0.64, 1.0, 0), rock.lightened(0.08), Vector3(0, 0.4, 0), "arm_r"],
		["head", Vector3(0.48, 0.4, 0.44), Vector3(0, 1.75, -0.12), rock.lightened(0.05), Vector3(0, -0.2, 0), "head"],
		["eye_l", Vector3(0.1, 0.06, 0.02), Vector3(-0.12, 1.78, -0.345), magma, Vector3.ZERO, "eye"],
		["eye_r", Vector3(0.1, 0.06, 0.02), Vector3(0.12, 1.78, -0.345), magma, Vector3.ZERO, "eye"],
	]
	_add(d)

	# --- Cinderwisp: a floating lantern-like spirit that hurls fire bolts.
	d = MobDef.new()
	d.key = "cinderwisp"
	d.display_name = "Cinderwisp"
	d.behaviour = "ranged"
	d.projectile = "ember"
	d.max_health = 14
	d.walk_speed = 1.4
	d.chase_speed = 2.2
	d.damage = 4
	d.attack_range = 16.0
	d.attack_cooldown = 2.6
	d.half_width = 0.35
	d.height = 1.4
	d.eye_height = 1.05
	d.fire_immune = true
	d.drops = [["glowdust", 1, 2], ["ember_quartz", 0, 1]]
	d.spawn_rules = PackedStringArray(["ember"])
	d.spawn_weight = 20
	var shell2 := Color("5a2a1a")
	var flame := Color("ffb02e")
	d.parts = [
		["tail", Vector3(0.18, 0.5, 0.18), Vector3(0, 0.3, 0), flame.darkened(0.3), Vector3(0, 0.25, 0), "leg_l"],
		["body", Vector3(0.6, 0.5, 0.6), Vector3(0, 0.85, 0), shell2, Vector3.ZERO, "body"],
		["glow", Vector3(0.46, 0.4, 0.46), Vector3(0, 0.85, 0), flame, Vector3.ZERO, "eye"],
		["cap", Vector3(0.7, 0.12, 0.7), Vector3(0, 1.16, 0), shell2.darkened(0.2), Vector3.ZERO, "fixed"],
		["arm_l", Vector3(0.1, 0.4, 0.1), Vector3(-0.38, 0.85, 0), shell2, Vector3(0, 0.15, 0), "arm_l"],
		["arm_r", Vector3(0.1, 0.4, 0.1), Vector3(0.38, 0.85, 0), shell2, Vector3(0, 0.15, 0), "arm_r"],
		["head", Vector3(0.3, 0.2, 0.3), Vector3(0, 1.3, 0), flame.lightened(0.2), Vector3(0, -0.1, 0), "head"],
		["eye_l", Vector3(0.12, 0.08, 0.02), Vector3(-0.12, 0.92, -0.31), Color("fff4c0"), Vector3.ZERO, "eye"],
		["eye_r", Vector3(0.12, 0.08, 0.02), Vector3(0.12, 0.92, -0.31), Color("fff4c0"), Vector3.ZERO, "eye"],
	]
	_add(d)

	# --- Frostling: a small hooded ice spirit of cold lands; its shards slow you.
	d = MobDef.new()
	d.key = "frostling"
	d.display_name = "Frostling"
	d.behaviour = "ranged"
	d.projectile = "frost"
	d.max_health = 16
	d.walk_speed = 1.3
	d.chase_speed = 2.3
	d.damage = 2
	d.attack_range = 14.0
	d.attack_cooldown = 2.0
	d.height = 1.5
	d.eye_height = 1.25
	d.burns_in_sun = true
	d.drops = [["skyshard", 0, 1], ["bone", 0, 1]]
	d.spawn_rules = PackedStringArray(["cold_night"])
	d.spawn_weight = 30
	d.group_size = Vector2i(1, 2)
	_humanoid(d, Color("cfe6f5"), Color("6a9ac8"), Color("4a6a98"), Color("8ff4ff"), 0.8)
	d.parts.append(["hood", Vector3(0.42, 0.24, 0.42), Vector3(0, 1.52, 0.02), Color("e8f6ff"), Vector3.ZERO, "head_fixed"])
	d.parts.append(["spike", Vector3(0.1, 0.24, 0.1), Vector3(0, 1.72, 0.02), Color("b8ecff"), Vector3.ZERO, "head_fixed"])
	_add(d)

	# --- Gloomstalker: a lanky shadow of the Hollow Reach, fast and silent.
	d = MobDef.new()
	d.key = "gloomstalker"
	d.display_name = "Gloomstalker"
	d.behaviour = "melee"
	d.max_health = 28
	d.walk_speed = 1.6
	d.chase_speed = 3.6
	d.damage = 5
	d.attack_cooldown = 1.1
	d.height = 2.4
	d.eye_height = 2.15
	d.half_width = 0.3
	d.drops = [["gloom_shard", 0, 2]]
	d.spawn_rules = PackedStringArray(["hollow"])
	d.spawn_weight = 30
	_humanoid(d, Color("2a2438"), Color("17131f"), Color("100d16"), Color("c08aff"), 1.25)
	_add(d)

	# --- Wayfolk: villagers in robes; their trim colour shows their trade.
	d = MobDef.new()
	d.key = "wayfolk"
	d.display_name = "Wayfolk"
	d.behaviour = "passive"
	d.hostile = false
	d.trader = true
	d.food = PackedStringArray(["bread"])
	d.max_health = 20
	d.walk_speed = 0.8
	d.chase_speed = 2.4
	d.damage = 0
	d.height = 1.9
	d.drops = []
	_humanoid(d, Color("c89a74"), Color("7a5a3a"), Color("5a4430"), Color("2a2a2a"))
	d.parts.append(["robe", Vector3(0.54, 0.5, 0.34), Vector3(0, 0.6, 0), Color("6a4c30"), Vector3.ZERO, "fixed"])
	d.parts.append(["trim", Vector3(0.52, 0.08, 0.32), Vector3(0, 1.4, 0), Color("d8c070"), Vector3.ZERO, "trim"])
	d.parts.append(["nose", Vector3(0.1, 0.16, 0.08), Vector3(0, 1.62, -0.26), Color("b08060"), Vector3.ZERO, "head_fixed"])
	_add(d)

	# --- The Hollow King: a towering crowned shade of the Hollow Reach.
	d = MobDef.new()
	d.key = "hollow_king"
	d.display_name = "The Hollow King"
	d.behaviour = "boss"
	d.boss = true
	d.projectile = "shadow"
	d.max_health = 400
	d.walk_speed = 1.4
	d.chase_speed = 2.4
	d.damage = 9
	d.attack_range = 3.2
	d.attack_cooldown = 1.8
	d.follow_range = 64.0
	d.half_width = 0.9
	d.height = 4.6
	d.eye_height = 4.0
	d.fire_immune = true
	d.model_scale = 2.4
	d.drops = [["hollow_crown", 1, 1], ["abyssite_scrap", 4, 8], ["emerald", 3, 6], ["gloom_shard", 6, 10]]
	_humanoid(d, Color("3a3250"), Color("1c1628"), Color("120e1a"), Color("e070ff"))
	d.parts.append(["crown", Vector3(0.52, 0.16, 0.52), Vector3(0, 1.96, 0), Color("c8a040"), Vector3.ZERO, "head_fixed"])
	for i in 4:
		var a := i * PI / 2
		d.parts.append(["spire_%d" % i, Vector3(0.08, 0.2, 0.08), Vector3(cos(a) * 0.2, 2.12, sin(a) * 0.2), Color("e070ff"), Vector3.ZERO, "eye"])
	d.parts.append(["cape", Vector3(0.6, 1.1, 0.06), Vector3(0, 0.95, 0.2), Color("2a0f3a"), Vector3.ZERO, "fixed"])
	_add(d)
