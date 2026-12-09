class_name Mob
extends Node3D
## A creature: VoxelBody physics, Vitals health and a small state machine.
## The same class runs every behaviour in MobRegistry (melee, ranged, fuse,
## leaper, passive); `def` decides which branches are used.

signal killed(mob: Mob)

const GRAVITY := 28.0
const JUMP_VELOCITY := 8.2
const LOS_INTERVAL := 0.4
const FUSE_TIME := 1.5
const EXPLOSION_POWER := 3.0
## Animals: a baby grows up in 10 minutes; love lasts 30 s; parents rest 5 min.
const BABY_TIME := 600.0
const LOVE_TIME := 30.0
const BREED_COOLDOWN := 300.0
const BABY_SCALE := 0.55
const TEMPT_RANGE := 9.0

var def: MobRegistry.MobDef
var world: VoxelWorld
var drops_root: Node3D
var body: VoxelBody
var vitals := Vitals.new()
var model: MobModel
var yaw := 0.0
var target: Node3D = null
## Is it currently night (set by the spawner from the game clock).
var is_night := false
var provoked := false
var fuse := 0.0
var age := 0.0
var exploded := false
## Multiplayer: id shared with joiners, and a counter that tells them to flash.
var net_id := 0
var hurt_seq := 0
## Animals: seconds until a baby grows up (0 = adult), love and rest timers.
var baby_left := 0.0
var love := 0.0
var breed_cd := 0.0
var _lay_t := 0.0
var _heart_t := 0.0
var _tempt_t := 0.0
var _tempter: Node3D = null
## Villagers: 0 farmer, 1 smith, 2 scholar (see Trading).
var profession := 0
## Villagers: the middle of their village; they wander back to it.
var home := Vector3.INF
## Village raid (Phase 13): raiders march on raid_center and attack
## villagers as well as players.
var raider := false
var raid_center := Vector3.INF
## Companions (Phase 17): the owner's name ("" = wild), whether a pet
## is sitting, whether a mount wears a saddle and who rides it.
var tamer := ""
var sitting := false
var saddled := false
var rider: Node3D = null
## Phase 23: a second rider sits behind (only while someone steers).
var passenger: Node3D = null
## What hurt it last (pets bite back) and when (msec).
var last_attacker: Node3D = null
var last_attacker_ms := 0
var pet_target: Node3D = null
var _bite_t := 0.0
## Boss: attack pattern timers.
var _boss_t := 0.0
var _boss_phase2 := false
var _summon_t := 0.0
static var _next_net_id := 1

var _wander_target := Vector3.INF
var _wander_timer := 0.0
var _attack_timer := 0.0
var _attack_anim := 0.0
var _los_timer := 0.0
var _has_los := false
var _flee_timer := 0.0
var _flee_from := Vector3.ZERO
var _jump_cooldown := 0.0
var _dead_timer := 0.0
var _look_pitch := 0.0
var _rng := RandomNumberGenerator.new()


static func create(p_def: MobRegistry.MobDef, p_world: VoxelWorld, p_drops: Node3D, pos: Vector3) -> Mob:
	var m := Mob.new()
	m.def = p_def
	m.world = p_world
	m.drops_root = p_drops
	m.body = VoxelBody.new(p_world, p_def.half_width, p_def.height)
	m.body.step_height = 0.6
	m.body.position = pos
	m.position = pos
	m.vitals.max_health = p_def.max_health
	m.vitals.health = p_def.max_health
	m.vitals.regenerates = false
	m.vitals.fire_immune = p_def.fire_immune
	m.vitals.gills = p_def.aquatic
	m.name = "%s_%d" % [p_def.key, m.get_instance_id()]
	m.net_id = _next_net_id
	_next_net_id += 1
	return m


func _ready() -> void:
	add_to_group("mobs")
	add_to_group("living")
	_rng.randomize()
	yaw = _rng.randf() * TAU
	model = MobModel.new()
	model.name = "Model"
	add_child(model)
	model.build(def)
	var el := EntityLight.new()
	el.name = "Light"
	add_child(el)
	vitals.damaged.connect(_on_damaged)
	vitals.died.connect(_on_died)
	_lay_t = _rng.randf_range(300.0, 600.0)
	_apply_size()
	if def.trader:
		set_profession(profession)
	refresh_gear()


func set_profession(p: int) -> void:
	profession = clampi(p, 0, Trading.PROFESSIONS.size() - 1)
	if model != null:
		model.tint_role("trim", Trading.PROFESSIONS[profession]["color"])


func is_baby() -> bool:
	return baby_left > 0.0


func _apply_size() -> void:
	if model != null:
		var sc := (BABY_SCALE if is_baby() else 1.0) * def.model_scale
		model.scale = Vector3(sc, sc, sc)


## Voice pitch: small creatures squeak higher, big ones lower.
func mob_pitch() -> float:
	return clampf(1.9 / maxf(def.height, 0.5), 0.6, 1.8) * randf_range(0.92, 1.08)


## State bits sent to joiners (see MobPuppet.push).
func net_flags() -> int:
	var f := 0
	if vitals.dead:
		f |= 1
	if vitals.burning > 0.0:
		f |= 2
	f |= (hurt_seq & 3) << 2
	f |= (clampi(int(_attack_anim * 255.0), 0, 255)) << 4
	f |= (clampi(int(fuse / FUSE_TIME * 255.0), 0, 255)) << 12
	if is_baby():
		f |= 1 << 20
	if love > 0.0:
		f |= 1 << 21
	f |= (profession & 3) << 22
	if def.boss:
		f |= (clampi(int(float(vitals.health) / vitals.max_health * 127.0), 0, 127)) << 24
	else:
		if tamer != "":
			f |= 1 << 24
		if saddled:
			f |= 1 << 25
		if sitting:
			f |= 1 << 26
	return f


func is_hostile_now() -> bool:
	if not def.hostile:
		return false
	if def.day_neutral and not is_night and not provoked:
		# Crawlers in the dark (underground) stay aggressive in daytime.
		return _is_dark_here()
	return true


func _is_dark_here() -> bool:
	var sy := world.surface_y(floori(body.position.x), floori(body.position.z))
	return sy >= 0 and body.position.y < sy - 4


func _process(dt: float) -> void:
	var _perf_t := Time.get_ticks_usec()
	_process_body(dt)
	Perf.add("mobs", _perf_t)


## Far-away idle creatures think every third frame (Phase 11 performance).
const LOD_DIST := 40.0
var _near_timer := 0.5
var _near_dist := 0.0
var _lod_acc := 0.0
var _lod_frames := 0


func _process_body(dt: float) -> void:
	dt = minf(dt, 0.05)
	if rider != null:
		if is_instance_valid(rider) and not vitals.dead:
			if passenger != null and not is_instance_valid(passenger):
				passenger = null
			return  # the rider drives it (ride_step)
		rider = null
	if passenger != null:
		drop_passenger()
	if world == null or not world.is_loaded_at(floori(body.position.x), floori(body.position.z)):
		return
	_near_timer -= dt
	if _near_timer <= 0.0:
		_near_timer = 0.5
		_near_dist = INF
		for pl in get_tree().get_nodes_in_group("player"):
			_near_dist = minf(_near_dist, pl.body.position.distance_to(body.position))
	if _near_dist > LOD_DIST and target == null and not def.boss and not vitals.dead:
		_lod_acc += dt
		_lod_frames += 1
		if _lod_frames < 3:
			return
		dt = minf(_lod_acc, 0.15)
	_lod_acc = 0.0
	_lod_frames = 0
	update(dt)


## One AI + physics step. Public so tests can drive mobs without frames.
func update(dt: float) -> void:
	age += dt
	if vitals.dead:
		_dead_timer += dt
		body.velocity.x *= 0.9
		body.velocity.z *= 0.9
		body.velocity.y -= GRAVITY * dt
		body.move(dt)
		position = body.position
		model.animate(dt, 0.0, 0.0, 0.0, 0.0, false)
		if _dead_timer > 1.0:
			queue_free()
		return
	_attack_timer = maxf(0.0, _attack_timer - dt)
	_attack_anim = maxf(0.0, _attack_anim - dt * 3.0)
	_jump_cooldown = maxf(0.0, _jump_cooldown - dt)
	_flee_timer = maxf(0.0, _flee_timer - dt)
	_update_sun(dt)
	vitals.update(dt, body, def.eye_height)
	if vitals.dead:
		return
	_pick_target(dt)
	if def.aquatic:
		_sea_update(dt)
		return
	var wish := Vector3.ZERO
	var speed := def.walk_speed
	match def.behaviour:
		"passive":
			_animal_timers(dt)
			var pw := _pet_ai(dt) if def.pet and tamer != "" else Vector3.INF
			if pw != Vector3.INF:
				wish = pw
				speed = _pet_speed
			elif _flee_timer > 0.0:
				wish = _flat(body.position - _flee_from)
				speed = def.chase_speed
			else:
				var aw := _animal_wish(dt)
				if aw != Vector3.INF:
					wish = aw
					speed = def.walk_speed * 1.4
				else:
					wish = _wander(dt)
		"ranged":
			wish = _ranged(dt)
			speed = def.chase_speed
		"fuse":
			wish = _fuse_ai(dt)
			speed = def.chase_speed
		"boss":
			wish = _boss_ai(dt)
			speed = def.chase_speed * (1.35 if _boss_phase2 else 1.0)
		_:
			wish = _melee(dt)
			if target != null:
				speed = def.chase_speed
	if exploded:
		return
	if target == null and def.behaviour != "passive" and _flee_timer <= 0.0:
		if raider and raid_center != Vector3.INF and _flat(raid_center - body.position).length() > 0.0 \
				and Vector2(raid_center.x - body.position.x, raid_center.z - body.position.z).length() > 5.0:
			wish = _flat(raid_center - body.position)
			speed = def.chase_speed
		else:
			wish = _wander(dt)
			speed = def.walk_speed
	_move(dt, wish, speed)
	position = body.position
	rotation.y = yaw
	var hspeed := Vector2(body.velocity.x, body.velocity.z).length()
	model.animate(dt, hspeed, _attack_anim, fuse / FUSE_TIME, _look_pitch, vitals.burning > 0.0)


# ------------------------------------------------------------------ senses

func _pick_target(dt: float) -> void:
	if not is_hostile_now():
		target = null
		return
	if target != null:
		if not is_instance_valid(target) or _target_gone(target) or (target.has_method("is_creative") and target.is_creative()) \
				or target.body.position.distance_to(body.position) > def.follow_range * 1.5:
			target = null
	if target == null:
		var best := def.follow_range
		for p in get_tree().get_nodes_in_group("player"):
			if p.dead or p.is_creative():
				continue
			var d: float = p.body.position.distance_to(body.position)
			if d < best:
				best = d
				target = p
		if raider and target == null:
			# Raiders also go for the villagers.
			var sp := get_parent()
			if sp != null and sp.has_method("mobs"):
				for m in sp.mobs():
					if m == self or not m.def.trader or m.vitals.dead:
						continue
					var d2: float = m.body.position.distance_to(body.position)
					if d2 < best:
						best = d2
						target = m
	_los_timer -= dt
	if target != null and _los_timer <= 0.0:
		_los_timer = LOS_INTERVAL
		_has_los = line_of_sight(target.eye_position())


func _target_gone(t: Node3D) -> bool:
	if "dead" in t and t.dead:
		return true
	return "vitals" in t and t.vitals != null and t.vitals.dead


func eye_position() -> Vector3:
	return body.position + Vector3(0, def.eye_height, 0)


func line_of_sight(to: Vector3) -> bool:
	var from := eye_position()
	var d := from.distance_to(to)
	if d < 0.01:
		return true
	var hit := VoxelRaycast.cast(world, from, to - from, d)
	return hit == null or BlockRegistry.solid_tbl[hit.id] == 0


func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length_squared() > 0.0001 else Vector3.ZERO


func _to_target() -> Vector3:
	return target.body.position - body.position


# ------------------------------------------------------------------ behaviours

func _wander(dt: float) -> Vector3:
	_wander_timer -= dt
	if _wander_timer <= 0.0:
		_wander_timer = _rng.randf_range(3.0, 8.0)
		_wander_target = pick_wander_target()
	if _wander_target == Vector3.INF:
		return Vector3.ZERO
	var d := _wander_target - body.position
	d.y = 0.0
	if d.length() < 0.8:
		_wander_target = Vector3.INF
		return Vector3.ZERO
	var dir := d.normalized()
	if _drop_ahead(dir) > 3:
		_wander_target = Vector3.INF
		return Vector3.ZERO
	return dir


## Where to stroll next (INF = stand still a while). Villagers far from
## their village head back to it.
func pick_wander_target() -> Vector3:
	if home != Vector3.INF and Vector2(body.position.x - home.x, body.position.z - home.z).length() > 14.0:
		return home + Vector3(_rng.randf_range(-6, 6), 0, _rng.randf_range(-6, 6))
	if _rng.randf() < 0.35:
		return Vector3.INF
	var a := _rng.randf() * TAU
	return body.position + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(3.0, 9.0)


func _melee(_dt: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var to := _to_target()
	var dist := Vector2(to.x, to.z).length()
	_look_pitch = atan2(target.eye_position().y - eye_position().y, maxf(dist, 0.1))
	if dist < def.attack_range and absf(to.y) < 2.0:
		if _attack_timer <= 0.0:
			_attack_timer = def.attack_cooldown
			_attack_anim = 1.0
			if target.vitals.damage(def.damage, "mob", body.position):
				Mob.note_attack(self, target)
		if def.behaviour == "leaper" or dist < def.attack_range * 0.6:
			return _flat(to) * 0.2
	# Leapers pounce from a few blocks away.
	if def.behaviour == "leaper" and dist < 4.0 and dist > 1.5 and body.on_ground and _jump_cooldown <= 0.0:
		_jump_cooldown = 1.6
		var f := _flat(to)
		body.velocity = Vector3(f.x * 7.0, 6.5, f.z * 7.0)
	return _flat(to)


func _ranged(dt: float) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var to := _to_target()
	var dist := Vector2(to.x, to.z).length()
	yaw = atan2(-to.x, -to.z)
	var move := Vector3.ZERO
	if not _has_los or dist > 12.0:
		move = _flat(to)
	elif dist < 6.0:
		move = -_flat(to)
	else:
		# Strafe slowly while in range.
		var side := Vector3(to.z, 0, -to.x).normalized()
		move = side * (0.4 if int(age / 3.0) % 2 == 0 else -0.4)
	if _has_los and dist < def.attack_range and _attack_timer <= 0.0:
		_attack_timer = def.attack_cooldown + _rng.randf_range(-0.3, 0.3)
		_attack_anim = 1.0
		shoot_at(target.body.position + Vector3(0, 1.2, 0))
	return move


## Fires an arrow (or bolt) that accounts for gravity drop over the distance.
func shoot_at(aim: Vector3) -> Arrow:
	var from := eye_position() + Vector3(0, -0.15, 0)
	var speed := 24.0 if def.projectile == "arrow" else 15.0
	var d := aim - from
	var flat := Vector2(d.x, d.z).length()
	var t := flat / speed
	aim.y += 0.5 * Arrow.gravity_of(def.projectile) * t * t
	var dir := (aim - from).normalized()
	var spread := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * 0.02
	var parent: Node = get_parent() if get_parent() != null else self
	return Arrow.fire(parent, world, from + dir * 0.6 * def.model_scale, (dir + spread).normalized() * speed, def.damage, self, def.projectile)


## The Hollow King: walks at you and slams (hurts everyone close), hurls
## shadow bolts from range and, below half health, calls Gloomstalkers and
## grows faster.
func _boss_ai(dt: float) -> Vector3:
	_boss_t -= dt
	_summon_t -= dt
	if not _boss_phase2 and vitals.health <= vitals.max_health / 2:
		_boss_phase2 = true
		_summon_t = 0.0
		Sfx.play("thunder", body.position, 2.0, 0.6)
	if target == null:
		return Vector3.ZERO
	if _boss_phase2 and _summon_t <= 0.0:
		_summon_t = 25.0
		summon_minions(2)
	var to := _to_target()
	var dist := Vector2(to.x, to.z).length()
	yaw = lerp_angle(yaw, atan2(-to.x, -to.z), clampf(dt * 4.0, 0.0, 1.0))
	if dist < def.attack_range and _attack_timer <= 0.0:
		_attack_timer = def.attack_cooldown
		_attack_anim = 1.0
		slam()
		return Vector3.ZERO
	if dist > 6.0 and _boss_t <= 0.0 and _has_los:
		_boss_t = 1.4 if _boss_phase2 else 2.4
		_attack_anim = 1.0
		shoot_at(target.eye_position())
		if _boss_phase2:
			var side := Vector3(to.z, 0, -to.x).normalized() * 2.5
			shoot_at(target.eye_position() + side)
			shoot_at(target.eye_position() - side)
	return _flat(to) if dist > def.attack_range * 0.7 else Vector3.ZERO


## Boss ground slam: damages and throws back everything living within 4.5 m.
func slam() -> int:
	var hit := 0
	Sfx.play("explosion", body.position, -6.0, 0.7)
	if drops_root != null:
		Fx.block_break(drops_root, world, Vector3i(body.position.floor()) + Vector3i(0, -1, 0), world.get_block(floori(body.position.x), floori(body.position.y) - 1, floori(body.position.z)))
	for n in get_tree().get_nodes_in_group("living"):
		if n == self or n.vitals.dead or (n is Mob and n.def.key == "gloomstalker"):
			continue
		var d: Vector3 = n.body.position - body.position
		if d.length() < 4.5:
			if n.vitals.damage(def.damage, "boss", body.position):
				hit += 1
				d.y = 0.0
				n.body.velocity += d.normalized() * 9.0 + Vector3(0, 6.0, 0)
	return hit


func summon_minions(n: int) -> Array:
	var out := []
	var sp := get_parent()
	if sp == null or not sp.has_method("spawn"):
		return out
	for i in n:
		var a := _rng.randf() * TAU
		var p := body.position + Vector3(cos(a) * 3.5, 0.5, sin(a) * 3.5)
		out.append(sp.spawn("gloomstalker", p))
	Sfx.play("rift", body.position, 0.0, 0.6)
	return out


func _fuse_ai(dt: float) -> Vector3:
	if target == null:
		fuse = maxf(0.0, fuse - dt)
		return Vector3.ZERO
	var to := _to_target()
	var dist := to.length()
	if dist < def.attack_range or (fuse > 0.0 and dist < 6.0):
		if fuse <= 0.0:
			Sfx.play("fuse", body.position + Vector3(0, 0.8, 0))
		fuse += dt
		if fuse >= FUSE_TIME:
			detonate()
		return Vector3.ZERO
	fuse = maxf(0.0, fuse - dt)
	return _flat(to)


func detonate() -> void:
	if exploded:
		return
	exploded = true
	var parent: Node = get_parent() if get_parent() != null else self
	vitals.dead = true
	remove_from_group("living")
	Explosion.explode(world, parent, body.position + Vector3(0, 0.6, 0), EXPLOSION_POWER, drops_root)
	queue_free()


# ------------------------------------------------------------------ movement

func _move(dt: float, wish: Vector3, speed: float) -> void:
	if wish != Vector3.ZERO and def.behaviour != "ranged":
		var want := atan2(-wish.x, -wish.z)
		yaw = lerp_angle(yaw, want, clampf(dt * 8.0, 0.0, 1.0))
	var v := body.velocity
	var tv := wish * speed
	var accel := 10.0 if body.on_ground else 2.0
	v.x = lerpf(v.x, tv.x, clampf(dt * accel, 0.0, 1.0))
	v.z = lerpf(v.z, tv.z, clampf(dt * accel, 0.0, 1.0))
	if body.in_water or body.in_lava:
		v.y = minf(v.y + 18.0 * dt, 2.0)  # bob up to the surface
		v.x *= 0.7
		v.z *= 0.7
	else:
		v.y = maxf(v.y - GRAVITY * dt, -50.0)
	body.velocity = v
	var before := body.position
	body.move(dt)
	# Blocked horizontally: jump a one-block step, or climb (crawlers).
	var moved := Vector2(body.position.x - before.x, body.position.z - before.z).length()
	var wanted := Vector2(tv.x, tv.z).length() * dt
	if wish != Vector3.ZERO and wanted > 0.0 and moved < wanted * 0.3:
		if def.climbs:
			body.velocity.y = 3.0
		elif body.on_ground and _jump_cooldown <= 0.0:
			body.velocity.y = JUMP_VELOCITY
			_jump_cooldown = 0.4
	_separate()


## Blocks of drop in front (stops walking off cliffs while wandering).
func _drop_ahead(dir: Vector3) -> int:
	var p := body.position + dir * (def.half_width + 0.6)
	var x := floori(p.x)
	var z := floori(p.z)
	var y := floori(body.position.y)
	for i in 6:
		if world.is_solid(x, y - 1 - i, z):
			return i
	return 6


## Soft push-apart so mobs do not stack inside each other.
func _separate() -> void:
	for n in get_tree().get_nodes_in_group("mobs"):
		if n == self or n.vitals.dead:
			continue
		var d: Vector3 = body.position - n.body.position
		d.y = 0.0
		var min_d: float = def.half_width + n.def.half_width
		var l: float = d.length()
		if l < min_d and l > 0.001:
			body.velocity += d / l * (min_d - l) * 6.0


func _update_sun(dt: float) -> void:
	if not def.burns_in_sun or is_night or body.in_water:
		return
	if Weather.current != null and Weather.current.rain_at(world, body.position + Vector3(0, def.height, 0)):
		return
	var hx := floori(body.position.x)
	var hz := floori(body.position.z)
	var top := world.surface_y(hx, hz)
	if top >= 0 and body.position.y + def.height >= top + 1:
		vitals.burning = maxf(vitals.burning, 1.0)


# ------------------------------------------------------------------ animals

## Feeding an animal its food: babies grow faster, adults fall in love.
## Returns true if the food was used.
func feed(item_key: String) -> bool:
	if vitals.dead or def.behaviour != "passive" or not item_key in def.food:
		return false
	if is_baby():
		baby_left = maxf(0.0, baby_left - BABY_TIME * 0.1)
		_apply_size()
		_hearts()
		return true
	if love > 0.0 or breed_cd > 0.0:
		return false
	if def.trader and village_full():
		return false
	love = LOVE_TIME
	_hearts()
	Sfx.play("love", body.position + Vector3(0, def.height, 0), -4.0, mob_pitch())
	return true


func _hearts() -> void:
	if drops_root != null:
		Fx.hearts(drops_root, body.position + Vector3(0, def.height + 0.2, 0))


func _animal_timers(dt: float) -> void:
	if baby_left > 0.0:
		baby_left = maxf(0.0, baby_left - dt)
		if baby_left == 0.0:
			_apply_size()
	breed_cd = maxf(0.0, breed_cd - dt)
	if love > 0.0:
		love = maxf(0.0, love - dt)
		_heart_t -= dt
		if _heart_t <= 0.0:
			_heart_t = 1.5
			_hearts()
	if def.lays != "" and not is_baby():
		_lay_t -= dt
		if _lay_t <= 0.0:
			_lay_t = _rng.randf_range(300.0, 600.0)
			if drops_root != null and ItemRegistry.exists(def.lays):
				DroppedItem.spawn(drops_root, world, body.position + Vector3(0, 0.3, 0), ItemStack.new(def.lays, 1), Vector3(0, 1.0, 0))
				Sfx.play("pickup", body.position, -6.0, 0.6)


## Where an animal wants to go: its mate, or a player holding its food.
## Vector3.INF = nothing special (wander).
func _animal_wish(dt: float) -> Vector3:
	var sp := get_parent()
	if love > 0.0:
		var mate := find_mate()
		if mate != null:
			var d := mate.body.position - body.position
			d.y = 0.0
			if d.length() < 1.2 + def.half_width * 2.0:
				breed_with(mate)
				return Vector3.ZERO
			return d.normalized()
	_tempt_t -= dt
	if _tempt_t <= 0.0:
		_tempt_t = 0.5
		_tempter = null
		var near_threat: Node3D = null
		if sp != null and sp.has_method("players"):
			for p in sp.players():
				var dist: float = p.body.position.distance_to(body.position)
				var held := String(p.held_key()) if p.has_method("held_key") else ""
				if dist < TEMPT_RANGE and held in def.food:
					_tempter = p
					break
				if def.skittish and dist < 5.0 and near_threat == null:
					near_threat = p
		if _tempter == null and near_threat != null:
			_flee_timer = 1.5
			_flee_from = near_threat.body.position
	if _tempter != null and is_instance_valid(_tempter):
		var d2: Vector3 = _tempter.body.position - body.position
		d2.y = 0.0
		if d2.length() < 2.0:
			yaw = atan2(-d2.x, -d2.z)
			return Vector3.ZERO
		return d2.normalized()
	return Vector3.INF


## Another adult of our kind, also in love, within 8 blocks.
func find_mate() -> Mob:
	var best: Mob = null
	var best_d := 8.0
	for n in get_tree().get_nodes_in_group("mobs"):
		if n == self or not (n is Mob):
			continue
		var o: Mob = n
		if o.def != def or o.love <= 0.0 or o.is_baby() or o.vitals.dead:
			continue
		var d := o.body.position.distance_to(body.position)
		if d < best_d:
			best_d = d
			best = o
	return best


const VILLAGE_MAX := 10


## Wayfolk only have children while their village has fewer than 10.
func village_full() -> bool:
	var sp := get_parent()
	if sp == null or not sp.has_method("mobs"):
		return false
	var centre := home if home != Vector3.INF else body.position
	var n := 0
	for m in sp.mobs():
		if m.def.trader and not m.vitals.dead and m.body.position.distance_to(centre) < 48.0:
			n += 1
	return n >= VILLAGE_MAX


## Two animals in love make a baby between them.
func breed_with(mate: Mob) -> Mob:
	love = 0.0
	mate.love = 0.0
	breed_cd = BREED_COOLDOWN
	mate.breed_cd = BREED_COOLDOWN
	var sp := get_parent()
	if sp == null or not sp.has_method("spawn"):
		return null
	var at := (body.position + mate.body.position) * 0.5
	var baby: Mob = sp.spawn(def.key, at + Vector3(0, 0.05, 0))
	if baby != null:
		baby.baby_left = BABY_TIME
		baby._apply_size()
		baby._hearts()
		if def.trader:
			baby.home = home if home != Vector3.INF else at
			baby.set_profession(_rng.randi_range(0, Trading.PROFESSIONS.size() - 1))
	return baby


# ------------------------------------------------------------------ sea (Phase 20)

## Nose up / down while swimming (radians).
var swim_pitch := 0.0
var _sting_timer := 0.0
var _flop_timer := 0.0


func _sea_update(dt: float) -> void:
	_sting_timer = maxf(0.0, _sting_timer - dt)
	var speed := def.walk_speed
	var wish := Vector3.ZERO
	if not body.in_water:
		# Stranded: flop about and slide back towards water if it is close.
		_flop_timer -= dt
		var v := body.velocity
		v.y = maxf(v.y - GRAVITY * dt, -50.0)
		v.x *= 0.96
		v.z *= 0.96
		if body.on_ground and _flop_timer <= 0.0:
			_flop_timer = _rng.randf_range(0.6, 1.2)
			var a := _rng.randf() * TAU
			v = Vector3(cos(a) * 2.0, 4.5, sin(a) * 2.0)
		body.velocity = v
		body.move(dt)
		swim_pitch = lerpf(swim_pitch, 0.0, clampf(dt * 4.0, 0.0, 1.0))
	else:
		match def.behaviour:
			"swim_hunter":
				if target != null and is_instance_valid(target) and "body" in target and target.body.in_water:
					var to: Vector3 = target.body.position + Vector3(0, 0.6, 0) - (body.position + Vector3(0, def.height * 0.5, 0))
					var dist := to.length()
					wish = to / maxf(dist, 0.001)
					speed = def.chase_speed
					if dist < def.attack_range + 0.4 and _attack_timer <= 0.0:
						_attack_timer = def.attack_cooldown
						_attack_anim = 1.0
						if target.vitals.damage(def.damage, "mob", body.position):
							Mob.note_attack(self, target)
				else:
					wish = _swim_wander(dt)
			"drift":
				wish = _swim_wander(dt)
				_sting_touching()
			_:
				if _flee_timer > 0.0:
					wish = (body.position - _flee_from).normalized()
					speed = def.chase_speed
				else:
					wish = _swim_wander(dt)
					var near := _nearest_player_within(3.0)
					if near != null:
						wish = (body.position - near.body.position).normalized()
						speed = def.chase_speed * 0.6
		_swim_move(dt, wish, speed)
	position = body.position
	rotation.y = yaw
	model.rotation.x = swim_pitch
	model.animate(dt, body.velocity.length(), _attack_anim, 0.0, 0.0, vitals.burning > 0.0)


func _nearest_player_within(r: float) -> Node3D:
	var best: Node3D = null
	var bd := r
	for p in get_tree().get_nodes_in_group("player"):
		if not "body" in p or p.body == null or ("dead" in p and p.dead):
			continue
		var d: float = p.body.position.distance_to(body.position)
		if d < bd:
			bd = d
			best = p
	return best


## Driftbells sting whoever bumps into them (players and land creatures).
func _sting_touching() -> void:
	if _sting_timer > 0.0:
		return
	for n in get_tree().get_nodes_in_group("living"):
		if n == self or not "body" in n or n.body == null or not "vitals" in n or n.vitals == null:
			continue
		if n is Mob and (n as Mob).def.aquatic:
			continue
		if n.has_method("is_creative") and n.is_creative():
			continue
		var c: Vector3 = body.position + Vector3(0, def.height * 0.5, 0)
		var q: Vector3 = n.body.position + Vector3(0, 0.6, 0)
		if Vector2(c.x - q.x, c.z - q.z).length() < def.half_width + 0.45 and absf(c.y - q.y) < 1.1:
			_sting_timer = def.attack_cooldown
			if n.vitals.damage(def.damage, "sting", body.position):
				n.vitals.add_effect("slowness", 3.0)
				Mob.note_attack(self, n)
			return


## A gentle wander that stays inside the water.
func _swim_wander(dt: float) -> Vector3:
	_wander_timer -= dt
	if _wander_timer <= 0.0 or _wander_target == Vector3.INF:
		_wander_timer = _rng.randf_range(2.0, 6.0)
		_wander_target = Vector3.INF
		for i in 4:
			var a := _rng.randf() * TAU
			var t := body.position + Vector3(cos(a), _rng.randf_range(-0.5, 0.5), sin(a)) * _rng.randf_range(2.0, 7.0)
			if is_water_at(t) and is_water_at(t + Vector3(0, 0.6, 0)):
				_wander_target = t
				break
	if _wander_target == Vector3.INF:
		return Vector3.ZERO
	var d := _wander_target - body.position
	if d.length() < 0.6:
		_wander_target = Vector3.INF
		return Vector3.ZERO
	return d.normalized()


func is_water_at(p: Vector3) -> bool:
	return BlockRegistry.is_watery(world.get_block(floori(p.x), floori(p.y), floori(p.z)))


func _swim_move(dt: float, wish: Vector3, speed: float) -> void:
	# Never swim up out of the water.
	var head := body.position + Vector3(0, def.height + 0.15, 0)
	if wish.y > 0.0 and not is_water_at(head):
		wish.y = 0.0
	if wish != Vector3.ZERO:
		yaw = lerp_angle(yaw, atan2(-wish.x, -wish.z), clampf(dt * 5.0, 0.0, 1.0))
		var hl := Vector2(wish.x, wish.z).length()
		swim_pitch = lerpf(swim_pitch, clampf(atan2(wish.y, maxf(hl, 0.001)), -0.7, 0.7), clampf(dt * 4.0, 0.0, 1.0))
	else:
		swim_pitch = lerpf(swim_pitch, 0.0, clampf(dt * 2.0, 0.0, 1.0))
	var tv := wish * speed
	var v := body.velocity.lerp(tv, clampf(dt * 3.0, 0.0, 1.0))
	if wish == Vector3.ZERO:
		v.y = lerpf(v.y, 0.0, clampf(dt * 2.0, 0.0, 1.0))
	body.velocity = v
	body.move(dt)
	_separate()


# ------------------------------------------------------------------ damage

## Called by the player's melee attack and other sources.
func hurt(amount: int, from: Vector3, cause: String = "player") -> bool:
	if not vitals.damage(amount, cause, from):
		return false
	if def.behaviour == "passive" or def.behaviour == "swim":
		if not (def.pet and tamer != ""):
			_flee_timer = 5.0
			_flee_from = from
	else:
		provoked = true
	return true


func _on_damaged(_amount: int, _cause: String, from: Vector3) -> void:
	hurt_seq = (hurt_seq + 1) & 3
	model.flash()
	Sfx.play("mob_hurt", body.position + Vector3(0, def.height * 0.6, 0), 0.0, mob_pitch())
	if from != Vector3.INF and not def.boss:
		var away := body.position - from
		away.y = 0.0
		if away.length_squared() > 0.0001:
			away = away.normalized()
		body.velocity += away * 6.0 + Vector3(0, 4.0, 0)


func _on_died(_cause: String) -> void:
	model.start_death()
	Sfx.play("mob_death", body.position + Vector3(0, def.height * 0.5, 0), 0.0, mob_pitch())
	remove_from_group("living")
	if rider != null and is_instance_valid(rider) and rider.has_method("dismount"):
		rider.dismount()
	drop_passenger()
	if tamer != "":
		var o := owner_node()
		if o != null and o.has_signal("notice"):
			o.notice.emit(Lang.f("Your %s died", [def.display_name]))
	if drops_root != null and saddled:
		DroppedItem.spawn(drops_root, world, body.position + Vector3(0, 0.8, 0), ItemStack.new("saddle", 1), Vector3(0, 3.0, 0))
	if drops_root != null and not exploded and not is_baby():
		for dr in def.drops:
			var n := _rng.randi_range(int(dr[1]), int(dr[2]))
			if n > 0 and ItemRegistry.exists(dr[0]):
				DroppedItem.spawn(drops_root, world, body.position + Vector3(0, 0.5, 0), ItemStack.new(dr[0], n),
						Vector3(_rng.randf_range(-1.5, 1.5), 3.0, _rng.randf_range(-1.5, 1.5)))
	killed.emit(self)


# ------------------------------------------------------------------ companions (Phase 17)

const PET_FOLLOW := 4.0
const PET_TELEPORT := 24.0
## Pets forget a fight after this long (msec) and do not chase further
## than this from their keeper.
const PET_MEMORY_MS := 10000
const PET_LEASH := 20.0
var _pet_speed := 1.4


## Remembers who hit whom, for pets that defend or help their keeper.
static func note_attack(attacker: Node, victim: Node) -> void:
	var now := Time.get_ticks_msec()
	if victim != null and is_instance_valid(victim) and "last_attacker" in victim:
		victim.last_attacker = attacker
		victim.last_attacker_ms = now
	if attacker != null and is_instance_valid(attacker) and "last_attacked" in attacker:
		attacker.last_attacked = victim
		attacker.last_attacked_ms = now


func is_tamed() -> bool:
	return tamer != ""


## Shows the collar and saddle parts to match the state.
func refresh_gear() -> void:
	if model == null:
		return
	model.set_role_visible("collar", tamer != "")
	model.set_role_visible("saddle", saddled)
	model.position.y = -0.12 * def.height if sitting else 0.0


## The player who owns it, if they are here. In single player the only
## player is the keeper even if they changed their name.
func owner_node() -> Node3D:
	if tamer == "" or not is_inside_tree():
		return null
	var list := get_tree().get_nodes_in_group("player")
	for p in list:
		if "player_name" in p and String(p.player_name) == tamer:
			return p
	if list.size() == 1 and list[0] is Player:
		return list[0]
	return null


func is_owned_by(p: Node) -> bool:
	return tamer != "" and p != null and owner_node() == p


## One try at taming with the creature's tame item. Returns true if it is
## now tamed by `p`.
func try_tame(p: Node, roll: float = -1.0) -> bool:
	if vitals.dead or tamer != "" or is_baby():
		return false
	if roll < 0.0:
		roll = _rng.randf()
	if roll >= def.tame_chance:
		return false
	tamer = String(p.player_name) if "player_name" in p and String(p.player_name) != "" else "Player"
	sitting = false
	_flee_timer = 0.0
	vitals.health = vitals.max_health
	refresh_gear()
	_hearts()
	Sfx.play("love", body.position + Vector3(0, def.height, 0), -2.0, mob_pitch())
	return true


## Heals a tamed creature with one of its foods. Returns true if eaten.
func heal_with(item_key: String) -> bool:
	if vitals.dead or tamer == "" or not item_key in def.heal_foods or vitals.health >= vitals.max_health:
		return false
	vitals.health = mini(vitals.max_health, vitals.health + 6)
	_hearts()
	return true


func toggle_sit() -> void:
	sitting = not sitting
	pet_target = null
	body.velocity.x = 0.0
	body.velocity.z = 0.0
	refresh_gear()


## Tamed pet: sit, fight, follow, or (INF) let the animal code wander.
func _pet_ai(dt: float) -> Vector3:
	_bite_t = maxf(0.0, _bite_t - dt)
	if sitting:
		_pet_speed = 0.0
		return Vector3.ZERO
	var keeper := owner_node()
	_choose_pet_target(keeper)
	if pet_target != null:
		var to: Vector3 = pet_target.body.position - body.position
		var dist := Vector2(to.x, to.z).length()
		_look_pitch = atan2(pet_target.eye_position().y - eye_position().y, maxf(dist, 0.1))
		var reach: float = def.attack_range + float(pet_target.def.half_width)
		if dist < reach and absf(to.y) < 2.0:
			if _bite_t <= 0.0:
				_bite_t = def.attack_cooldown
				_attack_anim = 1.0
				if pet_target.hurt(def.damage, body.position, "pet"):
					Mob.note_attack(self, pet_target)
			_pet_speed = def.walk_speed
			return _flat(to) * 0.2
		_pet_speed = def.chase_speed
		return _flat(to)
	if keeper == null:
		return Vector3.INF
	var d: Vector3 = keeper.body.position - body.position
	var flat_d := Vector2(d.x, d.z).length()
	var flies: bool = "flying" in keeper and keeper.flying
	if flat_d > PET_TELEPORT and not flies:
		teleport_near(keeper.body.position)
		return Vector3.ZERO
	if flat_d > PET_FOLLOW:
		_pet_speed = def.chase_speed if flat_d > 9.0 else def.walk_speed * 2.2
		return _flat(d)
	# Close by: stay and face the owner (no wandering off).
	_pet_speed = def.walk_speed
	if flat_d > 0.5:
		yaw = lerp_angle(yaw, atan2(-d.x, -d.z), clampf(dt * 4.0, 0.0, 1.0))
	return Vector3.ZERO


func _valid_foe(m: Variant, keeper: Node3D) -> bool:
	if m == null or not is_instance_valid(m) or not (m is Mob) or m == self:
		return false
	var mob: Mob = m
	if mob.vitals.dead or mob.tamer == tamer:
		return false
	var centre: Vector3 = keeper.body.position if keeper != null else body.position
	return mob.body.position.distance_to(centre) < PET_LEASH


func _choose_pet_target(keeper: Node3D) -> void:
	if pet_target != null and not _valid_foe(pet_target, keeper):
		pet_target = null
	if pet_target != null:
		return
	var now := Time.get_ticks_msec()
	if keeper != null:
		if "last_attacker" in keeper and now - int(keeper.last_attacker_ms) < PET_MEMORY_MS and _valid_foe(keeper.last_attacker, keeper):
			pet_target = keeper.last_attacker
			return
		if "last_attacked" in keeper and now - int(keeper.last_attacked_ms) < PET_MEMORY_MS and _valid_foe(keeper.last_attacked, keeper):
			pet_target = keeper.last_attacked
			return
	if now - last_attacker_ms < PET_MEMORY_MS and _valid_foe(last_attacker, keeper):
		pet_target = last_attacker


## Jumps the pet to a free spot next to `at` (it lost its keeper).
func teleport_near(at: Vector3) -> bool:
	for k in 12:
		var a := float(k) * TAU / 12.0
		var p := at + Vector3(cos(a), 0, sin(a)) * (1.5 + float(k % 2))
		var x := floori(p.x)
		var z := floori(p.z)
		for dy in [0, 1, -1, 2]:
			var y: int = floori(at.y) + dy
			if world.is_solid(x, y - 1, z) and not world.is_solid(x, y, z) and not world.is_solid(x, y + 1, z):
				body.position = Vector3(x + 0.5, y + 0.01, z + 0.5)
				body.velocity = Vector3.ZERO
				position = body.position
				return true
	return false


## The seat of a mount in world space (seat 1: the passenger, behind).
func seat_position(seat: int = 0) -> Vector3:
	var p := body.position + Vector3(0, def.height * 0.82, 0)
	if seat == 1:
		p += Vector3(sin(yaw), 0, cos(yaw)) * (def.half_width * 0.9 + 0.1)
	return p


## The passenger gets off (the rider left, or the mount died).
func drop_passenger() -> void:
	var ps := passenger
	passenger = null
	if ps != null and is_instance_valid(ps) and ps.has_method("dismount") and "riding" in ps and ps.riding == self:
		ps.dismount()


## A step of a ridden mount: the rider steers (`wish` in world space) and
## jumps; the mount runs its own physics.
func ride_step(dt: float, wish: Vector3, jump: bool) -> void:
	dt = minf(dt, 0.05)
	if world == null or not world.is_loaded_at(floori(body.position.x), floori(body.position.z)):
		return
	_jump_cooldown = maxf(0.0, _jump_cooldown - dt)
	vitals.update(dt, body, def.eye_height)
	if vitals.dead:
		return
	if jump and body.on_ground and not body.in_water:
		body.velocity.y = def.ride_jump
		_jump_cooldown = 0.3
	var sp := def.ride_speed * (0.35 if body.in_water else 1.0)
	_move(dt, wish, sp)
	position = body.position
	rotation.y = yaw
	model.animate(dt, Vector2(body.velocity.x, body.velocity.z).length(), 0.0, 0.0, 0.0, vitals.burning > 0.0)
