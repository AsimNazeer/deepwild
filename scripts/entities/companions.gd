class_name Companions
extends RefCounted
## What a right-click on a pet or mount does (Phase 17, shared with
## joiners in Phase 19): tame, heal, saddle, ride, sit / follow, or feed.
## `actor` is the player (or a joiner's stand-in on the host). Returns
## {done, notice, consume, mount}; the caller uses up the item, shows the
## notice and gets on.


static func use(actor: Node, mob: Mob, held: String, creative: bool) -> Dictionary:
	var r := {"done": false, "notice": "", "consume": false, "mount": false, "seat": 0}
	if mob == null or mob.vitals.dead or not (mob.def.pet or mob.def.rideable):
		return r
	if mob.is_baby():
		return _feed(r, mob, held)
	var nm := mob.def.display_name
	if not mob.is_tamed():
		if held != mob.def.tame_item:
			if held == "" and mob.def.rideable:
				r.done = true
				r.notice = Lang.f("Win the %s over with an %s first", [nm, ItemRegistry.get_item(mob.def.tame_item).display_name])
				return r
			return _feed(r, mob, held)
		r.done = true
		r.consume = not creative
		if mob.try_tame(actor, 0.0 if creative else -1.0):
			r.notice = Lang.f("The %s is now yours!", [nm])
		else:
			r.notice = Lang.f("The %s is not sure about you yet", [nm])
		return r
	if held in mob.def.heal_foods and mob.heal_with(held):
		r.done = true
		r.consume = not creative
		return r
	# Phase 23: anyone may sit behind the rider of a saddled mount.
	if held == "" and mob.def.rideable and mob.saddled and mob.rider != null and is_instance_valid(mob.rider) \
			and mob.rider != actor and mob.passenger == null:
		r.done = true
		r.mount = true
		r.seat = 1
		return r
	if not mob.is_owned_by(actor):
		r.done = true
		r.notice = Lang.f("This %s belongs to %s", [nm, mob.tamer])
		return r
	if mob.def.rideable:
		if not mob.saddled:
			r.done = true
			if held == "saddle":
				mob.saddled = true
				mob.refresh_gear()
				Sfx.play("click", mob.body.position, -2.0, 0.7)
				r.consume = not creative
			else:
				r.notice = Lang.f("Put a Saddle on the %s to ride it", [nm])
			return r
		if held in mob.def.food:
			return _feed(r, mob, held)
		if mob.rider == null:
			r.done = true
			r.mount = true
		return r
	if mob.def.pet:
		mob.toggle_sit()
		r.done = true
		r.notice = Lang.f("%s: sitting" if mob.sitting else "%s: following you", [nm])
	return r


## Breeding food (Sungrain for Gallopers).
static func _feed(r: Dictionary, mob: Mob, held: String) -> Dictionary:
	if held != "" and held in mob.def.food and mob.feed(held):
		r.done = true
		r.consume = true
	return r
