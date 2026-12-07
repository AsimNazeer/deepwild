class_name EntityLight
extends Node
## Darkens a creature, dropped item or other player to match the light where
## it stands, so things in dark caves are dark too (torches light them up).
## Add as a child: it finds the world through its parent and samples the
## light 4 times a second, easing between values. A parent with a MobModel
## `model` gets `model.light` set; anything else has the albedo colour of
## its StandardMaterial3D overrides scaled.

const INTERVAL := 0.25

var value := 1.0
var target := 1.0
var _t := 0.0
var _mats: Array[StandardMaterial3D] = []
var _base: Array[Color] = []
var _collected := false


## Light multiplier for an entity at `p` (0.12 in total darkness .. 1).
static func factor(world: VoxelWorld, p: Vector3) -> float:
	return lerpf(0.12, 1.0, Fx.brightness(world, p))


static func world_of(n: Node) -> VoxelWorld:
	while n != null:
		if "body" in n and n.get("body") != null and n.body.get("world") is VoxelWorld:
			return n.body.world
		if "world" in n and n.get("world") is VoxelWorld:
			return n.world
		n = n.get_parent()
	return null


func _process(dt: float) -> void:
	var p := get_parent() as Node3D
	if p == null:
		return
	_t -= dt
	if _t <= 0.0:
		_t = INTERVAL
		var w := world_of(p)
		if w != null:
			target = factor(w, p.global_position + Vector3(0, 0.4, 0))
	var nv := move_toward(value, target, dt * 2.0)
	if is_equal_approx(nv, value) and _collected:
		return
	value = nv
	_apply(p)


func _apply(p: Node3D) -> void:
	if "model" in p and p.get("model") is MobModel:
		p.model.light = value
		_collected = true
		return
	if not _collected:
		_collected = true
		_collect(p)
	for i in _mats.size():
		var c := _base[i]
		_mats[i].albedo_color = Color(c.r * value, c.g * value, c.b * value, c.a)


func _collect(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D and c.material_override is StandardMaterial3D:
			var m: StandardMaterial3D = c.material_override
			if not _mats.has(m):
				_mats.append(m)
				_base.append(m.albedo_color)
		if not (c is EntityLight):
			_collect(c)
