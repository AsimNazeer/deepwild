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

const INVULN_TIME := 0.5
const MAX_AIR := 15.0
const SAFE_FALL := 3.0
const LAVA_DAMAGE := 4
const BURN_TIME := 4.0
const DROWN_INTERVAL := 1.0
const VOID_Y := -40.0
const REGEN_DELAY := 5.0
const REGEN_INTERVAL := 3.0

var max_health := 20
var health := 20
var air := MAX_AIR
var dead := false
var invuln := 0.0
var burning := 0.0
## Natural regeneration (player only until hunger arrives).
var regenerates := true
## When false (creative mode) no damage is taken at all.
var vulnerable := true
var last_cause := ""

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
	changed.emit()


func hearts() -> float:
	return health / 2.0


## Applies damage. Returns true if it was taken (not blocked by invulnerability).
func damage(amount: int, cause: String, from: Vector3 = Vector3.INF) -> bool:
	if dead or amount <= 0 or not vulnerable:
		return false
	if invuln > 0.0:
		return false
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
	if body.eye_in_water(eye_height):
		air = maxf(0.0, air - dt)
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
	# Slow natural regeneration.
	if regenerates and health < max_health and _since_damage > REGEN_DELAY:
		_regen_timer += dt
		if _regen_timer >= REGEN_INTERVAL:
			_regen_timer = 0.0
			heal(1)
	else:
		_regen_timer = 0.0


func to_data() -> Dictionary:
	return {"health": health, "air": air}


func from_data(d: Dictionary) -> void:
	health = clampi(int(d.get("health", max_health)), 1, max_health)
	air = clampf(float(d.get("air", MAX_AIR)), 0.0, MAX_AIR)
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
		"mob": return "You were slain"
	return "You died"
