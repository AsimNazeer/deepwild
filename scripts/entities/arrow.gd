class_name Arrow
extends Node3D
## Projectile with gravity. Hits living things (except its shooter) or
## sticks into blocks and disappears after a while.
## Kinds: "arrow" (bone arrow), "ember" (Cinderwisp fire bolt: sets the
## target burning), "frost" (Frostling ice shard: slows), "shadow" (boss
## bolt). Bolts fly straight (little gravity) and burst on blocks.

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
var kind := "arrow"
## What a hit does when it differs from `kind` (player Ember/Frost arrows
## look like arrows but burn or slow): "ember", "frost" or "".
var cause := ""
## Item given back when a player walks over it once it is stuck (player
## arrows in survival), or "".
var pickup_key := ""
var _age := 0.0
var _stuck_t := 0.0


static func fire(parent: Node, p_world: VoxelWorld, from: Vector3, vel: Vector3, dmg: int, p_shooter: Node, p_kind: String = "arrow", p_cause: String = "") -> Arrow:
	var a := Arrow.new()
	a.kind = p_kind
	a.cause = p_cause
	a.world = p_world
	a.velocity = vel
	a.damage = dmg
	a.shooter = p_shooter
	parent.add_child(a)
	a.global_position = from
	a._orient()
	Sfx.play("bow" if p_kind == "arrow" else "cast", from, -3.0, randf_range(0.9, 1.1) * (1.0 if p_kind == "arrow" else 0.6))
	var net := NetSession.active()
	if net != null and net.is_host():
		net.sync.arrow_fired(from, vel, p_kind, p_cause)
	return a


## Gravity for this kind (bolts barely drop).
static func gravity_of(p_kind: String) -> float:
	return GRAVITY if p_kind == "arrow" else 2.0


func is_bolt() -> bool:
	return kind != "arrow"


const BOLT_COLORS := {"ember": Color(1.0, 0.55, 0.15), "frost": Color(0.6, 0.85, 1.0), "shadow": Color(0.6, 0.3, 1.0)}


func _ready() -> void:
	add_to_group("projectiles")
	if is_bolt():
		var orb := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.16 if kind != "frost" else 0.1
		sm.height = sm.radius * 2.0 if kind != "frost" else 0.5
		sm.radial_segments = 8
		sm.rings = 4
		orb.mesh = sm
		if kind == "frost":
			orb.rotation.x = PI / 2
		var om := StandardMaterial3D.new()
		var c: Color = BOLT_COLORS.get(kind, Color.WHITE)
		om.albedo_color = c
		om.emission_enabled = true
		om.emission = c
		om.emission_energy_multiplier = 2.5
		orb.material_override = om
		add_child(orb)
		var gl := OmniLight3D.new()
		gl.light_color = c
		gl.light_energy = 1.2
		gl.omni_range = 4.0
		add_child(gl)
		return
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
	tm.albedo_color = {"ember": Color("f08a2a"), "frost": Color("8ad8ff")}.get(cause, Color("9aa0a8"))
	if cause != "":
		tm.emission_enabled = true
		tm.emission = tm.albedo_color
		tm.emission_energy_multiplier = 1.5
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
	# The world it flew in is gone (dimension travel): the arrow goes too.
	if world == null or not is_instance_valid(world):
		queue_free()
		return
	step(minf(dt, 0.05))


## Advances the arrow; public for tests.
func step(dt: float) -> void:
	_age += dt
	if stuck:
		_stuck_t += dt
		if pickup_key != "" and _try_pickup():
			return
		if _stuck_t > (LIFETIME_STUCK * 7.5 if pickup_key != "" else LIFETIME_STUCK):
			queue_free()
		return
	if _age > MAX_AGE:
		queue_free()
		return
	velocity.y -= gravity_of(kind) * dt
	var from := global_position
	var to := from + velocity * dt
	# Living things first.
	for n in ([] if visual else get_tree().get_nodes_in_group("living")):
		if n == shooter or n.vitals.dead:
			continue
		if not pvp_allows(shooter, n):
			continue
		var mn: Vector3 = n.body.aabb_min()
		var mx: Vector3 = n.body.aabb_max()
		if _segment_hits_box(from, to, mn - Vector3.ONE * 0.1, mx + Vector3.ONE * 0.1):
			# Bolts pass their kind as the cause: Vitals adds burning or
			# slowness (also on joiners, whose damage arrives with the cause).
			if n.vitals.damage(damage, cause if cause != "" else kind, from - velocity.normalized()):
				Mob.note_attack(shooter, n)
			queue_free()
			return
	# Then blocks.
	var dist := from.distance_to(to)
	if dist > 0.0:
		var hit := VoxelRaycast.cast(world, from, to - from, dist)
		if hit != null and BlockRegistry.solid_tbl[hit.id] == 1:
			if is_bolt():
				queue_free()  # bolts burst on blocks
				return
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


## A stuck player arrow goes back into the shooter's bag when they walk
## over it.
func _try_pickup() -> bool:
	if shooter == null or not is_instance_valid(shooter) or not ("inventory" in shooter) or not ("body" in shooter):
		return false
	if shooter.body.position.distance_to(global_position) > 1.6:
		return false
	if shooter.inventory.add_item(pickup_key, 1) > 0:
		return false
	if shooter.has_signal("item_picked"):
		shooter.item_picked.emit(pickup_key, 1)
	Sfx.play("pickup", global_position, -8.0)
	queue_free()
	return true



## Phase 26: a player's arrow passes through other players when the world
## has PvP off.
func pvp_allows(from: Node, n: Node) -> bool:
	if from == null or not is_instance_valid(from) or not from.is_in_group("player") or not n.is_in_group("player"):
		return true
	var g := get_tree().current_scene
	return g == null or not ("pvp" in g) or bool(g.pvp)
