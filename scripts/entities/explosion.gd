class_name Explosion
extends Node3D
## Blast: carves a rough sphere of blocks, hurts and knocks back living
## things nearby, and shows a short flash with flying debris.

const IMMUNE := ["bedrock", "obsidian", "abyssal_debris"]

var _t := 0.0
var _flash: MeshInstance3D
var _flash_mat: StandardMaterial3D
var _debris: Array = []


## Returns the number of blocks destroyed.
static func explode(world: VoxelWorld, parent: Node, center: Vector3, power: float, drops_root: Node3D = null) -> int:
	var broken := 0
	var r := ceili(power)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(center))
	var immune := {}
	for k in IMMUNE:
		if BlockRegistry.get_by_key(k) != null:
			immune[BlockRegistry.id_of(k)] = true
	var drops_left := 12
	for dy in range(-r, r + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var d := Vector3(dx, dy, dz).length()
				if d > power * rng.randf_range(0.7, 1.05):
					continue
				var x := floori(center.x) + dx
				var y := floori(center.y) + dy
				var z := floori(center.z) + dz
				var id := world.get_block(x, y, z)
				if id <= 0 or immune.has(id) or BlockRegistry.is_liquid(id):
					continue
				if world.set_block(x, y, z, BlockRegistry.AIR):
					broken += 1
					var def := BlockRegistry.get_def(id)
					if drops_root != null and drops_left > 0 and rng.randf() < 0.3:
						var key := def.key if def.drop == "" else def.drop
						if key != "none" and ItemRegistry.exists(key):
							drops_left -= 1
							DroppedItem.spawn(drops_root, world, Vector3(x + 0.5, y + 0.5, z + 0.5), ItemStack.new(key, 1),
									Vector3(rng.randf_range(-3, 3), rng.randf_range(2, 5), rng.randf_range(-3, 3)))
	# Living things in range take damage that falls off with distance.
	if parent != null and parent.is_inside_tree():
		var reach := power * 2.0
		for n in parent.get_tree().get_nodes_in_group("living"):
			var pos: Vector3 = n.body.position + Vector3(0, n.body.height * 0.5, 0)
			var dist := pos.distance_to(center)
			if dist > reach:
				continue
			var f := 1.0 - dist / reach
			var dmg := int(round(f * f * 7.0 * power + f))
			if dmg > 0:
				n.vitals.invuln = 0.0
				n.vitals.damage(dmg, "explosion", center)
				var push := (pos - center).normalized() if dist > 0.01 else Vector3.UP
				n.body.velocity += push * f * 12.0 + Vector3(0, f * 4.0, 0)
		show_fx(parent, center)
		var net := NetSession.active()
		if net != null and net.is_host():
			net.sync.explosion_fx(center)
	return broken


## The flash, debris and smoke of a blast (also shown on joiners' screens).
static func show_fx(parent: Node, center: Vector3) -> void:
	var fx := Explosion.new()
	parent.add_child(fx)
	fx.global_position = center
	Fx.explosion(parent, center)
	Sfx.play("explosion", center, 4.0, randf_range(0.85, 1.05))


func _ready() -> void:
	_flash = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	_flash.mesh = sm
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.albedo_color = Color(1.0, 0.85, 0.5, 0.9)
	_flash.material_override = _flash_mat
	add_child(_flash)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.4)
	light.light_energy = 6.0
	light.omni_range = 14.0
	light.name = "Light"
	add_child(light)
	for i in 18:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3.ONE * randf_range(0.12, 0.3)
		m.mesh = b
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.25, 0.22, 0.2).lerp(Color(0.5, 0.5, 0.48), randf())
		m.material_override = mat
		add_child(m)
		_debris.append([m, Vector3(randf_range(-1, 1), randf_range(0.3, 1.2), randf_range(-1, 1)).normalized() * randf_range(5, 11)])


func _process(dt: float) -> void:
	_t += dt
	var s := 1.0 + _t * 22.0
	_flash.scale = Vector3(s, s, s)
	_flash_mat.albedo_color.a = maxf(0.0, 0.9 - _t * 3.0)
	var light := get_node("Light") as OmniLight3D
	light.light_energy = maxf(0.0, 6.0 - _t * 16.0)
	for d in _debris:
		var m: MeshInstance3D = d[0]
		d[1].y -= 22.0 * dt
		m.position += d[1] * dt
		m.rotation += Vector3(4, 3, 5) * dt
	if _t > 1.2:
		queue_free()
