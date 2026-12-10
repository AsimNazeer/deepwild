class_name Vitals
extends RefCounted
## Health, air and environmental damage for any living thing (player or mob).
##
## Health is counted in half hearts: 20 = 10 full hearts. Damage sources
## handled here: falling, lava, burning afterwards, drowning and the void.
## Mobs and other attackers call damage() directly.

signal damaged(amount: int, cause: String, from: Vector3)
signal died(cause: String)
signal changed
## Armour soaked up part of a hit (the player wears it down).
signal armor_hit(amount: int)

const INVULN_TIME := 0.5
const MAX_AIR := 15.0
const SAFE_FALL := 3.0
const LAVA_DAMAGE := 4
const BURN_TIME := 4.0
const DROWN_INTERVAL := 1.0
const VOID_Y := -40.0
const REGEN_DELAY := 5.0
const REGEN_INTERVAL := 3.0
## Hunger (player): 20 points = 10 icons. At rest one icon (2 points) lasts
## 3 minutes; walking, sprinting, swimming, jumping, mining and fighting use
## more, so a full bar lasts about 20 minutes of normal play.
const MAX_HUNGER := 20
const HUNGER_POINT_SECONDS := 90.0
const STARVE_INTERVAL := 4.0
const HUNGER_REGEN_MIN := 18
const HUNGER_REGEN_INTERVAL := 4.0
const NO_SPRINT_HUNGER := 6
## Damage types armour protects against; each defence point blocks 4%.
const ARMORED_CAUSES := ["mob", "arrow", "explosion", "lava", "fire", "ember", "frost", "shadow", "boss"]
const ARMOR_PER_POINT := 0.04
const ARMOR_MAX_BLOCK := 0.8

var max_health := 20
var health := 20
var air := MAX_AIR
## Air used per second under water (a Tide Helm makes it 1/3).
var air_drain := 1.0
## Sea creatures: breathe in water, run out of air on land.
var gills := false
var dead := false
var invuln := 0.0
var burning := 0.0
## Natural regeneration (player only until hunger arrives).
var regenerates := true
## When false (creative mode) no damage is taken at all.
var vulnerable := true
var last_cause := ""
## Hunger is used by the player in survival (off for mobs and creative).
var hunger_enabled := false
## Peaceful difficulty: hunger does not go down.
var hunger_paused := false
var hunger := MAX_HUNGER
var exhaustion := 0.0
## Multiplier on the hunger drain, set every frame by the player
## (1 at rest, more when walking, sprinting or swimming).
var activity := 1.0
## Armour defence points (set by the player from worn armour).
var defense := 0
## Extra blocked fraction from tough armour, added after the normal cap.
var toughness := 0.0
var _starve_timer := 0.0
## Potion effects: name -> seconds left ("regeneration", "swiftness",
## "strength", "fire_guard", "night_sight", "water_breath").
var effects := {}
## From armour enchantments (set by the player): Warding blocks this
## fraction of most damage, Featherfall this fraction of fall damage.
var warding := 0.0
var featherfall := 0.0
## Creatures of Emberdeep: lava and fire do not hurt them.
var fire_immune := false
var _effect_regen := 0.0

var _fall_start := NAN
var _since_damage := 100.0
var _regen_timer := 0.0
var _drown_timer := 0.0
var _burn_tick := 0.0


func reset() -> void:
	health = max_health
	air = MAX_AIR
	dead = false
	invuln = 0.0
	burning = 0.0
	_fall_start = NAN
	_since_damage = 100.0
	effects.clear()
	hunger = MAX_HUNGER
	exhaustion = 0.0
	changed.emit()


func hearts() -> float:
	return health / 2.0


## Applies damage. Returns true if it was taken (not blocked by invulnerability).
func damage(amount: int, cause: String, from: Vector3 = Vector3.INF) -> bool:
	if dead or amount <= 0 or not vulnerable:
		return false
	if invuln > 0.0:
		return false
	if (cause == "lava" or cause == "fire") and (fire_immune or has_effect("fire_guard")):
		burning = 0.0
		return false
	if cause == "fall" and featherfall > 0.0:
		amount = roundi(amount * (1.0 - featherfall))
		if amount <= 0:
			return false
	if warding > 0.0 and cause != "void" and cause != "starve" and cause != "drown":
		amount = maxi(1, roundi(amount * (1.0 - warding)))
	if defense > 0 and cause in ARMORED_CAUSES:
		var block := minf(ARMOR_MAX_BLOCK, defense * ARMOR_PER_POINT) + toughness
		var soaked := amount - maxi(1, roundi(amount * (1.0 - block)))
		if soaked > 0:
			amount -= soaked
		armor_hit.emit(maxi(1, amount))
	if cause == "ember" and not fire_immune and not has_effect("fire_guard"):
		burning = maxf(burning, 4.0)
	elif cause == "frost":
		effects["slowness"] = maxf(float(effects.get("slowness", 0.0)), 5.0)
	health = maxi(0, health - amount)
	invuln = INVULN_TIME
	_since_damage = 0.0
	last_cause = cause
	damaged.emit(amount, cause, from)
	changed.emit()
	if health == 0:
		dead = true
		died.emit(cause)
	return true


func heal(amount: int) -> void:
	if dead or amount <= 0 or health >= max_health:
		return
	health = mini(max_health, health + amount)
	changed.emit()


## Per-frame environment checks. `flying` disables fall tracking.
func update(dt: float, body: VoxelBody, eye_height: float, flying: bool = false) -> void:
	if dead:
		return
	invuln = maxf(0.0, invuln - dt)
	_since_damage += dt
	_tick_effects(dt)
	if not vulnerable:
		_fall_start = NAN
		air = MAX_AIR
		burning = 0.0
		return
	# Falling: remember the highest point since last touching ground/liquid.
	if flying or body.in_water or body.in_lava or body.on_climbable:
		_fall_start = NAN
	elif body.on_ground:
		if not is_nan(_fall_start):
			var dist := _fall_start - body.position.y
			if dist > SAFE_FALL:
				damage(ceili(dist - SAFE_FALL), "fall")
		_fall_start = NAN
	else:
		if is_nan(_fall_start) or body.position.y > _fall_start:
			_fall_start = body.position.y
	# Lava and burning.
	if body.in_lava:
		burning = BURN_TIME
		damage(LAVA_DAMAGE, "lava")
	elif body.in_water:
		burning = 0.0
	if burning > 0.0:
		burning -= dt
		_burn_tick -= dt
		if _burn_tick <= 0.0:
			_burn_tick = 1.0
			if not body.in_lava:
				invuln = 0.0
				damage(1, "fire")
	# Drowning.
	var under := body.eye_in_water(eye_height)
	if gills:
		under = not body.in_water  # sea creatures choke on dry land
	if under and not has_effect("water_breath"):
		air = maxf(0.0, air - dt * air_drain)
		if air <= 0.0:
			_drown_timer -= dt
			if _drown_timer <= 0.0:
				_drown_timer = DROWN_INTERVAL
				invuln = 0.0
				damage(2, "drown")
	else:
		air = minf(MAX_AIR, air + dt * 5.0)
		_drown_timer = 0.0
	# The void below the world.
	if body.position.y < VOID_Y:
		damage(4, "void")
	if hunger_enabled:
		_update_hunger(dt)
		return
	# Slow natural regeneration (creatures, and the player without hunger).
	if regenerates and health < max_health and _since_damage > REGEN_DELAY:
		_regen_timer += dt
		if _regen_timer >= REGEN_INTERVAL:
			_regen_timer = 0.0
			heal(1)
	else:
		_regen_timer = 0.0


func has_effect(e: String) -> bool:
	return float(effects.get(e, 0.0)) > 0.0


func add_effect(e: String, seconds: float) -> void:
	effects[e] = maxf(float(effects.get(e, 0.0)), seconds)
	changed.emit()


func _tick_effects(dt: float) -> void:
	if effects.is_empty():
		return
	for e in effects.keys():
		effects[e] = float(effects[e]) - dt
		if effects[e] <= 0.0:
			effects.erase(e)
			changed.emit()
	if has_effect("regeneration"):
		_effect_regen += dt
		if _effect_regen >= 2.5:
			_effect_regen = 0.0
			heal(1)
	else:
		_effect_regen = 0.0


func _update_hunger(dt: float) -> void:
	if not hunger_paused:
		add_exhaustion(dt / HUNGER_POINT_SECONDS * activity)
	# Well fed: heal slowly, which costs food.
	if hunger >= HUNGER_REGEN_MIN and health < max_health:
		_regen_timer += dt
		if _regen_timer >= HUNGER_REGEN_INTERVAL:
			_regen_timer = 0.0
			heal(1)
			add_exhaustion(1.0)
	else:
		_regen_timer = 0.0
	# Starving: lose half a heart every few seconds until fed or dead.
	if hunger <= 0:
		_starve_timer += dt
		if _starve_timer >= STARVE_INTERVAL:
			_starve_timer = 0.0
			invuln = 0.0
			damage(1, "starve")
	else:
		_starve_timer = 0.0


## Uses up food: every 1.0 of exhaustion costs one hunger point.
func add_exhaustion(amount: float) -> void:
	if not hunger_enabled or hunger_paused or dead:
		return
	exhaustion += amount
	while exhaustion >= 1.0:
		exhaustion -= 1.0
		if hunger > 0:
			hunger -= 1
			changed.emit()


## Eats food worth `points` hunger. Returns false when already full.
func eat(points: int) -> bool:
	if dead or hunger >= MAX_HUNGER:
		return false
	hunger = mini(MAX_HUNGER, hunger + points)
	exhaustion = 0.0
	changed.emit()
	return true


func can_sprint() -> bool:
	return not hunger_enabled or hunger > NO_SPRINT_HUNGER


func to_data() -> Dictionary:
	var d := {"health": health, "air": air, "hunger": hunger, "exhaustion": exhaustion}
	if not effects.is_empty():
		d["effects"] = effects.duplicate()
	return d


func from_data(d: Dictionary) -> void:
	health = clampi(int(d.get("health", max_health)), 1, max_health)
	air = clampf(float(d.get("air", MAX_AIR)), 0.0, MAX_AIR)
	hunger = clampi(int(d.get("hunger", MAX_HUNGER)), 0, MAX_HUNGER)
	exhaustion = clampf(float(d.get("exhaustion", 0.0)), 0.0, 1.0)
	effects.clear()
	var ef: Dictionary = d.get("effects", {})
	for e in ef:
		effects[String(e)] = float(ef[e])
	dead = false
	changed.emit()


static func death_message(cause: String) -> String:
	match cause:
		"fall": return "You hit the ground too hard"
		"lava": return "You tried to swim in lava"
		"fire": return "You burned to death"
		"drown": return "You drowned"
		"void": return "You fell out of the world"
		"explosion": return "You were blown up"
		"arrow": return "You were shot"
		"ember": return "You were burned by a Cinderwisp"
		"frost": return "You were frozen by a Frostling"
		"shadow", "boss": return "You fell to the Hollow King"
		"mob": return "You were slain"
		"player": return "You were beaten by another player"
		"starve": return "You starved to death"
	return "You died"
