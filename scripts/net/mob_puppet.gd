class_name MobPuppet
extends Node3D
## A joiner's copy of a creature that lives on the host. It only shows what
## the host reports (position, facing, attack swing, fuse, fire, death) and
## passes the joiner's hits to the host, which decides the damage.

const FLAG_DEAD := 1
const FLAG_BURNING := 2

var net_id := 0
var def: MobRegistry.MobDef
var body: VoxelBody
var vitals := Vitals.new()
var model: MobModel
var target_pos := Vector3.ZERO
var target_yaw := 0.0
var pitch := 0.0
var attack := 0.0
var fuse := 0.0
var burning := false
var _hurt_seq := -1
var _dead_t := 0.0
var _has_pos := false
var _speed := 0.0
var in_love := false
var profession := -1
var _heart_t := 0.0
## The joiner riding it (Phase 19), if any.
var rider: Node3D = null
## The joiner sitting behind (Phase 23), if any.
var passenger: Node3D = null


## Where its rider sits (seat 1: the passenger, behind).
func seat_position(seat: int = 0) -> Vector3:
	var p := position + Vector3(0, def.height * 0.82, 0)
	if seat == 1:
		p += Vector3(sin(rotation.y), 0, cos(rotation.y)) * (def.half_width * 0.9 + 0.1)
	return p


func setup(id: int, p_def: MobRegistry.MobDef, world) -> void:
	net_id = id
	def = p_def
	name = "Puppet_%d" % id
	body = VoxelBody.new(world, p_def.half_width, p_def.height)
	vitals.max_health = p_def.max_health
	vitals.health = p_def.max_health


func _ready() -> void:
	add_to_group("mobs")
	model = MobModel.new()
	model.name = "Model"
	add_child(model)
	model.build(def)
	var el := EntityLight.new()
	el.name = "Light"
	add_child(el)


## Host state: flags bit 0 dead, bit 1 burning, bits 2-3 hurt counter,
## bits 4-11 attack swing, bits 12-19 fuse.
func push(pos: Vector3, yaw: float, p_pitch: float, flags: int) -> void:
	if not _has_pos or pos.distance_to(target_pos) > 8.0:
		position = pos
		_has_pos = true
	target_pos = pos
	body.position = pos
	target_yaw = yaw
	pitch = p_pitch
	burning = (flags & FLAG_BURNING) != 0
	var sc := (Mob.BABY_SCALE if (flags & (1 << 20)) != 0 else 1.0) * def.model_scale
	if model != null:
		model.scale = Vector3(sc, sc, sc)
	if def.trader and profession != (flags >> 22) & 3:
		profession = (flags >> 22) & 3
		if model != null:
			model.tint_role("trim", Trading.PROFESSIONS[mini(profession, Trading.PROFESSIONS.size() - 1)]["color"])
	if def.boss:
		vitals.health = roundi(float((flags >> 24) & 127) / 127.0 * vitals.max_health)
	elif model != null and (def.pet or def.rideable):
		model.set_role_visible("collar", (flags & (1 << 24)) != 0)
		model.set_role_visible("saddle", (flags & (1 << 25)) != 0)
		model.position.y = -0.12 * def.height if (flags & (1 << 26)) != 0 else 0.0
	in_love = (flags & (1 << 21)) != 0
	attack = float((flags >> 4) & 0xFF) / 255.0
	var new_fuse := float((flags >> 12) & 0xFF) / 255.0
	if fuse <= 0.0 and new_fuse > 0.0:
		Sfx.play("fuse", pos + Vector3(0, 0.8, 0))
	fuse = new_fuse
	var seq := (flags >> 2) & 3
	if _hurt_seq >= 0 and seq != _hurt_seq and model != null:
		model.flash()
		Sfx.play("mob_hurt", pos + Vector3(0, def.height * 0.6, 0), 0.0, clampf(1.9 / maxf(def.height, 0.5), 0.6, 1.8))
	_hurt_seq = seq
	if (flags & FLAG_DEAD) != 0 and not vitals.dead:
		vitals.dead = true
		Sfx.play("mob_death", pos + Vector3(0, def.height * 0.5, 0))
		if model != null:
			model.start_death()


## The joiner fed it: the host decides. Returns true if it eats it.
func feed(item_key: String) -> bool:
	if vitals.dead or not item_key in def.food:
		return false
	var net := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GameState/Net")
	if net != null:
		net.sync.client_feed(net_id, item_key)
	Fx.hearts(get_parent(), position + Vector3(0, def.height + 0.2, 0))
	return true


## The joiner hit it: the host applies the damage.
func hurt(amount: int, _from: Vector3, _cause: String = "player") -> bool:
	if vitals.dead:
		return false
	var net := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GameState/Net")
	if net != null:
		net.sync.client_hit(net_id, amount)
	return true


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	var before := position
	position = position.lerp(target_pos, clampf(dt * 12.0, 0.0, 1.0))
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(dt * 12.0, 0.0, 1.0))
	var moved := Vector2(position.x - before.x, position.z - before.z).length() / maxf(dt, 0.001)
	_speed = lerpf(_speed, moved, clampf(dt * 10.0, 0.0, 1.0))
	if model != null:
		if def.aquatic:
			# Sea creatures tilt their whole body (pitch carries the swim angle).
			model.rotation.x = lerpf(model.rotation.x, pitch, clampf(dt * 8.0, 0.0, 1.0))
			model.animate(dt, maxf(_speed, 0.6) if not vitals.dead else 0.0, attack, fuse, 0.0, burning)
		else:
			model.animate(dt, _speed if not vitals.dead else 0.0, attack, fuse, pitch, burning)
	if in_love:
		_heart_t -= dt
		if _heart_t <= 0.0:
			_heart_t = 1.5
			Fx.hearts(get_parent(), position + Vector3(0, def.height + 0.2, 0))
	if vitals.dead:
		_dead_t += dt
		if _dead_t > 1.2:
			queue_free()
