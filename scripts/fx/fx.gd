class_name Fx
extends RefCounted
## Particle effects (Phase 5): block-break crumbs, mining chips, explosion
## smoke and sparks, lava sparks and torch smoke. All CPUParticles3D, so they
## look the same on every renderer, including phones.

## Graphics preset: 0 = off, 1 = normal, 1.5 = extra.
static var amount_scale := 1.0
static var _colors: Dictionary = {}
static var _box_mat: StandardMaterial3D
static var _glow_mat: StandardMaterial3D
static var _smoke_mat: StandardMaterial3D


## Average colour of a block's side texture (cached).
static func block_color(id: int) -> Color:
	if _colors.has(id):
		return _colors[id]
	var c := Color(0.5, 0.5, 0.5)
	if id > 0 and id < BlockRegistry.count():
		var layer := BlockRegistry.face_tex[id * 6]
		if layer < BlockRegistry.texture_images.size():
			var img: Image = BlockRegistry.texture_images[layer]
			var sum := Color(0, 0, 0, 0)
			var n := 0
			for y in range(0, img.get_height(), 2):
				for x in range(0, img.get_width(), 2):
					var p := img.get_pixel(x, y)
					if p.a > 0.5:
						sum += p
						n += 1
			if n > 0:
				c = Color(sum.r / n, sum.g / n, sum.b / n)
		var tint := BlockRegistry.tint_tbl[id]
		if tint != BlockDef.Tint.NONE:
			c *= BlockRegistry.ICON_TINT[tint]
	_colors[id] = c
	return c


## How bright the world is at a point (0.05..1), for tinting particles.
static func brightness(world: VoxelWorld, p: Vector3) -> float:
	if world == null:
		return 1.0
	var l := world.light_at(floori(p.x), floori(p.y), floori(p.z))
	var sky := pow(0.8, 15.0 - l.x)
	var blk := pow(0.8, 15.0 - l.y) if l.y > 0 else 0.0
	return clampf(maxf(sky, blk), 0.05, 1.0)


## Unshaded particles get the light of where they fly, lifted a little so
## they still read against the (tone-mapped) terrain.
static func _shade(b: float) -> float:
	return lerpf(0.3, 1.35, b)


static func _box_material() -> StandardMaterial3D:
	if _box_mat == null:
		_box_mat = StandardMaterial3D.new()
		_box_mat.vertex_color_use_as_albedo = true
		_box_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _box_mat


static func _glow_material() -> StandardMaterial3D:
	if _glow_mat == null:
		_glow_mat = StandardMaterial3D.new()
		_glow_mat.vertex_color_use_as_albedo = true
		_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	return _glow_mat


static func _smoke_material() -> StandardMaterial3D:
	if _smoke_mat == null:
		_smoke_mat = StandardMaterial3D.new()
		_smoke_mat.vertex_color_use_as_albedo = true
		_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	return _smoke_mat


static func _burst(parent: Node, at: Vector3, count: int, lifetime: float) -> CPUParticles3D:
	var n := int(round(count * amount_scale))
	if parent == null or not parent.is_inside_tree() or n <= 0:
		return null
	var p := CPUParticles3D.new()
	# CPUParticles3D starts emitting as soon as it exists; hold it until it
	# is placed and set up, or the burst comes out at the world origin.
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = n
	p.lifetime = lifetime
	p.local_coords = false
	parent.add_child(p)
	p.global_position = at
	p.finished.connect(p.queue_free)
	# Started at the end of the frame, once the caller has set it up.
	p.call_deferred("restart")
	return p


static func _cube(size: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3.ONE * size
	b.material = _box_material()
	return b


static func _quad(size: float, mat: Material) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	q.material = mat
	return q


## Crumbs of the block's colour when it breaks.
static func block_break(parent: Node, world: VoxelWorld, pos: Vector3i, id: int) -> CPUParticles3D:
	var center := Vector3(pos) + Vector3(0.5, 0.5, 0.5)
	var p := _burst(parent, center, 22, 0.9)
	if p == null:
		return null
	p.mesh = _cube(0.09)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.35, 0.35, 0.35)
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.5
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var c := block_color(id) * _shade(brightness(world, center + Vector3.UP))
	p.color = Color(c.r, c.g, c.b, 1.0)
	p.color_initial_ramp = _variation_ramp()
	return p


## A few chips flying off the face being mined.
static func mining_chips(parent: Node, world: VoxelWorld, pos: Vector3i, normal: Vector3i, id: int) -> CPUParticles3D:
	var face := Vector3(pos) + Vector3(0.5, 0.5, 0.5) + Vector3(normal) * 0.52
	var p := _burst(parent, face, 4, 0.5)
	if p == null:
		return null
	p.mesh = _cube(0.06)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.3, 0.3, 0.3) * (Vector3.ONE - Vector3(normal).abs())
	p.direction = Vector3(normal) + Vector3.UP * 0.5
	p.spread = 45.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.2
	p.gravity = Vector3(0, -12, 0)
	var c := block_color(id) * _shade(brightness(world, face))
	p.color = Color(c.r, c.g, c.b, 1.0)
	p.color_initial_ramp = _variation_ramp()
	return p


## Smoke and sparks for an explosion.
static func explosion(parent: Node, at: Vector3) -> void:
	var smoke := _burst(parent, at, 26, 2.2)
	if smoke != null:
		smoke.mesh = _quad(1.0, _smoke_material())
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		smoke.emission_sphere_radius = 1.5
		smoke.direction = Vector3.UP
		smoke.spread = 180.0
		smoke.initial_velocity_min = 1.0
		smoke.initial_velocity_max = 4.0
		smoke.gravity = Vector3(0, 1.2, 0)
		smoke.damping_min = 1.5
		smoke.damping_max = 2.5
		smoke.scale_amount_min = 1.0
		smoke.scale_amount_max = 2.2
		smoke.scale_amount_curve = _grow_curve()
		smoke.color_ramp = _fade_ramp(Color(0.32, 0.3, 0.29, 0.85))
	var sparks := _burst(parent, at, 30, 0.8)
	if sparks != null:
		sparks.mesh = _quad(0.12, _glow_material())
		sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		sparks.emission_sphere_radius = 0.6
		sparks.spread = 180.0
		sparks.initial_velocity_min = 6.0
		sparks.initial_velocity_max = 12.0
		sparks.gravity = Vector3(0, -10, 0)
		sparks.color_ramp = _fade_ramp(Color(1.0, 0.75, 0.3, 1.0))


## Glowing sparks popping out of a lava surface.
## Little hearts over an animal that was fed or is looking for a mate.
static func hearts(parent: Node, at: Vector3) -> CPUParticles3D:
	var p := _burst(parent, at, 4, 1.2)
	if p == null:
		return null
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(1.0, 0.3, 0.4)
	p.mesh = _quad(0.18, m)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3
	p.direction = Vector3.UP
	p.spread = 20.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.2
	p.gravity = Vector3.ZERO
	return p


## Small white-blue droplets (a fish biting, something landing in water).
static func splash(parent: Node, at: Vector3) -> CPUParticles3D:
	var p := _burst(parent, at, 10, 0.6)
	if p == null:
		return null
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(0.8, 0.9, 1.0)
	p.mesh = _quad(0.07, m)
	p.direction = Vector3.UP
	p.spread = 40.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.0
	p.gravity = Vector3(0, -12, 0)
	return p


static func lava_sparks(parent: Node, at: Vector3) -> CPUParticles3D:
	var p := _burst(parent, at, 5, 1.1)
	if p == null:
		return null
	p.mesh = _quad(0.08, _glow_material())
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.4, 0.05, 0.4)
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 4.5
	p.gravity = Vector3(0, -9, 0)
	p.color_ramp = _fade_ramp(Color(1.0, 0.62, 0.2, 1.0))
	return p


## A thin wisp of smoke above a torch flame.
static func torch_smoke(parent: Node, at: Vector3) -> CPUParticles3D:
	var p := _burst(parent, at, 2, 1.4)
	if p == null:
		return null
	p.explosiveness = 0.3
	p.mesh = _quad(0.12, _smoke_material())
	p.direction = Vector3.UP
	p.spread = 8.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 0.7
	p.gravity = Vector3.ZERO
	p.scale_amount_curve = _grow_curve()
	p.color_ramp = _fade_ramp(Color(0.25, 0.24, 0.24, 0.6))
	return p


static func _fade_ramp(c: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, c)
	g.set_color(1, Color(c.r, c.g, c.b, 0.0))
	return g


static func _variation_ramp() -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(0.75, 0.75, 0.75))
	g.set_color(1, Color(1.15, 1.15, 1.15))
	return g


static func _grow_curve() -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0, 0.4))
	c.add_point(Vector2(1, 1.0))
	return c
