class_name RemotePlayer
extends Node3D
## Another player in a multiplayer game: a blocky figure with a name tag,
## smoothly following the positions the server sends.

const FLAG_SNEAK := 1
const FLAG_FLYING := 2
const FLAG_DEAD := 4
const FLAG_TELEPORT := 8

var peer_id := 0
var player_name := ""
var target_pos := Vector3.ZERO
var target_yaw := 0.0
var target_pitch := 0.0
var flags := 0
var _head: Node3D
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _tag: Label3D
var _phase := 0.0
var _has_pos := false

## Host only: this figure stands in for the joiner in the host's world, so
## creatures can chase it, arrows and blasts can hit it and dropped items
## fly to it. Damage and pickups are passed on to the joiner's game.
var proxy := false
var net: Node = null
var body: VoxelBody
var vitals: Vitals
var inventory: RemoteInventory
var dead := false
var creative := false
## Pets of this joiner defend them / join their fights (Phase 19).
var last_attacker: Node3D = null
var last_attacker_ms := 0
var last_attacked: Node3D = null
var last_attacked_ms := 0


class RemoteVitals:
	extends Vitals
	var owner_proxy: WeakRef

	func damage(amount: int, cause: String, from: Vector3 = Vector3.INF) -> bool:
		if dead or amount <= 0 or invuln > 0.0:
			return false
		var o = owner_proxy.get_ref()
		if o == null or o.net == null:
			return false
		invuln = 0.5
		o.net.hurt_peer(o.peer_id, amount, cause, from)
		return true


class RemoteInventory:
	extends RefCounted
	var owner_proxy: WeakRef

	## Items reaching the joiner are sent to their game; never "full" here
	## (the joiner throws back what does not fit).
	func add_item(key: String, count: int, meta: Dictionary = {}) -> int:
		var o = owner_proxy.get_ref()
		if o == null or o.net == null:
			return count
		o.net.give_peer(o.peer_id, key, count, meta)
		return 0


## Host: turn this avatar into a stand-in for the joiner.
func make_proxy(p_net: Node, world, is_creative_mode: bool) -> void:
	proxy = true
	net = p_net
	creative = is_creative_mode
	body = VoxelBody.new(world, 0.3, 1.8)
	body.position = target_pos
	var rv := RemoteVitals.new()
	rv.owner_proxy = weakref(self)
	rv.regenerates = false
	vitals = rv
	inventory = RemoteInventory.new()
	inventory.owner_proxy = weakref(self)
	add_to_group("player")
	add_to_group("living")


## Phase 26: the box a hit has to land in (where the figure is drawn).
func hit_box_min() -> Vector3:
	return global_position + Vector3(-0.35, 0.0, -0.35)


func hit_box_max() -> Vector3:
	return global_position + Vector3(0.35, 1.85, 0.35)


func is_down() -> bool:
	return (flags & FLAG_DEAD) != 0 or (proxy and vitals != null and vitals.dead)


func is_creative() -> bool:
	return creative


func eye_position() -> Vector3:
	return target_pos + Vector3(0, 1.6, 0)


func on_item_picked(_key: String, _count: int) -> void:
	pass


func setup(id: int, p_name: String) -> void:
	peer_id = id
	add_to_group("remote_players")
	player_name = p_name
	name = "Remote_%d" % id
	var h := absi(hash(p_name))
	var shirt := Color.from_hsv(float(h % 360) / 360.0, 0.55, 0.75)
	var pants := Color.from_hsv(float((h / 360) % 360) / 360.0, 0.4, 0.35)
	var skin := Color("c99a74")
	_part(Vector3(0.5, 0.75, 0.28), Vector3(0, 1.075, 0), shirt, self)
	_head = Node3D.new()
	_head.position = Vector3(0, 1.45, 0)
	add_child(_head)
	_part(Vector3(0.46, 0.46, 0.46), Vector3(0, 0.23, 0), skin, _head)
	_part(Vector3(0.48, 0.14, 0.48), Vector3(0, 0.42, 0), pants.darkened(0.3), _head)  # hair
	# Eyes on the front (-Z, the way the player looks) so facing is readable.
	for ex in [-0.1, 0.1]:
		_part(Vector3(0.08, 0.07, 0.02), Vector3(ex, 0.26, -0.235), Color("1c1c24"), _head)
	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.position = Vector3(0.125 * side, 0.7, 0)
		add_child(leg)
		_part(Vector3(0.24, 0.7, 0.26), Vector3(0, -0.35, 0), pants, leg)
		_legs.append(leg)
		var arm := Node3D.new()
		arm.position = Vector3(0.37 * side, 1.4, 0)
		add_child(arm)
		_part(Vector3(0.22, 0.7, 0.24), Vector3(0, -0.33, 0), shirt.darkened(0.1), arm)
		_arms.append(arm)
	_tag = Label3D.new()
	_tag.text = p_name
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.no_depth_test = true
	_tag.font_size = 48
	_tag.pixel_size = 0.006
	_tag.outline_size = 10
	_tag.position = Vector3(0, 2.25, 0)
	add_child(_tag)
	var el := EntityLight.new()
	el.name = "Light"
	add_child(el)


func _part(size: Vector3, at: Vector3, color: Color, parent: Node3D) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = at
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mi.material_override = mat
	parent.add_child(mi)


## Latest state from the server.
func push_state(pos: Vector3, yaw: float, pitch: float, p_flags: int) -> void:
	if not _has_pos or pos.distance_to(target_pos) > 12.0:
		position = pos
		_has_pos = true
	target_pos = pos
	target_yaw = yaw
	target_pitch = pitch
	flags = p_flags
	if proxy:
		body.position = pos
		dead = (p_flags & FLAG_DEAD) != 0
		vitals.dead = dead


func _process(dt: float) -> void:
	if proxy and vitals.invuln > 0.0:
		vitals.invuln = maxf(0.0, vitals.invuln - dt)
	var before := position
	position = position.lerp(target_pos, clampf(dt * 12.0, 0.0, 1.0))
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(dt * 12.0, 0.0, 1.0))
	if _head != null:
		_head.rotation.x = lerpf(_head.rotation.x, target_pitch, clampf(dt * 12.0, 0.0, 1.0))
	var moved := Vector2(position.x - before.x, position.z - before.z).length() / maxf(dt, 0.001)
	if moved > 0.3 and (flags & FLAG_FLYING) == 0:
		_phase += dt * clampf(moved, 0.0, 7.0) * 1.6
	else:
		_phase = lerpf(_phase, roundf(_phase / PI) * PI, clampf(dt * 8.0, 0.0, 1.0))
	var swing := sin(_phase) * 0.7
	for i in _legs.size():
		_legs[i].rotation.x = swing * (1 if i == 0 else -1)
		_arms[i].rotation.x = -swing * (1 if i == 0 else -1)
	var sneak := (flags & FLAG_SNEAK) != 0
	scale = Vector3(1, 0.88 if sneak else 1.0, 1)
	rotation.z = lerpf(rotation.z, PI / 2.0 if (flags & FLAG_DEAD) != 0 else 0.0, clampf(dt * 6.0, 0.0, 1.0))
	if _tag != null:
		_tag.visible = not sneak
