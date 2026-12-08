class_name MobModel
extends Node3D
## Blocky creature model assembled from coloured boxes (MobDef.parts) with
## simple procedural animation: walking limbs, attack swing, head look,
## swelling bulb, hurt flash, burning tint and a topple-over death.

var def: MobRegistry.MobDef
var arms_forward := false
var _pivots: Dictionary = {}       # role -> Array[Node3D]
var _materials: Array[StandardMaterial3D] = []
var _base_colors: Array[Color] = []
var _head: Node3D
var _bulb: Node3D
var _phase := 0.0
var _flash := 0.0
var _death := 0.0
## Set by EntityLight: how lit the spot is (dark caves darken the colours).
var light := 1.0


func build(p_def: MobRegistry.MobDef) -> void:
	def = p_def
	arms_forward = def.behaviour == "melee"
	for p in def.parts:
		if p[5] == "head":
			_head = _make_part(p, self)
	if def.parts.any(func(p): return p[5] == "bulb" or p[5] == "bulb_eye"):
		_bulb = Node3D.new()
		_bulb.name = "BulbGroup"
		_bulb.position = Vector3(0, 1.0, 0)
		add_child(_bulb)
	for p in def.parts:
		var role: String = p[5]
		if role == "head":
			continue
		var parent: Node3D = self
		if role in ["eye", "eye_dark", "head_fixed"]:
			parent = _head if _head != null else (_bulb if _bulb != null else self)
		elif role in ["bulb", "bulb_eye"]:
			parent = _bulb
		_make_part(p, parent)
	# Gear (Phase 17) only shows once the creature is tamed or saddled.
	for role in GEAR_ROLES:
		set_role_visible(role, false)


## Parts that show only when earned: a pet's collar, a mount's saddle.
const GEAR_ROLES := ["collar", "saddle"]


func set_role_visible(role: String, on: bool) -> void:
	for pv in _pivots.get(role, []):
		pv.visible = on


func role_visible(role: String) -> bool:
	var list: Array = _pivots.get(role, [])
	return not list.is_empty() and list[0].visible


func _make_part(p: Array, parent: Node3D) -> Node3D:
	var size: Vector3 = p[1]
	var centre: Vector3 = p[2]
	var color: Color = p[3]
	var pivot_off: Vector3 = p[4]
	var role: String = p[5]
	var pivot := Node3D.new()
	pivot.name = String(p[0])
	var world_pivot := centre + pivot_off
	pivot.position = world_pivot - _parent_origin(parent)
	parent.add_child(pivot)
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = -pivot_off
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	if role == "eye" or role == "bulb_eye" or role == "glow":
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 1.6 if role != "glow" else 0.9
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	pivot.add_child(mi)
	_materials.append(mat)
	_base_colors.append(color)
	if not _pivots.has(role):
		_pivots[role] = []
	_pivots[role].append(pivot)
	return pivot


func _parent_origin(parent: Node3D) -> Vector3:
	# Accumulated local offset of `parent` relative to this model root.
	var o := Vector3.ZERO
	var n: Node = parent
	while n != null and n != self:
		o += (n as Node3D).position
		n = n.get_parent()
	return o


## Recolours every part of a role (villager trim shows their trade).
func tint_role(role: String, c: Color) -> void:
	for pv in _pivots.get(role, []):
		for ch in pv.get_children():
			if ch is MeshInstance3D:
				var mat: StandardMaterial3D = ch.material_override
				var i := _materials.find(mat)
				mat.albedo_color = c
				if i >= 0:
					_base_colors[i] = c


func flash() -> void:
	_flash = 0.35


func is_dying() -> bool:
	return _death > 0.0


func start_death() -> void:
	_death = 0.001


## speed: horizontal speed (m/s); attack: 0..1 swing; fuse: 0..1; look_pitch radians.
func animate(dt: float, speed: float, attack: float, fuse: float, look_pitch: float, burning: bool) -> void:
	_phase += dt * (2.0 + speed * 3.2)
	var amp := clampf(speed / 2.0, 0.0, 1.0) * 0.7
	var s := sin(_phase)
	for p in _pivots.get("leg_l", []):
		p.rotation.x = s * amp
	for p in _pivots.get("leg_r", []):
		p.rotation.x = -s * amp
	var arm_base := 1.45 if arms_forward else 0.0
	var swing := -sin(attack * PI) * 0.9
	for p in _pivots.get("arm_l", []):
		p.rotation.x = arm_base + (-s * amp * 0.6 if not arms_forward else s * 0.05) + swing
	for p in _pivots.get("arm_r", []):
		p.rotation.x = arm_base + (s * amp * 0.6 if not arms_forward else -s * 0.05) + swing
	for i in 6:
		for p in _pivots.get("leg_%d" % i, []):
			var side := 1.0 if i % 2 == 0 else -1.0
			p.rotation.y = sin(_phase * 1.6 + i * 1.3) * 0.35 * (0.3 + amp)
			p.rotation.z = side * (0.35 + sin(_phase * 1.6 + i) * 0.15)
	# Sea creatures (Phase 20): tails sweep, tentacles trail and sway.
	for p in _pivots.get("tail", []):
		p.rotation.y = sin(_phase * 2.4) * (0.25 + amp * 0.5)
	var ti := 0
	for p in _pivots.get("tentacle", []):
		p.rotation.x = sin(_phase * 0.9 + ti * 1.7) * 0.3
		p.rotation.z = cos(_phase * 0.7 + ti * 1.3) * 0.25
		ti += 1
	if _head != null:
		_head.rotation.x = clampf(look_pitch, -0.6, 0.6)
	if _bulb != null:
		var sc := 1.0 + fuse * 0.35 + sin(_phase * 0.5) * 0.02
		_bulb.scale = Vector3(sc, sc, sc)
	# Colour effects: hurt flash (red), fuse flash (white), burning (orange flicker).
	_flash = maxf(0.0, _flash - dt)
	var fuse_white := fuse > 0.0 and fmod(fuse * 10.0, 2.0) > 1.0
	for i in _materials.size():
		var c := _base_colors[i]
		if _flash > 0.0:
			c = c.lerp(Color(1.0, 0.15, 0.1), 0.6)
		elif fuse_white:
			c = c.lerp(Color(1, 1, 1), 0.7)
		elif burning:
			c = c.lerp(Color(1.0, 0.45, 0.1), 0.35 + 0.15 * sin(_phase * 3.0))
		_materials[i].albedo_color = Color(c.r * light, c.g * light, c.b * light, c.a)
	if _death > 0.0:
		_death += dt
		rotation.z = minf(_death * 3.5, PI * 0.5)
