class_name FishingBobber
extends Node3D
## The float of a cast fishing rod. It flies in an arc, floats on water and,
## after a wait, dips under: that is a bite. Reeling in during the bite
## (about a second) catches something; reeling at other times just brings
## the line back. Rain makes fish bite sooner.

const GRAVITY := 18.0
const MAX_DIST := 24.0
const BITE_WINDOW := 1.1
const WAIT := Vector2(5.0, 18.0)

## What can be caught: [item, weight].
const CATCHES := [
	["silverfin", 60], ["ember_carp", 18], ["glowgill", 5],
	["stick", 5], ["bone", 4], ["silk_thread", 4], ["feather", 3], ["emerald", 1],
]

var player: Node3D
var world  # VoxelWorld
var velocity := Vector3.ZERO
var in_water := false
var biting := false
var wait_left := 0.0
var bite_left := 0.0
## Lure enchantment level of the rod: fish bite sooner.
var lure := 0
var _rng := RandomNumberGenerator.new()
var _float: MeshInstance3D
var _line: MeshInstance3D
var _im: ImmediateMesh


static func cast_from(p_player: Node3D, p_world, from: Vector3, dir: Vector3) -> FishingBobber:
	var b := FishingBobber.new()
	b.player = p_player
	b.world = p_world
	b.velocity = dir.normalized() * 13.0 + Vector3(0, 2.5, 0)
	b.name = "Bobber"
	b.position = from + dir.normalized() * 0.6
	return b


func _ready() -> void:
	_rng.randomize()
	_float = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.1
	sm.height = 0.2
	_float.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("d83030")
	_float.material_override = m
	add_child(_float)
	var top := MeshInstance3D.new()
	var tm := SphereMesh.new()
	tm.radius = 0.06
	tm.height = 0.1
	top.mesh = tm
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color("f0f0f0")
	top.material_override = wm
	top.position = Vector3(0, 0.1, 0)
	add_child(top)
	_im = ImmediateMesh.new()
	_line = MeshInstance3D.new()
	_line.mesh = _im
	_line.top_level = true
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(0.9, 0.9, 0.9, 0.8)
	_line.material_override = lm
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_line)


func _process(dt: float) -> void:
	step(dt)
	_draw_line()


## One step of the float (tests call it directly).
func step(dt: float) -> void:
	if player == null or not is_instance_valid(player):
		queue_free()
		return
	if player.global_position.distance_to(global_position) > MAX_DIST + 8.0:
		player.call("reel_in")
		return
	if not in_water:
		# Small steps, so a slow frame can't carry the float over a narrow
		# strip of water (it moves up to 13 m/s).
		var n := clampi(ceili(dt / 0.01), 1, 50)
		for i in n:
			if not _fly(dt / n):
				break
		return
	# Floating: bob gently, wait for a bite.
	var raining := Weather.current != null and Weather.current.rain_at(world, position + Vector3(0, 1, 0))
	if biting:
		bite_left -= dt
		_float.position.y = -0.18
		if bite_left <= 0.0:
			biting = false
			wait_left = _rng.randf_range(WAIT.x, WAIT.y)
	else:
		wait_left -= dt * (1.4 if raining else 1.0) * (1.0 + 0.35 * lure)
		_float.position.y = sin(Time.get_ticks_msec() * 0.004) * 0.03
		if wait_left <= 0.0:
			biting = true
			bite_left = BITE_WINDOW
			Sfx.play("bobber", position, 0.0, 1.2)
			Fx.splash(get_parent(), position)


## One flight step. Returns false once it has landed (water or ground).
func _fly(dt: float) -> bool:
	if velocity == Vector3.ZERO:
		return false
	velocity.y -= GRAVITY * dt
	var next := position + velocity * dt
	var id := _block(next)
	if id == BlockRegistry.WATER:
		in_water = true
		position = Vector3(next.x, floorf(next.y) + 0.85, next.z)
		velocity = Vector3.ZERO
		wait_left = _rng.randf_range(WAIT.x, WAIT.y)
		Sfx.play("bobber", position, -6.0)
		return false
	if id > 0 and BlockRegistry.solid_tbl[id] == 1:
		velocity = Vector3.ZERO  # landed on ground: just sits there
		return false
	position = next
	return true


func _block(p: Vector3) -> int:
	if world == null:
		return 0
	return world.get_block(floori(p.x), floori(p.y), floori(p.z))


## Reels in: returns the item caught ("" if nothing).
func reel() -> String:
	var got := ""
	if biting:
		got = pick_catch(_rng)
	queue_free()
	return got


static func pick_catch(rng: RandomNumberGenerator) -> String:
	var total := 0
	for c in CATCHES:
		total += int(c[1])
	var roll := rng.randi_range(1, total)
	for c in CATCHES:
		roll -= int(c[1])
		if roll <= 0:
			return String(c[0])
	return "silverfin"


func _draw_line() -> void:
	if player == null or not is_instance_valid(player):
		return
	_im.clear_surfaces()
	var a: Vector3 = player.call("eye_position") - Vector3(0, 0.3, 0)
	var b := global_position + Vector3(0, 0.1, 0)
	_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var prev := a
	for i in range(1, 9):
		var t := float(i) / 8.0
		var p := a.lerp(b, t) - Vector3(0, sin(t * PI) * 0.6, 0)
		_im.surface_add_vertex(prev)
		_im.surface_add_vertex(p)
		prev = p
	_im.surface_end()
