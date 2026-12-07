class_name AmbientFx
extends Node
## Spawns ambient particles near the player: sparks over lava and smoke
## from torches. Uses the light emitter lists the world already keeps, so it
## costs almost nothing when nothing glows nearby.

const RANGE := 18.0
const INTERVAL := 0.2

var world: VoxelWorld
var player: Player
var enabled := true
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _lava := -1
var _torch := -1


func _ready() -> void:
	_rng.randomize()
	_lava = BlockRegistry.LAVA
	if BlockRegistry.get_by_key("torch") != null:
		_torch = BlockRegistry.id_of("torch")


func _process(dt: float) -> void:
	if not enabled or world == null or player == null or Fx.amount_scale <= 0.0:
		return
	_t += dt
	if _t < INTERVAL:
		return
	_t = 0.0
	var pp := player.body.position
	var cc := VC.chunk_of_pos(pp)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var col := world.get_column(cc + Vector2i(dx, dz))
			if col == null or col.emitters.is_empty():
				continue
			var n := col.emitters.size()
			# Look at a handful of random emitters per column per tick.
			for k in mini(n, 6):
				var i := col.emitters[_rng.randi() % n]
				var id := col.blocks[i] & 0xFFFF
				var p := Vector3((cc.x + dx) * 16 + (i & 15), i >> 8, (cc.y + dz) * 16 + ((i >> 4) & 15))
				if p.distance_squared_to(pp) > RANGE * RANGE:
					continue
				if id == _lava and _rng.randf() < 0.08:
					if world.get_block(int(p.x), int(p.y) + 1, int(p.z)) == 0:
						Fx.lava_sparks(get_parent(), p + Vector3(0.5, 0.95, 0.5))
				elif id == _torch and _rng.randf() < 0.12:
					Fx.torch_smoke(get_parent(), p + Vector3(0.5, 0.85, 0.5))
