class_name Commands
extends RefCounted
## Chat commands for creative play and world editing (Phase 11).
## Most need creative mode; world edits are made by whoever owns the world
## (single player or the host). Each command returns the reply lines.
##
## World editor: hold the Builder's Wand (creative), left-click a block for
## corner 1 and right-click for corner 2, then /fill, /replace, /copy,
## /paste and /undo work on that box.

const MAX_EDIT := 65536
const HELP := [
	"/give <item> [count]   /clear   /heal   /kill",
	"/gamemode survival|creative   /tp <x> <y> <z>   /tp <player>",
	"/summon <creature>   /effect <name> [seconds]   /time ...   /weather ...",
	"/pos1 /pos2 (or the Builder's Wand)   /fill <block>   /replace <old> <new>",
	"/copy   /paste   /undo   /seed   /pvp on|off   /help",
	"/village (creative: go to the nearest village)   /waypoint add|remove|list [name]",
]
const NEEDS_CREATIVE := ["give", "tp", "summon", "effect", "fill", "replace", "copy", "paste", "undo", "pos1", "pos2", "heal"]
const WORLD_EDITS := ["fill", "replace", "paste", "undo", "summon"]


## Handles `text` (without the leading "/"). Returns [] when the command is
## not one of these (the caller handles it).
static func run(game: Node, text: String, is_client: bool = false) -> Array:
	var parts := text.strip_edges().split(" ", false)
	if parts.is_empty():
		return []
	var cmd := parts[0].to_lower()
	var args := parts.slice(1)
	var p: Player = game.player if game != null else null
	if p == null:
		return ["No player"]
	if cmd == "help":
		return HELP
	if cmd == "seed":
		return ["Seed: %d" % game.world.world_seed]
	if cmd == "pvp":
		if is_client:
			return ["Only the host can change this"]
		if args.is_empty() or not args[0] in ["on", "off"]:
			return ["Players can hurt each other: %s. Use /pvp on or /pvp off" % ("on" if bool(game.pvp) else "off")]
		game.pvp = args[0] == "on"
		var gs = game.get_tree().root.get_node_or_null("GameState")
		if gs != null and gs.net != null and gs.net.is_host():
			gs.net.broadcast_notice("Players can hurt each other: %s" % args[0])
		return ["Players can hurt each other: %s" % args[0]]
	if cmd == "gamemode":
		if is_client:
			return ["Only the host can change game modes"]
		if args.is_empty() or not args[0] in ["survival", "creative"]:
			return ["Use /gamemode survival or /gamemode creative"]
		game.set_game_mode(args[0])
		return ["Game mode: %s" % args[0]]
	if cmd == "kill":
		p.vitals.invuln = 0.0
		var was := p.vitals.vulnerable
		p.vitals.vulnerable = true
		p.vitals.damage(1000, "void")
		p.vitals.vulnerable = was
		return []
	if cmd == "waypoint" or cmd == "wp":
		return waypoint_command(p, args)
	if cmd == "village":
		if not p.is_creative():
			return ["/village needs creative mode"]
		return [game.teleport_to_village()]
	if cmd == "clear":
		p.inventory.clear()
		return ["Inventory cleared"]
	if not cmd in NEEDS_CREATIVE:
		return []
	if not p.is_creative():
		return ["/%s needs creative mode" % cmd]
	if is_client and cmd in WORLD_EDITS:
		return ["Only the host can use /%s" % cmd]
	match cmd:
		"give":
			if args.is_empty():
				return ["Use /give <item> [count]"]
			var key := find_item(String(args[0]))
			if key == "":
				return ["No item called %s" % args[0]]
			var n := clampi(int(args[1]) if args.size() > 1 else 1, 1, 64 * 36)
			var left := p.inventory.add_item(key, n)
			return ["Gave %d %s" % [n - left, ItemRegistry.get_item(key).display_name]]
		"heal":
			p.vitals.heal(p.vitals.max_health)
			p.vitals.hunger = Vitals.MAX_HUNGER
			return ["Healed"]
		"tp":
			if args.size() == 3 and args[0].is_valid_float() and args[1].is_valid_float() and args[2].is_valid_float():
				var to := Vector3(float(args[0]), float(args[1]), float(args[2]))
				to.y = clampf(to.y, 1.0, VC.WORLD_HEIGHT - 2)
				p.spawn_at(to)
				return ["Teleported to %d %d %d" % [to.x, to.y, to.z]]
			if args.size() == 1:
				for o in game.get_tree().get_nodes_in_group("player"):
					if o == p or not "player_name" in o or o.body == null:
						continue
					if String(o.player_name).to_lower() == String(args[0]).to_lower():
						p.spawn_at(o.body.position + Vector3(1, 0, 0))
						return ["Teleported to %s" % o.player_name]
				return ["No player called %s" % args[0]]
			return ["Use /tp <x> <y> <z> or /tp <player>"]
		"summon":
			if args.is_empty() or MobRegistry.get_def(String(args[0]).to_lower()) == null:
				return ["Creatures: " + ", ".join(MobRegistry.keys())]
			var at := p.body.position + p.look_direction() * Vector3(3, 0, 3)
			var m: Mob = game.mobs.spawn(String(args[0]).to_lower(), at + Vector3(0, 0.5, 0))
			if m.def.trader:
				m.home = m.body.position
			return ["Summoned %s" % m.def.display_name]
		"effect":
			if args.is_empty():
				return ["Effects: " + ", ".join(Brewing.EFFECT_NAMES.keys()) + " (or clear)"]
			if args[0] == "clear":
				p.vitals.effects.clear()
				return ["Effects cleared"]
			if not Brewing.EFFECT_NAMES.has(String(args[0])):
				return ["Effects: " + ", ".join(Brewing.EFFECT_NAMES.keys())]
			p.vitals.add_effect(String(args[0]), clampf(float(args[1]) if args.size() > 1 else 60.0, 1.0, 3600.0))
			return ["%s for %d s" % [Brewing.EFFECT_NAMES[args[0]], int(float(args[1]) if args.size() > 1 else 60.0)]]
		"pos1", "pos2":
			var at2 := Vector3i(p.body.position.floor())
			if p.target != null:
				at2 = p.target.block
			if cmd == "pos1":
				p.sel_a = at2
			else:
				p.sel_b = at2
			return ["Corner %s: %d %d %d%s" % [cmd.substr(3), at2.x, at2.y, at2.z, selection_text(p)]]
		"fill":
			if args.is_empty():
				return ["Use /fill <block> (air clears)"]
			var id := find_block(String(args[0]))
			if id < 0:
				return ["No block called %s" % args[0]]
			return [edit_box(game, p, func(_old: int) -> int: return id)]
		"replace":
			if args.size() < 2:
				return ["Use /replace <old block> <new block>"]
			var from := find_block(String(args[0]))
			var to2 := find_block(String(args[1]))
			if from < 0 or to2 < 0:
				return ["Unknown block"]
			return [edit_box(game, p, func(old: int) -> int: return to2 if (old & 0xFFFF) == from else old)]
		"copy":
			var box := selection(p)
			if box.is_empty():
				return ["Select two corners first (Builder's Wand, /pos1, /pos2)"]
			var mn: Vector3i = box[0]
			var mx: Vector3i = box[1]
			var size := mx - mn + Vector3i.ONE
			if size.x * size.y * size.z > MAX_EDIT:
				return ["Too big (max %d blocks)" % MAX_EDIT]
			var data := PackedInt32Array()
			for y in size.y:
				for z in size.z:
					for x in size.x:
						data.append(maxi(0, game.world.get_raw(mn.x + x, mn.y + y, mn.z + z)))
			p.clipboard = {"size": size, "data": data, "offset": mn - Vector3i(p.body.position.floor())}
			return ["Copied %d blocks" % data.size()]
		"paste":
			if p.clipboard.is_empty():
				return ["Nothing copied yet (/copy)"]
			var size2: Vector3i = p.clipboard["size"]
			var data2: PackedInt32Array = p.clipboard["data"]
			var origin: Vector3i = Vector3i(p.body.position.floor()) + Vector3i(p.clipboard["offset"])
			var undo := []
			var i := 0
			for y in size2.y:
				for z in size2.z:
					for x in size2.x:
						var w := origin + Vector3i(x, y, z)
						var old2: int = game.world.get_raw(w.x, w.y, w.z)
						if old2 >= 0 and old2 != data2[i]:
							undo.append([w, old2])
							game.world.set_raw(w.x, w.y, w.z, data2[i])
						i += 1
			p.undo_stack.append(undo)
			return ["Pasted %d blocks" % data2.size()]
		"undo":
			if p.undo_stack.is_empty():
				return ["Nothing to undo"]
			var list: Array = p.undo_stack.pop_back()
			for e in list:
				game.world.set_raw(e[0].x, e[0].y, e[0].z, e[1])
			return ["Undid %d blocks" % list.size()]
	return []


## [min, max] corners of the selection, or [].
static func selection(p: Player) -> Array:
	if p.sel_a == Vector3i.MIN or p.sel_b == Vector3i.MIN:
		return []
	return [Vector3i(mini(p.sel_a.x, p.sel_b.x), mini(p.sel_a.y, p.sel_b.y), mini(p.sel_a.z, p.sel_b.z)),
			Vector3i(maxi(p.sel_a.x, p.sel_b.x), maxi(p.sel_a.y, p.sel_b.y), maxi(p.sel_a.z, p.sel_b.z))]


static func selection_text(p: Player) -> String:
	var box := selection(p)
	if box.is_empty():
		return ""
	var s: Vector3i = box[1] - box[0] + Vector3i.ONE
	return " (selection %dx%dx%d = %d blocks)" % [s.x, s.y, s.z, s.x * s.y * s.z]


## Changes every block in the selection with `f(old_raw) -> new_raw`.
static func edit_box(game: Node, p: Player, f: Callable) -> String:
	var box := selection(p)
	if box.is_empty():
		return "Select two corners first (Builder's Wand, /pos1, /pos2)"
	var mn: Vector3i = box[0]
	var mx: Vector3i = box[1]
	var s := mx - mn + Vector3i.ONE
	if s.x * s.y * s.z > MAX_EDIT:
		return "Too big (max %d blocks)" % MAX_EDIT
	var undo := []
	for y in range(mn.y, mx.y + 1):
		for z in range(mn.z, mx.z + 1):
			for x in range(mn.x, mx.x + 1):
				var old: int = game.world.get_raw(x, y, z)
				if old < 0:
					continue
				var nw: int = f.call(old)
				if nw != old and game.world.set_raw(x, y, z, nw):
					undo.append([Vector3i(x, y, z), old])
	p.undo_stack.append(undo)
	if p.undo_stack.size() > 10:
		p.undo_stack.pop_front()
	return "Changed %d blocks" % undo.size()


static func find_item(name: String) -> String:
	var n := name.to_lower().replace(" ", "_")
	if ItemRegistry.exists(n):
		return n
	for k in ItemRegistry.order:
		if ItemRegistry.get_item(k).display_name.to_lower().replace(" ", "_") == n:
			return k
	return ""


static func find_block(name: String) -> int:
	var n := name.to_lower()
	if n == "air":
		return 0
	var d := BlockRegistry.get_by_key(n)
	return d.id if d != null and d.render != BlockDef.Render.NONE else -1


static func waypoint_command(p: Player, args: Array) -> Array:
	var sub := String(args[0]).to_lower() if not args.is_empty() else "list"
	var wname := " ".join(args.slice(1)).strip_edges()
	match sub:
		"add", "set":
			if wname == "":
				return ["Use /waypoint add <name>"]
			if p.add_waypoint(wname, p.body.position):
				return ["Waypoint %s added" % wname]
			return ["You can keep up to %d waypoints" % Player.MAX_WAYPOINTS]
		"remove", "delete", "del":
			if p.remove_waypoint(wname):
				return ["Waypoint %s removed" % wname]
			return ["No waypoint called %s" % wname]
		_:
			var here := p.waypoints_here()
			if here.is_empty():
				return ["No waypoints here. Use /waypoint add <name>"]
			var out := []
			for w in here:
				var wp := Player.waypoint_pos(w)
				out.append("%s: %d %d %d (%d m)" % [w["name"], wp.x, wp.y, wp.z, roundi(wp.distance_to(p.body.position))])
			return out

