extends "res://tools/demo_driver.gd"
## Store trailer recorder: plays scripted moments of real gameplay while
## Godot's Movie Maker records every frame, and logs which frames belong to
## which shot (cues.json) so tools/trailer/make_trailer.py can cut them.
## Also saves a 1920x1080 still of each feature for the store screenshots.
##
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . \
##     --rendering-method gl_compatibility --resolution 1920x1080 \
##     --write-movie /tmp/trailer/raw.avi --fixed-fps 30 -- --dw-demo=/tmp/trailer --dw-trailer

const FPS := 30.0
var cues: Array = []
var _cue_name := ""
var _cue_start := 0


func _run() -> void:
	_view(false)
	GameState.settings["render_distance"] = int(OS.get_environment("DW_RD")) if OS.get_environment("DW_RD") != "" else 8
	GameState.settings["graphics"] = "high"
	GameState.settings["music_volume"] = 0.0
	GameState.settings["show_fps"] = false
	if GameState.audio != null:
		GameState.audio.apply_volumes()
	var wn := OS.get_environment("DW_WORLD") if OS.get_environment("DW_WORLD") != "" else "Trailer World"
	WorldStorage.delete_world(wn.replace(" ", "_"))
	var folder := WorldStorage.create_world(wn, 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(300.0), "spawned (trailer)")
	var g := _game()
	_view(false)
	g.time_frozen = true
	g.weather.set_state(Weather.CLEAR, 9999.0)
	g.weather.rain = 0.0
	g.mobs.enabled = false
	for m in g.mobs.mobs():
		m.queue_free()
	var only := OS.get_environment("DW_SHOTS")
	for s in ["aerial", "mine", "build", "village", "ride", "bow", "circuit", "sea", "temple", "realms"]:
		if only != "" and not (s in only.split(",")):
			continue
		_log("--- shot " + s)
		await call("_shot_" + s)
		_save_cues()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


# ------------------------------------------------------------------ helpers

func _log(s: String) -> void:
	super._log(s)
	var f := FileAccess.open(out_dir.path_join("progress.txt"), FileAccess.READ_WRITE if FileAccess.file_exists(out_dir.path_join("progress.txt")) else FileAccess.WRITE)
	f.seek_end()
	f.store_line("%d %s" % [_frame(), s])


func _frame() -> int:
	return Engine.get_frames_drawn()


## 3D drawing is off between shots so the long loading waits cost little
## (software rendering at 1080p is slow); it comes back on just before a take.
func _view(on: bool) -> void:
	get_viewport().disable_3d = not on


func _rec(name: String) -> void:
	_view(true)
	for i in 10:
		await get_tree().process_frame
	_cue_name = name
	_cue_start = _frame()


func _cut() -> void:
	cues.append({"name": _cue_name, "start": _cue_start, "end": _frame()})
	_log("cue %s frames %d-%d" % [_cue_name, _cue_start, _frame()])


func _save_cues() -> void:
	var f := FileAccess.open(out_dir.path_join("cues.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(cues, " "))


func _frames(sec: float) -> void:
	for i in int(sec * FPS):
		await get_tree().process_frame


## Waits until the area around the camera is meshed and the world is idle.
func _settle(w: VoxelWorld, x: float, z: float, extra: float = 2.0) -> void:
	var t := 0.0
	while t < 90.0 and not (w.is_meshed_at(floori(x), floori(z)) and w.is_idle()):
		await _wait(0.5)
		t += 0.5
	await _wait(extra)


## Turns the view smoothly to a point over `sec` seconds.
func _turn_to(p: Player, at: Vector3, sec: float) -> void:
	var to: Vector3 = at - p.eye_position()
	var ty := atan2(-to.x, -to.z)
	var tp := atan2(to.y, Vector2(to.x, to.z).length())
	var y0 := p.yaw
	var dy := wrapf(ty - y0, -PI, PI)
	var p0 := p.pitch
	var n := maxi(1, int(sec * FPS))
	for i in n:
		var k := smoothstep(0.0, 1.0, float(i + 1) / n)
		p.yaw = y0 + dy * k
		p.pitch = lerpf(p0, tp, k)
		await get_tree().process_frame


## Holds Attack on a block until it breaks (max `limit` seconds).
func _mine(p: Player, w: VoxelWorld, c: Vector3i, limit: float) -> void:
	Input.action_press("attack")
	var t := 0.0
	while t < limit and w.get_block(c.x, c.y, c.z) != 0:
		_look_at_cell(p, c, 0.5)
		await get_tree().process_frame
		t += 1.0 / FPS
	Input.action_release("attack")


## Clears a flat patch: `top` blocks at gy, air above.
func _flatten(w: VoxelWorld, x0: int, x1: int, z0: int, z1: int, gy: int, top: int, h: int = 12) -> void:
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			w.set_block(x, gy, z, top)
			for y in range(gy + 1, gy + h):
				w.set_block(x, y, z, 0)


## Finds the flattest dry strip (half_w either side of x, `length` blocks
## to the north) among loaded land near (cx, cz). Returns (x, ground y, z).
func _find_flat(w: VoxelWorld, cx: int, cz: int, half_w: int, length: int) -> Vector3i:
	var best := Vector3i(cx, maxi(w.surface_y(cx, cz), 64), cz)
	var best_score := 1e9
	var grass := BlockRegistry.id_of("grass")
	for oz in range(-112, 113, 8):
		for ox in range(-112, 113, 8):
			var x := cx + ox
			var z := cz + oz
			var lo := 999
			var hi := -999
			var ok := true
			var bad := 0
			for dz in range(0, length + 1, 3):
				for dx in range(-half_w, half_w + 1, 3):
					var y := w.surface_y(x + dx, z - dz)
					if y < 0:
						ok = false
						break
					if w.get_block(x + dx, y, z - dz) != grass:
						bad += 1
					lo = mini(lo, y)
					hi = maxi(hi, y)
				if not ok:
					break
			if not ok:
				continue
			var score := float(hi - lo) + bad * 0.5
			if score < best_score:
				best_score = score
				best = Vector3i(x, lo, z)
	_log("flat strip at %s (score %.1f)" % [str(best), best_score])
	return best


## A point on the top face of `cell` that the player's own ray hits as
## that top face (so Use stacks a block on it), or INF.
func _top_aim(p: Player, w: VoxelWorld, cell: Vector3i) -> Vector3:
	var eye := p.eye_position()
	for zo in [0.5, 0.35, 0.2, 0.65, 0.8]:
		for xo in [0.5, 0.3, 0.7]:
			var pt := Vector3(cell) + Vector3(xo, 0.999, zo)
			var hit: VoxelRaycast.Hit = VoxelRaycast.cast(w, eye, (pt - eye).normalized(), Player.REACH_SURVIVAL)
			if hit != null and hit.block == cell and hit.normal == Vector3i.UP:
				return pt
	return Vector3.INF


func _still(name: String) -> void:
	await _shot("still_" + name)
	_view(false)


# ------------------------------------------------------------------ shots

## Endless worlds: a slow glide over the land around spawn.
func _shot_aerial() -> void:
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_of_day = 0.3
	p.frozen = true
	var c := p.body.position
	var start := Vector3(c.x + 10.0, 0, c.z + 30.0)
	var sy := maxf(w.surface_y(floori(start.x), floori(start.z)), 64.0)
	var h := sy + 26.0
	p.spawn_at(Vector3(c.x - 10.0, h, c.z + 10.0))
	await _settle(w, c.x, c.z, 4.0)
	g.hud.visible = false
	var n := int(5.0 * FPS)
	p.spawn_at(Vector3(start.x, h, start.z))
	p.yaw = 0.7
	p.pitch = -0.6
	await _frames(0.3)
	await _rec("aerial")
	for i in n:
		var k := float(i) / n
		p.spawn_at(Vector3(start.x - 20.0 * k, h - 3.0 * k, start.z - 36.0 * k))
		p.yaw = 0.7 - 0.45 * k
		p.pitch = -0.6 + 0.08 * k
		await get_tree().process_frame
	_cut()
	await _still("01_world")
	g.hud.visible = true


## Dig for ore: a rock face with ores, mined with a diamond pickaxe.
func _shot_mine() -> void:
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_of_day = 0.4
	var c := p.body.position
	var x0 := floori(c.x) + 40
	var z0 := floori(c.z)
	var gy := maxi(w.surface_y(x0, z0), 64)
	p.frozen = true
	p.spawn_at(Vector3(x0 + 0.5, gy + 12.0, z0 + 0.5))
	await _settle(w, x0, z0, 1.0)
	var stone := BlockRegistry.id_of("stone")
	_flatten(w, x0 - 6, x0 + 6, z0 - 6, z0 + 4, gy, BlockRegistry.id_of("grass"))
	# A rock face 3 blocks north of the player.
	for x in range(x0 - 6, x0 + 7):
		for y in range(gy + 1, gy + 7):
			for z in range(z0 - 6, z0 - 2):
				w.set_block(x, y, z, stone)
	var ores := {Vector3i(x0 - 1, gy + 2, z0 - 3): "iron_ore", Vector3i(x0, gy + 2, z0 - 3): "iron_ore",
			Vector3i(x0 + 1, gy + 1, z0 - 3): "coal_ore", Vector3i(x0 - 2, gy + 1, z0 - 3): "coal_ore",
			Vector3i(x0, gy + 3, z0 - 3): "gold_ore", Vector3i(x0 + 2, gy + 3, z0 - 3): "coal_ore",
			Vector3i(x0, gy + 1, z0 - 4): "diamond_ore", Vector3i(x0 + 1, gy + 1, z0 - 4): "diamond_ore",
			Vector3i(x0 - 2, gy + 4, z0 - 3): "emerald_ore", Vector3i(x0 + 2, gy + 1, z0 - 3): "glowdust_ore"}
	for k in ores:
		w.set_block(k.x, k.y, k.z, BlockRegistry.id_of(ores[k]))
	w.set_block(x0 - 4, gy + 1, z0 - 2, BlockRegistry.id_of("torch"))
	w.set_block(x0 + 4, gy + 1, z0 - 2, BlockRegistry.id_of("torch"))
	var inv := p.inventory
	inv.clear()
	inv.set_slot(0, ItemStack.new("diamond_pickaxe", 1))
	inv.set_slot(1, ItemStack.new("diamond_sword", 1))
	inv.set_slot(2, ItemStack.new("oak_planks", 64))
	inv.set_slot(3, ItemStack.new("torch", 32))
	inv.set_slot(4, ItemStack.new("bread", 12))
	inv.selected = 0
	p.spawn_at(Vector3(x0 + 0.5, gy + 1.01, z0 + 0.5))
	p.frozen = false
	_look_at_cell(p, Vector3i(x0 - 1, gy + 2, z0 - 3), 0.5)
	await _settle(w, x0, z0, 2.0)
	await _rec("mine")
	await _frames(0.3)
	for cell in [Vector3i(x0 - 1, gy + 2, z0 - 3), Vector3i(x0, gy + 2, z0 - 3), Vector3i(x0 + 1, gy + 1, z0 - 3),
			Vector3i(x0, gy + 1, z0 - 3), Vector3i(x0, gy + 1, z0 - 4)]:
		await _turn_to(p, Vector3(cell) + Vector3(0.5, 0.5, 0.5), 0.18)
		await _mine(p, w, cell, 1.5)
	await _frames(0.6)
	_cut()
	_look_at_cell(p, Vector3i(x0 + 1, gy + 1, z0 - 4), 0.5)
	await _frames(0.3)
	await _still("02_mine")


## Build anything: a wall goes up block by block, with two friends nearby.
func _shot_build() -> void:
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_of_day = 0.42
	var c := p.body.position
	var x0 := floori(c.x) - 30
	var z0 := floori(c.z) + 10
	var gy := maxi(w.surface_y(x0, z0), 64)
	p.frozen = true
	p.spawn_at(Vector3(x0 + 0.5, gy + 12.0, z0 + 0.5))
	await _settle(w, x0, z0, 1.0)
	_flatten(w, x0 - 9, x0 + 9, z0 - 12, z0 + 5, gy, BlockRegistry.id_of("grass"), 14)
	# A cottage already half built to the side.
	var planks := BlockRegistry.id_of("oak_planks")
	var bricks := BlockRegistry.id_of("stone_bricks")
	var logb := BlockRegistry.id_of("oak_log")
	for x in range(x0 - 8, x0 - 2):
		for z in range(z0 - 10, z0 - 5):
			w.set_block(x, gy, z, planks)
			var edge := x == x0 - 8 or x == x0 - 3 or z == z0 - 10 or z == z0 - 6
			if edge:
				for y in range(gy + 1, gy + 4):
					var corner := (x == x0 - 8 or x == x0 - 3) and (z == z0 - 10 or z == z0 - 6)
					w.set_block(x, y, z, logb if corner else bricks)
	w.set_block(x0 - 5, gy + 2, z0 - 6, BlockRegistry.id_of("glass"))
	w.set_block(x0 - 6, gy + 2, z0 - 6, BlockRegistry.id_of("glass"))
	for x in range(x0 - 9, x0 - 1):
		for z in range(z0 - 11, z0 - 4):
			w.set_block(x, gy + 4, z, planks)
	# A plank deck one block up, where the player builds from.
	for x in range(x0 - 1, x0 + 5):
		for z in range(z0 - 1, z0 + 3):
			w.set_block(x, gy + 1, z, planks)
	var wz := z0 - 3
	# Two friends (the same figures other players appear as online).
	var friends := []
	for f in [["Ayesha", Vector3(x0 + 7.5, gy + 1.0, z0 - 1.5), 1.2], ["Bilal", Vector3(x0 - 3.5, gy + 1.0, z0 - 4.5), -0.9]]:
		var r := RemotePlayer.new()
		r.setup(9000 + friends.size(), f[0])
		g.add_child(r)
		r.push_state(f[1], f[2], -0.2, 0)
		friends.append(r)
	var inv := p.inventory
	inv.set_slot(2, ItemStack.new("stone_bricks", 64))
	inv.selected = 2
	p.spawn_at(Vector3(x0 + 2.5, gy + 2.01, z0 + 0.8))
	p.frozen = false
	_look_at_cell(p, Vector3i(x0, gy, wz), 0.999)
	await _settle(w, x0, z0, 2.0)
	await _rec("build")
	await _frames(0.2)
	var placed := 0
	for row in 3:
		for i in 5:
			var x := x0 + i if row % 2 == 0 else x0 + 4 - i
			var below := Vector3i(x, gy + row, wz)
			var aim := _top_aim(p, w, below)
			if aim == Vector3.INF:
				continue
			await _turn_to(p, aim, 0.1)
			await _tap("use")
			if w.get_block(x, gy + row + 1, wz) == bricks:
				placed += 1
			friends[0].push_state(Vector3(x0 + 7.5 - placed * 0.08, gy + 1.0, z0 - 1.5), 1.2, -0.2, 0)
	_check(placed >= 12, "the player builds a wall with Use (%d blocks)" % placed)
	await _turn_to(p, Vector3(x0 + 0.5, gy + 2.0, z0 - 6.0), 0.5)
	await _frames(0.5)
	_cut()
	await _still("03_build_together")
	for r in friends:
		r.queue_free()


## A village of the Wayfolk (seed 4242, around chunk (-5, 1)).
func _shot_village() -> void:
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_of_day = 0.36
	p.frozen = true
	p.spawn_at(Vector3(-72.5, 120.0, 52.5))
	await _settle(w, -72, 30, 3.0)
	var sy := w.surface_y(-72, 40)
	var folk: Array = g.mobs.populate_villages()
	_check(folk.size() >= 3, "villagers at home (%d)" % folk.size())
	p.spawn_at(Vector3(-78.5, sy + 16.0, 60.5))
	p.yaw = -0.25
	p.pitch = -0.55
	await _settle(w, -72, 40, 2.0)
	g.hud.visible = false
	await _rec("village")
	var n := int(4.5 * FPS)
	for i in n:
		var k := float(i) / n
		p.spawn_at(Vector3(-78.5 + 8.0 * k, sy + 16.0 - 4.0 * k, 60.5 - 12.0 * k))
		p.pitch = -0.55 + 0.1 * k
		p.yaw = -0.25 + 0.3 * k
		await get_tree().process_frame
	_cut()
	await _still("04_village")
	g.hud.visible = true


## Tame and ride: galloping on a Galloper with a Duskpaw running alongside.
func _shot_ride() -> void:
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_of_day = 0.33
	var c := p.body.position
	p.frozen = true
	p.spawn_at(Vector3(c.x, 110.0, c.z))
	await _settle(w, c.x, c.z, 1.0)
	var fl := _find_flat(w, floori(c.x), floori(c.z), 10, 60)
	var x0 := fl.x
	var z0 := fl.z
	var gy := fl.y
	p.spawn_at(Vector3(x0 + 0.5, gy + 14.0, z0 - 20.0))
	await _settle(w, x0, z0 - 20, 1.0)
	_flatten(w, x0 - 4, x0 + 4, z0 - 66, z0 + 4, gy, BlockRegistry.id_of("grass"), 7)
	for i in 10:
		var fx := x0 + (-5 if i % 2 == 0 else 5)
		w.set_block(fx, gy + 1, z0 - 6 - i * 6, BlockRegistry.id_of("oak_fence"))
	await _wait(1.5)
	p.spawn_at(Vector3(x0 + 0.5, gy + 1.01, z0 + 0.5))
	p.frozen = false
	var gal: Mob = g.mobs.spawn("galloper", Vector3(x0 + 0.5, gy + 1.01, z0 - 1.5))
	gal.try_tame(p, 0.0)
	gal.saddled = true
	gal.refresh_gear()
	var d: Mob = g.mobs.spawn("duskpaw", Vector3(x0 - 1.5, gy + 1.01, z0 - 2.5))
	d.try_tame(p, 0.0)
	await _wait(0.5)
	p.inventory.selected = 5
	p.mount(gal)
	p.yaw = 0.0
	p.pitch = -0.1
	# The rider as others see them: the player figure on the saddle.
	var rider := RemotePlayer.new()
	rider.setup(9100, "")
	g.add_child(rider)
	# A chase camera beside the Galloper.
	var cam := Camera3D.new()
	cam.fov = 62.0
	cam.far = 1500.0
	g.add_child(cam)
	cam.current = true
	g.hud.visible = false
	await _wait(1.0)
	var cam_pos := gal.body.position + Vector3(-4.5, 2.2, 3.5)
	await _rec("ride")
	Input.action_press("move_forward")
	Input.action_press("sprint")
	var n := int(4.5 * FPS)
	for i in n:
		var k := float(i) / n
		p.yaw = 0.12 * sin(k * TAU)
		var seat := gal.seat_position()
		rider.push_state(seat - Vector3(0, 0.75, 0), gal.yaw, -0.1, RemotePlayer.FLAG_FLYING)
		rider.position = seat - Vector3(0, 0.75, 0)
		var want := gal.body.position + Vector3(-4.0 + 1.5 * k, 2.0, 4.0 - 6.0 * k)
		cam_pos = cam_pos.lerp(want, 0.15)
		cam.global_position = cam_pos
		cam.look_at(gal.body.position + Vector3(0, 1.3, -1.5 - 2.0 * k), Vector3.UP)
		await get_tree().process_frame
	Input.action_release("move_forward")
	Input.action_release("sprint")
	_cut()
	await _still("05_companions")
	cam.queue_free()
	rider.queue_free()
	p.camera.current = true
	g.hud.visible = true
	await _tap("sneak")
	await _wait(0.3)
	gal.queue_free()
	d.queue_free()


## Bows: Rotwalkers come at dusk and the player shoots them down.
func _shot_bow() -> void:
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_of_day = 0.715
	var c := p.body.position
	p.frozen = true
	p.spawn_at(Vector3(c.x + 30.0, 110.0, c.z + 30.0))
	await _settle(w, c.x + 30.0, c.z + 30.0, 1.0)
	var fl := _find_flat(w, floori(c.x) + 30, floori(c.z) + 30, 10, 26)
	var x0 := fl.x
	var z0 := fl.z
	var gy := fl.y
	p.spawn_at(Vector3(x0 + 0.5, gy + 12.0, z0 - 10.0))
	await _settle(w, x0, z0, 1.0)
	_flatten(w, x0 - 4, x0 + 4, z0 - 24, z0 + 3, gy, BlockRegistry.id_of("grass"), 7)
	await _wait(1.0)
	var inv := p.inventory
	inv.set_slot(6, ItemStack.new("emerald_bow", 1))
	inv.set_slot(7, ItemStack.new("arrow", 48))
	inv.selected = 6
	p.spawn_at(Vector3(x0 + 0.5, gy + 1.01, z0 + 0.5))
	p.frozen = false
	p.vitals.health = p.vitals.max_health
	var foes := []
	for i in 3:
		var m: Mob = g.mobs.spawn(["skitterling", "fusebloom", "skitterling"][i], Vector3(x0 - 2.5 + i * 2.5, gy + 1.01, z0 - 14.5 - i * 2.0))
		foes.append(m)
	p.yaw = 0.0
	p.pitch = 0.0
	await _wait(0.6)
	await _rec("bow")
	for m in foes:
		if not is_instance_valid(m) or m.vitals.dead:
			continue
		_aim(p, m, "emerald_bow")
		Input.action_press("use")
		for k in 20:
			_aim(p, m, "emerald_bow")
			await get_tree().process_frame
		Input.action_release("use")
		await _frames(0.45)
		if foes.find(m) == 1:
			# Still while the next arrow is drawn.
			pass
	await _frames(0.6)
	_cut()
	# Still: drawing at the last one standing (or a fresh one).
	var last: Mob = null
	for m in foes:
		if is_instance_valid(m) and not m.vitals.dead:
			last = m
	if last == null:
		last = g.mobs.spawn("skitterling", Vector3(x0 + 0.5, gy + 1.01, z0 - 10.5))
		await _wait(0.5)
	_aim(p, last, "emerald_bow")
	Input.action_press("use")
	for k in 24:
		_aim(p, last, "emerald_bow")
		await get_tree().process_frame
	await _still("06_bows")
	Input.action_release("use")
	await _wait(1.0)
	for m in g.mobs.mobs():
		m.queue_free()
	p.vitals.health = p.vitals.max_health


## Glowdust circuits at night: a lever lights a row of lamps and opens a door.
func _shot_circuit() -> void:
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_of_day = 0.86
	var c := p.body.position
	var x0 := floori(c.x) - 25
	var z0 := floori(c.z) - 30
	var gy := maxi(w.surface_y(x0, z0), 64)
	p.frozen = true
	p.spawn_at(Vector3(x0 + 0.5, gy + 12.0, z0))
	await _settle(w, x0, z0, 1.0)
	var stone := BlockRegistry.id_of("stone")
	_flatten(w, x0 - 10, x0 + 10, z0 - 14, z0 + 4, gy, stone, 12)
	var y := gy + 1
	var lever := Vector3i(x0 - 6, y, z0 - 5)
	w.set_raw(lever.x, lever.y, lever.z, Circuits.LEVER | ((4 << 1) << 16))
	for x in range(x0 - 5, x0 + 8):
		w.set_block(x, y, z0 - 5, Circuits.TRAIL)
	for i in 5:
		if x0 - 4 + i * 3 != x0 + 3:
			w.set_block(x0 - 4 + i * 3, y, z0 - 6, Circuits.LAMP)
	w.set_block(x0 + 8, y, z0 - 5, Circuits.LAMP)
	var door := BlockRegistry.id_of("oak_door")
	var planks := BlockRegistry.id_of("oak_planks")
	for x in range(x0 - 6, x0 + 10):
		for yy in range(y, y + 4):
			if w.get_block(x, yy, z0 - 7) == 0:
				w.set_block(x, yy, z0 - 7, planks)
	w.set_raw(x0 + 3, y, z0 - 7, door | (2 << 16))
	w.set_raw(x0 + 3, y + 1, z0 - 7, door | ((2 | 8) << 16))
	w.set_block(x0 + 3, y + 1, z0 - 8, BlockRegistry.id_of("torch"))
	await _wait(1.0)
	p.inventory.selected = 5
	p.spawn_at(Vector3(lever.x + 2.5, y + 0.01, lever.z + 3.5))
	p.frozen = false
	_look_at_cell(p, lever, 0.15)
	await _settle(w, x0, z0, 1.5)
	await _rec("circuit")
	await _frames(0.6)
	await _tap("use")
	await _frames(0.3)
	# Step back for the whole row: lamps lit, trail glowing, door open.
	p.frozen = true
	var from := p.body.position
	var to := Vector3(x0 + 1.5, y + 1.2, z0 + 2.5)
	var n := int(1.4 * FPS)
	for i in n:
		var k := smoothstep(0.0, 1.0, float(i + 1) / n)
		p.spawn_at(from.lerp(to, k))
		var look: Vector3 = Vector3(x0 + 1.5, y + 0.6, z0 - 6.0) - p.eye_position()
		var ty := atan2(-look.x, -look.z)
		var tp := atan2(look.y, Vector2(look.x, look.z).length())
		p.yaw = lerp_angle(p.yaw, ty, 0.25)
		p.pitch = lerpf(p.pitch, tp, 0.25)
		await get_tree().process_frame
	await _frames(0.8)
	_cut()
	_check(w.get_block(x0 + 8, y, z0 - 5) == Circuits.LAMP_ON, "the lever lights the lamps")
	await _still("07_circuits")


## Under the sea: a school of Silverfin, Driftbells and glowing plants.
func _shot_sea() -> void:
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_of_day = 0.4
	p.frozen = true
	p.spawn_at(Vector3(56.5, 90.0, 0.5))
	await _settle(w, 56, 0, 2.0)
	var best := Vector3i(56, -1, 0)
	var best_depth := 0
	for z in range(-24, 25):
		for x in range(32, 81):
			var sy := w.surface_y(x, z)
			var depth := 0
			while depth < 40 and BlockRegistry.is_watery(w.get_block(x, sy + 1 + depth, z)):
				depth += 1
			if depth > best_depth and w.get_block(x, sy + 1, z) == BlockRegistry.WATER:
				best_depth = depth
				best = Vector3i(x, sy, z)
	_check(best_depth >= 5, "open sea at least 5 deep (%d)" % best_depth)
	var fy := best.y
	for i in 6:
		var gc := Vector3i(best.x - 4 + i * 2, fy + 1, best.z - 7 - (i % 2))
		if w.get_block(gc.x, gc.y, gc.z) == BlockRegistry.WATER:
			w.set_block(gc.x, gc.y, gc.z, BlockRegistry.id_of("glowpolyp"))
	p.inventory.set_armor(0, ItemStack.new("tide_helm", 1))
	p._on_inventory_changed()
	var cc := Vector3(best.x + 0.5, fy + 2.5, best.z - 5.5)
	for i in 7:
		g.mobs.spawn("silverfin", cc + Vector3(randf_range(-2.0, 2.0), randf_range(-0.5, 1.0), randf_range(-2.0, 2.0)))
	g.mobs.spawn("driftbell", cc + Vector3(2.5, 1.0, 1.0))
	g.mobs.spawn("driftbell", cc + Vector3(-3.0, 1.5, -2.0))
	p._selection.layers = 0  # no block outline in this swim-through
	p.spawn_at(Vector3(best.x + 0.5, fy + 2.0, best.z + 3.5))
	p.yaw = 0.0
	p.pitch = -0.05
	await _wait(2.5)
	await _rec("sea")
	var n := int(4.0 * FPS)
	for i in n:
		var k := float(i) / n
		p.spawn_at(Vector3(best.x + 0.5, fy + 2.0 + 0.3 * k, best.z + 3.5 - 3.0 * k))
		p.yaw = 0.25 * sin(k * PI)
		await get_tree().process_frame
	_cut()
	await _still("08_sea_life")
	for m in g.mobs.mobs():
		m.queue_free()


## A sunken Tide Temple.
func _shot_temple() -> void:
	var g := _game()
	var p: Player = g.player
	var gen: OverworldGen = g.village_finder()
	var list: Array = gen.temples_near(floori(p.body.position.x), floori(p.body.position.z), 1500.0)
	if list.is_empty():
		_check(false, "a Tide Temple near spawn")
		return
	list.sort_custom(func(a, b): return Vector2(a.x - p.body.position.x, a.z - p.body.position.z).length() < Vector2(b.x - p.body.position.x, b.z - p.body.position.z).length())
	var tp: Vector3i = list[0]
	g.teleport_to_xz(tp.x, tp.z + 12)
	var t := 0.0
	while t < 90.0 and g.is_teleporting():
		await _wait(0.5)
		t += 0.5
	var w: VoxelWorld = g.world
	p.frozen = true
	await _settle(w, tp.x, tp.z, 3.0)
	var base := tp.y
	for i in 3:
		g.mobs.spawn("silverfin", Vector3(tp.x + 3.5 + i, base + 6.0, tp.z + 9.5))
	# Clear tall sea plants between the camera and the temple.
	for cz in range(tp.z + 7, tp.z + 23):
		for cx in range(tp.x - 1, tp.x + 9):
			for cy in range(base - 3, base + 12):
				var b := w.get_block(cx, cy, cz)
				if b != BlockRegistry.WATER and BlockRegistry.is_watery(b):
					w.set_block(cx, cy, cz, BlockRegistry.WATER)
	p.spawn_at(Vector3(tp.x + 6.5, base + 8.0, tp.z + 20.5))
	_look_at_cell(p, Vector3i(tp.x, base + 4, tp.z), 0.5)
	await _wait(1.5)
	await _rec("temple")
	var n := int(3.5 * FPS)
	for i in n:
		var k := float(i) / n
		p.spawn_at(Vector3(tp.x + 6.5 - 5.0 * k, base + 8.0 - 2.0 * k, tp.z + 20.5 - 4.0 * k))
		_look_at_cell(p, Vector3i(tp.x, base + 4, tp.z), 0.5)
		await get_tree().process_frame
	_cut()
	await _still("09_tide_temple")
	for m in g.mobs.mobs():
		m.queue_free()
	p.inventory.set_armor(0, null)
	p._on_inventory_changed()
	p._selection.layers = 1


## The three other realms, ending with the Hollow King.
func _shot_realms() -> void:
	var g := _game()
	var p: Player = g.player
	p._selection.layers = 0
	for dim in ["emberdeep", "skylands", "hollow_reach"]:
		g.travel_to(dim)
		_check(await _wait_ready(300.0), "arrived in %s" % dim)
		var w: VoxelWorld = g.world
		g.mobs.enabled = false
		for m in g.mobs.mobs():
			m.queue_free()
		p.frozen = true
		var arrive := p.body.position
		var cam := arrive + Vector3(-6.0, 6.0, -6.0)
		if dim == "emberdeep" or w.get_block(floori(cam.x), floori(cam.y), floori(cam.z)) != 0:
			cam = arrive + Vector3(0, 1.0, 0)
		p.spawn_at(cam)
		var yaw0 := 0.6 if dim == "emberdeep" else -2.36
		p.yaw = yaw0
		p.pitch = -0.1 if dim == "emberdeep" else -0.3
		await _settle(w, cam.x, cam.z, 2.0)
		if dim == "hollow_reach":
			p.pitch = 0.0
			p.yaw = 0.0
			var king: Mob = g.summon_boss(p.body.position + Vector3(0, 0, -16.0))
			_log("king %s at %s" % [str(king != null), str(king.body.position) if king != null else "-"])
			await _wait(1.5)
			if king != null and is_instance_valid(king):
				_look_at_mob(p, king)
				p.pitch = clampf(p.pitch, -0.2, 0.25)
		g.hud.visible = dim != "skylands"
		await _rec(dim)
		var n := int(3.0 * FPS)
		var yaw_s := p.yaw
		var boss: Mob = null
		for m in g.mobs.mobs():
			if m.def.boss:
				boss = m
		for i in n:
			var k := float(i) / n
			if dim != "hollow_reach":
				p.yaw = yaw_s + 0.35 * k
				p.spawn_at(cam + Vector3(0, 0.6 * k, 0))
			elif boss != null and is_instance_valid(boss):
				var to: Vector3 = boss.body.position + Vector3(0, boss.def.height * 0.6, 0) - p.eye_position()
				p.yaw = lerp_angle(p.yaw, atan2(-to.x, -to.z), 0.2)
				p.pitch = lerpf(p.pitch, clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.3, 0.45), 0.2)
			await get_tree().process_frame
		_cut()
		await _still("10_" + dim)
		g.hud.visible = true
	g.travel_to("overworld")
	await _wait_ready(300.0)
