class_name Player
extends Node3D
## First-person player: movement (walk/sprint/sneak/swim/fly), camera,
## block targeting, mining with progress, placement, item pickup.
##
## Movement is split into gather_input() -> simulate(dt, input) so the same
## simulation can be driven by touch controls, a network replay or tests.

signal hotbar_changed
signal mode_changed(mode: String)
signal item_picked(key: String, count: int)
signal died(message: String)
signal respawned
signal hurt(amount: int, cause: String)
## Use on a Crafting Table, Furnace or Chest: kind is "workbench",
## "furnace" or "chest".
signal station_opened(kind: String, pos: Vector3i)
## Short messages for the HUD ("Your Iron Pickaxe broke", "Ate an Apple").
signal notice(text: String)
## The player lay down in a bed (the game decides whether night is skipped).
signal bed_used(pos: Vector3i)
## Right-click on a villager: the HUD opens the trade screen.
signal trade_opened(trader: Node3D)
## Umbral Beacon used in the Hollow Reach: the game summons the boss here.
signal boss_summoned(pos: Vector3)

const EYE_HEIGHT := 1.62
const SNEAK_EYE_HEIGHT := 1.32
const WALK_SPEED := 4.3
const SPRINT_SPEED := 6.4
## Extra field of view while sprinting (degrees).
const SPRINT_FOV := 10.0
## Seconds of holding Use to eat.
const EAT_TIME := 1.4
const SNEAK_SPEED := 1.4
const SWIM_SPEED := 2.4
const SWIM_UP_SPEED := 3.2
## Upward speed while climbing out of water against a bank.
const WATER_CLIMB_SPEED := 5.0
## Seconds after leaving water during which the bank scramble still helps.
const WATER_SCRAMBLE_TIME := 0.45
const FLY_SPEED := 10.9
const FLY_SPRINT_SPEED := 21.6
const GRAVITY := 28.0
const JUMP_VELOCITY := 8.7
const REACH_SURVIVAL := 5.0
const REACH_CREATIVE := 6.5
const PLACE_REPEAT := 0.22
const CREATIVE_BREAK_REPEAT := 0.2
const DOUBLE_TAP := 0.3
const STICK_LOOK_SPEED := 2.6

var world: VoxelWorld
var drops_root: Node3D
var body: VoxelBody
var camera: Camera3D
var inventory := Inventory.new()
var game_mode := "survival"
var flying := false
var yaw := 0.0
var pitch := 0.0
var input_enabled := true
## Frozen players are not simulated (used while the spawn area loads).
var frozen := false
var _step_dist := 0.0
var _hit_toggle := false
var _was_in_water := false
## Sneak key held this frame (quieter steps).
var sneaking_now := false
var mouse_sensitivity := 0.0025
## Settings: look up by moving the mouse down.
var invert_y := false

var target: VoxelRaycast.Hit
var mine_block := Vector3i(0, -999, 0)
var mine_progress := 0.0
var blocks_broken := 0
var blocks_placed := 0
var vitals := Vitals.new()
var dead := false
## True while running. Starts with Ctrl (or double-tapping forward) and keeps
## going until you stop moving forward, sneak, bump into a wall or get hungry.
var sprinting := false
## 0..1 while eating.
var eat_progress := 0.0
## Normal field of view from the settings (sprinting widens it).
var base_fov := 75.0
## Where the player returns after dying (set by the game on first spawn).
var spawn_point := Vector3(0.5, 100.0, 0.5)
## Where the last bed used is (Vector3i.MIN = none) and its dimension.
var bed_pos := Vector3i.MIN
var bed_dim := "overworld"
## Lying in a bed (can't move).
var sleeping := false
## Camera tilt kick when hurt (radians, decays).
var hurt_tilt := 0.0
## Set when the player is moved instantly (spawn, respawn); multiplayer
## tells the host so it is not taken for cheating.
var teleported := false

var _place_timer := 0.0
var _break_timer := 0.0
var _last_jump_time := -10.0
var _water_exit_timer := 0.0
var _last_forward_tap := -10.0
var _was_forward := false
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
var _attack_cd := 0.0
var _eye := EYE_HEIGHT
var _selection: MeshInstance3D
var _sel_mat: ShaderMaterial
## Changes after each enchanting, so the table offers new choices.
var enchant_seed := 1
## Wearing the Hollow Crown: Night Sight for as long as it is worn.
var crowned := false
## Phase 20 sea gear being worn.
var tide_helm := false
var swimfins := false
## World editor (Phase 11): selection corners (MIN = not set), clipboard, undo.
var sel_a := Vector3i.MIN
var sel_b := Vector3i.MIN
var clipboard := {}
var undo_stack: Array = []
var _edit_box: MeshInstance3D
var _edit_mat: ShaderMaterial
## Waypoints (Phase 15): [{"name", "pos": [x, y, z], "dim"}], saved.
var waypoints: Array = []
const MAX_WAYPOINTS := 50
## The boat or mount being ridden (Phase 15/17), or null.
var riding: Node3D = null
## 0 = steering, 1 = sitting behind someone else (Phase 23).
var ride_seat := 0
## Name pets and mounts know their owner by (Phase 17).
var player_name := "Player"
## Who hit us last and what we hit last (msec), for pets.
var last_attacker: Node3D = null
var last_attacker_ms := 0
var last_attacked: Node3D = null
var last_attacked_ms := 0
## Bow draw 0..1 while the use button is held with a bow (Phase 16).
var bow_draw := 0.0
var _frame_dt := 0.0
signal arrow_shot(arrow: Node3D)


func setup(p_world: VoxelWorld, p_drops_root: Node3D, mode: String) -> void:
	world = p_world
	drops_root = p_drops_root
	body = VoxelBody.new(world, 0.3, 1.8)
	body.step_height = 0.6
	vitals.damaged.connect(_on_damaged)
	vitals.died.connect(_on_died)
	vitals.armor_hit.connect(_on_armor_hit)
	inventory.changed.connect(_on_inventory_changed)
	_rng.randomize()
	set_game_mode(mode)


## Armour stats and armour enchantments (Warding, Featherfall).
func _on_inventory_changed() -> void:
	vitals.defense = inventory.armor_points()
	vitals.toughness = inventory.armor_toughness()
	var ward := 0
	var feather := 0
	for a in inventory.armor:
		ward += Enchanting.level(a, "warding")
		feather += Enchanting.level(a, "featherfall")
	vitals.warding = minf(0.64, ward * 0.04)
	crowned = inventory.armor[0] != null and inventory.armor[0].key == "hollow_crown"
	tide_helm = inventory.armor[0] != null and inventory.armor[0].key == "tide_helm"
	swimfins = inventory.armor[3] != null and inventory.armor[3].key == "swimfins"
	vitals.air_drain = 1.0 / 3.0 if tide_helm else 1.0
	vitals.featherfall = minf(0.6, feather * 0.15)


func _ready() -> void:
	add_to_group("player")
	add_to_group("living")
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 75.0
	camera.near = 0.05
	camera.far = 1500.0
	camera.position.y = EYE_HEIGHT
	add_child(camera)
	camera.current = true
	_selection = MeshInstance3D.new()
	_selection.name = "Selection"
	_selection.mesh = MeshUtil.unit_cube()
	_sel_mat = ShaderMaterial.new()
	_sel_mat.shader = load("res://shaders/selection.gdshader")
	_selection.material_override = _sel_mat
	_selection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_selection.top_level = true
	_selection.visible = false
	add_child(_selection)
	inventory.changed.connect(func(): hotbar_changed.emit())


func set_game_mode(mode: String) -> void:
	game_mode = mode
	if mode != "creative":
		flying = false
	vitals.vulnerable = mode != "creative"
	vitals.hunger_enabled = mode != "creative"
	mode_changed.emit(mode)


func is_creative() -> bool:
	return game_mode == "creative"


func spawn_at(p: Vector3) -> void:
	teleported = true
	body.position = p
	body.velocity = Vector3.ZERO
	position = p


# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * mouse_sensitivity
		pitch = clampf(pitch - event.relative.y * mouse_sensitivity * (-1.0 if invert_y else 1.0), -1.55, 1.55)
	elif event.is_action_pressed("hotbar_next"):
		inventory.selected += 1
	elif event.is_action_pressed("hotbar_prev"):
		inventory.selected -= 1
	elif event.is_action_pressed("pick_block"):
		_pick_block()
	elif event.is_action_pressed("drop_item"):
		drop_selected(Input.is_key_pressed(KEY_CTRL))
	elif event.is_action_pressed("jump") and is_creative():
		if _clock - _last_jump_time < DOUBLE_TAP:
			flying = not flying
			body.velocity.y = 0.0
			_last_jump_time = -10.0
		else:
			_last_jump_time = _clock
	else:
		for i in 9:
			if event.is_action_pressed("hotbar_%d" % (i + 1)):
				inventory.selected = i
				break


func gather_input() -> Dictionary:
	if not input_enabled:
		return {"move": Vector2.ZERO, "jump": false, "sneak": false, "sprint": false, "attack": false, "use": false, "use_pressed": false}
	var mv := Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	var look := Input.get_vector("look_left", "look_right", "look_down", "look_up")
	return {
		"move": mv,
		"look": look,
		"jump": Input.is_action_pressed("jump"),
		"sneak": Input.is_action_pressed("sneak"),
		"sprint": Input.is_action_pressed("sprint"),
		"attack": Input.is_action_pressed("attack"),
		"attack_pressed": Input.is_action_just_pressed("attack"),
		"use": Input.is_action_pressed("use"),
		"use_pressed": Input.is_action_just_pressed("use"),
		"eat": Input.is_action_pressed("eat"),
	}


# ------------------------------------------------------------------ simulation

func _process(dt: float) -> void:
	var _perf_t := Time.get_ticks_usec()
	_process_body(dt)
	Perf.add("player", _perf_t)


func _process_body(dt: float) -> void:
	# Timers the player waits on (drawing a bow) use real time even when
	# the frame rate is low; physics steps are capped.
	_frame_dt = minf(dt, 0.25)
	dt = minf(dt, 0.05)
	_clock += dt
	if world == null:
		return
	world.focus_position = body.position
	var inp := gather_input()
	var look: Vector2 = inp.get("look", Vector2.ZERO)
	if look != Vector2.ZERO:
		yaw -= look.x * STICK_LOOK_SPEED * dt
		pitch = clampf(pitch + look.y * STICK_LOOK_SPEED * dt * (-1.0 if invert_y else 1.0), -1.55, 1.55)
	if crowned:
		vitals.effects["night_sight"] = maxf(float(vitals.effects.get("night_sight", 0.0)), 6.0)
	if dead or sleeping:
		_update_camera(dt, {})
		return
	if not frozen and world.is_loaded_at(floori(body.position.x), floori(body.position.z)):
		simulate(dt, inp)
		vitals.update(dt, body, _eye, flying)
	_update_camera(dt, inp)
	if not dead:
		_update_interaction(dt, inp)


func simulate(dt: float, inp: Dictionary) -> void:
	if riding != null:
		_ride(dt, inp)
		return
	if body.in_water and not _was_in_water and body.velocity.y < -4.0:
		Sfx.play("splash", body.position, -2.0, randf_range(0.9, 1.1))
	_was_in_water = body.in_water
	var mv: Vector2 = inp.get("move", Vector2.ZERO)
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var wish := right * mv.x + forward * mv.y
	if wish.length_squared() > 1.0:
		wish = wish.normalized()
	var jump: bool = inp.get("jump", false)
	var sneak: bool = inp.get("sneak", false)
	sneaking_now = sneak
	var sprint: bool = inp.get("sprint", false)
	var v := body.velocity
	if flying:
		var sp := FLY_SPRINT_SPEED if sprint else FLY_SPEED
		var vert := (1.0 if jump else 0.0) - (1.0 if sneak else 0.0)
		var tv := Vector3(wish.x * sp, vert * sp * 0.7, wish.z * sp)
		v = v.lerp(tv, clampf(dt * 10.0, 0.0, 1.0))
		body.velocity = v
		body.move(dt)
		if body.on_ground and sneak:
			flying = false
		return
	if body.in_water or body.in_lava:
		_water_exit_timer = WATER_SCRAMBLE_TIME
		sprinting = false
		vitals.activity = 2.0 if wish.length_squared() > 0.01 else 1.0
		var tv := wish * (SWIM_SPEED * 0.45 if body.in_lava else (SWIM_SPEED * 1.6 if swimfins else SWIM_SPEED))
		v.x = lerpf(v.x, tv.x, clampf(dt * 6.0, 0.0, 1.0))
		v.z = lerpf(v.z, tv.z, clampf(dt * 6.0, 0.0, 1.0))
		if v.y > SWIM_UP_SPEED:
			# Still carrying a jump or a climb boost: let it fade naturally.
			v.y -= GRAVITY * dt
		elif jump:
			v.y = minf(v.y + 22.0 * dt, SWIM_UP_SPEED)
		elif sneak:
			v.y = maxf(v.y - 10.0 * dt, -3.2)
		else:
			v.y -= GRAVITY * 0.22 * dt
		if jump and body.on_ground:
			# Shallow water: you can still jump off the bottom.
			v.y = JUMP_VELOCITY * 0.85
		v.y = maxf(v.y, -4.0)
		body.velocity = v
		body.move(dt)
		# Climb out over the bank when swimming into it. Works with Jump held,
		# or just by pushing forward while your head is above the surface.
		if _pushing_into_wall(wish) and (jump or not body.eye_in_water(EYE_HEIGHT)):
			body.velocity.y = maxf(body.velocity.y, WATER_CLIMB_SPEED)
		return
	_update_sprint(mv, sprint, sneak)
	var speed := WALK_SPEED
	if sneak:
		speed = SNEAK_SPEED
	elif sprinting:
		speed = SPRINT_SPEED
	if vitals.has_effect("swiftness"):
		speed *= 1.2
	if vitals.has_effect("slowness"):
		speed *= 0.55
	if bow_draw > 0.0:
		speed *= 0.4
	# Hunger: resting costs least, walking more, running most.
	var moving := wish.length_squared() > 0.01
	vitals.activity = 3.0 if sprinting else (1.4 if moving else 1.0)
	var tv := wish * speed
	var accel := 14.0 if body.on_ground else 3.0
	v.x = lerpf(v.x, tv.x, clampf(dt * accel, 0.0, 1.0))
	v.z = lerpf(v.z, tv.z, clampf(dt * accel, 0.0, 1.0))
	v.y = maxf(v.y - GRAVITY * dt, -60.0)
	if jump and body.on_ground:
		v.y = JUMP_VELOCITY
		vitals.add_exhaustion(0.15 if sprinting else 0.04)
	body.velocity = v
	var was_ground := body.on_ground
	var before := body.position
	var fall_v := body.velocity.y
	body.move(dt)
	_footsteps(was_ground, before, fall_v)
	# Just left the water and still pressed against the bank: keep scrambling
	# up so a block one higher than the water surface can be climbed.
	if _water_exit_timer > 0.0:
		_water_exit_timer -= dt
		if _pushing_into_wall(wish) and not body.on_ground:
			body.velocity.y = maxf(body.velocity.y, WATER_CLIMB_SPEED)
	# Sneaking keeps you from walking off ledges.
	if sneak and was_ground and not body.on_ground and v.y <= 0.0:
		var probe := body.position - Vector3(0, 0.6, 0)
		if not _has_ground_below(probe):
			body.position = Vector3(before.x, body.position.y, before.z)
			body.velocity.x = 0.0
			body.velocity.z = 0.0
			body.velocity.y = 0.0
			body.position.y = before.y
			body.on_ground = true


## Footstep sounds from the block underfoot, and a thud when landing.
func _footsteps(was_ground: bool, before: Vector3, fall_v: float) -> void:
	if not body.on_ground:
		return
	var under := world.get_block(floori(body.position.x), floori(body.position.y - 0.1), floori(body.position.z))
	if not was_ground:
		if fall_v < -7.0:
			Sfx.block("step", under, body.position, 2.0)
			_step_dist = 0.0
		return
	_step_dist += Vector2(body.position.x - before.x, body.position.z - before.z).length()
	if _step_dist >= (2.3 if sprinting else 1.8):
		_step_dist = 0.0
		Sfx.block("step", under, body.position, -8.0 if sneaking_now else -3.0)


## Sprint latch: Ctrl or a double tap of forward starts it; it ends when you
## stop going forward, sneak, are too hungry, or run into a wall.
func _update_sprint(mv: Vector2, sprint_key: bool, sneak: bool) -> void:
	var forward := mv.y > 0.5
	if forward and not _was_forward:
		if _clock - _last_forward_tap < DOUBLE_TAP:
			sprinting = true
		_last_forward_tap = _clock
	_was_forward = forward
	if sprint_key and mv.y > 0.1:
		sprinting = true
	if mv.y <= 0.1 or sneak or not vitals.can_sprint():
		sprinting = false
	elif sprinting and absf(body.velocity.x) + absf(body.velocity.z) < 0.05 and body.on_ground and _clock - _last_forward_tap > 0.3:
		sprinting = false


## True when the last move was stopped by a wall in the direction you push.
func _pushing_into_wall(wish: Vector3) -> bool:
	return (body.velocity.x == 0.0 and absf(wish.x) > 0.2) or (body.velocity.z == 0.0 and absf(wish.z) > 0.2)


func _has_ground_below(p: Vector3) -> bool:
	var hw := body.half_width - 0.01
	for c in [Vector2(-hw, -hw), Vector2(hw, -hw), Vector2(hw, hw), Vector2(-hw, hw)]:
		if world.is_solid(floori(p.x + c.x), floori(p.y), floori(p.z + c.y)):
			return true
	return false


func _update_camera(dt: float, inp: Dictionary) -> void:
	position = body.position
	var target_eye := SNEAK_EYE_HEIGHT if (inp.get("sneak", false) and not flying) else EYE_HEIGHT
	_eye = lerpf(_eye, target_eye, clampf(dt * 12.0, 0.0, 1.0))
	camera.position = Vector3(0, _eye, 0)
	hurt_tilt = move_toward(hurt_tilt, 0.0, dt * 0.5)
	camera.rotation = Vector3(pitch, yaw, hurt_tilt)
	var want_fov := base_fov + (SPRINT_FOV if sprinting and not flying else 0.0) - bow_draw * 12.0
	camera.fov = lerpf(camera.fov, want_fov, clampf(dt * 8.0, 0.0, 1.0))


func eye_position() -> Vector3:
	return body.position + Vector3(0, _eye, 0)


func look_direction() -> Vector3:
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))


# ------------------------------------------------------------------ interaction

func _update_interaction(dt: float, inp: Dictionary) -> void:
	if bobber != null and (not is_instance_valid(bobber) or held_key() != "fishing_rod"):
		if is_instance_valid(bobber):
			bobber.queue_free()
		bobber = null
	_place_timer = maxf(0.0, _place_timer - dt)
	_break_timer = maxf(0.0, _break_timer - dt)
	var reach := REACH_CREATIVE if is_creative() else REACH_SURVIVAL
	target = VoxelRaycast.cast(world, eye_position(), look_direction(), reach)
	_attack_cd = maxf(0.0, _attack_cd - dt)
	if is_creative() and _selected_item_key() == "builder_wand":
		# World editor: left-click = corner 1, right-click = corner 2.
		mine_progress = 0.0
		if target != null and (inp.get("attack_pressed", false) or inp.get("use_pressed", false)):
			set_corner(1 if inp.get("attack_pressed", false) else 2, target.block)
		_update_selection_box()
		return
	if inp.get("attack_pressed", false) and _attack_cd <= 0.0:
		var bt := boat_in_sight()
		if bt != null and bt != riding:
			_attack_cd = 0.25
			if bt.remote:
				bt.hit()
				_net_sync().client_boat_hit(bt.net_id)
			elif bt.hit() or is_creative():
				break_boat(bt)
			mine_progress = 0.0
			_update_selection_box()
			return
	if inp.get("use_pressed", false) and riding == null and not inp.get("sneak", false):
		var bt2 := boat_in_sight()
		if bt2 != null and (bt2.remote or bt2.rider == null or bt2.passenger == null):
			if bt2.remote:
				_net_sync().client_mount_boat(bt2.net_id)
			else:
				mount(bt2, 0 if bt2.rider == null else 1)
			_update_selection_box()
			return
		var cm := mob_in_sight()
		if cm != null and companion_use(cm):
			_update_selection_box()
			return
		if _selected_item_key() == "boat" and place_boat():
			_update_selection_box()
			return
		if _selected_item_key() == "treasure_map" and (target == null or not _is_station(target.id)):
			read_treasure_map()
			return
	if inp.get("attack_pressed", false) and _attack_cd <= 0.0:
		var m := mob_in_sight()
		# Phase 26: another player in front of the creature (or no creature).
		var rp := player_in_sight()
		if rp != null and (m == null or eye_position().distance_to(rp.global_position + Vector3(0, 0.9, 0)) < eye_position().distance_to(m.body.position + Vector3(0, 0.5, 0))):
			attack_player(rp)
			mine_progress = 0.0
			_update_selection_box()
			return
		if m != null:
			attack_mob(m)
			mine_progress = 0.0
			_update_selection_box()
			return
	if inp.get("attack", false) and target != null:
		_mine(dt)
	else:
		mine_progress = 0.0
		mine_block = Vector3i(0, -999, 0)
	var held := _selected_item_def()
	if inp.get("use_pressed", false) and target != null and not inp.get("sneak", false):
		var tkey := BlockRegistry.get_def(target.id).key
		if BlockShapes.shape_of(target.id) == BlockShapes.Shape.DOOR:
			toggle_door(target.block)
			_update_selection_box()
			return
		if tkey == "bed":
			use_bed(target.block)
			_update_selection_box()
			return
		if tkey in ["lever", "stone_button", "glowdust_relay", "glowdust_relay_on"]:
			use_switch(target.block)
			_update_selection_box()
			return
		if tkey in ["workbench", "furnace", "lit_furnace", "chest", "anvil", "enchanting_table", "brewing_stand"]:
			station_opened.emit("furnace" if tkey == "lit_furnace" else tkey, target.block)
			eat_progress = 0.0
			_update_selection_box()
			return
	if held != null and held.key == "rift_striker" and inp.get("use_pressed", false) and target != null:
		var dest := Rifts.try_light(world, target.block, target.normal)
		if dest != "":
			use_selected_tool(1)
			notice.emit(Lang.f("A rift to %s opens!", [WorldGen.display_name(dest)]))
		else:
			notice.emit("Use the striker inside a closed frame of Obsidian, Glow Lamps or Dark Bricks")
		_update_selection_box()
		return
	if held != null and held.tool_type == "bow":
		_update_bow(maxf(dt, _frame_dt), held, inp)
		_update_selection_box()
		return
	bow_draw = 0.0
	if inp.get("use_pressed", false) and use_special(held):
		_update_selection_box()
		return
	var eat_slot := _food_slot() if inp.get("eat", false) else -1
	if eat_slot >= 0 and not is_creative():
		# L: eat the food in your hand, or the first food in your bag.
		_eat(dt, ItemRegistry.get_item(inventory.get_slot(eat_slot).key), eat_slot)
	elif held != null and held.is_food() and not is_creative() and inp.get("use", false):
		_eat(dt, held)
	else:
		eat_progress = 0.0
	if held != null and held.is_food() and not is_creative():
		pass
	elif held != null and held.bucket != "":
		if inp.get("use_pressed", false):
			use_bucket()
	elif inp.get("use", false) and target != null:
		if held != null and held.key == "glowdust":
			if inp.get("use_pressed", false) or _place_timer <= 0.0:
				if place_trail():
					_place_timer = PLACE_REPEAT
		elif inp.get("use_pressed", false) or _place_timer <= 0.0:
			if place_block_at_target():
				_place_timer = PLACE_REPEAT
	_update_selection_box()


## Sets the respawn point to this bed and asks the game to sleep.
func use_bed(pos: Vector3i) -> void:
	var g := get_parent()
	bed_pos = pos
	bed_dim = String(g.get("dimension")) if g != null and g.get("dimension") != null else "overworld"
	notice.emit("Respawn point set")
	bed_used.emit(pos)


func _current_dim() -> String:
	var g := get_parent()
	return String(g.get("dimension")) if g != null and g.get("dimension") != null else "overworld"


## Where to come back after dying: the bed if it is still there.
func respawn_position() -> Vector3:
	if bed_pos != Vector3i.MIN and bed_dim == _current_dim() and world != null:
		var id := world.get_block(bed_pos.x, bed_pos.y, bed_pos.z)
		if id >= 0 and BlockRegistry.get_def(id).key == "bed":
			return Vector3(bed_pos) + Vector3(0.5, 1.01, 0.5)
		if id >= 0:
			bed_pos = Vector3i.MIN
			notice.emit("Your bed was missing")
	var p := spawn_point
	var sy := world.surface_y(floori(p.x), floori(p.z)) if world != null else -1
	if sy >= 0:
		p.y = maxf(p.y, sy + 1.01)
	return p


## The float of the fishing rod while the line is out.
var bobber: FishingBobber = null


## Pulls the fishing line in; a fish on the hook goes into the bag.
func reel_in() -> String:
	if bobber == null or not is_instance_valid(bobber):
		bobber = null
		return ""
	var got := bobber.reel()
	bobber = null
	Sfx.play("reel", eye_position(), -4.0)
	if got != "":
		if inventory.add_item(got, 1) > 0 and drops_root != null:
			DroppedItem.spawn(drops_root, world, body.position + Vector3(0, 0.5, 0), ItemStack.new(got, 1))
		notice.emit(Lang.f("Caught %s!", [ItemRegistry.get_item(got).display_name]))
		Sfx.play("splash", eye_position(), -6.0)
	if not is_creative():
		use_selected_tool(1)
	return got


func _cast_line() -> void:
	bobber = FishingBobber.cast_from(self, world, eye_position(), look_direction())
	bobber.lure = Enchanting.level(inventory.get_selected(), "lure")
	var parent: Node = drops_root if drops_root != null else get_parent()
	parent.add_child(bobber)
	Sfx.play("cast", eye_position(), -4.0)


## Key of the item in hand ("" if empty), for animals that follow food.
func held_key() -> String:
	var s := inventory.get_selected()
	return s.key if s != null else ""


## Right-click actions of special items: feeding animals, hoe, seeds.
## Returns true if done.
func use_special(held: ItemDef) -> bool:
	if held == null:
		return false
	if Brewing.is_potion(held.key):
		return drink_potion()
	if held.key == "glass_bottle":
		return fill_bottle()
	if held.tool_type == "rod":
		if bobber != null and is_instance_valid(bobber):
			reel_in()
		else:
			_cast_line()
		return true
	var m := mob_in_sight()
	if held.key == "umbral_beacon":
		return use_beacon()
	if m != null and m.def.trader and not m.vitals.dead and held.key in m.def.food and not m.is_baby():
		# Bread: Wayfolk start a family (while the village has room).
		if m.feed(held.key):
			if not is_creative():
				inventory.remove_from_slot(inventory.selected, 1)
		else:
			notice.emit("This village is full" if m.village_full() else "Not now")
		return true
	if m != null and m.def.trader and not m.vitals.dead and not m.is_baby():
		trade_opened.emit(m)
		return true
	if m != null and m.has_method("feed") and m.feed(held.key):
		if not is_creative():
			inventory.remove_from_slot(inventory.selected, 1)
		return true
	if target == null:
		return false
	if held.tool_type == "hoe":
		var tp: Vector3i = target.block
		if Farming.till(world, tp):
			Sfx.play("till", Vector3(tp) + Vector3(0.5, 1.0, 0.5))
			if not is_creative():
				use_selected_tool(1)
			return true
		return false
	var crop := Farming.crop_for_seed(held.key)
	if crop != "":
		var soil: Vector3i = target.block
		if target.id != Farming.soil_id() and Farming.is_crop(target.id):
			return false
		if Farming.plant(world, soil, held.key):
			Sfx.block("place", Farming.stage_id(crop, 0), Vector3(soil) + Vector3(0.5, 1.2, 0.5))
			if not is_creative():
				inventory.remove_from_slot(inventory.selected, 1)
			return true
	return false


## Umbral Beacon: only answers in the Hollow Reach, once at a time.
func use_beacon() -> bool:
	if _current_dim() != "hollow_reach":
		notice.emit("The beacon stays dark. It only answers in the Hollow Reach")
		return false
	for n in get_tree().get_nodes_in_group("mobs"):
		if "def" in n and n.def != null and n.def.boss and not n.vitals.dead:
			notice.emit("The Hollow King is already here")
			return false
	var f := look_direction()
	f.y = 0.0
	f = f.normalized() if f.length_squared() > 0.001 else Vector3.FORWARD
	if not is_creative():
		inventory.remove_from_slot(inventory.selected, 1)
	notice.emit("The Hollow King rises!")
	boss_summoned.emit(body.position + f * 9.0)
	return true


## Drinks the potion in hand; the empty bottle stays in hand.
func drink_potion() -> bool:
	var s := inventory.get_selected()
	if s == null or not Brewing.drink(s.key, vitals):
		return false
	Sfx.play("eat", eye_position(), -2.0, 0.8)
	notice.emit(Lang.f("Drank %s", [ItemRegistry.get_item(s.key).display_name]))
	if not is_creative():
		_swap_selected("glass_bottle")
	return true


## Glass bottle at water: becomes a Water Bottle (the water stays).
func fill_bottle() -> bool:
	var reach := REACH_CREATIVE if is_creative() else REACH_SURVIVAL
	var hit := VoxelRaycast.cast(world, eye_position(), look_direction(), reach, true)
	if hit == null or hit.id != BlockRegistry.WATER:
		return false
	Sfx.play("bobber", Vector3(hit.block) + Vector3(0.5, 0.8, 0.5), -4.0)
	_swap_selected("water_bottle")
	return true


## Slot of the food to eat with the Eat key: the selected item if it is
## food, else the first food in the hotbar, then the main inventory.
func _food_slot() -> int:
	var sel := inventory.get_selected()
	if sel != null and ItemRegistry.get_item(sel.key).is_food():
		return inventory.selected
	for i in Inventory.SIZE:
		var s := inventory.get_slot(i)
		if s != null and ItemRegistry.get_item(s.key).is_food():
			return i
	return -1


func _eat(dt: float, food: ItemDef, slot: int = -1) -> void:
	if slot < 0:
		slot = inventory.selected
	if vitals.hunger >= Vitals.MAX_HUNGER:
		eat_progress = 0.0
		return
	var eat_before := eat_progress
	eat_progress += dt / EAT_TIME
	if int(eat_before * 4.0) != int(eat_progress * 4.0):
		Sfx.play("eat", eye_position(), -4.0, randf_range(0.9, 1.15))
	if eat_progress >= 1.0:
		eat_progress = 0.0
		if vitals.eat(food.food):
			inventory.remove_from_slot(slot, 1)
			notice.emit(Lang.f("Ate %s", [food.display_name]))


## Adds wear to the selected tool; breaks it when worn out.
func use_selected_tool(amount: int = 1) -> void:
	if is_creative():
		return
	var s := inventory.get_selected()
	if s == null:
		return
	var it := ItemRegistry.get_item(s.key)
	if it == null or not it.is_tool() or it.durability <= 0:
		return
	if Enchanting.skips_wear(s, _rng):
		return
	var dmg := int(s.meta.get("dmg", 0)) + amount
	if dmg >= it.durability:
		inventory.set_slot(inventory.selected, null)
		notice.emit(Lang.f("Your %s broke", [it.display_name]))
	else:
		s.meta["dmg"] = dmg
		inventory.changed.emit()


func _on_armor_hit(amount: int) -> void:
	var wear := maxi(1, amount / 4)
	for i in 4:
		var s: ItemStack = inventory.armor[i]
		if s == null:
			continue
		if Enchanting.skips_wear(s, _rng):
			continue
		var it := ItemRegistry.get_item(s.key)
		var dmg := int(s.meta.get("dmg", 0)) + wear
		if it != null and dmg >= it.durability:
			inventory.set_armor(i, null)
			notice.emit(Lang.f("Your %s broke", [it.display_name]))
		else:
			s.meta["dmg"] = dmg
	inventory.changed.emit()


var _chip_timer := 0.0


func _mine(dt: float) -> void:
	var def := BlockRegistry.get_def(target.id)
	if not MiningRules.can_break(def):
		mine_progress = 0.0
		return
	if is_creative():
		if _break_timer <= 0.0:
			break_block(target.block)
			_break_timer = CREATIVE_BREAK_REPEAT
		return
	if target.block != mine_block:
		mine_block = target.block
		mine_progress = 0.0
	var tool := _selected_item_def()
	var swift := Enchanting.level(inventory.get_selected(), "swiftcut")
	var bt := MiningRules.break_time(def, tool)
	if swift > 0 and tool != null and tool.tool_type == def.tool:
		bt /= 1.0 + 0.25 * swift
	mine_progress += dt / bt
	_chip_timer -= dt
	if _chip_timer <= 0.0 and drops_root != null:
		_chip_timer = 0.18
		_hit_toggle = not _hit_toggle
		if _hit_toggle:
			Sfx.block("hit", target.id, Vector3(target.block) + Vector3(0.5, 0.5, 0.5), -4.0)
		Fx.mining_chips(drops_root, world, target.block, target.normal, target.id)
	if mine_progress >= 1.0:
		break_block(target.block)
		mine_progress = 0.0
		mine_block = Vector3i(0, -999, 0)


func _selected_item_def() -> ItemDef:
	var s := inventory.get_selected()
	return ItemRegistry.get_item(s.key) if s != null else null


## Breaks a block (no timing checks). Spawns drops in survival.
func break_block(p: Vector3i) -> bool:
	var id := world.get_block(p.x, p.y, p.z)
	if id <= 0:
		return false
	var def := BlockRegistry.get_def(id)
	if not MiningRules.can_break(def):
		return false
	var door_st := (world.get_raw(p.x, p.y, p.z) >> 16) & 0xFF if def.shape == BlockShapes.Shape.DOOR else -1
	if not world.set_block(p.x, p.y, p.z, BlockRegistry.AIR):
		return false
	if door_st >= 0:
		# The other half of the door goes too (one door item drops).
		var oy := p.y - 1 if (door_st & 8) != 0 else p.y + 1
		if world.get_block(p.x, oy, p.z) == id:
			world.set_block(p.x, oy, p.z, BlockRegistry.AIR)
	# Tidewrack above the cut floats free (one item each).
	var loose := 0
	if def.key == "tidewrack":
		while p.y + 1 + loose < VC.WORLD_HEIGHT and world.get_block(p.x, p.y + 1 + loose, p.z) == id:
			world.set_block(p.x, p.y + 1 + loose, p.z, BlockRegistry.AIR)
			loose += 1
		if loose > 0 and not is_creative():
			_spawn_drop(p, "tidewrack", loose)
	blocks_broken += 1
	Sfx.block("break", id, Vector3(p) + Vector3(0.5, 0.5, 0.5))
	if drops_root != null:
		Fx.block_break(drops_root, world, p, id)
	vitals.add_exhaustion(0.02)
	Rifts.collapse_near(world, p)
	var tool := _selected_item_def()
	if tool != null and tool.is_tool() and def.hardness > 0.0:
		use_selected_tool(1 if tool.tool_type == def.tool or tool.tool_type != "sword" else 2)
	if not is_creative() and def.key in ["oak_leaves", "dark_oak_leaves"] and _rng.randf() < 0.06:
		_spawn_drop(p, "apple", 1)
	if not is_creative() and not MiningRules.can_harvest(def, tool):
		var need := MiningRules.requirement_text(def)
		if need != "":
			notice.emit(Lang.f("%s - nothing dropped", [need]))
	if not is_creative():
		for e in Farming.harvest(id, _rng) + Farming.wild_drops(def.key, _rng):
			_spawn_drop(p, e[0], e[1])
	if not is_creative() and MiningRules.can_harvest(def, tool):
		var drop_key := def.key if def.drop == "" else def.drop
		if drop_key != "none" and ItemRegistry.exists(drop_key):
			var n := def.drop_count
			# Bounty: ores that drop a gem or dust sometimes give more.
			var bounty := Enchanting.level(inventory.get_selected(), "bounty")
			if bounty > 0 and def.key.ends_with("_ore") and drop_key != def.key:
				n += _rng.randi_range(0, bounty)
			_spawn_drop(p, drop_key, n)
	return true


func _spawn_drop(p: Vector3i, key: String, count: int) -> void:
	var center := Vector3(p) + Vector3(0.5, 0.3, 0.5)
	if drops_root != null:
		DroppedItem.spawn(drops_root, world, center, ItemStack.new(key, count))
	else:
		inventory.add_item(key, count)


## Places the selected hotbar block against the targeted face.
func place_block_at_target() -> bool:
	if target == null:
		return false
	var stack := inventory.get_selected()
	if stack == null:
		return false
	var it := ItemRegistry.get_item(stack.key)
	if it == null or it.block_id < 0:
		return false
	var sdef := BlockRegistry.get_def(it.block_id)
	if sdef.render == BlockDef.Render.SHAPE:
		return _place_shape(it.block_id, sdef)
	var p := target.block + target.normal
	var existing := world.get_block(p.x, p.y, p.z)
	if existing < 0 or p.y < 0 or p.y >= VC.WORLD_HEIGHT:
		return false
	if not BlockRegistry.get_def(existing).replaceable:
		return false
	var def := BlockRegistry.get_def(it.block_id)
	if def.solid and body.intersects_block(p):
		return false
	if def.wet and not can_place_sea_plant(p, it.block_id):
		notice.emit(Lang.f("%s only grows in still water, on the sea floor", [def.display_name]))
		return false
	if not world.set_block(p.x, p.y, p.z, it.block_id):
		return false
	blocks_placed += 1
	Sfx.block("place", it.block_id, Vector3(p) + Vector3(0.5, 0.5, 0.5))
	if not is_creative():
		inventory.remove_from_slot(inventory.selected, 1)
	return true


## Sea plants (Phase 20) go into still water, on solid ground (Tidewrack
## also on Tidewrack).
func can_place_sea_plant(p: Vector3i, id: int) -> bool:
	var raw := world.get_raw(p.x, p.y, p.z)
	if (raw & 0xFFFF) != BlockRegistry.WATER or not FluidSim.is_source(raw):
		return false
	var below := world.get_block(p.x, p.y - 1, p.z)
	if below == id and BlockRegistry.get_def(id).key == "tidewrack":
		return true
	return below > 0 and BlockRegistry.solid_tbl[below] == 1


## Slabs, stairs, fences and doors: orientation from the look direction
## and the clicked spot; two slabs make a full block; doors are two high.
func _place_shape(id: int, sdef: BlockDef) -> bool:
	var hit_pt := eye_position() + look_direction() * target.distance
	var frac := hit_pt.y - floorf(hit_pt.y)
	# Slab on a matching slab: becomes the full block.
	if sdef.shape == BlockShapes.Shape.SLAB and target.id == id:
		var st := (world.get_raw(target.block.x, target.block.y, target.block.z) >> 16) & 1
		if (st == 0 and target.normal == Vector3i.UP) or (st == 1 and target.normal == Vector3i.DOWN):
			var full := BlockRegistry.get_by_key(sdef.tex_names[0])
			if full != null and full.render == BlockDef.Render.CUBE:
				world.set_block(target.block.x, target.block.y, target.block.z, full.id)
				_after_place(id, target.block)
				return true
	var p := target.block + target.normal
	var existing := world.get_block(p.x, p.y, p.z)
	if existing < 0 or p.y < 0 or p.y >= VC.WORLD_HEIGHT - 1:
		return false
	if not BlockRegistry.get_def(existing).replaceable:
		return false
	if sdef.solid and body.intersects_block(p) and sdef.shape != BlockShapes.Shape.DOOR:
		return false
	# Circuit parts sit on a solid block (levers and buttons on walls too).
	if sdef.shape in [BlockShapes.Shape.PLATE, BlockShapes.Shape.LEVER, BlockShapes.Shape.BUTTON, BlockShapes.Shape.RELAY, BlockShapes.Shape.INVERTER]:
		if target.normal.y < 0 or not world.is_solid(target.block.x, target.block.y, target.block.z):
			return false
		if sdef.shape in [BlockShapes.Shape.PLATE, BlockShapes.Shape.RELAY, BlockShapes.Shape.INVERTER] and target.normal != Vector3i.UP:
			return false
	var state := BlockShapes.place_state(sdef.shape, look_direction(), target.normal, frac)
	if sdef.shape == BlockShapes.Shape.DOOR:
		var above := world.get_block(p.x, p.y + 1, p.z)
		if above < 0 or not BlockRegistry.get_def(above).replaceable:
			return false
		if not BlockRegistry.solid_tbl[world.get_block(p.x, p.y - 1, p.z) if world.get_block(p.x, p.y - 1, p.z) > 0 else 0]:
			return false
		world.set_raw(p.x, p.y, p.z, id | (state << 16))
		world.set_raw(p.x, p.y + 1, p.z, id | ((state | 8) << 16))
	elif not world.set_raw(p.x, p.y, p.z, id | (state << 16)):
		return false
	_after_place(id, p)
	return true


func _after_place(id: int, p: Vector3i) -> void:
	blocks_placed += 1
	Sfx.block("place", id, Vector3(p) + Vector3(0.5, 0.5, 0.5))
	if not is_creative():
		inventory.remove_from_slot(inventory.selected, 1)


## Glowdust circuits (Phase 18): flips a lever or presses a button.
func use_switch(p: Vector3i) -> bool:
	var raw := world.get_raw(p.x, p.y, p.z)
	if raw <= 0:
		return false
	var id := raw & 0xFFFF
	var key := BlockRegistry.get_def(id).key
	var st := (raw >> 16) & 0xFF
	if key == "lever":
		world.set_raw(p.x, p.y, p.z, id | ((st ^ 1) << 16))
		Sfx.play("click", Vector3(p) + Vector3(0.5, 0.5, 0.5), -2.0, 1.2 if (st & 1) == 0 else 0.9)
		return true
	if key == "glowdust_relay" or key == "glowdust_relay_on":
		# Phase 21: each right-click adds a step of delay (0.1 to 0.4 s).
		var dl := ((st >> 2) + 1) & 3
		world.set_raw(p.x, p.y, p.z, id | (((st & 3) | (dl << 2)) << 16))
		Sfx.play("click", Vector3(p) + Vector3(0.5, 0.2, 0.5), -4.0, 1.0 + dl * 0.1)
		notice.emit(Lang.f("Relay delay: %s s", ["%.1f" % ((dl + 1) * Circuits.STEP)]))
		return true
	if key == "stone_button":
		if st & 1:
			world.set_raw(p.x, p.y, p.z, id | ((st & ~1) << 16))  # press again: restart it
		world.set_raw(p.x, p.y, p.z, id | ((st | 1) << 16))
		Sfx.play("click", Vector3(p) + Vector3(0.5, 0.5, 0.5), -2.0, 1.1)
		return true
	return false


## Lays Glowdust on top of the targeted block as a Glowdust Trail.
func place_trail() -> bool:
	if target == null or target.normal != Vector3i.UP or not world.is_solid(target.block.x, target.block.y, target.block.z):
		return false
	var p: Vector3i = target.block + Vector3i.UP
	var existing := world.get_block(p.x, p.y, p.z)
	if existing < 0 or p.y >= VC.WORLD_HEIGHT or not BlockRegistry.get_def(existing).replaceable:
		return false
	var trail := BlockRegistry.id_of("glowdust_trail")
	if not world.set_block(p.x, p.y, p.z, trail):
		return false
	_after_place(trail, p)
	return true


## Opens or closes a door (both halves).
func toggle_door(p: Vector3i) -> bool:
	var raw := world.get_raw(p.x, p.y, p.z)
	var id := raw & 0xFFFF
	if BlockShapes.shape_of(id) != BlockShapes.Shape.DOOR:
		return false
	var st := (raw >> 16) & 0xFF
	var base_y := p.y - 1 if (st & 8) != 0 else p.y
	for yy in [base_y, base_y + 1]:
		var r2 := world.get_raw(p.x, yy, p.z)
		if (r2 & 0xFFFF) == id:
			world.set_raw(p.x, yy, p.z, id | ((((r2 >> 16) & 0xFF) ^ 4) << 16))
	Sfx.play("place_wood", Vector3(p) + Vector3(0.5, 0.5, 0.5), -2.0, 1.3 if (st & 4) == 0 else 0.9)
	return true


## Empty bucket: scoops a liquid source. Filled bucket: pours a source.
func use_bucket() -> bool:
	var it := _selected_item_def()
	if it == null or it.bucket == "":
		return false
	var reach := REACH_CREATIVE if is_creative() else REACH_SURVIVAL
	if it.bucket == "empty":
		var hit := VoxelRaycast.cast(world, eye_position(), look_direction(), reach, true)
		if hit == null or not BlockRegistry.is_liquid(hit.id):
			return false
		var raw := world.get_raw(hit.block.x, hit.block.y, hit.block.z)
		if raw < 0 or not FluidSim.is_source(raw):
			return false
		var filled := "lava_bucket" if hit.id == BlockRegistry.LAVA else "water_bucket"
		world.set_block(hit.block.x, hit.block.y, hit.block.z, BlockRegistry.AIR)
		if not is_creative():
			_swap_selected(filled)
		return true
	if target == null:
		return false
	var liquid := BlockRegistry.id_of(it.bucket)
	var p := target.block
	if not BlockRegistry.get_def(target.id).replaceable:
		p = target.block + target.normal
	var existing := world.get_raw(p.x, p.y, p.z)
	if existing < 0 or p.y < 0 or p.y >= VC.WORLD_HEIGHT:
		return false
	var eid := existing & 0xFFFF
	if eid == liquid and FluidSim.is_source(existing):
		return false
	if not BlockRegistry.get_def(eid).replaceable:
		return false
	if not world.set_block(p.x, p.y, p.z, liquid):
		return false
	blocks_placed += 1
	if not is_creative():
		_swap_selected("bucket")
	return true


## Replaces one item of the selected stack with `key` (bucket fill/empty).
func _swap_selected(key: String) -> void:
	var s := inventory.get_selected()
	if s != null and s.count == 1:
		inventory.set_slot(inventory.selected, ItemStack.new(key, 1))
		return
	inventory.remove_from_slot(inventory.selected, 1)
	var left := inventory.add_item(key, 1)
	if left > 0 and drops_root != null:
		DroppedItem.spawn(drops_root, world, eye_position(), ItemStack.new(key, 1), look_direction() * 3.0)


func _pick_block() -> void:
	if not is_creative() or target == null:
		return
	var def := BlockRegistry.get_def(target.id)
	if not ItemRegistry.exists(def.key):
		return
	for i in Inventory.HOTBAR_SIZE:
		var s := inventory.get_slot(i)
		if s != null and s.key == def.key:
			inventory.selected = i
			return
	inventory.set_slot(inventory.selected, ItemStack.new(def.key, 64))


func drop_selected(whole_stack: bool) -> void:
	var s := inventory.get_selected()
	if s == null or drops_root == null:
		return
	var n := s.count if whole_stack else 1
	var dropped := ItemStack.new(s.key, n)
	inventory.remove_from_slot(inventory.selected, n)
	var d := DroppedItem.spawn(drops_root, world, eye_position() - Vector3(0, 0.3, 0), dropped, look_direction() * 5.0 + Vector3(0, 1.5, 0))
	if d != null:
		d.age = -1.0  # Don't immediately re-collect.


# ------------------------------------------------------------------ combat

const MELEE_REACH := 3.5
const HAND_DAMAGE := 2
const ATTACK_COOLDOWN := 0.45


## Closest living mob under the crosshair, nearer than the targeted block.
func mob_in_sight() -> Node3D:
	var o := eye_position()
	var dir := look_direction()
	var reach := MELEE_REACH if not is_creative() else 5.0
	if target != null:
		reach = minf(reach, target.distance + 0.05)
	var best: Node3D = null
	var best_t := reach
	for n in get_tree().get_nodes_in_group("mobs"):
		var m = n  # a Mob, or a MobPuppet when joined to a host
		if not (m is Mob or m is MobPuppet) or m.vitals.dead or m == riding:
			continue
		var t: float = _ray_box(o, dir, m.body.aabb_min() - Vector3.ONE * 0.05, m.body.aabb_max() + Vector3.ONE * 0.05)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = m
	return best


## Phase 26: another player (a RemotePlayer figure) in reach and in sight.
func player_in_sight() -> Node3D:
	var o := eye_position()
	var dir := look_direction()
	var reach := MELEE_REACH if not is_creative() else 5.0
	if target != null:
		reach = minf(reach, target.distance + 0.05)
	var best: Node3D = null
	var best_t := reach
	for n in get_tree().get_nodes_in_group("remote_players"):
		if not (n is RemotePlayer) or n.is_down() or not n.visible:
			continue
		var t: float = _ray_box(o, dir, n.hit_box_min(), n.hit_box_max())
		if t >= 0.0 and t < best_t:
			best_t = t
			best = n
	return best


## Phase 26: hit another player. The host decides (PvP may be off) and
## passes the damage on; returns true when the hit was sent.
func attack_player(rp: RemotePlayer) -> bool:
	_attack_cd = ATTACK_COOLDOWN
	var dmg := melee_damage()
	vitals.add_exhaustion(0.08)
	var sync := _net_sync()
	if sync == null:
		return false
	var sent: bool = sync.player_hits_player(rp.peer_id, dmg, body.position)
	var it := _selected_item_def()
	if sent and it != null and it.is_tool():
		use_selected_tool(1 if it.tool_type == "sword" else 2)
	return sent


## Damage of a melee hit with what is in hand (not creative's one-hit).
func melee_damage() -> int:
	var dmg := HAND_DAMAGE
	var it := _selected_item_def()
	if it != null and it.attack_damage > 0:
		dmg = it.attack_damage
	dmg += roundi(1.5 * Enchanting.level(inventory.get_selected(), "keen"))
	if vitals.has_effect("strength"):
		dmg += 3
	return dmg


func attack_mob(m) -> bool:
	_attack_cd = ATTACK_COOLDOWN
	var dmg := HAND_DAMAGE
	var it := _selected_item_def()
	if it != null and it.attack_damage > 0:
		dmg = it.attack_damage
	var held_s := inventory.get_selected()
	dmg += roundi(1.5 * Enchanting.level(held_s, "keen"))
	if vitals.has_effect("strength"):
		dmg += 3
	var flame := Enchanting.level(held_s, "flame_edge")
	if is_creative():
		dmg = 1000
	vitals.add_exhaustion(0.08)
	var hit: bool = m.hurt(dmg, body.position, "player")
	if hit and m is Mob:
		Mob.note_attack(self, m)
	if hit and flame > 0 and "vitals" in m and m.vitals is Vitals:
		m.vitals.burning = maxf(m.vitals.burning, 4.0 * flame)
	if hit and it != null and it.is_tool():
		use_selected_tool(1 if it.tool_type == "sword" else 2)
	return hit


static func _ray_box(o: Vector3, d: Vector3, mn: Vector3, mx: Vector3) -> float:
	var t0 := 0.0
	var t1 := 1e9
	for i in 3:
		if absf(d[i]) < 1e-6:
			if o[i] < mn[i] or o[i] > mx[i]:
				return -1.0
		else:
			var ta := (mn[i] - o[i]) / d[i]
			var tb := (mx[i] - o[i]) / d[i]
			if ta > tb:
				var tmp := ta
				ta = tb
				tb = tmp
			t0 = maxf(t0, ta)
			t1 = minf(t1, tb)
			if t0 > t1:
				return -1.0
	return t0


# ------------------------------------------------------------------ health

func _on_damaged(amount: int, cause: String, from: Vector3) -> void:
	hurt_tilt = 0.12
	Sfx.play("hurt", eye_position(), 0.0, randf_range(0.92, 1.05))
	if from != Vector3.INF:
		var away := body.position - from
		away.y = 0.0
		if away.length_squared() > 0.0001:
			away = away.normalized()
		body.velocity += away * 7.0 + Vector3(0, 4.5, 0)
	hurt.emit(amount, cause)


func _on_died(cause: String) -> void:
	dismount()
	dead = true
	mine_progress = 0.0
	if _selection != null:
		_selection.visible = false
	# Survival death scatters the inventory where the player fell.
	if drops_root != null:
		for i in Inventory.SIZE:
			var s := inventory.get_slot(i)
			if s == null:
				continue
			var dir := Vector3(randf_range(-1, 1), 1.5, randf_range(-1, 1)) * 2.5
			DroppedItem.spawn(drops_root, world, body.position + Vector3(0, 1.0, 0), s, dir)
		inventory.clear()
	died.emit(Vitals.death_message(cause))


## Brings the player back at the spawn point with full health.
func respawn() -> void:
	vitals.reset()
	dead = false
	flying = false
	sleeping = false
	spawn_at(respawn_position())
	respawned.emit()


func on_item_picked(key: String, count: int) -> void:
	Sfx.play("pickup", body.position + Vector3(0, 1, 0), -8.0, randf_range(0.9, 1.3))
	item_picked.emit(key, count)


## Sets a world-editor corner (1 or 2) and tells the player the box size.
func set_corner(which: int, at: Vector3i) -> void:
	if which == 1:
		sel_a = at
	else:
		sel_b = at
	notice.emit("Corner %d: %d %d %d%s" % [which, at.x, at.y, at.z, Commands.selection_text(self)])


func _selected_item_key() -> String:
	var st := inventory.get_selected()
	return st.key if st != null else ""


func _update_edit_box() -> void:
	var box := Commands.selection(self) if is_creative() else []
	if box.is_empty():
		if _edit_box != null:
			_edit_box.visible = false
		return
	if _edit_box == null:
		_edit_box = MeshInstance3D.new()
		_edit_box.name = "EditBox"
		_edit_box.mesh = MeshUtil.unit_cube()
		_edit_mat = ShaderMaterial.new()
		_edit_mat.shader = load("res://shaders/edit_box.gdshader")
		_edit_box.material_override = _edit_mat
		_edit_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_edit_box.top_level = true
		add_child(_edit_box)
	var size := Vector3(box[1] - box[0] + Vector3i.ONE)
	_edit_box.visible = true
	_edit_box.global_position = Vector3(box[0]) - Vector3.ONE * 0.01
	_edit_box.scale = size + Vector3.ONE * 0.02
	_edit_mat.set_shader_parameter("size", size)


func _update_selection_box() -> void:
	_update_edit_box()
	if target == null:
		_selection.visible = false
		return
	_selection.visible = true
	_selection.global_position = Vector3(target.block) - Vector3.ONE * 0.002
	_selection.scale = Vector3.ONE * 1.004
	_sel_mat.set_shader_parameter("progress", mine_progress)


# ------------------------------------------------------------------ persistence

func to_data() -> Dictionary:
	return {
		"pos": [body.position.x, body.position.y, body.position.z],
		"yaw": yaw,
		"pitch": pitch,
		"flying": flying,
		"vitals": vitals.to_data(),
		"spawn": [spawn_point.x, spawn_point.y, spawn_point.z],
		"bed": [bed_pos.x, bed_pos.y, bed_pos.z, bed_dim] if bed_pos != Vector3i.MIN else [],
		"inventory": inventory.to_data(),
		"stats": {"broken": blocks_broken, "placed": blocks_placed},
		"enchant_seed": enchant_seed,
		"waypoints": waypoints.duplicate(true),
	}


func from_data(d: Dictionary) -> bool:
	if d.is_empty() or not d.has("pos"):
		return false
	var p: Array = d["pos"]
	spawn_at(Vector3(p[0], p[1], p[2]))
	yaw = float(d.get("yaw", 0.0))
	pitch = float(d.get("pitch", 0.0))
	flying = bool(d.get("flying", false)) and is_creative()
	vitals.from_data(d.get("vitals", {}))
	var sp: Array = d.get("spawn", [])
	if sp.size() == 3:
		spawn_point = Vector3(sp[0], sp[1], sp[2])
	var bd: Array = d.get("bed", [])
	if bd.size() == 4:
		bed_pos = Vector3i(int(bd[0]), int(bd[1]), int(bd[2]))
		bed_dim = String(bd[3])
	inventory.from_data(d.get("inventory", {}))
	enchant_seed = int(d.get("enchant_seed", 1))
	waypoints.clear()
	for w in d.get("waypoints", []):
		if w is Dictionary and w.has("name") and w.get("pos", []).size() == 3:
			waypoints.append({"name": String(w["name"]), "pos": [float(w["pos"][0]), float(w["pos"][1]), float(w["pos"][2])], "dim": String(w.get("dim", "overworld"))})
	var st: Dictionary = d.get("stats", {})
	blocks_broken = int(st.get("broken", 0))
	blocks_placed = int(st.get("placed", 0))
	return true


# ------------------------------------------------------------------ exploration (Phase 15)

## Marks a place. A waypoint with the same name is moved. False when the
## name is empty or the list is full.
func add_waypoint(wname: String, pos: Vector3, dim: String = "") -> bool:
	wname = wname.strip_edges().substr(0, 24)
	if wname == "":
		return false
	if dim == "":
		dim = _current_dim()
	remove_waypoint(wname)
	if waypoints.size() >= MAX_WAYPOINTS:
		return false
	waypoints.append({"name": wname, "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1), snappedf(pos.z, 0.1)], "dim": dim})
	return true


func remove_waypoint(wname: String) -> bool:
	for i in waypoints.size():
		if String(waypoints[i]["name"]).to_lower() == wname.strip_edges().to_lower():
			waypoints.remove_at(i)
			return true
	return false


## Waypoints in the place the player is now.
func waypoints_here() -> Array:
	var d := _current_dim()
	return waypoints.filter(func(w): return String(w["dim"]) == d)


static func waypoint_pos(w: Dictionary) -> Vector3:
	return Vector3(float(w["pos"][0]), float(w["pos"][1]), float(w["pos"][2]))


## Where the compass points: your bed if it is in this place, else the
## world spawn. Vector3.INF where a compass can't find home (other places).
func home_position() -> Vector3:
	var d := _current_dim()
	if bed_pos != Vector3i.MIN and bed_dim == d:
		return Vector3(bed_pos) + Vector3(0.5, 0.0, 0.5)
	if d == "overworld":
		return spawn_point
	return Vector3.INF


func has_item(key: String) -> bool:
	return inventory.count_of(key) > 0


## Boat under the crosshair (nearer than the targeted block), or null.
func boat_in_sight() -> Boat:
	var o := eye_position()
	var dir := look_direction()
	var reach := 4.5
	if target != null:
		reach = minf(reach, target.distance + 0.05)
	var best: Boat = null
	var best_t := reach
	for n in get_tree().get_nodes_in_group("boats"):
		var b := n as Boat
		if b == null or b == riding or b.body == null:
			continue
		var t: float = _ray_box(o, dir, b.body.aabb_min() - Vector3(0.1, 0.1, 0.1), b.body.aabb_max() + Vector3(0.1, 0.1, 0.1))
		if t >= 0.0 and t < best_t:
			best_t = t
			best = b
	return best


## Puts a boat on the water (or ground) you look at.
func place_boat() -> bool:
	var g := get_parent()
	if g == null or not g.has_method("spawn_boat"):
		return false
	var gs := get_tree().root.get_node_or_null("GameState")
	var at := Boat.place_point(world, eye_position(), look_direction(), REACH_CREATIVE if is_creative() else REACH_SURVIVAL)
	if at == Vector3.INF:
		return false
	if gs != null and gs.net.is_client():
		# The host makes the boat; everyone then sees it.
		gs.net.sync.client_place_boat(at, yaw)
		Sfx.block("place", BlockRegistry.id_of("oak_planks"), at)
		if not is_creative():
			inventory.remove_from_slot(inventory.selected, 1)
		return true
	g.spawn_boat(at, yaw)
	Sfx.block("place", BlockRegistry.id_of("oak_planks"), at)
	if not is_creative():
		inventory.remove_from_slot(inventory.selected, 1)
	return true


func break_boat(b: Boat) -> void:
	if b.rider != null and b.rider.has_method("dismount"):
		b.rider.dismount()
	b.drop_passenger()
	if not is_creative() and drops_root != null:
		DroppedItem.spawn(drops_root, world, b.body.position + Vector3(0, 0.5, 0), ItemStack.new("boat", 1), Vector3(0, 3, 0))
	Sfx.block("break", BlockRegistry.id_of("oak_planks"), b.body.position)
	b.remove_from_group("boats")
	b.queue_free()


## Joined to a host and riding its boat or mount (a puppet here).
## The camera is under water (Phase 20: the game turns the view blue-green).
func head_under_water() -> bool:
	if world == null:
		return false
	var c := camera.global_position if camera != null and camera.is_inside_tree() else body.position + Vector3(0, _eye, 0)
	return BlockRegistry.is_watery(world.get_block(floori(c.x), floori(c.y), floori(c.z)))


## How far you can see under water, in blocks.
func underwater_sight() -> float:
	var d := 14.0
	if tide_helm:
		d = 40.0
	if vitals.has_effect("night_sight"):
		d += 16.0
	return d


## Phase 22: reading a Treasure Map marks the nearest buried treasure with a
## "Treasure" waypoint (shown on the map, minimap and compass bar).
## Returns the chest position or Vector3i.MAX.
func read_treasure_map(finder: OverworldGen = null) -> Vector3i:
	if finder == null:
		var g := get_tree().current_scene if is_inside_tree() else null
		if g != null and g.has_method("village_finder"):
			finder = g.village_finder()
	if finder == null:
		notice.emit(Lang.f("The map shows nothing here"))
		return Vector3i.MAX
	var at := finder.nearest_treasure(floori(body.position.x), floori(body.position.z))
	if at == Vector3i.MAX:
		notice.emit(Lang.f("The map shows no treasure nearby"))
		return at
	add_waypoint("Treasure", Vector3(at) + Vector3(0.5, 2.0, 0.5), "overworld")
	var to := Vector2(at.x + 0.5 - body.position.x, at.z + 0.5 - body.position.z)
	notice.emit(Lang.f("X marks the spot: %d blocks %s. Dig down at the Treasure waypoint", [roundi(to.length()), compass_word(to)]))
	Sfx.play("pickup", body.position, -4.0, 0.8)
	return at


## "north", "south-east"... for a flat direction (north is -Z).
static func compass_word(v: Vector2) -> String:
	if v.length() < 0.5:
		return "right here"
	var a := fposmod(rad_to_deg(atan2(v.x, -v.y)), 360.0)
	var names := ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
	return names[int(round(a / 45.0)) % 8]


func _is_station(id: int) -> bool:
	return BlockRegistry.get_def(id).key in ["workbench", "furnace", "lit_furnace", "chest", "anvil", "enchanting_table", "brewing_stand", "bed"]


func _is_remote_ride() -> bool:
	return riding != null and is_instance_valid(riding) and (riding is MobPuppet or (riding is Boat and riding.remote))


func _net_sync() -> Node:
	var gs := get_tree().root.get_node_or_null("GameState")
	return gs.net.sync if gs != null and gs.net != null else null


func mount(b: Node3D, seat: int = 0) -> void:
	riding = b
	ride_seat = seat
	if seat == 1:
		b.passenger = self
	else:
		b.rider = self
	flying = false
	sprinting = false
	body.velocity = Vector3.ZERO
	body.position = b.seat_position(seat)


## Gets out of the boat onto the nearest free ground (or on top of it).
func dismount() -> void:
	if riding == null:
		return
	if _is_remote_ride():
		_net_sync().client_dismount()
	var b := riding
	riding = null
	var was_seat := ride_seat
	ride_seat = 0
	if is_instance_valid(b):
		if was_seat == 1:
			if b.passenger == self:
				b.passenger = null
		elif b.rider == self:
			b.rider = null
		var bp: Vector3 = b.body.position
		var spot := bp + Vector3(0, 0.7, 0)
		for k in 8:
			var a := yaw + PI * 0.5 + k * TAU / 8.0
			var p := bp + Vector3(cos(a), 0, sin(a)) * 1.6
			for dy in [1, 0, 2]:
				var x := floori(p.x)
				var z := floori(p.z)
				var y: int = floori(bp.y) + dy
				if world.is_solid(x, y - 1, z) and not world.is_solid(x, y, z) and not world.is_solid(x, y + 1, z) \
						and world.get_block(x, y, z) != BlockRegistry.WATER:
					spot = Vector3(x + 0.5, y, z + 0.5)
					break
			if spot.y != bp.y + 0.7:
				break
		body.position = spot
	body.velocity = Vector3.ZERO


func _ride(dt: float, inp: Dictionary) -> void:
	if not is_instance_valid(riding):
		riding = null
		return
	if inp.get("sneak", false):
		dismount()
		return
	var mv: Vector2 = inp.get("move", Vector2.ZERO)
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	if (riding is Mob or riding is MobPuppet) and riding.vitals.dead:
		dismount()
		return
	if ride_seat == 1:
		# Sitting behind: the one in front steers.
		vitals.activity = 1.0
		body.velocity = Vector3.ZERO
		body.position = riding.seat_position(1)
		body.on_ground = true
		body.in_water = false
		return
	var wish := forward * mv.y + right * mv.x * (0.7 if (riding is Mob or riding is MobPuppet) else 0.4)
	if wish.length_squared() > 1.0:
		wish = wish.normalized()
	if _is_remote_ride():
		# Joined to a host: it moves the boat or mount; we send the steering.
		_net_sync().client_ride(wish, bool(inp.get("jump", false)), dt)
	elif riding.has_method("ride_step"):
		riding.ride_step(dt, wish, bool(inp.get("jump", false)))
	else:
		riding.step(dt, wish)
	vitals.activity = 1.2 if wish.length_squared() > 0.01 else 1.0
	body.velocity = Vector3.ZERO
	body.position = riding.seat_position()
	body.on_ground = true
	body.in_water = false


# ------------------------------------------------------------------ companions (Phase 17)

## Right-click on a creature that can be a companion: tame it, heal it,
## saddle it, ride it or tell it to sit. Returns true if something happened.
func companion_use(m: Node3D) -> bool:
	if not ("def" in m) or not (m.def.pet or m.def.rideable):
		return false
	var held := held_key()
	if m is MobPuppet:
		# Joined to a host: the host decides (see NetSync.c_companion).
		if m.vitals.dead:
			return false
		var gs := get_tree().root.get_node_or_null("GameState")
		if gs == null or gs.net == null:
			return false
		gs.net.sync.client_companion(m.net_id, held)
		return true
	var res := Companions.use(self, m as Mob, held, is_creative())
	apply_companion_result(res, held, m)
	return res.done


## Uses up the item, shows the message and gets on (also for a joiner,
## with the host's answer).
func apply_companion_result(res: Dictionary, held: String, m: Node3D) -> void:
	if res.get("consume", false) and not is_creative():
		var s := inventory.get_selected()
		if s != null and s.key == held:
			inventory.remove_from_slot(inventory.selected, 1)
	if String(res.get("notice", "")) != "":
		notice.emit(String(res.notice))
	if res.get("mount", false) and m != null and is_instance_valid(m) and riding == null:
		mount(m, int(res.get("seat", 0)))


# ------------------------------------------------------------------ bows (Phase 16)

const ARROW_KEYS := ["arrow", "ember_arrow", "frost_arrow"]
## Arrow speed (blocks/s) at full draw with an Overworld Bow.
const ARROW_SPEED := 34.0


## Inventory slot of the arrows the bow will shoot: the first arrows in
## the bag (hotbar first). -1 = none.
func ammo_slot() -> int:
	for i in Inventory.SIZE:
		var s := inventory.get_slot(i)
		if s != null and s.key in ARROW_KEYS:
			return i
	return -1


## Seconds this bow needs for a full draw (Quickdraw makes it faster).
func draw_seconds(bow: ItemDef) -> float:
	var q := Enchanting.level(inventory.get_selected(), "quickdraw")
	return maxf(0.2, bow.draw_time * (1.0 - 0.15 * q))


func _update_bow(dt: float, bow: ItemDef, inp: Dictionary) -> void:
	mine_progress = 0.0
	eat_progress = 0.0
	if inp.get("use", false):
		if bow_draw == 0.0 and ammo_slot() < 0 and not is_creative():
			if inp.get("use_pressed", false):
				notice.emit("You have no arrows")
			return
		bow_draw = minf(1.0, bow_draw + dt / draw_seconds(bow))
		return
	if bow_draw > 0.0:
		var d := bow_draw
		bow_draw = 0.0
		if d >= 0.15:
			shoot_bow(bow, d)


## Damage of an arrow from `bow` drawn `draw` (0..1): about 2 to 8 hearts'
## worth of half hearts times the bow's power, more with Farshot; a full
## draw adds one.
static func arrow_damage(bow: ItemDef, draw: float, farshot: int = 0) -> int:
	var base := (1.5 + 6.5 * draw) * bow.bow_power * (1.0 + 0.2 * farshot)
	return roundi(base) + (1 if draw >= 0.98 else 0)


static func arrow_speed(bow: ItemDef, draw: float) -> float:
	return ARROW_SPEED * (0.25 + 0.75 * draw) * (1.0 + 0.08 * (bow.tool_tier - 1))


## Fires an arrow from the held bow. Returns the arrow (null on a joiner,
## where the host fires it).
func shoot_bow(bow: ItemDef, draw: float) -> Node3D:
	var slot := ammo_slot()
	var key := "arrow"
	if slot >= 0:
		key = inventory.get_slot(slot).key
	elif not is_creative():
		return null
	var cause: String = {"ember_arrow": "ember", "frost_arrow": "frost"}.get(key, "")
	var dmg := arrow_damage(bow, draw, Enchanting.level(inventory.get_selected(), "farshot"))
	var dir := look_direction()
	var from := eye_position() + dir * 0.4 + Vector3(0, -0.1, 0)
	var vel := dir * arrow_speed(bow, draw)
	if not is_creative():
		inventory.remove_from_slot(slot, 1)
		use_selected_tool(1)
	var gs := get_tree().root.get_node_or_null("GameState")
	if gs != null and gs.net.is_client():
		gs.net.sync.client_shoot(from, vel, dmg, cause)
		Sfx.play("bow", from, -3.0)
		return null
	var parent: Node = drops_root if drops_root != null else get_parent()
	var a := Arrow.fire(parent, world, from, vel, dmg, self, "arrow", cause)
	if not is_creative():
		a.pickup_key = key
	arrow_shot.emit(a)
	return a

