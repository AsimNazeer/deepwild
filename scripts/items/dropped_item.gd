class_name DroppedItem
extends Node3D
## A floating, spinning item in the world. Falls with VoxelBody physics and
## is magnetically collected by the nearest player with room for it.

const PICKUP_DELAY := 0.5
const MAGNET_RADIUS := 4.0
const LIFETIME := 300.0
const GRAVITY := 20.0

var stack: ItemStack
var body: VoxelBody
var age := 0.0
var _mesh: MeshInstance3D
## Multiplayer: id shared with joiners. A joiner's copies (remote_copy) only
## fall and spin; the host decides who picks them up.
var net_id := 0
var remote_copy := false


## A joiner's drops are made by the host (see NetSync), so everyone sees the
## same items; this returns null on a joiner.

static func spawn(parent: Node, world: VoxelWorld, pos: Vector3, p_stack: ItemStack, impulse: Vector3 = Vector3.ZERO) -> DroppedItem:
	var net := NetSession.active()
	if net != null and net.is_client():
		net.sync.client_drop(p_stack, pos, impulse)
		return null
	var d := make(parent, world, pos, p_stack, impulse)
	if net != null and net.is_host():
		net.sync.item_added(d)
	return d


static func make(parent: Node, world: VoxelWorld, pos: Vector3, p_stack: ItemStack, impulse: Vector3 = Vector3.ZERO) -> DroppedItem:
	var d := DroppedItem.new()
	d.stack = p_stack
	d.body = VoxelBody.new(world, 0.125, 0.25)
	d.body.position = pos
	d.body.velocity = impulse if impulse != Vector3.ZERO else Vector3(randf_range(-1, 1), 3.5, randf_range(-1, 1))
	parent.add_child(d)
	d.add_to_group("dropped_items")
	return d


func _ready() -> void:
	_mesh = MeshInstance3D.new()
	_mesh.mesh = MeshUtil.unit_cube()
	_mesh.scale = Vector3.ONE * 0.25
	_mesh.position = Vector3(-0.125, 0.0, -0.125)
	var it := ItemRegistry.get_item(stack.key)
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if it != null and it.block_id >= 0 and BlockRegistry.render_tbl[it.block_id] != BlockDef.Render.CROSS:
		mat.albedo_texture = MeshUtil.block_side_texture(it.block_id)
		mat.alpha_scissor_threshold = 0.5
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	elif it != null:
		# Flat items (plants, buckets, tools) are shown as a thin icon card.
		var q := QuadMesh.new()
		q.size = Vector2(1.6, 1.6)
		_mesh.mesh = q
		_mesh.position = Vector3(0.0, 0.2, 0.0)
		mat.albedo_texture = ItemRegistry.get_icon(stack.key)
		mat.alpha_scissor_threshold = 0.5
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh.material_override = mat
	var pivot := Node3D.new()
	pivot.name = "Pivot"
	add_child(pivot)
	pivot.add_child(_mesh)
	position = body.position
	var el := EntityLight.new()
	el.name = "Light"
	add_child(el)


func _process(dt: float) -> void:
	var _perf_t := Time.get_ticks_usec()
	_process_body(dt)
	Perf.add("items", _perf_t)


func _process_body(dt: float) -> void:
	dt = minf(dt, 0.05)
	age += dt
	if remote_copy:
		_fall(dt)
		return
	if age > LIFETIME:
		queue_free()
		return
	if not body.world.is_loaded_at(floori(body.position.x), floori(body.position.z)):
		return
	if body.collides():
		# Unstick (e.g. a block was placed on top of the item).
		body.position.y = floorf(body.position.y) + 1.001
	var player := _nearest_player()
	if player != null and age > PICKUP_DELAY:
		var to_player: Vector3 = (player.body.position + Vector3(0, 0.8, 0)) - body.position
		var dist := to_player.length()
		var mn: Vector3 = player.body.aabb_min() - Vector3(1.0, 1.0, 1.0)
		var mx: Vector3 = player.body.aabb_max() + Vector3(1.0, 0.5, 1.0)
		var c := body.position + Vector3(0, 0.125, 0)
		var touching := c.x > mn.x and c.x < mx.x and c.y > mn.y and c.y < mx.y and c.z > mn.z and c.z < mx.z
		if touching:
			var left: int = player.inventory.add_item(stack.key, stack.count, stack.meta)
			if left == 0:
				player.on_item_picked(stack.key, stack.count)
				queue_free()
				return
			stack.count = left
			var net := NetSession.active()
			if net != null and net.is_host():
				net.sync.item_added(self)
		elif dist < MAGNET_RADIUS:
			body.velocity = body.velocity.lerp(to_player.normalized() * 6.0, clampf(dt * 6.0, 0.0, 1.0))
	_fall(dt)


func _fall(dt: float) -> void:
	if not body.world.is_loaded_at(floori(body.position.x), floori(body.position.z)):
		return
	if body.in_water:
		body.velocity.y = minf(body.velocity.y + GRAVITY * 0.6 * dt, 1.0)
	else:
		body.velocity.y = maxf(body.velocity.y - GRAVITY * dt, -30.0)
	if body.on_ground:
		body.velocity.x *= 0.8
		body.velocity.z *= 0.8
	body.move(dt)
	position = body.position
	$Pivot.rotation.y += dt * 1.6
	$Pivot.position.y = 0.08 + sin(age * 2.5) * 0.05


func _exit_tree() -> void:
	if net_id != 0 and not remote_copy:
		var net := NetSession.active()
		if net != null and net.is_host():
			net.sync.item_removed(net_id)


func _nearest_player() -> Node:
	var best: Node = null
	var best_d := INF
	for p in get_tree().get_nodes_in_group("player"):
		var d: float = p.body.position.distance_squared_to(body.position)
		if d < best_d:
			best_d = d
			best = p
	return best
