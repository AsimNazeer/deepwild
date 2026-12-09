class_name Boat
extends Node3D
## A wooden boat (Phase 15). Place it on water with a Wooden Boat item,
## right-click it to sit in, steer with forward/back where you look, press
## Sneak to get out. Two hits break it back into an item. It floats on the
## water surface, is fast on water and slow when dragged over land.

const WATER_SPEED := 8.0
const LAND_SPEED := 1.2
const HALF_WIDTH := 0.65
const HEIGHT := 0.6
## How deep the hull sits in the water.
const DRAFT := 0.3
const SEAT := 0.25
const PASSENGER_BACK := 0.55

var world: VoxelWorld
var body: VoxelBody
var yaw := 0.0
var rider: Node = null
## Phase 23: a second person sits behind the rower.
var passenger: Node = null
var hits := 0
var _hit_t := 0.0
var _model: Node3D
## True while floating (tests).
var afloat := false
## Multiplayer (Phase 19): id shared with joiners. On a joiner the boat is
## a copy (`remote`) that only shows where the host says it is.
var net_id := 0
var remote := false
var _target_pos := Vector3.ZERO
var _target_yaw := 0.0
static var _next_net_id := 1


func setup(p_world: VoxelWorld, pos: Vector3, p_yaw: float) -> void:
	world = p_world
	body = VoxelBody.new(world, HALF_WIDTH, HEIGHT)
	body.position = pos
	yaw = p_yaw
	add_to_group("boats")
	net_id = _next_net_id
	_next_net_id += 1
	_target_pos = pos
	_target_yaw = p_yaw
	_build_model()
	_sync()


func _build_model() -> void:
	_model = Node3D.new()
	add_child(_model)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("9a6a38")
	wood.roughness = 0.9
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color("6a4422")
	dark.roughness = 0.9
	# Bottom, two long sides, bow and stern, and a seat.
	for part in [
			[Vector3(1.2, 0.1, 1.9), Vector3(0, 0.05, 0), wood],
			[Vector3(0.1, 0.45, 2.0), Vector3(0.6, 0.27, 0), dark],
			[Vector3(0.1, 0.45, 2.0), Vector3(-0.6, 0.27, 0), dark],
			[Vector3(1.3, 0.45, 0.1), Vector3(0, 0.27, -1.0), dark],
			[Vector3(1.3, 0.45, 0.1), Vector3(0, 0.27, 1.0), dark],
			[Vector3(1.1, 0.08, 0.3), Vector3(0, 0.3, 0.25), wood]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[0]
		mi.mesh = bm
		mi.position = part[1]
		mi.material_override = part[2]
		_model.add_child(mi)


func _sync() -> void:
	position = body.position
	rotation = Vector3(0, yaw, 0)


## Height of the water surface the boat is in or on, or -INF.
func water_surface() -> float:
	var x := floori(body.position.x)
	var z := floori(body.position.z)
	var y0 := floori(body.position.y + DRAFT + 0.5)
	for y in range(y0, y0 - 3, -1):
		if world.get_block(x, y, z) == BlockRegistry.WATER:
			var top := y
			while world.get_block(x, top + 1, z) == BlockRegistry.WATER and top < y0 + 4:
				top += 1
			return float(top) + 0.9
	return -INF


## One physics step. `wish` = where the rider wants to go (length 0..1).
func step(dt: float, wish: Vector3) -> void:
	if world == null or not world.is_loaded_at(floori(body.position.x), floori(body.position.z)):
		return
	_hit_t = maxf(0.0, _hit_t - dt)
	if _hit_t <= 0.0:
		hits = 0
	var surf := water_surface()
	afloat = surf > -INF
	var v := body.velocity
	var speed := WATER_SPEED if afloat else LAND_SPEED
	var tv := wish * speed
	var accel := 2.2 if afloat else 8.0
	v.x = lerpf(v.x, tv.x, clampf(dt * accel, 0.0, 1.0))
	v.z = lerpf(v.z, tv.z, clampf(dt * accel, 0.0, 1.0))
	if afloat:
		# Float: rise to the surface, with a little bob.
		var target := surf - DRAFT
		v.y = clampf((target - body.position.y) * 6.0, -3.0, 4.0)
	else:
		v.y = maxf(v.y - 28.0 * dt, -40.0)
	body.velocity = v
	var before := body.position
	body.move(dt)
	# Ran into a bank: stop instead of sliding along at full speed.
	if Vector2(body.position.x - before.x, body.position.z - before.z).length() < Vector2(v.x, v.z).length() * dt * 0.3:
		body.velocity.x *= 0.5
		body.velocity.z *= 0.5
	var hv := Vector2(body.velocity.x, body.velocity.z)
	if hv.length() > 0.4:
		yaw = lerp_angle(yaw, atan2(-hv.x, -hv.y), clampf(dt * 4.0, 0.0, 1.0))
	_sync()


func _process(dt: float) -> void:
	if remote:
		var k := clampf(dt * 12.0, 0.0, 1.0)
		body.position = body.position.lerp(_target_pos, k) if body.position.distance_to(_target_pos) < 6.0 else _target_pos
		yaw = lerp_angle(yaw, _target_yaw, k)
		_sync()
		return
	if rider != null and not is_instance_valid(rider):
		rider = null
	if passenger != null and (not is_instance_valid(passenger) or rider == null):
		drop_passenger()
	if rider == null:
		step(minf(dt, 0.05), Vector3.ZERO)


## Joiner: where the host says the boat is.
func push(pos: Vector3, p_yaw: float) -> void:
	_target_pos = pos
	_target_yaw = p_yaw


## The rider's seat in world space (seat 1: the passenger, behind).
func seat_position(seat: int = 0) -> Vector3:
	var p := body.position + Vector3(0, SEAT, 0)
	if seat == 1:
		p += Vector3(sin(yaw), 0, cos(yaw)) * PASSENGER_BACK
	return p


## The passenger gets off when nobody rows (Phase 23).
func drop_passenger() -> void:
	var ps := passenger
	passenger = null
	if ps != null and is_instance_valid(ps) and ps.has_method("dismount") and "riding" in ps and ps.riding == self:
		ps.dismount()


## A hit from a player. Returns true when the boat broke.
func hit() -> bool:
	hits += 1
	_hit_t = 1.0
	_model.position.y = 0.08
	create_tween().tween_property(_model, "position:y", 0.0, 0.15)
	return hits >= 2


func to_data() -> Array:
	return [snappedf(body.position.x, 0.01), snappedf(body.position.y, 0.01), snappedf(body.position.z, 0.01), snappedf(yaw, 0.01)]


## Where a boat placed by a player looking from `eye` along `dir` goes:
## on the first water surface or solid block top within `reach`, or INF.
static func place_point(w: VoxelWorld, eye: Vector3, dir: Vector3, reach: float) -> Vector3:
	var t := 0.0
	while t < reach:
		var p := eye + dir * t
		var x := floori(p.x)
		var y := floori(p.y)
		var z := floori(p.z)
		var id := w.get_block(x, y, z)
		if id == BlockRegistry.WATER:
			var top := y
			while w.get_block(x, top + 1, z) == BlockRegistry.WATER:
				top += 1
			if w.get_block(x, top + 1, z) != 0:
				return Vector3.INF
			return Vector3(p.x, float(top) + 0.9 - DRAFT, p.z)
		if id > 0 and BlockRegistry.solid_tbl[id] == 1:
			if w.is_solid(x, y + 1, z):
				return Vector3.INF
			return Vector3(p.x, float(y + 1), p.z)
		t += 0.1
	return Vector3.INF
