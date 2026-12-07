class_name Arrow
extends Node3D
## Projectile with gravity. Hits living things (except its shooter) or
## sticks into blocks and disappears after a while.

const GRAVITY := 20.0
const LIFETIME_STUCK := 8.0
const MAX_AGE := 20.0

var world: VoxelWorld
var velocity := Vector3.ZERO
var damage := 3
var shooter: Node = null
var stuck := false
## Joiner's copy of a host arrow: flies and sticks, hurts nobody.
var visual := false
var _age := 0.0
var _stuck_t := 0.0


static func fire(parent: Node, p_world: VoxelWorld, from: Vector3, vel: Vector3, dmg: int, p_shooter: Node) -> Arrow:
	var a := Arrow.new()
	a.world = p_world
	a.velocity = vel
	a.damage = dmg
	a.shooter = p_shooter
	parent.add_child(a)
	a.global_position = from
	a._orient()
	Sfx.play("bow", from, -3.0, randf_range(0.9, 1.1))
	var net := NetSession.active()
	if net != null and net.is_host():
		net.sync.arrow_fired(from, vel)
	return a


func _ready() -> void:
	add_to_group("projectiles")
	var shaft := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.05, 0.05, 0.7)
	shaft.mesh = b
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("8a6a44")
	shaft.material_override = m
	add_child(shaft)
	var tip := MeshInstance3D.new()
	var tb := BoxMesh.new()
	tb.size = Vector3(0.09, 0.09, 0.12)
	tip.mesh = tb
	tip.position = Vector3(0, 0, -0.38)
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color("9aa0a8")
	tip.material_override = tm
	add_child(tip)
	var fl := MeshInstance3D.new()
	var fb := BoxMesh.new()
	fb.size = Vector3(0.16, 0.02, 0.16)
	fl.mesh = fb
	fl.position = Vector3(0, 0, 0.3)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("e8e2d0")
	fl.material_override = fm
	add_child(fl)


func _orient() -> void:
	if velocity.length_squared() > 0.001:
		look_at(global_position + velocity, Vector3.UP if absf(velocity.normalized().y) < 0.99 else Vector3.FORWARD)


func _process(dt: float) -> void:
	step(minf(dt, 0.05))


## Advances the arrow; public for tests.
func step(dt: float) -> void:
	_age += dt
	if stuck:
		_stuck_t += dt
		if _stuck_t > LIFETIME_STUCK:
			queue_free()
		return
	if _age > MAX_AGE:
		queue_free()
		return
	velocity.y -= GRAVITY * dt
	var from := global_position
	var to := from + velocity * dt
	# Living things first.
	for n in ([] if visual else get_tree().get_nodes_in_group("living")):
		if n == shooter or n.vitals.dead:
			continue
		var mn: Vector3 = n.body.aabb_min()
		var mx: Vector3 = n.body.aabb_max()
		if _segment_hits_box(from, to, mn - Vector3.ONE * 0.1, mx + Vector3.ONE * 0.1):
			n.vitals.damage(damage, "arrow", from - velocity.normalized())
			queue_free()
			return
	# Then blocks.
	var dist := from.distance_to(to)
	if dist > 0.0:
		var hit := VoxelRaycast.cast(world, from, to - from, dist)
		if hit != null and BlockRegistry.solid_tbl[hit.id] == 1:
			global_position = from + (to - from).normalized() * maxf(hit.distance - 0.05, 0.0)
			stuck = true
			Sfx.play("arrow_hit", global_position, -4.0)
			return
	global_position = to
	_orient()


static func _segment_hits_box(a: Vector3, b: Vector3, mn: Vector3, mx: Vector3) -> bool:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	for i in 3:
		if absf(d[i]) < 1e-6:
			if a[i] < mn[i] or a[i] > mx[i]:
				return false
		else:
			var inv := 1.0 / d[i]
			var ta := (mn[i] - a[i]) * inv
			var tb := (mx[i] - a[i]) * inv
			if ta > tb:
				var tmp := ta
				ta = tb
				tb = tmp
			t0 = maxf(t0, ta)
			t1 = minf(t1, tb)
			if t0 > t1:
				return false
	return true
