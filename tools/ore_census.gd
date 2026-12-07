extends SceneTree
## Counts ores over a grid of columns: godot --headless --path . -s res://tools/ore_census.gd


func _initialize() -> void:
	ItemRegistry.init()


var _done := false


func _process(_d: float) -> bool:
	if _done:
		return false
	_done = true
	var g := OverworldGen.new(777777)
	var em := BlockRegistry.id_of("emerald_ore")
	var di := BlockRegistry.id_of("diamond_ore")
	var ddi := BlockRegistry.id_of("deep_diamond_ore")
	var n := 0
	var mtn := 0
	var e := 0
	var d := 0
	var e_mtn := 0
	for cz in range(-12, 12):
		for cx in range(-12, 12):
			var res: Array = g.generate_column(cx * 7, cz * 7)
			var b: PackedInt32Array = res[0]
			var ce := b.count(em)
			e += ce
			d += b.count(di) + b.count(ddi)
			n += 1
			var bn: String = BiomeRegistry.get_biome(res[1][136]).key
			if ce > 0 or bn.contains("mountain") or bn.contains("peaks"):
				mtn += 1
				e_mtn += ce
	print("columns %d  diamond %d (%.2f/col)  emerald %d (%.2f/col)  mountain-ish cols %d emerald/mtn col %.2f" % [n, d, float(d) / n, e, float(e) / n, mtn, float(e_mtn) / maxi(mtn, 1)])
	quit(0)
	return false
