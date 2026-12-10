extends Node
## Automated play-through used to verify the real game scene renders and
## behaves correctly. Enabled with:  -- --dw-demo=<output_dir>
## It creates a world, waits for spawn, mines, builds, opens the inventory,
## captures screenshots, saves, reloads the world and checks persistence.

var out_dir := "user://demo"
var log_lines: PackedStringArray = []
var _fail := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dw-demo="):
			out_dir = a.substr(10)
	DirAccess.make_dir_recursive_absolute(out_dir)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _log(s: String) -> void:
	print("[demo] ", s)
	log_lines.append(s)


func _check(cond: bool, msg: String) -> void:
	_log(("OK   " if cond else "FAIL ") + msg)
	if not cond:
		_fail += 1


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	_log("screenshot " + name)


func _game() -> Node:
	return get_tree().current_scene


func _wait_ready(max_sec: float) -> bool:
	var t := 0.0
	while t < max_sec:
		var g := _game()
		if g != null and g.has_method("save_game") and g.world != null and not g.spawn_pending and g.world.is_idle():
			return true
		await _wait(0.25)
		t += 0.25
	return false


## Puts the (frozen) player at x/z, standing clear of terrain.
func _place_camera(p: Player, w: VoxelWorld, at: Vector3) -> void:
	var sy := w.surface_y(floori(at.x), floori(at.z))
	p.frozen = true
	p.spawn_at(Vector3(at.x, maxf(at.y + 1.0, sy + 1.01), at.z))


## Short run for the phone layout: -- --dw-demo=<dir> --dw-touch
func _run_touch() -> void:
	GameState.settings["force_touch_controls"] = true
	GameState.settings["render_distance"] = 5
	WorldStorage.delete_world("Touch_World")
	var folder := WorldStorage.create_world("Touch World", 20261206, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (touch layout)")
	var g := _game()
	var p: Player = g.player
	_check(g.hud.touch != null, "touch controls created")
	p.vitals.health = 15
	# Simulate a thumb on the joystick and a finger on Mine for the screenshot.
	g.hud.touch._touch_down(0, Vector2(220, 520))
	g.hud.touch._touch_drag(0, Vector2(250, 470), Vector2(30, -50))
	var t := 0.0
	var start := p.body.position
	while t < 1.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	_check(p.body.position.distance_to(start) > 0.2, "joystick walks the player (%.2f m)" % p.body.position.distance_to(start))
	await _shot("touch_layout")
	g.hud.touch._touch_up(0)
	# Phase 26: open the bag with the Bag button, close it with its X button.
	await _wait(0.3)
	var bag_c: Vector2 = Rect2(g.hud.touch._buttons["inventory"]["rect"]).get_center()
	g.hud.touch._touch_down(1, bag_c)
	await _wait(0.15)
	g.hud.touch._touch_up(1)
	await _wait(0.6)
	var scr = g.hud.inventory_screen
	_check(scr.visible, "the Bag button opens the bag")
	_check(scr.close_button != null and scr.close_button.is_visible_in_tree(), "the bag shows an X button")
	await _shot("touch_bag_close")
	if scr.close_button != null:
		var xc: Vector2 = scr.close_button.get_global_rect().get_center()
		for pressed in [true, false]:
			var ev := InputEventScreenTouch.new()
			ev.index = 2
			ev.position = xc
			ev.pressed = pressed
			Input.parse_input_event(ev)
			await _wait(0.1)
	await _wait(0.5)
	_check(not scr.visible, "tapping X closes the bag")
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Plays a fresh world untouched, like a player standing at spawn, and logs
## what a player would see: creatures nearby and liquid activity.
## -- --dw-demo=<dir> --dw-soak
func _run_soak() -> void:
	WorldStorage.delete_world("Soak_World")
	var folder := WorldStorage.create_world("Soak World", 777123, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (soak)")
	var g := _game()
	var w: VoxelWorld = g.world
	var p: Player = g.player
	p.frozen = true
	for phase in [["day", 0.4], ["night", 0.9]]:
		g.time_of_day = phase[1]
		for i in 6:
			await _wait(10.0)
			var near := 0
			var kinds := {}
			for m in g.mobs.mobs():
				if m.body.position.distance_to(p.body.position) < 64.0:
					near += 1
				kinds[m.def.key] = int(kinds.get(m.def.key, 0)) + 1
			_log("%s t=%ds mobs=%d near=%d %s fluid_updates=%d pending=%d" % [phase[0], (i + 1) * 10,
					g.mobs.mobs().size(), near, str(kinds), w.fluids.updates_done, w.fluids.pending_count()])
		await _shot("soak_" + phase[0])
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 13 (snow, dungeons, brewing while away, villager families, raids):
## -- --dw-demo=<dir> --dw-phase13
func _run_phase13() -> void:
	WorldStorage.delete_world("P13_World")
	var folder := WorldStorage.create_world("P13 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 13)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	var hud = g.hud
	g.time_frozen = true
	g.time_of_day = 0.36
	p.frozen = true
	var gen := OverworldGen.new(4242, GenSettings.new())
	# --- Snow: find snowy plains and let it snow there.
	var snow_at := Vector2i(999999, 0)
	for r in range(0, 2400, 48):
		for k in 16:
			var x := int(cos(k * TAU / 16.0) * r)
			var z := int(sin(k * TAU / 16.0) * r)
			var bb := BiomeRegistry.get_biome(gen.climate.column(x, z).y)
			if bb != null and bb.key == "snowy_plains":
				snow_at = Vector2i(x, z)
				break
		if snow_at.x != 999999:
			break
	_check(snow_at.x != 999999, "found snowy plains at %s" % str(snow_at))
	p.spawn_at(Vector3(snow_at.x + 0.5, 140.0, snow_at.y + 0.5))
	var t := 0.0
	while t < 90.0 and not w.is_meshed_at(snow_at.x, snow_at.y):
		await _wait(0.5)
		t += 0.5
	await _wait(2.0)
	var sy := w.surface_y(snow_at.x, snow_at.y)
	p.spawn_at(Vector3(snow_at.x + 0.5, sy + 6.0, snow_at.y + 8.5))
	p.flying = true
	p.yaw = 0.0
	p.pitch = -0.35
	g.weather.set_state(Weather.RAIN, 9999.0)
	g.weather.rain = 1.0
	var layer := BlockRegistry.id_of("snow_layer")
	var rng := RandomNumberGenerator.new()
	rng.seed = 13
	for i in 60:
		Snowfall.step(w, rng, p.body.position, 40)
	await _wait(4.0)
	var layers := 0
	for dz in range(-20, 21):
		for dx in range(-20, 21):
			var yy := w.surface_y(snow_at.x + dx, snow_at.y + dz)
			if w.get_block(snow_at.x + dx, yy, snow_at.y + dz) == layer:
				layers += 1
	_check(layers > 60, "snow covers the ground (%d spots)" % layers)
	await _shot("p13_snow")
	g.weather.set_state(Weather.CLEAR, 9999.0)
	g.weather.rain = 0.0
	# --- A dungeon: find a loot chest near spawn.
	var chest_id := BlockRegistry.id_of("chest")
	var found := Vector3i.MIN
	for r in range(0, 10):
		for cz in range(-r, r + 1):
			for cx in range(-r, r + 1):
				if maxi(absi(cx), absi(cz)) != r or found != Vector3i.MIN:
					continue
				var blocks: PackedInt32Array = gen.generate_column(cx, cz)[0]
				for i in blocks.size():
					if (blocks[i] & 0xFFFF) == chest_id and Loot.has_loot(blocks[i]):
						found = Vector3i(cx * 16 + (i & 15), i >> 8, cz * 16 + ((i >> 4) & 15))
						break
	_check(found != Vector3i.MIN, "a dungeon near spawn (%s)" % str(found))
	p.spawn_at(Vector3(found.x + 0.5, found.y + 3.0, found.z + 3.5))
	t = 0.0
	while t < 90.0 and not w.is_meshed_at(found.x, found.z):
		await _wait(0.5)
		t += 0.5
	await _wait(2.0)
	p.spawn_at(Vector3(found.x + 0.5, found.y, found.z + 3.5))
	p.flying = true
	p.yaw = 0.0
	p.pitch = -0.25
	var torch := BlockRegistry.id_of("torch")
	w.set_block(found.x - 2, found.y, found.z + 1, torch)
	w.set_block(found.x + 2, found.y, found.z + 1, torch)
	await _wait(2.0)
	await _shot("p13_dungeon")
	_check(Loot.has_loot(w.get_raw(found.x, found.y, found.z)), "the chest still holds its loot")
	hud._on_station_opened("chest", found)
	await _wait(1.0)
	var c: Chest = g.chests.get_chest(found)
	var stacks := 0
	for st in c.slots:
		if st != null:
			stacks += 1
	_check(stacks >= 3 and not Loot.has_loot(w.get_raw(found.x, found.y, found.z)), "opening it hands out the loot (%d stacks)" % stacks)
	await _shot("p13_dungeon_loot")
	hud.inventory_screen.close()
	# --- Brewing while away.
	var base := Vector3i(found.x, found.y, found.z + 2)
	w.set_block(base.x, base.y, base.z, BlockRegistry.id_of("brewing_stand"))
	hud._on_station_opened("brewing_stand", base)
	var scr = hud.inventory_screen
	scr.work[0] = ItemStack.new("water_bottle", 1)
	scr.work[1] = ItemStack.new("water_bottle", 1)
	scr.work[2] = ItemStack.new("water_bottle", 1)
	scr.work[3] = ItemStack.new("glowgill", 1)
	scr.start_brew()
	scr.close()
	await _wait(6.0)
	var stand: BrewStand = g.stands.get_stand(base)
	_check(stand.slots[0] != null and stand.slots[0].key == "potion_night_sight", "potions brewed with the screen closed")
	# --- The village of seed 4242: a family and a raid.
	g.time_of_day = 0.4
	p.spawn_at(Vector3(-72.5, 120.0, 46.5))
	t = 0.0
	while t < 90.0 and not w.is_meshed_at(-72, 24):
		await _wait(0.5)
		t += 0.5
	await _wait(3.0)
	var folk: Array = g.mobs.populate_villages()
	if folk.is_empty():
		for m in g.mobs.mobs():
			if m.def.trader:
				folk.append(m)
	_check(folk.size() >= 2, "villagers at home (%d)" % folk.size())
	var vy := w.surface_y(-72, 24)
	var a1: Mob = folk[0]
	var a2: Mob = folk[1]
	# On the road south of the well, where they can walk to each other.
	var ry := w.surface_y(-72, 30)
	if ry < 0:
		ry = vy
	a1.body.position = Vector3(-72.5, ry + 1.01, 30.5)
	a2.body.position = Vector3(-72.5, ry + 1.01, 33.5)
	_log("family spot y=%d: %s / %s" % [ry, BlockRegistry.get_def(w.get_block(-73, ry, 30)).key, BlockRegistry.get_def(w.get_block(-73, ry + 1, 30)).key])
	_check(a1.feed("bread") and a2.feed("bread"), "bread for two villagers")
	var child: Mob = null
	t = 0.0
	while t < 20.0 and child == null:
		await _wait(0.25)
		t += 0.25
		for m in g.mobs.mobs():
			if m.def.trader and m.is_baby():
				child = m
	_check(child != null, "a Wayfolk child is born (%.1f s; parents %.1f apart, love %.1f/%.1f)" % [t, a1.body.position.distance_to(a2.body.position), a1.love, a2.love])
	p.spawn_at(Vector3(child.body.position.x if child != null else -72.5, ry + 3.0, (child.body.position.z if child != null else 32.0) + 5.0))
	p.yaw = 0.0
	p.pitch = -0.3
	await _wait(1.0)
	await _shot("p13_village_family")
	# Night: a raid.
	g.time_of_day = 0.8
	var center := Vector3(-72.0, vy + 1, 24.0)
	var raiders: Array = g.mobs.start_raid(center, p.body.position)
	_check(raiders.size() >= 4, "a raid arrives at night (%d raiders)" % raiders.size())
	for i in raiders.size():
		var m: Mob = raiders[i]
		m.body.position = center + Vector3((float(i) - 2.5) * 2.0, 0, 7.0)
		m.body.position.y = w.surface_y(floori(m.body.position.x), floori(m.body.position.z)) + 1.01
	p.spawn_at(Vector3(-72.5, vy + 6.0, 40.5))
	p.pitch = -0.3
	await _wait(3.0)
	await _shot("p13_raid")
	inv_give(p, "abyssite_sword")
	for m in raiders:
		if is_instance_valid(m) and not m.vitals.dead:
			m.vitals.invuln = 0.0
			m.hurt(1000, p.body.position)
	await _wait(3.0)
	var emeralds := p.inventory.count_of("emerald")
	for d in g.drops.get_children():
		if d is DroppedItem and d.stack.key == "emerald":
			emeralds += d.stack.count
	_check(g.mobs.raid.is_empty(), "raid beaten")
	_check(emeralds >= MobSpawner.RAID_REWARD, "the Wayfolk's reward: %d emeralds" % emeralds)
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 14 (languages and accessibility): -- --dw-demo=<dir> --dw-phase14
func _run_phase14() -> void:
	WorldStorage.delete_world("P14_World")
	var folder := WorldStorage.create_world("P14 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 14)")
	var g := _game()
	var p: Player = g.player
	var hud = g.hud
	var gs: Node = get_tree().root.get_node("GameState")
	g.time_frozen = true
	g.time_of_day = 0.36
	await _wait(3.0)
	# --- Urdu: names on the hotbar, messages, the crafting list.
	Lang.apply("ur")
	for i in 5:
		p.inventory.set_slot(i, ItemStack.new(["diamond_pickaxe", "apple", "oak_planks", "iron_sword", "potion_healing"][i], 3 if i == 1 or i == 2 else 1))
	p.inventory.selected = 3
	await _wait(0.3)
	p.inventory.selected = 0
	await _wait(0.4)
	_check(hud._name_label.text == "ہیرے کی کدال", "Urdu item name over the hotbar (%s)" % hud._name_label.text)
	p.vitals.hunger = 10
	p.inventory.selected = 1
	for i in 30:
		p._eat(0.1, ItemRegistry.get_item("apple"), 1)
	await _wait(0.3)
	_check(hud._toast.text == "سیب کھایا", "Urdu message when eating (%s)" % hud._toast.text)
	await _shot("p14_hud_ur")
	p.inventory.set_slot(6, ItemStack.new("oak_log", 4))
	hud.inventory_screen.open(InventoryScreen.Station.CRAFT)
	await _wait(0.6)
	var urdu_recipe := false
	for b in hud.inventory_screen._recipe_list.get_children():
		if b is Button and b.text.contains("تختے"):
			urdu_recipe = true
	_check(urdu_recipe, "crafting list shows Urdu names")
	await _shot("p14_inventory_ur")
	hud.inventory_screen.close()
	await _wait(0.3)
	# --- Spanish.
	Lang.apply("es")
	p.inventory.selected = 3
	await _wait(0.4)
	_check(hud._name_label.text == "Espada de hierro", "Spanish item name (%s)" % hud._name_label.text)
	hud.toast(Lang.f("Entered %s", [WorldGen.display_name("emberdeep")]))
	await _wait(0.3)
	_check(hud._toast.text == "Has entrado en Brasahonda", "Spanish place message (%s)" % hud._toast.text)
	await _shot("p14_hud_es")
	# --- Bigger text: the HUD still fits on the screen.
	Lang.apply("en")
	Access.apply_text_size(gs, 1.5)
	await _wait(0.8)
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var fits := true
	for s in hud._hot_slots:
		var r: Rect2 = s.get_global_rect()
		if r.position.x < 0 or r.end.x > vp.x + 1 or r.end.y > vp.y + 1:
			fits = false
	_check(fits and vp.x < 900.0, "hotbar fits at 150%% text size (screen %s)" % str(vp))
	await _shot("p14_text_150")
	hud.inventory_screen.open(InventoryScreen.Station.CRAFT)
	await _wait(0.6)
	await _shot("p14_inventory_150")
	hud.inventory_screen.close()
	Access.apply_text_size(gs, 1.0)
	await _wait(0.5)
	# --- Colour-blind filter: same view with and without it.
	p.frozen = true
	p.pitch = -0.2
	await _wait(1.0)
	var plain := get_viewport().get_texture().get_image()
	await _shot("p14_filter_off")
	Access.apply_filter(gs, "deuteranopia")
	await _wait(0.5)
	await RenderingServer.frame_post_draw
	var filt := get_viewport().get_texture().get_image()
	await _shot("p14_filter_deuteranopia")
	var diff := 0
	for i in 400:
		var x := (i * 37) % plain.get_width()
		var y := (i * 53) % plain.get_height()
		if plain.get_pixel(x, y).is_equal_approx(filt.get_pixel(x, y)) == false:
			diff += 1
	_check(diff > 100, "the filter changes the picture (%d of 400 spots)" % diff)
	Access.apply_filter(gs, "protanopia")
	await _wait(0.4)
	await _shot("p14_filter_protanopia")
	Access.apply_filter(gs, "off")
	# --- Death screen in Urdu.
	Lang.apply("ur")
	p.vitals.damage(1000, "lava")
	await _wait(0.6)
	_check(hud._death_msg.text == "آپ نے لاوے میں تیرنے کی کوشش کی", "Urdu death message (%s)" % hud._death_msg.text)
	await _shot("p14_death_ur")
	Lang.apply("en")
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 15 (exploration): -- --dw-demo=<dir> --dw-phase15
func _run_phase15() -> void:
	WorldStorage.delete_world("P15_World")
	var folder := WorldStorage.create_world("P15 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 15)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	var hud = g.hud
	g.time_frozen = true
	g.time_of_day = 0.36
	await _wait(4.0)
	# --- Map and compass.
	_check(not hud.minimap.visible, "no minimap without a Map")
	p.inventory.set_slot(0, ItemStack.new("map", 1))
	p.inventory.set_slot(1, ItemStack.new("compass", 1))
	p.inventory.set_slot(2, ItemStack.new("boat", 1))
	p.inventory.selected = 1
	p.pitch = -0.25
	await _wait(3.0)
	_check(hud.minimap.visible and hud.minimap.tex != null, "carrying a Map shows the minimap")
	var mimg: Image = hud.minimap.tex.get_image()
	var known := 0
	for i in 64:
		var px: Color = mimg.get_pixel(20 + (i % 8) * 7, 20 + (i / 8) * 7)
		if absf(px.r - MapRender.UNKNOWN.r) + absf(px.g - MapRender.UNKNOWN.g) > 0.03:
			known += 1
	_check(known > 50, "the minimap shows the land around (%d of 64)" % known)
	_check(hud.compass.visible and hud.compass.distance >= 0.0, "holding a Compass shows the way home (%.0f m)" % hud.compass.distance)
	await _shot("p15_minimap_compass")
	# --- Waypoint ahead.
	var ahead := p.body.position + Vector3(-sin(p.yaw), 0, -cos(p.yaw)) * 25.0
	var ay := w.surface_y(floori(ahead.x), floori(ahead.z))
	p.add_waypoint("Lookout", Vector3(ahead.x, ay + 1, ahead.z))
	p.pitch = -0.1
	await _wait(1.0)
	_check("Lookout" in hud.markers.shown, "a waypoint sign floats in view")
	await _shot("p15_waypoint")
	# --- Big map.
	_check(hud.open_map(), "M opens the map")
	await _wait(2.0)
	hud.map_screen._name_edit.text = "Camp"
	hud.map_screen.mark_here()
	_check(p.waypoints.size() == 2, "marking a spot from the map")
	await _wait(1.0)
	await _shot("p15_map")
	hud.map_screen.close()
	await _wait(0.5)
	# --- Boat: on a pond dug beside the player (real game loop, real keys).
	var bp := p.body.position
	var sy := w.surface_y(floori(bp.x), floori(bp.z))
	var x0 := floori(bp.x) + 2
	var z0 := floori(bp.z) - 30
	for z in range(z0, z0 + 34):
		for x in range(x0, x0 + 7):
			for y in range(sy - 2, sy + 4):
				w.set_block(x, y, z, BlockRegistry.WATER if y <= sy else 0)
	p.spawn_at(Vector3(x0 - 0.5, sy + 1.01, z0 + 31.5))
	for x in range(x0 - 2, x0):
		for y in range(sy + 1, sy + 4):
			w.set_block(x, y, floori(z0 + 31.5), 0)
		w.set_block(x, sy, floori(z0 + 31.5), BlockRegistry.id_of("dirt"))
	await _wait(2.0)
	p.yaw = -PI * 0.5   # face east, over the pond
	p.pitch = -0.9
	p.inventory.selected = 2
	await _wait(0.5)
	var boats_before: int = g.boats.get_child_count()
	_check(p.place_boat() and g.boats.get_child_count() == boats_before + 1, "a boat is put on the water")
	await _wait(1.5)
	var boat: Boat = g.boats.get_child(g.boats.get_child_count() - 1)
	_check(boat.afloat, "it floats")
	_check(p.boat_in_sight() == boat, "looking at the boat")
	p.mount(boat)
	p.yaw = 0.0
	p.pitch = -0.2
	var start := boat.body.position
	Input.action_press("move_forward")
	await _wait(2.5)
	var sp := Vector2(boat.body.velocity.x, boat.body.velocity.z).length()
	Input.action_release("move_forward")
	var moved := start.distance_to(boat.body.position)
	_check(moved > 3.0 and sp > 5.0 and p.riding == boat, "rowing with the forward key (%.1f blocks, %.1f blocks/s)" % [moved, sp])
	await _shot("p15_boat")
	await _wait(0.5)
	Input.action_press("sneak")
	await _wait(0.3)
	Input.action_release("sneak")
	_check(p.riding == null, "Sneak gets out of the boat")
	g.save_game()
	_check(Array(g.level.get("boats", {}).get("overworld", [])).size() >= 1, "boats are saved with the world")
	# --- Melting: snow in warm plains goes away.
	var layer := BlockRegistry.id_of("snow_layer")
	var c := p.body.position
	var placed := 0
	for dz in range(-5, 6):
		for dx in range(-5, 6):
			var x := floori(c.x) + dx + 22
			var z := floori(c.z) + dz
			var yy := w.surface_y(x, z)
			var above := BlockRegistry.get_def(maxi(0, w.get_block(x, yy + 1, z)))
			if yy > 0 and (above.id == 0 or above.replaceable) and not Snowfall.is_snowy(w, x, z):
				w.set_block(x, yy + 1, z, layer)
				placed += 1
	await _wait(25.0)
	var left := 0
	for dz in range(-5, 6):
		for dx in range(-5, 6):
			var x := floori(c.x) + dx + 22
			var z := floori(c.z) + dz
			var yy := w.surface_y(x, z)
			if w.get_block(x, yy + 1, z) == layer:
				left += 1
	_check(placed > 50 and left < placed, "snow melts in the warm plains (%d of %d left after 25 s)" % [left, placed])
	# --- Creative: teleport to villages.
	p.set_game_mode("creative")
	var msg: String = g.teleport_to_village()
	_log("teleport: " + msg)
	var t := 0.0
	while g.is_teleporting() and t < 60.0:
		await _wait(0.5)
		t += 0.5
	var f: OverworldGen = g.village_finder()
	var v1: Vector2i = f.nearest_village(floori(p.body.position.x), floori(p.body.position.z))
	_check(not g.is_teleporting() and Vector2(v1.x - p.body.position.x, v1.y - p.body.position.z).length() < 6.0, "creative teleport lands in a village (%s)" % msg)
	await _wait(6.0)
	var folk := 0
	for m in g.mobs.get_children():
		if m is Mob and m.def.trader and m.body.position.distance_to(p.body.position) < 60.0:
			folk += 1
	_check(folk > 0, "Wayfolk live there (%d)" % folk)
	p.pitch = -0.3
	await _shot("p15_village")
	var first := p.body.position
	msg = g.teleport_to_village()
	t = 0.0
	while g.is_teleporting() and t < 60.0:
		await _wait(0.5)
		t += 0.5
	_check(first.distance_to(p.body.position) > 64.0, "and on to the next village (%s)" % msg)
	await _wait(3.0)
	await _shot("p15_village2")
	_check(hud.open_map(), "creative map opens without a Map item")
	await _wait(0.5)
	_check(hud.map_screen._village_btn.visible, "map has the village button in creative")
	hud.map_screen.close()
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 16 (bows): -- --dw-demo=<dir> --dw-phase16
func _run_phase16() -> void:
	WorldStorage.delete_world("P16_World")
	var folder := WorldStorage.create_world("P16 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 16)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	var hud = g.hud
	g.time_frozen = true
	g.time_of_day = 0.36
	await _wait(3.0)
	var bows := ["overworld_bow", "skylands_bow", "diamond_bow", "emerald_bow"]
	for i in 4:
		p.inventory.set_slot(i, ItemStack.new(bows[i], 1))
	p.inventory.set_slot(4, ItemStack.new("arrow", 32))
	p.inventory.set_slot(5, ItemStack.new("frost_arrow", 8))
	# Flat range: clear a strip to the north.
	var bp := p.body.position
	var x0 := floori(bp.x)
	var z0 := floori(bp.z)
	var gy := floori(bp.y) - 1
	for z in range(z0 - 24, z0 + 2):
		for x in range(x0 - 3, x0 + 4):
			w.set_block(x, gy, z, BlockRegistry.id_of("grass"))
			for y in range(gy + 1, gy + 8):
				w.set_block(x, y, z, 0)
	await _wait(2.0)
	p.spawn_at(Vector3(x0 + 0.5, gy + 1.01, z0 + 0.5))
	p.yaw = 0.0
	p.pitch = 0.0
	var dmg := []
	var shots := 0
	for i in 4:
		var m: Mob = g.mobs.spawn("woolhorn", Vector3(x0 + 0.5, gy + 1.01, z0 - 12.5))
		m.vitals.max_health = 200
		m.vitals.health = 200
		var bar := false
		for attempt in 3:
			if m.vitals.health < 200:
				break
			await _wait(0.5)
			bar = await _shoot_at(p, m, bows[i], i) or bar
			shots += 1
		dmg.append(200 - m.vitals.health)
		_check(bar and m.vitals.health < 200, "%s hits from about 12 blocks (%d damage)" % [bows[i], 200 - m.vitals.health])
		m.queue_free()
	_check(dmg[3] > dmg[2] and dmg[2] > dmg[1] and dmg[1] > dmg[0], "each bow hits harder; Emerald is the strongest (%s)" % str(dmg))
	_check(p.inventory.count_of("arrow") == 32 - shots, "one arrow per shot (%d shots)" % shots)
	_check(int(p.inventory.get_slot(3).meta.get("dmg", 0)) >= 1, "the bow wears")
	# Frost arrows slow what they hit.
	p.inventory.set_slot(4, null)
	var fm: Mob = g.mobs.spawn("bristleboar", Vector3(x0 + 0.5, gy + 1.01, z0 - 9.5))
	await _wait(0.5)
	for attempt in 3:
		if fm.vitals.has_effect("slowness") or fm.vitals.dead:
			break
		await _shoot_at(p, fm, "diamond_bow", 2)
	_check(fm.vitals.has_effect("slowness") or fm.vitals.dead, "a Frost arrow slows the creature")
	if is_instance_valid(fm):
		fm.queue_free()
	# Shoot into the ground, then walk over the arrow to get it back.
	p.pitch = -0.5
	Input.action_press("use")
	await _wait(1.0)
	Input.action_release("use")
	await _wait(1.5)
	var stuck: Arrow = null
	for n in get_tree().get_nodes_in_group("projectiles"):
		if n is Arrow and n.stuck and n.pickup_key == "frost_arrow":
			stuck = n
	_check(stuck != null, "the arrow is stuck in the ground")
	await _shot("p16_stuck_arrow")
	var before := p.inventory.count_of("frost_arrow")
	if stuck != null:
		p.spawn_at(stuck.global_position + Vector3(0, 0.05, 0))
	await _wait(1.0)
	_check(p.inventory.count_of("frost_arrow") == before + 1, "walking over it picks it up")
	hud._open_overlay(hud.inventory_screen)
	hud.inventory_screen.open()
	await _wait(0.8)
	await _shot("p16_bows_inventory")
	hud.inventory_screen.close()
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 24 (region-file saves): -- --dw-demo=<dir> --dw-phase24
func _run_phase24() -> void:
	WorldStorage.delete_world("P24_World")
	var folder := WorldStorage.create_world("P24 World", 4242, "creative")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 24)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.mobs.enabled = false
	var a := Vector3i(floori(p.body.position.x) + 2, 0, floori(p.body.position.z))
	a.y = w.surface_y(a.x, a.z) + 1
	w.set_block(a.x, a.y, a.z, BlockRegistry.id_of("tide_lantern"))
	_check(w.get_block(a.x, a.y, a.z) == BlockRegistry.id_of("tide_lantern"), "a Tide Lantern placed at spawn %s" % str(a))
	# Travel far: the spawn columns unload into their region file.
	g.teleport_to_xz(a.x + 700, a.z)
	var t := 0.0
	while t < 90.0 and g.is_teleporting():
		await _wait(0.5)
		t += 0.5
	await _wait(5.0)
	var dir: String = WorldStorage.new(folder).path.path_join("chunks")
	var files := Array(DirAccess.get_files_at(dir))
	var dwr := files.filter(func(f): return String(f).ends_with(".dwr"))
	var dwc := files.filter(func(f): return String(f).ends_with(".dwc"))
	_check(dwr.size() >= 1 and dwc.is_empty(), "far away, the spawn columns sit in region files (%d region files, %d single-column files)" % [dwr.size(), dwc.size()])
	var b := Vector3i(floori(p.body.position.x) + 2, 0, floori(p.body.position.z))
	b.y = w.surface_y(b.x, b.z) + 1
	w.set_block(b.x, b.y, b.z, BlockRegistry.id_of("glowdust_block"))
	await _shot("p24_far_away")
	# Save and quit to the menu, then open the world again.
	g.save_and_quit()
	t = 0.0
	while t < 30.0 and (_game() == null or _game().has_method("save_game")):
		await _wait(0.5)
		t += 0.5
	_check(_game() != null and not _game().has_method("save_game"), "back at the main menu")
	files = Array(DirAccess.get_files_at(dir))
	_log("saved world: %d files in chunks (%s)" % [files.size(), ", ".join(files)])
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "the world opens again")
	g = _game()
	p = g.player
	w = g.world
	g.mobs.enabled = false
	_check(w.get_block(b.x, b.y, b.z) == BlockRegistry.id_of("glowdust_block"), "the block placed far away is still there")
	g.teleport_to_xz(a.x, a.z + 3)
	t = 0.0
	while t < 90.0 and g.is_teleporting():
		await _wait(0.5)
		t += 0.5
	await _wait(2.0)
	_check(w.get_block(a.x, a.y, a.z) == BlockRegistry.id_of("tide_lantern"), "and so is the Tide Lantern at spawn")
	_look_at_cell(p, a, 0.5)
	await _wait(1.0)
	await _shot("p24_back_home")
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 23 (sunken temples): -- --dw-demo=<dir> --dw-phase23
func _run_phase23() -> void:
	WorldStorage.delete_world("P23_World")
	var folder := WorldStorage.create_world("P23 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 23)")
	var g := _game()
	var p: Player = g.player
	g.time_frozen = true
	g.time_of_day = 0.4
	g.mobs.enabled = false
	var gen: OverworldGen = g.village_finder()
	var list: Array = gen.temples_near(floori(p.body.position.x), floori(p.body.position.z), 1500.0)
	list.sort_custom(func(a, b): return Vector2(a.x - p.body.position.x, a.z - p.body.position.z).length() < Vector2(b.x - p.body.position.x, b.z - p.body.position.z).length())
	_check(not list.is_empty(), "a Tide Temple lies in the sea near spawn (%d within 1500 blocks)" % list.size())
	if list.is_empty():
		_log("RESULT: FAIL (%d failures)" % _fail)
		get_tree().quit(1)
		return
	var tp: Vector3i = list[0]
	g.teleport_to_xz(tp.x, tp.z + 12)
	var t := 0.0
	while t < 60.0 and g.is_teleporting():
		await _wait(0.5)
		t += 0.5
	await _wait(2.0)
	var w: VoxelWorld = g.world
	var base := tp.y
	var craw := w.get_raw(tp.x, base + 1, tp.z)
	_check((craw & 0xFFFF) == BlockRegistry.id_of("chest") and OverworldGen.loot_kind(craw) == OverworldGen.LOOT_TREASURE, "the temple's vault chest is in the world (%s)" % str(tp))
	_check(w.get_block(tp.x, base + 9, tp.z) == BlockRegistry.id_of("tide_lantern"), "a Tide Lantern on the roof")
	_check(w.get_block(tp.x, base + 9, tp.z) > 0 and base + 9 < OverworldGen.SEA, "the whole temple is under water")
	# --- Look at it from the water, with a Tide Helm for clear sight.
	p.inventory.set_armor(0, ItemStack.new("tide_helm", 1))
	p.inventory.set_slot(0, ItemStack.new("diamond_sword", 1))
	p.inventory.selected = 0
	p._on_inventory_changed()
	p.spawn_at(Vector3(tp.x + 0.5, base + 7.0, tp.z + 17.5))
	_look_at_cell(p, Vector3i(tp.x, base + 4, tp.z), 0.5)
	await _wait(2.0)
	_check(p.head_under_water(), "you are under water by the temple")
	await _shot("p23_temple")
	# --- Murkfangs come to guard it.
	g.mobs.enabled = true
	var guards := 0
	t = 0.0
	while t < 30.0 and guards < 2:
		await _wait(1.0)
		t += 1.0
		guards = 0
		for m in g.mobs.mobs():
			if m.def.key == "murkfang" and m.body.position.distance_to(Vector3(tp) + Vector3(0.5, 2, 0.5)) < 24.0:
				guards += 1
	_check(guards >= 2, "Murkfangs guard the temple (%d)" % guards)
	await _shot("p23_guards")
	g.mobs.enabled = false
	for m in g.mobs.mobs():
		if m.def.hostile:
			m.vitals.invuln = 0.0
			m.hurt(1000, p.body.position)
	await _wait(2.0)
	# --- Swim in through the door to the vault.
	p.spawn_at(Vector3(tp.x + 0.5, base + 1.0, tp.z + 4.5))
	_look_at_cell(p, Vector3i(tp.x, base + 1, tp.z), 0.5)
	await _wait(1.5)
	await _shot("p23_vault")
	_check(p.target != null and p.target.id == BlockRegistry.id_of("chest"), "the vault chest is in sight")
	await _tap("use")
	await _wait(0.8)
	var hud = g.hud
	_check(hud.inventory_screen.visible, "Use opens the vault chest")
	var c: Chest = g.chests.get_chest(Vector3i(tp.x, base + 1, tp.z))
	var emeralds := 0
	for st in c.slots:
		if st != null and st.key == "emerald":
			emeralds += st.count
	_check(emeralds >= 6, "the vault holds riches (%d emeralds)" % emeralds)
	await _shot("p23_vault_chest")
	hud.inventory_screen.close()
	await _wait(0.4)
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 22 (ruins and treasure): -- --dw-demo=<dir> --dw-phase22
func _run_phase22() -> void:
	WorldStorage.delete_world("P22_World")
	var folder := WorldStorage.create_world("P22 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 22)")
	var g := _game()
	var p: Player = g.player
	g.time_frozen = true
	g.time_of_day = 0.36
	g.mobs.enabled = false
	var hud = g.hud
	# --- Read a Treasure Map with the real Use key (looking at the sky).
	p.inventory.set_slot(0, ItemStack.new("treasure_map", 1))
	p.inventory.set_slot(1, ItemStack.new("diamond_shovel", 1))
	p.inventory.set_slot(2, ItemStack.new("map", 1))
	p.inventory.selected = 0
	p.pitch = 1.2
	await _wait(0.4)
	await _tap("use")
	await _wait(0.5)
	var wp := {}
	for w2 in p.waypoints:
		if w2["name"] == "Treasure":
			wp = w2
	_check(not wp.is_empty(), "Use with a Treasure Map marks a Treasure waypoint")
	if wp.is_empty():
		_log("RESULT: FAIL (%d failures)" % _fail)
		get_tree().quit(1)
		return
	var tx := floori(float(wp["pos"][0]))
	var tz := floori(float(wp["pos"][2]))
	_check(hud.open_map(), "M opens the map")
	await _wait(1.0)
	await _shot("p22_map_treasure")
	hud.map_screen.close()
	await _wait(0.3)
	# --- Walk there (teleport beside it), dig down with the shovel.
	g.teleport_to_xz(tx + 3, tz)
	var t := 0.0
	while t < 60.0 and g.is_teleporting():
		await _wait(0.5)
		t += 0.5
	await _wait(2.0)
	var w: VoxelWorld = g.world
	var chest_id := BlockRegistry.id_of("chest")
	var cy := -1
	for y in range(w.surface_y(tx, tz) + 1, 4, -1):
		if w.get_block(tx, y, tz) == chest_id:
			cy = y
			break
	_check(cy > 0 and Loot.has_loot(w.get_raw(tx, cy, tz)), "a treasure chest is buried under the waypoint (y %d, kind %d)" % [cy, OverworldGen.loot_kind(w.get_raw(tx, cy, tz))])
	await _shot("p22_dig_site")
	p.spawn_at(Vector3(tx + 0.5, w.surface_y(tx, tz) + 1.01, tz + 0.5))
	p.inventory.selected = 1
	p.pitch = -1.55
	await _wait(0.4)
	t = 0.0
	Input.action_press("attack")
	while t < 20.0 and cy > 0:
		var tg = p.target
		if tg != null and tg.id == chest_id:
			break
		await _wait(0.1)
		t += 0.1
	Input.action_release("attack")
	await _wait(0.3)
	_check(p.target != null and p.target.id == chest_id, "digging down with the shovel reaches the chest")
	var craw := w.get_raw(tx, cy, tz)
	_check(OverworldGen.loot_kind(craw) == OverworldGen.LOOT_TREASURE, "it is still a treasure chest before opening (raw %d, kind %d)" % [craw, OverworldGen.loot_kind(craw)])
	await _tap("use")
	await _wait(0.8)
	var c: Chest = g.chests.get_chest(Vector3i(tx, cy, tz))
	var stacks := 0
	var emeralds := 0
	for st in c.slots:
		if st != null:
			stacks += 1
			if st.key == "emerald":
				emeralds += st.count
	_check(stacks >= 5 and emeralds >= 6, "the treasure chest opens full of riches (%d stacks, %d emeralds)" % [stacks, emeralds])
	_check(hud.inventory_screen.visible, "Use on the chest opens it")
	await _shot("p22_treasure_chest")
	hud.inventory_screen.close()
	await _wait(0.4)
	# --- A shipwreck on the sea floor.
	var gen: OverworldGen = g.village_finder()
	var wreck := Vector2i.MAX
	for r in range(0, 30):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if wreck != Vector2i.MAX or maxi(absi(dx), absi(dz)) != r:
					continue
				var wx := dx * 16 + 8
				var wz := dz * 16 + 8
				var b := BiomeRegistry.get_biome(gen.biome_at(wx, wz))
				if b == null or b.category != "water" or gen.surface_height(wx, wz) >= OverworldGen.SEA - 5:
					continue
				if gen._rng(dx, dz, 5).randf() < OverworldGen.SHIPWRECK_CHANCE and gen.village_for_chunk(dx, dz).is_empty():
					wreck = Vector2i(dx, dz)
	_check(wreck != Vector2i.MAX, "a shipwreck lies somewhere off the coast (chunk %s)" % str(wreck))
	if wreck != Vector2i.MAX:
		var wx := wreck.x * 16 + 8
		var wz := wreck.y * 16 + 8
		g.teleport_to_xz(wx, wz + 6)
		t = 0.0
		while t < 60.0 and g.is_teleporting():
			await _wait(0.5)
			t += 0.5
		await _wait(2.0)
		var wchest := Vector3i.MAX
		for dz in range(-8, 8):
			for dx in range(-8, 8):
				for y in range(20, OverworldGen.SEA):
					var raw := w.get_raw(wreck.x * 16 + 8 + dx, y, wreck.y * 16 + 8 + dz)
					if raw > 0 and (raw & 0xFFFF) == chest_id and OverworldGen.loot_kind(raw) == OverworldGen.LOOT_SHIPWRECK:
						wchest = Vector3i(wreck.x * 16 + 8 + dx, y, wreck.y * 16 + 8 + dz)
		_check(wchest != Vector3i.MAX, "the wreck's chest is there on the sea floor")
		if wchest != Vector3i.MAX:
			p.spawn_at(Vector3(wchest.x + 0.5, wchest.y + 3.0, wchest.z + 6.5))
			p.inventory.set_armor(0, ItemStack.new("tide_helm", 1))
			p._on_inventory_changed()
			_look_at_cell(p, wchest, 0.5)
			await _wait(1.5)
			await _shot("p22_shipwreck")
			var wc: Chest = g.chests.get_chest(wchest)
			var has_map := false
			for st in wc.slots:
				if st != null and st.key == "treasure_map":
					has_map = true
			_check(has_map, "the shipwreck chest holds a Treasure Map")
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 21 (more circuit parts): -- --dw-demo=<dir> --dw-phase21
func _run_phase21() -> void:
	WorldStorage.delete_world("P21_World")
	var folder := WorldStorage.create_world("P21 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 21)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_frozen = true
	g.time_of_day = 0.36
	g.mobs.enabled = false
	await _wait(3.0)
	var bp := p.body.position
	var x0 := floori(bp.x)
	var z0 := floori(bp.z)
	var gy := floori(bp.y) - 1
	var stone := BlockRegistry.id_of("stone")
	for z in range(z0 - 16, z0 + 6):
		for x in range(x0 - 10, x0 + 11):
			w.set_block(x, gy, z, stone)
			for yy in range(gy + 1, gy + 10):
				w.set_block(x, yy, z, 0)
	await _wait(2.0)
	var y := gy + 1
	# --- Place a Relay with the real Use key, looking east.
	var rp := Vector3i(x0 + 2, y, z0 - 4)
	p.spawn_at(Vector3(x0 - 1.5, y + 0.01, rp.z + 0.5))
	p.inventory.set_slot(0, ItemStack.new("glowdust_relay", 2))
	p.inventory.set_slot(1, ItemStack.new("glowdust_inverter", 2))
	p.inventory.selected = 0
	await _wait(0.3)
	_look_at_cell(p, Vector3i(rp.x, y - 1, rp.z), 0.99)
	await _wait(0.3)
	await _tap("use")
	await _wait(0.4)
	var rraw := w.get_raw(rp.x, rp.y, rp.z)
	_check((rraw & 0xFFFF) == Circuits.RELAY and ((rraw >> 16) & 3) == 1, "Use places a Glowdust Relay facing where you look (east)")
	# Right-click it twice: delay 0.3 s.
	p.inventory.selected = 4
	_look_at_cell(p, rp, 0.1)
	await _wait(0.2)
	await _tap("use")
	await _wait(0.3)
	await _tap("use")
	await _wait(0.3)
	_check(((w.get_raw(rp.x, rp.y, rp.z) >> 18) & 3) == 2, "right-clicking the Relay adds delay (now 0.3 s)")
	# Lever - trail - relay - trail - lamp.
	var lever := Vector3i(rp.x - 4, y, rp.z)
	w.set_raw(lever.x, lever.y, lever.z, Circuits.LEVER | ((4 << 1) << 16))
	for x in range(lever.x + 1, rp.x):
		w.set_block(x, y, rp.z, Circuits.TRAIL)
	for x in range(rp.x + 1, rp.x + 4):
		w.set_block(x, y, rp.z, Circuits.TRAIL)
	var lamp := Vector3i(rp.x + 4, y, rp.z)
	w.set_block(lamp.x, lamp.y, lamp.z, Circuits.LAMP)
	# Power through a block: stone with a lamp on its far side, fed by the relay line.
	await _wait(0.5)
	p.spawn_at(Vector3(lever.x + 0.5, y + 0.01, lever.z + 2.5))
	await _wait(0.3)
	_look_at_cell(p, lever, 0.15)
	await _wait(0.2)
	await _tap("use")
	var t := 0.0
	while t < 3.0 and w.get_block(lamp.x, lamp.y, lamp.z) != Circuits.LAMP_ON:
		await _wait(0.05)
		t += 0.05
	_check(w.get_block(rp.x, rp.y, rp.z) == Circuits.RELAY_ON and w.get_block(lamp.x, lamp.y, lamp.z) == Circuits.LAMP_ON, "lever on: the Relay switches on after its delay and lights the lamp")
	p.spawn_at(Vector3(rp.x + 0.5, y + 0.01, rp.z + 3.5))
	p.yaw = 0.0
	p.pitch = -0.5
	await _wait(0.8)
	await _shot("p21_relay_line")
	# --- An Inverter clock: blinks a lamp on its own.
	var ip := Vector3i(x0 - 4, y, z0 - 10)
	p.inventory.selected = 1
	p.spawn_at(Vector3(ip.x + 0.5, y + 0.01, ip.z + 3.5))
	await _wait(0.3)
	p.yaw = -PI / 2.0
	_look_at_cell(p, Vector3i(ip.x, y - 1, ip.z), 0.99)
	var look_before := p.look_direction()
	await _wait(0.2)
	await _tap("use")
	await _wait(0.4)
	_check(Circuits.is_diode(w.get_block(ip.x, ip.y, ip.z)), "Use places a Glowdust Inverter (looking %s)" % str(look_before.snapped(Vector3(0.1, 0.1, 0.1))))
	var f := (w.get_raw(ip.x, ip.y, ip.z) >> 16) & 3
	var d: Vector3i = BlockShapes.DIRS[f]
	var side := Vector3i(-d.z, 0, d.x)
	# Loop: front -> side -> back round to the inverter's back.
	var loop := [ip + d, ip + d + side, ip + side, ip - d + side, ip - d]
	for q in loop:
		w.set_block(q.x, q.y, q.z, Circuits.TRAIL)
	var lamp2 := ip + d * 2
	w.set_block(lamp2.x, lamp2.y, lamp2.z, Circuits.LAMP)
	var changes := 0
	var last := w.get_block(lamp2.x, lamp2.y, lamp2.z)
	t = 0.0
	while t < 3.0:
		await _wait(0.05)
		t += 0.05
		var now := w.get_block(lamp2.x, lamp2.y, lamp2.z)
		if now != last:
			changes += 1
			last = now
	_check(changes >= 4, "an Inverter wired back into itself blinks a lamp (%d changes in 3 s)" % changes)
	await _shot("p21_inverter_clock")
	# --- Clinging Pusher: pushes a block out and pulls it back.
	var cp := Vector3i(x0 + 4, y, z0 - 12)
	w.set_raw(cp.x, cp.y, cp.z, Circuits.CLING | (1 << 16))
	var planks := BlockRegistry.id_of("oak_planks")
	w.set_block(cp.x + 1, y, cp.z, planks)
	var lv2 := Vector3i(cp.x - 1, y, cp.z)
	w.set_raw(lv2.x, lv2.y, lv2.z, Circuits.LEVER | ((4 << 1) << 16))
	await _wait(0.5)
	p.spawn_at(Vector3(lv2.x + 0.5, y + 0.01, lv2.z + 2.5))
	await _wait(0.3)
	_look_at_cell(p, lv2, 0.15)
	await _wait(0.2)
	await _tap("use")
	await _wait(0.8)
	_check(w.get_block(cp.x + 2, y, cp.z) == planks and w.get_block(cp.x + 1, y, cp.z) == Circuits.HEAD, "the Clinging Pusher pushes the planks out")
	await _shot("p21_clinging_out")
	_look_at_cell(p, lv2, 0.15)
	await _wait(0.2)
	await _tap("use")
	await _wait(0.8)
	_check(w.get_block(cp.x + 1, y, cp.z) == planks and w.get_block(cp.x + 2, y, cp.z) == 0, "and pulls them back when the lever goes off")
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 20 (the sea): -- --dw-demo=<dir> --dw-phase20
func _run_phase20() -> void:
	WorldStorage.delete_world("P20_World")
	var folder := WorldStorage.create_world("P20 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 20)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_frozen = true
	g.time_of_day = 0.36
	g.mobs.enabled = false
	# The ocean east of spawn (seed 4242, around x 48).
	p.spawn_at(Vector3(56.5, 90.0, 0.5))
	p.frozen = true
	var t := 0.0
	while t < 60.0 and not (w.is_meshed_at(56, 0) and w.is_idle()):
		await _wait(0.5)
		t += 0.5
	await _wait(2.0)
	var best := Vector3i(56, -1, 0)
	var best_depth := 0
	var plants := {"brinegrass": 0, "tidewrack": 0, "glowpolyp": 0}
	for z in range(-24, 25):
		for x in range(32, 81):
			var sy := w.surface_y(x, z)
			var depth := 0
			while depth < 40 and BlockRegistry.is_watery(w.get_block(x, sy + 1 + depth, z)):
				var k := BlockRegistry.get_def(w.get_block(x, sy + 1 + depth, z)).key
				if plants.has(k):
					plants[k] += 1
				depth += 1
			if depth > best_depth and w.get_block(x, sy + 1, z) == BlockRegistry.WATER:
				best_depth = depth
				best = Vector3i(x, sy, z)
	_log("ocean spot %s depth %d, plants %s" % [str(best), best_depth, str(plants)])
	_check(best_depth >= 5, "found open sea at least 5 deep (%d)" % best_depth)
	_check(plants["brinegrass"] + plants["tidewrack"] > 10, "the sea floor has Brinegrass and Tidewrack (%s)" % str(plants))
	# --- Dive: the view turns blue-green.
	var floor_y := best.y
	p.frozen = false
	p.spawn_at(Vector3(best.x + 0.5, floor_y + 2.2, best.z + 0.5))
	p.yaw = 0.0
	p.pitch = -0.2
	await _wait(1.5)
	_check(g.underwater and p.body.in_water, "under water the game knows it (blue-green fog)")
	await _shot("p20_underwater")
	# --- Plant Brinegrass with the real Use key, then break it with Attack.
	var cell := Vector3i(best.x, floor_y + 1, best.z - 2)
	if w.get_block(cell.x, cell.y, cell.z) != BlockRegistry.WATER:
		w.set_block(cell.x, cell.y, cell.z, BlockRegistry.WATER)
	p.inventory.set_slot(0, ItemStack.new("brinegrass", 4))
	p.inventory.selected = 0
	_look_at_cell(p, Vector3i(cell.x, floor_y, cell.z), 0.98)
	await _wait(0.3)
	await _tap("use")
	await _wait(0.4)
	_check(w.get_block(cell.x, cell.y, cell.z) == BlockRegistry.id_of("brinegrass"), "Use plants Brinegrass on the sea floor")
	p.inventory.selected = 5
	_look_at_cell(p, cell, 0.3)
	await _wait(0.3)
	Input.action_press("attack")
	t = 0.0
	while t < 3.0 and w.get_block(cell.x, cell.y, cell.z) != BlockRegistry.WATER:
		await _wait(0.1)
		t += 0.1
	Input.action_release("attack")
	_check(w.get_block(cell.x, cell.y, cell.z) == BlockRegistry.WATER, "breaking it leaves water, not a hole")
	# --- Sea life.
	var c := Vector3(best.x + 0.5, floor_y + 2.5, best.z - 4.5)
	var fish := []
	for i in 5:
		fish.append(g.mobs.spawn("silverfin", c + Vector3(randf_range(-1.5, 1.5), randf_range(-0.5, 0.5), randf_range(-1.5, 1.5))))
	var bell: Mob = g.mobs.spawn("driftbell", c + Vector3(2.5, 0.5, 1.0))
	await _wait(3.0)
	var alive_in_water := 0
	for f in fish:
		if is_instance_valid(f) and not f.vitals.dead and f.body.in_water:
			alive_in_water += 1
	_check(alive_in_water == 5, "a school of Silverfin swims about in the water (%d of 5)" % alive_in_water)
	p.spawn_at(Vector3(best.x + 0.5, floor_y + 1.6, best.z + 1.5))
	p.yaw = 0.0
	p.pitch = 0.05
	await _wait(0.6)
	await _shot("p20_sea_life")
	# --- Tide Helm: air lasts longer, the view clears.
	p.inventory.set_armor(0, ItemStack.new("tide_helm", 1))
	p._on_inventory_changed()
	await _wait(0.5)
	_check(is_equal_approx(p.vitals.air_drain, 1.0 / 3.0) and p.underwater_sight() >= 40.0, "the Tide Helm slows air loss and clears the view")
	await _shot("p20_tide_helm")
	# --- Night: Glowpolyps and a Driftlamp light the sea floor.
	g.time_of_day = 0.9
	for i in 3:
		var gc := Vector3i(best.x - 2 + i * 2, floor_y + 1, best.z - 6)
		if w.get_block(gc.x, gc.y, gc.z) == BlockRegistry.WATER:
			w.set_block(gc.x, gc.y, gc.z, BlockRegistry.id_of("glowpolyp"))
	w.set_block(best.x + 3, floor_y, best.z - 7, BlockRegistry.id_of("driftlamp"))
	await _wait(2.0)
	await _shot("p20_night_glow")
	g.time_of_day = 0.36
	# --- A Murkfang hunts swimmers.
	p.inventory.set_armor(0, null)
	p._on_inventory_changed()
	p.vitals.health = p.vitals.max_health
	var m: Mob = g.mobs.spawn("murkfang", Vector3(best.x + 0.5, floor_y + 2.0, best.z - 5.5))
	t = 0.0
	while t < 12.0 and p.vitals.health >= p.vitals.max_health:
		await _wait(0.25)
		t += 0.25
	_check(p.vitals.health < p.vitals.max_health, "a Murkfang swims over and bites (%d hp)" % p.vitals.health)
	_look_at_mob(p, m)
	await _wait(0.2)
	await _shot("p20_murkfang")
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 18 (Glowdust circuits): -- --dw-demo=<dir> --dw-phase18
func _run_phase18() -> void:
	WorldStorage.delete_world("P18_World")
	var folder := WorldStorage.create_world("P18 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 18)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_frozen = true
	g.time_of_day = 0.36
	g.mobs.enabled = false
	await _wait(3.0)
	var bp := p.body.position
	var x0 := floori(bp.x)
	var z0 := floori(bp.z)
	var gy := floori(bp.y) - 1
	var stone := BlockRegistry.id_of("stone")
	for z in range(z0 - 16, z0 + 6):
		for x in range(x0 - 10, x0 + 11):
			w.set_block(x, gy, z, stone)
			for y in range(gy + 1, gy + 10):
				w.set_block(x, y, z, 0)
	await _wait(2.0)
	var y := gy + 1
	p.spawn_at(Vector3(x0 + 0.5, y + 0.01, z0 + 0.5))
	# --- Lay a trail with the real Use key: Glowdust in hand, look down.
	p.inventory.set_slot(0, ItemStack.new("glowdust", 16))
	p.inventory.selected = 0
	p.yaw = 0.0
	p.pitch = -0.9
	await _wait(0.3)
	var tgt_before := p.target
	await _tap("use")
	await _wait(0.3)
	var laid := 0
	for z in range(z0 - 4, z0 + 1):
		if Circuits.is_trail(w.get_block(x0, y, z)):
			laid += 1
	_check(laid >= 1 and p.inventory.count_of("glowdust") == 15, "Use with Glowdust lays a trail on the ground (%s)" % str(tgt_before.block if tgt_before != null else "no target"))
	# --- The circuit: lever, trail east to a lamp, a door and a pusher.
	var lever := Vector3i(x0 - 2, y, z0 - 6)
	w.set_raw(lever.x, lever.y, lever.z, Circuits.LEVER | ((4 << 1) << 16))
	for x in range(x0 - 1, x0 + 6):
		w.set_block(x, y, z0 - 6, Circuits.TRAIL)
	var lamp := Vector3i(x0 + 6, y, z0 - 6)
	w.set_block(lamp.x, lamp.y, lamp.z, Circuits.LAMP)
	var door := BlockRegistry.id_of("oak_door")
	w.set_raw(x0 + 2, y, z0 - 7, door | (2 << 16))
	w.set_raw(x0 + 2, y + 1, z0 - 7, door | ((2 | 8) << 16))
	w.set_raw(x0 + 4, y, z0 - 7, Circuits.PUSHER | (0 << 16))
	w.set_block(x0 + 4, y, z0 - 8, BlockRegistry.id_of("oak_planks"))
	await _wait(1.0)
	_check(w.get_block(lamp.x, lamp.y, lamp.z) == Circuits.LAMP, "the lamp starts dark")
	# Flip the lever with the real Use key.
	p.inventory.selected = 3
	p.spawn_at(Vector3(lever.x + 0.5, y + 0.01, lever.z + 2.5))
	await _wait(0.3)
	_look_at_cell(p, lever, 0.15)
	await _wait(0.2)
	await _tap("use")
	await _wait(1.0)
	_check(((w.get_raw(lever.x, lever.y, lever.z) >> 16) & 1) == 1, "right-click flips the lever on")
	_check(w.get_block(lamp.x, lamp.y, lamp.z) == Circuits.LAMP_ON, "the Signal Lamp lights")
	_check(((w.get_raw(x0 + 2, y, z0 - 7) >> 16) & 4) != 0, "the door beside the trail opens")
	_check(w.get_block(x0 + 4, y, z0 - 8) == Circuits.HEAD and w.get_block(x0 + 4, y, z0 - 9) == BlockRegistry.id_of("oak_planks"), "the Pusher pushes the planks away")
	p.spawn_at(Vector3(x0 + 2.5, y + 0.01, z0 - 1.5))
	p.yaw = 0.0
	p.pitch = -0.45
	await _wait(1.0)
	await _shot("p18_circuit_on")
	p.spawn_at(Vector3(lever.x + 0.5, y + 0.01, lever.z + 2.5))
	await _wait(0.3)
	_look_at_cell(p, lever, 0.15)
	await _wait(0.2)
	await _tap("use")
	await _wait(1.0)
	_check(w.get_block(lamp.x, lamp.y, lamp.z) == Circuits.LAMP and ((w.get_raw(x0 + 2, y, z0 - 7) >> 16) & 4) == 0 and w.get_block(x0 + 4, y, z0 - 8) == 0, "lever off: lamp out, door shut, Pusher pulls back")
	# --- Pressure plate and button at night.
	g.time_of_day = 0.85
	var plate := Vector3i(x0 - 4, y, z0 - 12)
	w.set_block(plate.x, plate.y, plate.z, Circuits.PLATE)
	w.set_block(plate.x + 1, y, plate.z, Circuits.LAMP)
	var button := Vector3i(x0 + 4, y, z0 - 12)
	w.set_raw(button.x, button.y, button.z, Circuits.BUTTON | ((4 << 1) << 16))
	w.set_block(button.x + 1, y, button.z, Circuits.LAMP)
	await _wait(1.0)
	p.spawn_at(Vector3(plate.x + 0.5, y + 0.01, plate.z + 0.5))
	await _wait(1.0)
	_check(w.get_block(plate.x + 1, y, plate.z) == Circuits.LAMP_ON, "walking onto the pressure plate lights its lamp")
	p.spawn_at(Vector3(plate.x + 0.5, y + 0.01, plate.z + 3.5))
	await _wait(1.0)
	_check(w.get_block(plate.x + 1, y, plate.z) == Circuits.LAMP, "stepping off puts it out")
	p.spawn_at(Vector3(button.x + 0.5, y + 0.01, button.z + 2.5))
	await _wait(0.3)
	_look_at_cell(p, button, 0.05)
	await _wait(0.2)
	await _tap("use")
	await _wait(0.3)
	_check(w.get_block(button.x + 1, y, button.z) == Circuits.LAMP_ON, "pressing the button lights its lamp")
	p.yaw = 0.0
	p.pitch = -0.3
	await _shot("p18_button_night")
	var t := 0.0
	while t < 5.0 and w.get_block(button.x + 1, y, button.z) == Circuits.LAMP_ON:
		await _wait(0.25)
		t += 0.25
	_check(w.get_block(button.x + 1, y, button.z) == Circuits.LAMP, "and it goes out again by itself")
	g.save_game()
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


func _look_at_cell(p: Player, c: Vector3i, h: float) -> void:
	var to: Vector3 = Vector3(c) + Vector3(0.5, h, 0.5) - p.eye_position()
	p.yaw = atan2(-to.x, -to.z)
	p.pitch = atan2(to.y, Vector2(to.x, to.z).length())


## Phase 17 (companions): -- --dw-demo=<dir> --dw-phase17
func _run_phase17() -> void:
	WorldStorage.delete_world("P17_World")
	var folder := WorldStorage.create_world("P17 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 17)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_frozen = true
	g.time_of_day = 0.36
	g.mobs.enabled = false
	await _wait(3.0)
	# A flat meadow to play in.
	var bp := p.body.position
	var x0 := floori(bp.x)
	var z0 := floori(bp.z)
	var gy := floori(bp.y) - 1
	for z in range(z0 - 40, z0 + 8):
		for x in range(x0 - 8, x0 + 9):
			w.set_block(x, gy, z, BlockRegistry.id_of("grass"))
			for y in range(gy + 1, gy + 10):
				w.set_block(x, y, z, 0)
	await _wait(2.0)
	p.spawn_at(Vector3(x0 + 0.5, gy + 1.01, z0 + 0.5))
	# --- Duskpaw: tame it with bones through the real right-click.
	var d: Mob = g.mobs.spawn("duskpaw", Vector3(x0 + 0.5, gy + 1.01, z0 - 2.5))
	p.inventory.set_slot(0, ItemStack.new("bone", 30))
	p.inventory.selected = 0
	var tries := 0
	while not d.is_tamed() and tries < 30:
		d.body.position = Vector3(x0 + 0.5, gy + 1.01, z0 - 2.5)
		d.body.velocity = Vector3.ZERO
		await _wait(0.1)
		_look_at_mob(p, d)
		await _wait(0.1)
		await _tap("use")
		await _wait(0.2)
		tries += 1
	_check(d.is_tamed() and d.model.role_visible("collar"), "bones tame a Duskpaw (%d tries); it wears a collar" % tries)
	_check(p.inventory.count_of("bone") == 30 - tries, "each try uses a bone")
	await _wait(0.5)
	_look_at_mob(p, d)
	await _shot("p17_duskpaw_tamed")
	# It follows: walk away 14 blocks.
	p.spawn_at(Vector3(x0 + 0.5, gy + 1.01, z0 - 16.5))
	var dist := await _wait_pet_near(p, d, 5.0, 20.0)
	_check(dist < 5.0, "the Duskpaw follows its owner (%.1f blocks away)" % dist)
	# Sit, by right-click with an empty hand.
	p.inventory.selected = 3
	# Step up to it.
	var to_pet := d.body.position - p.body.position
	to_pet.y = 0.0
	p.spawn_at(d.body.position - to_pet.normalized() * 2.0 + Vector3(0, 0.01, 0))
	await _wait(0.3)
	_look_at_mob(p, d)
	await _wait(0.1)
	_look_at_mob(p, d)
	await _wait(0.2)
	await _tap("use")
	await _wait(0.3)
	_check(d.sitting, "right-click with an empty hand tells it to sit")
	_look_at_mob(p, d)
	await _shot("p17_duskpaw_sitting")
	var sit_at := d.body.position
	p.spawn_at(Vector3(x0 + 0.5, gy + 1.01, z0 - 28.5))
	await _wait(3.0)
	_check(d.body.position.distance_to(sit_at) < 0.5, "a sitting Duskpaw stays where it is")
	d.toggle_sit()
	dist = await _wait_pet_near(p, d, 5.0, 20.0)
	_check(dist < 5.0, "told to follow again, it comes (%.1f blocks)" % dist)
	# It joins in when you hit something.
	var boar: Mob = g.mobs.spawn("bristleboar", p.body.position + Vector3(0, 0, -2.5))
	boar.vitals.max_health = 60
	boar.vitals.health = 60
	await _wait(0.3)
	_look_at_mob(p, boar)
	await _wait(0.1)
	await _tap("attack")
	var after_hit := boar.vitals.health
	_check(after_hit < 60, "the player hits a Bristleboar")
	var fought := 0.0
	var shot_taken := false
	while fought < 20.0 and is_instance_valid(boar) and not boar.vitals.dead and boar.vitals.health >= after_hit:
		await _wait(0.25)
		fought += 0.25
		if not shot_taken and d.pet_target == boar and d.body.position.distance_to(boar.body.position) < 2.5:
			_look_at_mob(p, boar)
			await _shot("p17_duskpaw_fights")
			shot_taken = true
	_check(not is_instance_valid(boar) or boar.vitals.dead or boar.vitals.health < after_hit, "the Duskpaw joins the fight (%d -> %d)" % [after_hit, boar.vitals.health if is_instance_valid(boar) else 0])
	if is_instance_valid(boar):
		boar.queue_free()
	# --- Galloper: apples, a saddle, then ride.
	var gal: Mob = g.mobs.spawn("galloper", p.body.position + Vector3(2.5, 0, -3.0))
	p.inventory.set_slot(1, ItemStack.new("apple", 40))
	p.inventory.set_slot(2, ItemStack.new("saddle", 1))
	p.inventory.selected = 1
	tries = 0
	while not gal.is_tamed() and tries < 40:
		gal.body.velocity = Vector3.ZERO
		await _step_up_to(p, gal)
		_look_at_mob(p, gal)
		await _wait(0.1)
		await _tap("use")
		await _wait(0.2)
		tries += 1
	_check(gal.is_tamed(), "apples win a Galloper over (%d apples)" % tries)
	p.inventory.selected = 2
	await _step_up_to(p, gal)
	_look_at_mob(p, gal)
	await _wait(0.2)
	await _tap("use")
	await _wait(0.3)
	_check(gal.saddled and gal.model.role_visible("saddle"), "the Saddle goes on")
	_look_at_mob(p, gal)
	await _shot("p17_galloper_saddled")
	p.inventory.selected = 3
	await _step_up_to(p, gal)
	_look_at_mob(p, gal)
	await _wait(0.2)
	await _tap("use")
	await _wait(0.3)
	_check(p.riding == gal, "right-click the saddled Galloper to ride it")
	p.yaw = 0.0
	p.pitch = -0.15
	var start := gal.body.position
	var t0 := Time.get_ticks_msec()
	Input.action_press("move_forward")
	var top_speed := 0.0
	for k in 25:
		await _wait(0.1)
		top_speed = maxf(top_speed, Vector2(gal.body.velocity.x, gal.body.velocity.z).length())
		if k == 10:
			p.pitch = -0.75
			await _wait(0.15)
			await _shot("p17_galloper_riding")
			p.pitch = -0.15
	Input.action_release("move_forward")
	var secs := float(Time.get_ticks_msec() - t0) / 1000.0
	var moved := Vector2(gal.body.position.x - start.x, gal.body.position.z - start.z).length()
	_check(moved > 6.0 and top_speed > 7.5, "galloping: %.1f blocks, top speed %.1f blocks/s (%.1f s real time)" % [moved, top_speed, secs])
	_check(p.body.position.distance_to(gal.seat_position()) < 0.05, "the rider stays in the saddle")
	await _wait(2.0)
	dist = Vector2(d.body.position.x - p.body.position.x, d.body.position.z - p.body.position.z).length()
	_check(dist < 30.0, "the Duskpaw keeps up: it jumps to you when more than 24 blocks behind (%.1f blocks)" % dist)
	await _tap("sneak")
	await _wait(0.3)
	_check(p.riding == null, "Sneak gets off")
	g.save_game()
	var saved: Array = g.mobs.to_data()
	var found_pet := false
	var found_mount := false
	for e in saved:
		if e.get("k", "") == "duskpaw" and e.get("tm", "") != "":
			found_pet = true
		if e.get("k", "") == "galloper" and e.get("sd", false):
			found_mount = true
	_check(found_pet and found_mount, "the save keeps the tamed Duskpaw and the saddled Galloper")
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Waits (up to max_sec) until the pet is within `near` blocks. Returns the distance.
func _wait_pet_near(p: Player, d: Mob, near: float, max_sec: float) -> float:
	var t := 0.0
	var dist := 999.0
	while t < max_sec:
		dist = Vector2(d.body.position.x - p.body.position.x, d.body.position.z - p.body.position.z).length()
		if dist < near:
			break
		await _wait(0.25)
		t += 0.25
	return dist


## Moves the player to 2 blocks from a creature (within reach).
func _step_up_to(p: Player, m: Mob) -> void:
	var to := m.body.position - p.body.position
	to.y = 0.0
	if to.length() > 2.6:
		p.spawn_at(m.body.position - to.normalized() * 2.0 + Vector3(0, 0.01, 0))
		await _wait(0.2)


## A real button tap through the input queue, so "just pressed" fires.
func _tap(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	await _wait(0.12)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)


func _look_at_mob(p: Player, m: Node3D) -> void:
	if not is_instance_valid(m):
		return
	var to: Vector3 = m.body.position + Vector3(0, m.def.height * 0.5, 0) - p.eye_position()
	p.yaw = atan2(-to.x, -to.z)
	p.pitch = atan2(to.y, Vector2(to.x, to.z).length())


## Phase 16 demo: aims (allowing for the drop), draws fully with the real
## Use key and lets go. True when the draw bar showed.
func _aim(p: Player, m: Node3D, bow_key: String) -> void:
	if not is_instance_valid(m):
		return
	var aim: Vector3 = m.body.position + Vector3(0, 0.7, 0) - p.eye_position()
	var tof: float = Vector2(aim.x, aim.z).length() / Player.arrow_speed(ItemRegistry.get_item(bow_key), 1.0)
	aim.y += 0.5 * Arrow.GRAVITY * tof * tof
	p.yaw = atan2(-aim.x, -aim.z)
	p.pitch = atan2(aim.y, Vector2(aim.x, aim.z).length())


func _shoot_at(p: Player, m: Mob, bow_key: String, slot: int) -> bool:
	p.inventory.selected = slot
	_aim(p, m, bow_key)
	await _wait(0.3)
	Input.action_press("use")
	# Keep the target in the sights while drawing (animals wander).
	for k in 22:
		_aim(p, m, bow_key)
		await _wait(0.1)
	_aim(p, m, bow_key)
	if slot == 3:
		await _shot("p16_drawing")
	var bar: bool = _game().hud._mine_bar.visible
	Input.action_release("use")
	await _wait(1.5)
	return bar


func inv_give(p: Player, key: String) -> void:
	p.inventory.set_slot(0, ItemStack.new(key, 1))
	p.inventory.selected = 0


## Phase 11 screens: -- --dw-demo=<dir> --dw-phase11
func _run_phase11() -> void:
	WorldStorage.delete_world("P11_World")
	var folder := WorldStorage.create_world("P11 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 11)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	var hud = g.hud
	var net: NetSession = GameState.net
	g.time_frozen = true
	g.time_of_day = 0.36
	g.weather.set_state(Weather.CLEAR, 9999.0)
	g.weather.rain = 0.0
	# --- Commands through the real chat path.
	net.send_chat("/give diamond")
	_check(p.inventory.count_of("diamond") == 0, "/give refused in survival")
	net.send_chat("/gamemode creative")
	_check(p.is_creative(), "/gamemode creative from chat")
	net.send_chat("/give builder_wand")
	net.send_chat("/give stone_bricks 64")
	_check(p.inventory.count_of("builder_wand") == 1 and p.inventory.count_of("stone_bricks") == 64, "/give wand and bricks")
	# Flat spot for building.
	var base := Vector3i(int(p.body.position.x) + 4, 0, int(p.body.position.z))
	base.y = w.surface_y(base.x, base.z) + 1
	p.flying = true
	p.frozen = true
	p.spawn_at(Vector3(base.x + 3.5, base.y + 11.0, base.z + 17.5))
	p.yaw = 0.0
	p.pitch = -0.55
	# The wand: corner 1 and corner 2 (as a click would).
	var slot := -1
	for i in 9:
		var st := p.inventory.get_slot(i)
		if st != null and st.key == "builder_wand":
			slot = i
	if slot < 0:
		p.inventory.set_slot(0, ItemStack.new("builder_wand", 1))
		slot = 0
	p.inventory.selected = slot
	# Clear trees around the building spot (also shows /fill air).
	p.set_corner(1, base + Vector3i(-4, 0, -13))
	p.set_corner(2, base + Vector3i(10, 14, 16))
	net.send_chat("/fill air")
	_check(w.get_block(base.x + 2, base.y + 2, base.z + 2) == 0, "/fill air cleared the spot")
	p.set_corner(1, base)
	p.set_corner(2, base + Vector3i(6, 4, 4))
	await _wait(1.0)
	_check(p._edit_box != null and p._edit_box.visible, "selection box shows")
	await _shot("p11_selection")
	net.send_chat("/fill stone_bricks")
	net.send_chat("/pos1")
	p.set_corner(1, base + Vector3i(1, 0, 1))
	p.set_corner(2, base + Vector3i(5, 3, 3))
	net.send_chat("/fill air")
	p.set_corner(1, base)
	p.set_corner(2, base + Vector3i(6, 4, 4))
	net.send_chat("/copy")
	var me := Vector3i(p.body.position.floor())
	p.spawn_at(p.body.position + Vector3(0, 0, -9))
	net.send_chat("/paste")
	var bricks := BlockRegistry.get_by_key("stone_bricks").id
	_check(w.get_block(base.x, base.y + 4, base.z - 9) == bricks and w.get_block(base.x + 3, base.y + 1, base.z - 7) == 0,
			"hollow box filled, copied and pasted")
	p.spawn_at(Vector3(me) + Vector3(0.5, 0, 0.5))
	net.send_chat("/effect swiftness 120")
	hud.open_chat()
	await _wait(1.5)
	await _shot("p11_build_and_chat")
	net.send_chat("/summon wayfolk")
	hud._close_chat()
	net.send_chat("/undo")
	_check(w.get_block(base.x, base.y + 4, base.z - 9) != bricks, "/undo removes the paste")
	# --- Controller pointer in the inventory.
	var pad: GamepadCursor = GameState.get_node("Pad")
	hud._open_overlay(hud.inventory_screen)
	hud.inventory_screen.open()
	pad.force_active = true
	pad.pos = Vector2(640, 360)
	for i in 12:
		pad.step(1.0 / 30.0, Vector2(-0.9, 0.45))
		await get_tree().process_frame
	_check(pad.pos.x < 600 and pad.pos.y > 380, "stick moved the pointer (%s)" % str(pad.pos))
	_check(hud.inventory_screen._row.scale.x < 1.0 and hud.inventory_screen._row.get_global_rect().position.x >= 0.0, "creative inventory fits the screen")
	await _wait(0.5)
	await _shot("p11_gamepad_inventory")
	pad.force_active = false
	hud.inventory_screen.close()
	hud._on_overlay_closed()
	# --- Languages.
	for code in ["ur", "es"]:
		Lang.apply(code)
		hud._open_overlay(hud._pause)
		await _wait(1.0)
		_check(hud._pause_panel.get_global_rect().position.y >= 0.0, "%s pause menu fits the screen" % code)
		await _shot("p11_pause_" + code)
		hud._close_pause()
	Lang.apply("ur")
	await _wait(1.0)
	await _shot("p11_hud_ur")
	Lang.apply("en")
	_check(Lang.current() == "en", "back to English")
	# --- Frame profile.
	Perf.reset()
	await _wait(5.0)
	_log("PERF " + Perf.summary(6))
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Performance run: -- --dw-demo=<dir> --dw-perf
## Stands still, then flies fast in a straight line (new terrain all the
## time) on each graphics preset, logging frame times and where they go.
func _run_perf() -> void:
	WorldStorage.delete_world("Perf_World")
	var folder := WorldStorage.create_world("Perf World", 4242, "creative")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (perf)")
	var g := _game()
	var p: Player = g.player
	g.time_frozen = true
	g.time_of_day = 0.4
	p.flying = true
	p.frozen = true
	for preset in ["low", "high"]:
		Graphics.choose(preset)
		Graphics.apply(g)
		g.world.set_render_distance(int(GameState.settings.render_distance))
		await _wait(3.0)
		_check(await _wait_ready(120.0), "%s: terrain ready" % preset)
		for mode in ["still", "flying"]:
			Perf.reset()
			var times := PackedFloat32Array()
			var t := 0.0
			var start := p.body.position
			while t < 20.0:
				var dt := get_process_delta_time()
				if mode == "flying":
					p.body.position += Vector3(10.0 * dt, 0, 0)  # fast flight: 10 blocks/s
				await get_tree().process_frame
				times.append(get_process_delta_time() * 1000.0)
				t += get_process_delta_time()
			var sorted := Array(times)
			sorted.sort()
			var avg := 0.0
			for x in sorted:
				avg += x
			avg /= maxf(1.0, sorted.size())
			var p95: float = sorted[int(sorted.size() * 0.95)]
			var worst: float = sorted.back()
			_log("PERF %s/%s: %d frames, avg %.1f ms (%.0f fps), 95%% %.1f ms, worst %.1f ms, moved %.0f blocks, %s, draw calls %d, mem %.0f MB, stats %s" % [
					preset, mode, sorted.size(), avg, 1000.0 / avg, p95, worst, p.body.position.distance_to(start), Perf.summary(6),
					Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
					Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, str(g.world.debug_stats())])
		await _shot("perf_" + preset)
	Graphics.choose("high")
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 4 screens: -- --dw-demo=<dir> --dw-phase4
func _run_phase4() -> void:
	WorldStorage.delete_world("P4_World")
	var folder := WorldStorage.create_world("P4 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 4)")
	var g := _game()
	var p: Player = g.player
	g.time_frozen = true
	g.time_of_day = 0.4
	var inv := p.inventory
	inv.clear()
	for k in [["iron_pickaxe", 1], ["diamond_sword", 1], ["oak_planks", 20], ["stick", 8], ["cobblestone", 16], ["iron_ingot", 9], ["apple", 5], ["coal", 6], ["raw_mossback", 4]]:
		inv.add_item(k[0], k[1])
	inv.get_slot(0).meta["dmg"] = 120
	inv.set_armor(0, ItemStack.new("iron_helmet", 1))
	inv.set_armor(1, ItemStack.new("diamond_chestplate", 1))
	p.vitals.hunger = 13
	p.vitals.health = 17
	await _wait(1.0)
	await _shot("p4_hud")
	var hud = g.hud
	hud._open_overlay(hud.inventory_screen)
	hud.inventory_screen.open(InventoryScreen.Station.TABLE)
	var scr: InventoryScreen = hud.inventory_screen
	for i in [0, 1, 2]:
		scr.grid[i] = ItemStack.new("iron_ingot", 1)
	scr.grid[4] = ItemStack.new("stick", 1)
	scr.grid[7] = ItemStack.new("stick", 1)
	scr._refresh()
	await _wait(0.5)
	_check(scr.current_recipe() != null and scr.current_recipe().output == "iron_pickaxe", "table grid shows iron pickaxe")
	await _shot("p4_crafting_table")
	scr.close()
	var pos := Vector3i(floori(p.body.position.x) + 2, floori(p.body.position.y), floori(p.body.position.z))
	g.world.set_block(pos.x, pos.y, pos.z, BlockRegistry.id_of("furnace"))
	var f: Furnace = g.furnaces.get_furnace(pos)
	f.set_slot(Furnace.INPUT, ItemStack.new("raw_mossback", 4))
	f.set_slot(Furnace.FUEL, ItemStack.new("coal", 2))
	await _wait(3.0)
	_check(g.world.get_block(pos.x, pos.y, pos.z) == BlockRegistry.id_of("lit_furnace"), "furnace lit in the world")
	hud._open_overlay(scr)
	scr.open(InventoryScreen.Station.FURNACE, f)
	await _wait(0.5)
	await _shot("p4_furnace")
	scr.close()
	hud._open_overlay(scr)
	scr.open(InventoryScreen.Station.CRAFT)
	await _wait(0.5)
	await _shot("p4_inventory")
	scr.close()
	# Look at the lit furnace.
	p.frozen = true
	p.yaw = -PI / 2.0
	p.pitch = -0.35
	await _wait(1.0)
	await _shot("p4_lit_furnace")
	# Chest.
	var cpos := pos + Vector3i(0, 0, 2)
	g.world.set_block(cpos.x, cpos.y, cpos.z, BlockRegistry.id_of("chest"))
	g.chests.get_chest(cpos).add_item("diamond", 5)
	hud._open_overlay(scr)
	scr.open(InventoryScreen.Station.CHEST, null, g.chests.get_chest(cpos))
	await _wait(0.5)
	await _shot("p4_chest")
	scr.close()
	# Rift: obsidian frame, light it with a Rift Striker, step in.
	p.frozen = false
	var base := Vector3i(floori(p.body.position.x) - 4, floori(p.body.position.y), floori(p.body.position.z) - 3)
	var obs := BlockRegistry.id_of("obsidian")
	for x in range(-1, 3):
		for y in range(-1, 4):
			for z in range(-1, 2):
				g.world.set_block(base.x + x, base.y + y, base.z + z, 0)
			if x == -1 or x == 2 or y == -1 or y == 3:
				g.world.set_block(base.x + x, base.y + y, base.z, obs)
	inv.set_slot(0, ItemStack.new("rift_striker", 1))
	inv.selected = 0
	p.spawn_at(Vector3(base.x + 0.5, base.y, base.z + 2.6))
	p.yaw = 0.0
	p.pitch = -0.5
	await _wait(0.3)
	p.target = VoxelRaycast.cast(g.world, p.eye_position(), p.look_direction(), 5.0)
	var lit := ""
	if p.target != null:
		lit = Rifts.try_light(g.world, p.target.block, p.target.normal)
	if lit == "":
		lit = Rifts.try_light(g.world, Vector3i(base.x, base.y - 1, base.z), Vector3i(0, 1, 0))
	_check(lit == "emberdeep", "rift lit to Emberdeep")
	p.pitch = 0.0
	await _wait(1.0)
	await _shot("p4_rift")
	p.spawn_at(Vector3(base.x + 1.0, base.y, base.z + 0.5))
	var t0 := Time.get_ticks_msec()
	while g.dimension != "emberdeep" and Time.get_ticks_msec() - t0 < 20000:
		await get_tree().process_frame
	_check(g.dimension == "emberdeep", "stepping into the rift travels to Emberdeep")
	_check(await _wait_ready(240.0), "arrived in Emberdeep")
	await _wait(3.0)
	_check(g.level.get("rift_home", {}).has("emberdeep"), "return rift built on arrival")
	p.frozen = true
	p.yaw = -PI / 2.0
	p.pitch = -0.1
	await _wait(1.5)
	await _shot("p4_return_rift")
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 5 screens (lighting, water, night): -- --dw-demo=<dir> --dw-phase5
func _run_phase5() -> void:
	WorldStorage.delete_world("P5_World")
	var folder := WorldStorage.create_world("P5 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 5)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_frozen = true
	g.time_of_day = 0.42
	p.frozen = true
	p.pitch = -0.15
	await _wait(1.5)
	await _shot("p5_day")
	g.time_of_day = 0.255
	await _wait(1.0)
	await _shot("p5_sunrise")
	# A pool in front of the player for the water shot.
	var o := Vector3i(floori(p.body.position.x), floori(p.body.position.y) - 1, floori(p.body.position.z))
	var water := BlockRegistry.id_of("water")
	var stone := BlockRegistry.id_of("stone")
	for x in range(-6, 7):
		for z in range(-14, -3):
			for y in range(-2, 5):
				w.set_block(o.x + x, o.y + y, o.z + z, 0)
			w.set_block(o.x + x, o.y - 3, o.z + z, stone)
			w.set_block(o.x + x, o.y - 2, o.z + z, water)
			w.set_block(o.x + x, o.y - 1, o.z + z, water)
	g.time_of_day = 0.4
	p.yaw = 0.0
	p.pitch = -0.25
	await _wait(2.5)
	await _shot("p5_water")
	# Night with torches around the pool.
	var torch := BlockRegistry.id_of("torch")
	for t in [Vector3i(-7, 0, -4), Vector3i(7, 0, -4), Vector3i(-7, 0, -10), Vector3i(7, 0, -10), Vector3i(0, 0, -2)]:
		var tp: Vector3i = o + t
		w.set_block(tp.x, tp.y - 1, tp.z, stone)
		w.set_block(tp.x, tp.y, tp.z, torch)
	g.time_of_day = 0.02
	await _wait(0.2)
	_check(await _wait_ready(60.0), "torches lit")
	_check(w.light_at(o.x, o.y, o.z - 2).y >= 13, "a torch lights the ground beside it (%d)" % w.light_at(o.x, o.y, o.z - 2).y)
	await _wait(1.0)
	await _shot("p5_night_torches")
	# Underground room: dark, then a sky shaft and torches.
	var c := Vector3i(o.x + 30, 0, o.z)
	var top := w.surface_y(c.x, c.z)
	c.y = top - 24
	for x in range(-6, 7):
		for z in range(-6, 7):
			for y in range(-1, 6):
				var edge := absi(x) == 6 or absi(z) == 6 or y == -1 or y == 5
				w.set_block(c.x + x, c.y + y, c.z + z, stone if edge else 0)
	g.time_of_day = 0.42
	p.spawn_at(Vector3(c.x + 0.5, c.y, c.z + 4.5))
	p.yaw = 0.0
	p.pitch = -0.2
	_check(await _wait_ready(60.0), "room lit")
	_check(w.light_at(c.x, c.y + 1, c.z) == Vector2i(0, 0), "a sealed room is dark")
	await _wait(1.0)
	await _shot("p5_cave_dark")
	for y in range(c.y + 5, top + 2):
		for x in range(-5, -3):
			for z in range(-5, -3):
				w.set_block(c.x + x, y, c.z + z, 0)
	w.set_block(c.x + 3, c.y, c.z - 3, torch)
	w.set_block(c.x - 2, c.y, c.z + 1, torch)
	_check(await _wait_ready(60.0), "room re-lit")
	_check(w.light_at(c.x - 4, c.y + 1, c.z - 4).x >= 13, "sunlight pours down the shaft (%d)" % w.light_at(c.x - 4, c.y + 1, c.z - 4).x)
	await _wait(1.0)
	await _shot("p5_cave_lit")
	# Particles: break a block in front, then a blast nearby.
	p.frozen = false
	var bp := Vector3i(c.x, c.y, c.z + 1)
	w.set_block(bp.x, bp.y, bp.z, BlockRegistry.id_of("grass"))
	p.break_block(bp)
	Fx.explosion(g.drops, Vector3(c.x + 0.5, c.y + 1.5, c.z - 2.5))
	await _wait(0.12)
	await _shot("p5_particles")
	# Graphics presets cycle in the pause menu.
	for k in 4:
		g.hud._on_graphics()
		await _wait(0.3)
	_check(Graphics.current() == String(GameState.settings.get("graphics")), "graphics preset cycles")
	_log("graphics preset now %s, render distance %d" % [Graphics.current(), w.render_distance])
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 8 (weather, farming, animals, fishing, beds): -- --dw-demo=<dir> --dw-phase8
func _run_phase8() -> void:
	WorldStorage.delete_world("P8_World")
	var folder := WorldStorage.create_world("P8 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 8)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_frozen = true
	g.time_of_day = 0.42
	g.mobs.enabled = false
	for m in g.mobs.mobs():
		m.queue_free()
	var base := Vector3i(floori(p.body.position.x), 0, floori(p.body.position.z))
	# Flatten a 15x15 garden around the player.
	var sy := w.surface_y(base.x, base.z)
	var grass := BlockRegistry.id_of("grass")
	for x in range(-7, 8):
		for z in range(-7, 8):
			for yy in range(sy + 1, sy + 12):
				w.set_block(base.x + x, yy, base.z + z, 0)
			w.set_block(base.x + x, sy, base.z + z, grass)
			for yy in range(sy - 3, sy):
				w.set_block(base.x + x, yy, base.z + z, BlockRegistry.id_of("dirt"))
	await _wait(2.0)
	p.frozen = true
	p.spawn_at(Vector3(base.x + 0.5, sy + 1.01, base.z + 6.5))
	p.yaw = 0.0
	p.pitch = -0.35
	# Farm: water channel, tilled rows, crops at every stage.
	for x in range(-5, 6):
		w.set_block(base.x + x, sy, base.z - 2, BlockRegistry.WATER)
	var inv := p.inventory
	inv.clear()
	inv.add_item("iron_hoe", 1)
	inv.add_item("sungrain_seeds", 20)
	inv.add_item("sweetroot", 10)
	inv.add_item("fishing_rod", 1)
	inv.add_item("sungrain", 16)
	var planted := 0
	for x in range(-5, 6):
		for z in [-4, -3, -1, 0]:
			var sp := Vector3i(base.x + x, sy, base.z + z)
			if Farming.till(w, sp):
				var crop := "sungrain" if z < -2 else "sweetroot"
				if Farming.plant(w, sp, "sungrain_seeds" if crop == "sungrain" else "sweetroot"):
					planted += 1
					var stages := int(Farming.CROPS[crop].stages)
					w.set_block(sp.x, sp.y + 1, sp.z, Farming.stage_id(crop, (x + 5) % stages))
	_check(planted == 44 and g.farming.crops.size() == 44, "44 crops planted and tracked (%d)" % g.farming.crops.size())
	await _wait(2.0)
	await _shot("p8_farm")
	# Real growth through the game loop: fast-forward the farm.
	var ripe0 := 0
	for c in g.farming.crops:
		if Farming.is_ripe(w.get_block(c.x, c.y, c.z)):
			ripe0 += 1
	for i in 1200:
		g.farming.tick(1.0)
	var ripe1 := 0
	for c in g.farming.crops:
		if Farming.is_ripe(w.get_block(c.x, c.y, c.z)):
			ripe1 += 1
	_check(ripe1 > ripe0 + 20, "crops grow in the game (%d -> %d ripe)" % [ripe0, ripe1])
	# Animals: one of each, plus a family.
	var kinds := ["woolhorn", "bristleboar", "hopkit", "pebblehen", "mossback"]
	for i in kinds.size():
		var m: Mob = g.mobs.spawn(kinds[i], Vector3(base.x - 5.5 + i * 2.6, sy + 1.01, base.z + 3.0))
		m.yaw = PI * 0.9
	var a1: Mob = g.mobs.spawn("woolhorn", Vector3(base.x + 4.5, sy + 1.01, base.z + 1.5))
	var a2: Mob = g.mobs.spawn("woolhorn", Vector3(base.x + 6.0, sy + 1.01, base.z + 1.5))
	a1.feed("sungrain")
	a2.feed("sungrain")
	var t := 0.0
	var n0: int = g.mobs.mobs().size()
	while t < 20.0 and g.mobs.mobs().size() == n0:
		await _wait(0.25)
		t += 0.25
	_check(g.mobs.mobs().size() == n0 + 1, "two fed woolhorns have a baby in the game (%.1f s)" % t)
	p.pitch = -0.25
	await _wait(1.0)
	await _shot("p8_animals")
	# Fishing: cast into the channel.
	for i in Inventory.HOTBAR_SIZE:
		var st := inv.get_slot(i)
		if st != null and st.key == "fishing_rod":
			inv.selected = i
	p.spawn_at(Vector3(base.x + 0.5, sy + 1.01, base.z + 1.5))
	p.yaw = 0.0
	p.pitch = -0.5
	p.use_special(ItemRegistry.get_item("fishing_rod"))
	t = 0.0
	while t < 5.0 and p.bobber != null and not p.bobber.in_water:
		await _wait(0.1)
		t += 0.1
	if p.bobber != null:
		var bp := p.bobber.position
		_log("float at %s (player %s), block here %s, below %s" % [str(bp - Vector3(base.x, sy, base.z)), str(p.body.position - Vector3(base.x, sy, base.z)),
				BlockRegistry.get_def(w.get_block(floori(bp.x), floori(bp.y), floori(bp.z))).key,
				BlockRegistry.get_def(w.get_block(floori(bp.x), floori(bp.y) - 1, floori(bp.z))).key])
	else:
		_log("no float")
	_check(p.bobber != null and p.bobber.in_water, "the float lands in the water")
	if p.bobber != null:
		p.bobber.wait_left = 0.2
	await _wait(0.6)
	_check(p.bobber != null and p.bobber.biting, "a fish bites")
	await _shot("p8_fishing")
	_check(p.reel_in() != "", "and is caught")
	# Weather: rain, then a thunderstorm with lightning.
	p.spawn_at(Vector3(base.x + 0.5, sy + 1.01, base.z + 6.5))
	p.yaw = 0.0
	p.pitch = 0.05
	g.weather.set_state(Weather.RAIN, 600.0)
	g.weather.rain = 1.0
	await _wait(3.0)
	_log("weather here: %s, outdoors %s" % [g.weather.local_kind, str(g.weather.outdoors)])
	_check(g.weather.local_kind != "rain" or g.weather._rain_fx.emitting, "rain falls around the player")
	await _shot("p8_rain")
	g.weather.set_state(Weather.THUNDER, 600.0)
	g.weather.storm = 1.0
	await _wait(0.5)
	g.weather.strike(p.body.position + Vector3(6, 0, -18), 20.0)
	await _wait(0.05)
	await _shot("p8_lightning")
	# Bed at night: sleep skips to morning and clears the storm.
	var bed := Vector3i(base.x + 2, sy + 1, base.z + 5)
	w.set_block(bed.x, bed.y, bed.z, BlockRegistry.id_of("bed"))
	g.time_of_day = 0.9
	p.use_bed(bed)
	_check(p.sleeping, "player lies down at night")
	await _wait(4.0)
	_check(not p.sleeping and g.time_of_day > 0.24 and g.time_of_day < 0.3, "sleeping skips to morning (time %.2f)" % g.time_of_day)
	_check(not g.weather.is_raining(), "the storm is over after sleeping")
	_check(p.bed_pos == bed, "bed is the new respawn point")
	g.time_of_day = 0.5
	p.use_bed(bed)
	_check(not p.sleeping, "can't sleep at noon")
	g.weather.rain = 0.0
	g.weather.storm = 0.0
	await _wait(1.0)
	_check(g.save_game(), "world saves")
	var lv := WorldStorage.new(folder).load_level()
	_check(lv.get("crops", {}).get("overworld", []).size() > 0 and lv.has("weather"), "crops and weather saved")
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 9 (building shapes, anvil, enchanting, potions): -- --dw-demo=<dir> --dw-phase9
func _run_phase9() -> void:
	WorldStorage.delete_world("P9_World")
	var folder := WorldStorage.create_world("P9 World", 5151, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 9)")
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	g.time_frozen = true
	g.time_of_day = 0.42
	g.mobs.enabled = false
	g.weather.set_state(Weather.CLEAR, 9999.0)
	g.weather.rain = 0.0
	for m in g.mobs.mobs():
		m.queue_free()
	var base := Vector3i(floori(p.body.position.x), 0, floori(p.body.position.z))
	var sy := w.surface_y(base.x, base.z)
	var grass := BlockRegistry.id_of("grass")
	for x in range(-9, 10):
		for z in range(-9, 10):
			for yy in range(sy + 1, sy + 14):
				w.set_block(base.x + x, yy, base.z + z, 0)
			w.set_block(base.x + x, sy, base.z + z, grass)
			for yy in range(sy - 3, sy):
				w.set_block(base.x + x, yy, base.z + z, BlockRegistry.id_of("dirt"))
	var Y := sy + 1
	var id := func(k: String) -> int: return BlockRegistry.id_of(k)
	# A small stone-brick house with an oak door and a stair roof edge.
	for x in range(-3, 4):
		for z in range(-8, -3):
			var wall := x == -3 or x == 3 or z == -8 or z == -4
			for yy in range(Y, Y + 3):
				w.set_block(base.x + x, yy, base.z + z, id.call("stone_bricks") if wall else 0)
			w.set_block(base.x + x, Y + 3, base.z + z, id.call("oak_planks"))
	for x in range(-4, 5):
		w.set_raw(base.x + x, Y + 3, base.z - 3, id.call("oak_stairs") | (0 << 16))
	var door := Vector3i(base.x, Y, base.z - 4)
	w.set_raw(door.x, door.y, door.z, id.call("oak_door") | (2 << 16))
	w.set_raw(door.x, door.y + 1, door.z, id.call("oak_door") | ((2 | 8) << 16))
	# A fenced pen and a staircase up onto a platform.
	for x in range(4, 9):
		for z in range(-8, -3):
			if x == 4 or x == 8 or z == -8 or z == -4:
				w.set_block(base.x + x, Y, base.z + z, id.call("oak_fence"))
	for k in 3:
		var sz := base.z - 1 - k
		for yy in range(Y, Y + k):
			w.set_block(base.x - 7, yy, sz, id.call("cobblestone"))
			w.set_block(base.x - 6, yy, sz, id.call("cobblestone"))
		w.set_raw(base.x - 7, Y + k, sz, id.call("cobblestone_stairs") | (0 << 16))
		w.set_raw(base.x - 6, Y + k, sz, id.call("cobblestone_stairs") | (0 << 16))
	# Slabs: a low path, top slabs, and every wood fence.
	for x in range(-2, 3):
		w.set_raw(base.x + x, Y, base.z - 1, id.call("stone_bricks_slab"))
		w.set_raw(base.x + x, Y + 2, base.z - 2, id.call("birch_slab") | (1 << 16))
	var woods := ["oak", "birch", "spruce", "jungle", "acacia", "dark_oak", "cherry", "mangrove"]
	for i in woods.size():
		w.set_block(base.x - 8 + i * 2, Y, base.z + 8, id.call(woods[i] + "_fence"))
		w.set_raw(base.x - 8 + i * 2, Y, base.z + 7, id.call(woods[i] + "_door") | (2 << 16))
		w.set_raw(base.x - 8 + i * 2, Y + 1, base.z + 7, id.call(woods[i] + "_door") | ((2 | 8) << 16))
	# The three new stations.
	var anvil := Vector3i(base.x + 3, Y, base.z + 2)
	w.set_block(anvil.x, anvil.y, anvil.z, id.call("anvil"))
	w.set_block(base.x + 5, Y, base.z + 2, id.call("enchanting_table"))
	w.set_block(base.x + 7, Y, base.z + 2, id.call("brewing_stand"))
	await _wait(3.0)
	p.frozen = true
	p.spawn_at(Vector3(base.x + 0.5, Y + 0.01, base.z + 5.5))
	p.yaw = 0.0
	p.pitch = -0.2
	await _wait(1.0)
	await _shot("p9_build")
	p.spawn_at(Vector3(base.x + 5.5, Y + 0.01, base.z + 5.5))
	p.pitch = -0.45
	await _wait(0.5)
	await _shot("p9_stations")
	# Walk up the stairs (no jumping): body steps from stair to stair.
	p.spawn_at(Vector3(base.x - 6.0, Y + 0.01, base.z + 1.5))
	p.yaw = 0.0
	var top_y := p.body.position.y
	for i in 90:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1)})
		if p.body.on_ground:
			top_y = maxf(top_y, p.body.position.y)
	p.body.position.y = top_y
	_check(top_y >= Y + 2.4, "walks up three stairs without jumping (highest footing %.2f, ground %d)" % [top_y, Y])
	# Door: closed it blocks, opened you can walk through.
	p.spawn_at(Vector3(door.x + 0.5, Y + 0.01, door.z + 2.5))
	p.yaw = 0.0
	for i in 90:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1)})
	_check(p.body.position.z > door.z + 0.4, "closed door blocks the way (z %.2f)" % (p.body.position.z - door.z))
	p.toggle_door(door)
	await _wait(0.3)
	for i in 90:
		p.simulate(1.0 / 60.0, {"move": Vector2(0, 1)})
	_check(p.body.position.z < door.z, "open door lets you in (z %.2f)" % (p.body.position.z - door.z))
	# Anvil through the crosshair.
	var inv := p.inventory
	inv.clear()
	var worn := ItemStack.new("diamond_sword", 1)
	worn.meta["dmg"] = 900
	inv.set_slot(0, worn)
	inv.add_item("diamond", 3)
	inv.add_item("abyssite_ingot", 2)
	inv.add_item("lapis", 20)
	inv.add_item("iron_pickaxe", 1)
	inv.add_item("water_bottle", 1)
	inv.add_item("glass_bottle", 4)
	inv.add_item("blast_spores", 2)
	inv.add_item("glowgill", 2)
	p.spawn_at(Vector3(anvil.x + 0.5, Y + 0.01, anvil.z + 2.3))
	p.yaw = 0.0
	p.pitch = -0.55
	p._update_interaction(0.0, {})
	_check(p.target != null and p.target.block == anvil, "crosshair on the anvil")
	p._update_interaction(0.0, {"use_pressed": true})
	await _wait(0.3)
	var scr: InventoryScreen = g.hud.inventory_screen
	_check(scr.visible and scr.station == InventoryScreen.Station.ANVIL, "using the anvil opens its screen")
	scr.work[0] = inv.get_slot(0)
	inv.set_slot(0, null)
	for i in Inventory.SIZE:
		var st := inv.get_slot(i)
		if st != null and st.key == "diamond":
			scr.work[1] = st
			inv.set_slot(i, null)
	scr._refresh()
	await _wait(0.3)
	await _shot("p9_anvil")
	scr._take_anvil()
	_check(scr.held != null and not scr.held.meta.has("dmg"), "diamonds mend the sword")
	var sword: ItemStack = scr.held
	scr.held = null
	scr.work[0] = sword
	for i in Inventory.SIZE:
		var st2 := inv.get_slot(i)
		if st2 != null and st2.key == "abyssite_ingot":
			scr.work[1] = st2
			inv.set_slot(i, null)
	scr._refresh()
	scr._take_anvil()
	_check(scr.held != null and scr.held.key == "abyssite_sword", "abyssite ingot upgrades it to an Abyssite Sword")
	inv.add_item(scr.held.key, 1, scr.held.meta)
	scr.held = null
	scr.close()
	# Enchanting table.
	g.hud._on_station_opened("enchanting_table", Vector3i(base.x + 5, Y, base.z + 2))
	await _wait(0.2)
	_check(scr.visible and scr.station == InventoryScreen.Station.ENCHANT, "enchanting table screen")
	for i in Inventory.SIZE:
		var st3 := inv.get_slot(i)
		if st3 != null and st3.key == "abyssite_sword":
			scr.work[0] = st3
			inv.set_slot(i, null)
		elif st3 != null and st3.key == "lapis":
			scr.work[1] = st3
			inv.set_slot(i, null)
	scr._refresh()
	await _wait(0.3)
	await _shot("p9_enchant")
	_check(scr.choose_offer(2), "3-lapis enchantment chosen")
	scr.close()
	_check(inv.count_of("abyssite_sword") == 1, "enchanted sword back in the bag")
	# Brewing stand.
	g.hud._on_station_opened("brewing_stand", Vector3i(base.x + 7, Y, base.z + 2))
	await _wait(0.2)
	inv.remove_item("water_bottle", 1)
	scr.work[0] = ItemStack.new("water_bottle", 1)
	scr.work[1] = ItemStack.new("water_bottle", 1)
	scr.work[3] = ItemStack.new("glowgill", 1)
	scr._refresh()
	scr.start_brew()
	await _wait(2.0)
	await _shot("p9_brewing")
	await _wait(3.6)
	_check(scr.work[0] != null and scr.work[0].key == "potion_night_sight", "5 seconds later: Potions of Night Sight")
	# Take the potions (since Phase 13 the stand keeps what is left in it).
	for i in 3:
		if scr.work[i] != null:
			inv.add_item(scr.work[i].key, scr.work[i].count)
			scr.work[i] = null
	scr.close()
	# Night sight at midnight.
	g.time_of_day = 0.0
	p.spawn_at(Vector3(base.x + 0.5, Y + 0.01, base.z + 5.5))
	p.yaw = 0.0
	p.pitch = -0.1
	await _wait(1.5)
	await _shot("p9_night")
	for i in Inventory.SIZE:
		var st4 := inv.get_slot(i)
		if st4 != null and st4.key == "potion_night_sight":
			inv.selected = i if i < Inventory.HOTBAR_SIZE else inv.selected
			if i >= Inventory.HOTBAR_SIZE:
				inv.set_slot(inv.selected, st4)
				inv.set_slot(i, null)
			break
	_check(p.drink_potion() and p.vitals.has_effect("night_sight"), "drank Night Sight")
	await _wait(1.5)
	await _shot("p9_night_sight")
	# Enchantments survive saving.
	g.time_of_day = 0.42
	_check(g.save_game(), "world saves")
	var d: Dictionary = p.to_data()
	var inv2 := Inventory.new()
	inv2.from_data(d["inventory"])
	var kept := false
	for i in Inventory.SIZE:
		var st5 := inv2.get_slot(i)
		if st5 != null and st5.key == "abyssite_sword" and not Enchanting.enchants_of(st5).is_empty():
			kept = true
	_check(kept, "the enchanted Abyssite Sword is saved")
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


## Phase 10 (monsters, villages, trading, the Hollow King): -- --dw-demo=<dir> --dw-phase10
func _run_phase10() -> void:
	WorldStorage.delete_world("P10_World")
	var folder := WorldStorage.create_world("P10 World", 4242, "survival")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "spawned (phase 10)")
	var g := _game()
	var p: Player = g.player
	g.time_frozen = true
	g.time_of_day = 0.36
	g.weather.set_state(Weather.CLEAR, 9999.0)
	g.weather.rain = 0.0
	# --- The village of seed 4242 around chunk (-5, 1).
	p.frozen = true
	p.spawn_at(Vector3(-72.5, 120.0, 46.5))
	var t := 0.0
	while t < 60.0 and not g.world.is_meshed_at(-72, 24):
		await _wait(0.5)
		t += 0.5
	await _wait(3.0)
	var w: VoxelWorld = g.world
	var sy := w.surface_y(-72, 40)
	p.spawn_at(Vector3(-72.5, sy + 9.0, 46.5))
	p.yaw = 0.0
	p.pitch = -0.42
	var folk: Array = g.mobs.populate_villages()
	if folk.is_empty():
		for m in g.mobs.mobs():
			if m.def.trader:
				folk.append(m)
	_check(folk.size() >= 4, "villagers live in the village (%d)" % folk.size())
	await _wait(2.0)
	await _shot("p10_village")
	var gravel := 0
	var doors := 0
	for z in range(-24, 72):
		for x in range(-120, -24):
			var yy := w.surface_y(x, z)
			var k := BlockRegistry.get_def(w.get_block(x, yy, z)).key
			if k == "gravel":
				gravel += 1
			for dy in range(-9, 3):
				if BlockRegistry.get_def(w.get_block(x, yy + dy, z)).key.ends_with("_door"):
					doors += 1
	_check(gravel > 150 and doors > 4, "roads and houses in the real world (%d road blocks, %d door blocks)" % [gravel, doors])
	# --- Trading with a smith.
	var smith: Mob = null
	for m in folk:
		if m.profession == 1:
			smith = m
	var inv := p.inventory
	inv.clear()
	inv.add_item("coal", 40)
	inv.add_item("sungrain", 30)
	inv.add_item("abyssite_sword", 1)
	p.spawn_at(smith.body.position + Vector3(0, 0, 2.5))
	p.yaw = 0.0
	p.pitch = -0.1
	smith.yaw = PI
	await _wait(0.5)
	g.hud._on_trade_opened(smith)
	await _wait(0.4)
	var scr: InventoryScreen = g.hud.inventory_screen
	_check(scr.visible and scr.station == InventoryScreen.Station.TRADE, "trade screen opens")
	_check(scr.do_trade(0) and scr.do_trade(0), "sold 32 coal")
	_check(scr.do_trade(4) and inv.count_of("diamond") == 1, "bought a diamond with 2 emeralds")
	await _wait(0.3)
	await _shot("p10_trading")
	scr.close()
	# --- New monsters, side by side (creative: they ignore us for the photo).
	p.set_game_mode("creative")
	# A stone stage up in the air so nothing hides them.
	var row := smith.body.position + Vector3(0, 0, 10)
	var stage_y := w.surface_y(floori(row.x), floori(row.z)) + 14
	for xx in range(-8, 9):
		for zz in range(-9, 3):
			w.set_block(floori(row.x) + xx, stage_y, floori(row.z) + zz, BlockRegistry.id_of("stone_bricks"))
			for yy2 in range(1, 5):
				w.set_block(floori(row.x) + xx, stage_y + yy2, floori(row.z) + zz, 0)
	await _wait(1.5)
	var ry := stage_y + 1.01
	var shown := []
	var keys := ["slagbrute", "cinderwisp", "frostling", "gloomstalker"]
	for i in keys.size():
		var m: Mob = g.mobs.spawn(keys[i], Vector3(row.x - 4.5 + i * 3.0, ry, row.z))
		m.yaw = 0.0
		shown.append(m)
	p.spawn_at(Vector3(row.x, ry, row.z - 7.0))
	p.yaw = PI
	p.pitch = -0.12
	await _wait(1.0)
	await _shot("p10_monsters")
	for m in shown:
		m.queue_free()
	p.set_game_mode("survival")
	# --- The Hollow Reach and its king.
	g.travel_to("hollow_reach")
	_check(await _wait_ready(300.0), "arrived in the Hollow Reach")
	w = g.world
	g.mobs.enabled = false
	for m in g.mobs.mobs():
		m.queue_free()
	await _wait(1.0)
	p.frozen = true
	inv.add_item("umbral_beacon", 1)
	for i in Inventory.HOTBAR_SIZE:
		var st := inv.get_slot(i)
		if st != null and st.key == "umbral_beacon":
			inv.selected = i
	p.yaw = 0.0
	p.pitch = 0.0
	_check(p.use_beacon(), "the Umbral Beacon answers in the Hollow Reach")
	await _wait(0.5)
	var king: Mob = null
	for m in g.mobs.mobs():
		if m.def.boss:
			king = m
	_check(king != null, "the Hollow King rises")
	if king == null:
		_log("RESULT: FAIL (%d failures)" % _fail)
		get_tree().quit(1)
		return
	king.target = null
	king.provoked = true
	p.vitals.vulnerable = false
	await _wait(1.5)
	p.yaw = atan2(-(king.body.position.x - p.body.position.x), -(king.body.position.z - p.body.position.z))
	p.pitch = 0.25
	await _wait(1.0)
	await _shot("p10_boss")
	_check(g.hud._boss_box.visible, "boss health bar on screen")
	# Fight: it comes at us; hit it with the Abyssite sword until it falls.
	p.frozen = false
	for i in Inventory.HOTBAR_SIZE:
		var st2 := inv.get_slot(i)
		if st2 != null and st2.key == "abyssite_sword":
			inv.selected = i
	var hits := 0
	var phase2_seen := false
	var minions := 0
	t = 0.0
	while t < 120.0 and not king.vitals.dead:
		await _wait(0.25)
		t += 0.25
		if king.body.position.distance_to(p.body.position) < 6.0 and king.vitals.invuln <= 0.0:
			king.vitals.invuln = 0.0
			p.attack_mob(king)
			hits += 1
		elif king.body.position.distance_to(p.body.position) >= 6.0 and int(t * 4) % 8 == 0:
			king.vitals.damage(12, "player", p.body.position)
		if king._boss_phase2 and not phase2_seen:
			phase2_seen = true
			await _wait(0.5)
			for m in g.mobs.mobs():
				if m.def.key == "gloomstalker":
					minions += 1
			await _shot("p10_boss_phase2")
	_check(phase2_seen and minions >= 2, "at half health it calls Gloomstalkers (%d)" % minions)
	_check(king.vitals.dead, "the Hollow King falls (%d sword hits, %.0f s)" % [hits, t])
	await _wait(1.5)
	var crown_drop := false
	for d in g.drops.get_children():
		if d is DroppedItem and d.stack.key == "hollow_crown":
			crown_drop = true
	_check(crown_drop or inv.count_of("hollow_crown") > 0, "the Hollow Crown drops")
	await _shot("p10_victory")
	p.vitals.vulnerable = true
	_check(g.save_game(), "world saves")
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 1)


func _run() -> void:
	if "--dw-phase10" in OS.get_cmdline_user_args():
		await _run_phase10()
		return
	if "--dw-phase9" in OS.get_cmdline_user_args():
		await _run_phase9()
		return
	if "--dw-phase8" in OS.get_cmdline_user_args():
		await _run_phase8()
		return
	if "--dw-phase5" in OS.get_cmdline_user_args():
		await _run_phase5()
		return
	if "--dw-phase4" in OS.get_cmdline_user_args():
		await _run_phase4()
		return
	if "--dw-touch" in OS.get_cmdline_user_args():
		await _run_touch()
		return
	if "--dw-soak" in OS.get_cmdline_user_args():
		await _run_soak()
		return
	if "--dw-phase24" in OS.get_cmdline_user_args():
		await _run_phase24()
		return
	if "--dw-phase23" in OS.get_cmdline_user_args():
		await _run_phase23()
		return
	if "--dw-phase22" in OS.get_cmdline_user_args():
		await _run_phase22()
		return
	if "--dw-phase21" in OS.get_cmdline_user_args():
		await _run_phase21()
		return
	if "--dw-phase20" in OS.get_cmdline_user_args():
		await _run_phase20()
		return
	if "--dw-phase18" in OS.get_cmdline_user_args():
		await _run_phase18()
		return
	if "--dw-phase17" in OS.get_cmdline_user_args():
		await _run_phase17()
		return
	if "--dw-phase16" in OS.get_cmdline_user_args():
		await _run_phase16()
		return
	if "--dw-phase15" in OS.get_cmdline_user_args():
		await _run_phase15()
		return
	if "--dw-phase14" in OS.get_cmdline_user_args():
		await _run_phase14()
		return
	if "--dw-phase13" in OS.get_cmdline_user_args():
		await _run_phase13()
		return
	if "--dw-phase11" in OS.get_cmdline_user_args():
		await _run_phase11()
		return
	if "--dw-perf" in OS.get_cmdline_user_args():
		await _run_perf()
		return
	WorldStorage.delete_world("Demo_World")
	var folder := WorldStorage.create_world("Demo World", 20261206, "survival")
	_log("created world folder " + folder)
	GameState.play_world(folder)
	await _wait(0.5)
	var t0 := Time.get_ticks_msec()
	_check(await _wait_ready(240.0), "spawned and terrain streamed")
	_log("spawn + initial streaming took %d ms" % (Time.get_ticks_msec() - t0))
	var g := _game()
	var p: Player = g.player
	var w: VoxelWorld = g.world
	_log("stats %s, player at %s" % [str(w.debug_stats()), str(p.body.position)])
	g.time_frozen = true
	g.time_of_day = 0.36
	p.pitch = -0.12
	await _wait(1.0)
	await _shot("01_spawn_view")
	w.mat_water.set_shader_parameter("opacity", 0.0)
	await _wait(0.3)
	await _shot("01b_debug_no_water")
	w.mat_water.set_shader_parameter("opacity", 0.8)
	p.yaw = PI
	await _wait(0.5)
	await _shot("02_spawn_view_back")

	# --- mining: look down and break the block under the crosshair
	var feet := VC.block_pos(p.body.position)
	p.pitch = -1.2
	await _wait(0.2)
	var tgt := p.target
	_check(tgt != null, "targeting a block")
	if tgt != null:
		var before := w.get_block(tgt.block.x, tgt.block.y, tgt.block.z)
		var key := BlockRegistry.get_def(before).key
		# Hold attack through the real input path.
		Input.action_press("attack")
		var waited := 0.0
		while w.get_block(tgt.block.x, tgt.block.y, tgt.block.z) == before and waited < 8.0:
			await _wait(0.1)
			waited += 0.1
			if waited > 0.4 and waited < 0.55:
				await _shot("03_mining_progress")
		Input.action_release("attack")
		_check(w.get_block(tgt.block.x, tgt.block.y, tgt.block.z) == 0, "held attack broke %s in %.1fs" % [key, waited])
		await _wait(3.0)
		var dl := []
		for dd in get_tree().get_nodes_in_group("dropped_items"):
			dl.append("%s age %.1f" % [str(dd.body.position), dd.age])
		_log("after mining: player %s frozen=%s drops=%s" % [str(p.body.position), str(p.frozen), str(dl)])
		var drop_key := BlockRegistry.get_def(before).drop
		if drop_key == "":
			drop_key = key
		_check(p.inventory.count_of(drop_key) >= 1, "dropped item %s picked up (inventory has %d)" % [drop_key, p.inventory.count_of(drop_key)])

	# --- building: give materials and place blocks through the real input path
	p.inventory.add_item("oak_planks", 64)
	p.inventory.add_item("glass", 32)
	p.inventory.add_item("bricks", 64)
	p.inventory.add_item("glowstone_lamp", 8)
	p.inventory.selected = p.inventory.slots.find(p.inventory.slots.filter(func(s): return s != null and s.key == "oak_planks")[0])
	# Look back into the hole we just dug and fill it with planks.
	p.pitch = -1.2
	p.yaw = PI
	await _wait(0.3)
	_check(p.target != null, "found a face to place against (player %s pitch %.2f)" % [str(p.body.position), p.pitch])
	var placed_at := Vector3i.ZERO
	if p.target != null:
		placed_at = p.target.block + p.target.normal
		Input.action_press("use")
		await _wait(0.05)
		Input.action_release("use")
		await _wait(0.3)
		_check(w.get_block(placed_at.x, placed_at.y, placed_at.z) == BlockRegistry.id_of("oak_planks"), "right click placed oak planks at %s" % str(placed_at))
	# A small hut built via the same API the player uses.
	var base := VC.block_pos(p.body.position) + Vector3i(-3, 0, -9)
	var gy := w.surface_y(base.x + 3, base.z + 3)
	base.y = gy + 1
	var planks := BlockRegistry.id_of("oak_planks")
	var bricks := BlockRegistry.id_of("bricks")
	var glass := BlockRegistry.id_of("glass")
	for x in 7:
		for z in 7:
			w.set_block(base.x + x, base.y - 1, base.z + z, bricks)
			for y in range(0, 5):
				var edge := x == 0 or z == 0 or x == 6 or z == 6
				var id := 0
				if edge:
					id = planks
					if y in [1, 2] and (x == 3 or z == 3):
						id = glass
				if y == 4:
					id = bricks
				w.set_block(base.x + x, base.y + y, base.z + z, id)
	w.set_block(base.x + 3, base.y, base.z + 6, 0)
	w.set_block(base.x + 3, base.y + 1, base.z + 6, 0)
	await _wait(1.0)
	_place_camera(p, w, Vector3(base.x + 3.5, base.y, base.z + 15.5))
	p.pitch = -0.15
	p.yaw = 0.0
	await _wait(1.5)
	await _shot("04_built_hut")

	# --- inventory screen
	g.hud._open_overlay(g.hud.inventory_screen)
	g.hud.inventory_screen.open()
	await _wait(0.5)
	await _shot("05_inventory")
	g.hud.inventory_screen.close()
	await _wait(0.2)

	# --- aerial overview
	p.flying = false
	p.frozen = true
	p.spawn_at(p.body.position + Vector3(0, 45, 20))
	p.pitch = -0.55
	await _wait(1.5)
	await _shot("06_aerial")

	# --- flowing liquids: a stepped stone fountain with water and lava
	var fz := Vector3i(base.x + 24, base.y + 14, base.z)
	var stone_id := BlockRegistry.id_of("stone")
	for x in range(-9, 10):
		for z in range(-9, 10):
			for y in range(0, 12):
				w.set_block(fz.x + x, fz.y + y, fz.z + z, 0)
			w.set_block(fz.x + x, fz.y - 1, fz.z + z, stone_id)
	for y in range(0, 4):
		w.set_block(fz.x, fz.y + y, fz.z, stone_id)
	w.set_block(fz.x, fz.y + 4, fz.z, BlockRegistry.WATER)
	w.set_block(fz.x + 6, fz.y, fz.z - 6, BlockRegistry.LAVA)
	await _wait(6.0)
	var wet := 0
	for x in range(-9, 10):
		for z in range(-9, 10):
			if w.get_block(fz.x + x, fz.y, fz.z + z) == BlockRegistry.WATER:
				wet += 1
	_check(wet > 40, "water flowed across the platform (%d wet cells)" % wet)
	_check(w.get_block(fz.x + 8, fz.y, fz.z - 6) == BlockRegistry.LAVA or w.get_block(fz.x + 7, fz.y, fz.z - 6) != 0, "lava spread")
	_place_camera(p, w, Vector3(fz.x + 0.5, fz.y + 6.0, fz.z + 14.5))
	p.yaw = 0.0
	p.pitch = -0.45
	await _wait(1.0)
	await _shot("06b_flowing_water")

	# --- creatures lined up on the stone platform; player hurt to show hearts
	g.mobs.enabled = false
	w.set_block(fz.x, fz.y + 4, fz.z, 0)
	await _wait(4.0)
	_check(w.get_block(fz.x + 3, fz.y, fz.z) != BlockRegistry.WATER, "water dried up after removing the source")
	var lineup := ["rotwalker", "bonecaster", "fusebloom", "skitterling", "mossback"]
	var made := []
	for i in lineup.size():
		var mpos := Vector3(fz.x - 6.5 + i * 3.2, fz.y + 0.01, fz.z + 6.5)
		for yy in range(0, 3):
			for xx in range(-1, 2):
				w.set_block(floori(mpos.x) + xx, fz.y + yy, floori(mpos.z), 0)
		var m: Mob = g.mobs.spawn(lineup[i], mpos)
		m.set_process(false)
		m.yaw = 0.0
		m.is_night = true
		m.update(0.0)
		m.rotation.y = 0.0
		made.append(m)
	_check(made.size() == 5, "spawned the five creatures")
	p.vitals.health = 13
	_place_camera(p, w, Vector3(fz.x + 0.0, fz.y, fz.z + 1.0))
	p.yaw = PI
	p.pitch = -0.12
	for m in made:
		m.rotation.y = 0.0
	await _wait(0.6)
	await _shot("06c_creatures_and_hearts")
	for m in made:
		m.queue_free()
	p.vitals.health = 20

	# --- underground: carve a cavity and look at the exposed rock and ores
	var c := Vector3i(feet.x, 24, feet.z)
	for x in range(-6, 7):
		for y in range(-2, 4):
			for z in range(-6, 7):
				w.set_block(c.x + x, c.y + y, c.z + z, 0)
	w.set_block(c.x, c.y + 3, c.z, BlockRegistry.id_of("glowstone_lamp"))
	await _wait(1.0)
	p.spawn_at(Vector3(c.x + 0.5, c.y - 2.0, c.z + 5.5))
	p.pitch = -0.1
	p.yaw = 0.0
	await _wait(1.5)
	await _shot("07_underground_ores")
	var ores := 0
	for x in range(-7, 8):
		for y in range(-3, 5):
			for z in range(-7, 8):
				if BlockRegistry.get_def(w.get_block(c.x + x, c.y + y, c.z + z)).key.ends_with("_ore"):
					ores += 1
	_log("ore blocks in the cavity walls: %d" % ores)

	# --- sunset and night
	_place_camera(p, w, Vector3(base.x + 3.5, base.y, base.z + 17.5))
	g.time_of_day = 0.735
	p.yaw = 0.0
	p.pitch = 0.05
	await _wait(1.0)
	await _shot("08_sunset")

	# --- biome tour: fly high over the new terrain in a few directions
	g.time_of_day = 0.42
	for i in 3:
		var tour := Vector3(base.x + 0.5 + (i - 1) * 400.0, 0, base.z + 0.5 + (i - 1) * -300.0)
		p.frozen = true
		w.focus_position = tour
		p.spawn_at(Vector3(tour.x, 150.0, tour.z))
		var tt := 0.0
		while tt < 40.0 and not (w.is_loaded_at(floori(tour.x), floori(tour.z)) and w.is_idle()):
			await get_tree().process_frame
			tt += get_process_delta_time()
		var sy := w.surface_y(floori(tour.x), floori(tour.z))
		p.spawn_at(Vector3(tour.x, maxf(sy, 64) + 28.0, tour.z))
		p.pitch = -0.4
		p.yaw = i * 1.3
		await _wait(1.5)
		var bname := BiomeRegistry.get_biome(w.get_column(Vector2i(floori(tour.x) >> 4, floori(tour.z) >> 4)).biomes[0]).display_name if w.get_column(Vector2i(floori(tour.x) >> 4, floori(tour.z) >> 4)) != null and not w.get_column(Vector2i(floori(tour.x) >> 4, floori(tour.z) >> 4)).biomes.is_empty() else "?"
		_log("tour %d biome %s" % [i, bname])
		await _shot("08%s_biome_tour_%d" % ["abc"[i], i])

	# --- other dimensions (pause-menu travel until portals exist)
	for dim in ["emberdeep", "skylands", "hollow_reach"]:
		g.travel_to(dim)
		_check(await _wait_ready(300.0), "arrived in %s" % dim)
		w = g.world
		p.frozen = true
		# Step back and up from the arrival point for a wider view.
		var arrive := p.body.position
		var cam := arrive + Vector3(-6.0, 5.0, -6.0)
		if dim == "emberdeep" or w.get_block(floori(cam.x), floori(cam.y), floori(cam.z)) != 0:
			cam = arrive + Vector3(0, 1.0, 0)
		p.spawn_at(cam)
		p.pitch = -0.1 if dim == "emberdeep" else -0.35
		p.yaw = 0.6 if dim == "emberdeep" else -2.36
		await _wait(1.5)
		_log("%s: player at %s" % [dim, str(p.body.position)])
		_check(arrive.y > 0.0 and w.get_block(floori(arrive.x), floori(arrive.y), floori(arrive.z)) == 0, "arrived standing in open air in %s" % dim)
		await _shot("08d_%s" % dim)
	g.travel_to("overworld")
	_check(await _wait_ready(300.0), "back in the overworld")
	w = g.world

	# --- save, quit to menu, reload and verify persistence
	g.time_of_day = 0.4
	p.frozen = false
	p.spawn_at(Vector3(base.x + 3.5, base.y + 0.01, base.z + 3.5))
	await _wait(0.6)
	var inv_count := p.inventory.count_of("bricks")
	var saved_pos := p.body.position
	g.save_and_quit()
	await _wait(1.0)
	_check(get_tree().current_scene != null and get_tree().current_scene.name == "MainMenu", "returned to main menu")
	await _shot("09_main_menu")
	GameState.play_world(folder)
	await _wait(0.5)
	_check(await _wait_ready(240.0), "world reloaded")
	g = _game()
	w = g.world
	p = g.player
	_check(w.get_block(base.x, base.y + 4, base.z) == bricks, "built roof persisted after reload")
	_check(w.get_block(base.x + 3, base.y + 1, base.z) == glass, "glass window persisted after reload")
	_check(placed_at == Vector3i.ZERO or w.get_block(placed_at.x, placed_at.y, placed_at.z) == planks, "hand-placed block persisted")
	_check(p.inventory.count_of("bricks") == inv_count, "inventory persisted (%d bricks)" % p.inventory.count_of("bricks"))
	_check(p.body.position.distance_to(saved_pos) < 0.05, "player position persisted (%s vs %s)" % [str(p.body.position), str(saved_pos)])
	await _wait(0.5)
	await _shot("10_after_reload")
	_log("RESULT: %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	var f := FileAccess.open(out_dir.path_join("demo_log.txt"), FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	f.close()
	g.save_and_quit()
	await _wait(0.5)
	get_tree().quit(0 if _fail == 0 else 1)
