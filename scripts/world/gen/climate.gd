class_name Climate
extends RefCounted
## Seed-driven climate model for the overworld. Six smooth 2D noise fields
## (continentalness, erosion, peaks/valleys, temperature, humidity,
## "weirdness") define terrain height continuously, so biome borders never
## create cliffs; the biome is then chosen from climate + height.
## Every world uses the same biome library, but placement/size/terrain vary
## with the seed and GenSettings.biome_scale.

var settings: GenSettings
var world_seed := 0
var _cont := FastNoiseLite.new()
var _eros := FastNoiseLite.new()
var _peaks := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _temp := FastNoiseLite.new()
var _humid := FastNoiseLite.new()
var _weird := FastNoiseLite.new()
var _river := FastNoiseLite.new()
var _lake := FastNoiseLite.new()

var B := {}   # biome key -> id (cached)
var _fallback := PackedInt32Array()

# Continentalness -> base height spline.
const SPLINE_X := [-1.0, -0.55, -0.3, -0.18, -0.1, 0.05, 0.3, 0.6, 1.0]
const SPLINE_Y := [28.0, 36.0, 50.0, 59.0, 65.0, 68.0, 76.0, 90.0, 106.0]


func _init(p_seed: int, p_settings: GenSettings) -> void:
	world_seed = p_seed
	settings = p_settings
	var s := 1.0 / settings.biome_scale
	_setup(_cont, 11, 0.0011 * s, 5)
	_setup(_eros, 12, 0.0016 * s, 3)
	_setup(_peaks, 13, 0.0038, 4)
	_setup(_hills, 14, 0.012, 4)
	_setup(_temp, 15, 0.0010 * s, 3)
	_setup(_humid, 16, 0.0012 * s, 3)
	_setup(_weird, 17, 0.0020 * s, 3)
	_setup(_river, 18, 0.0021 * s, 2)
	_setup(_lake, 19, 0.009, 2)
	BiomeRegistry.init()
	for b in BiomeRegistry.biomes:
		B[b.key] = b.id
	_fallback.resize(BiomeRegistry.biomes.size())
	for b in BiomeRegistry.biomes:
		_fallback[b.id] = _resolve(b)


func _setup(n: FastNoiseLite, salt: int, freq: float, octaves: int) -> void:
	n.seed = hash(str(world_seed) + "#" + str(salt))
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves


## Replacement for disabled biomes (same category first, then plains/ocean).
func _resolve(b: BiomeRegistry.Biome) -> int:
	if not settings.disabled_biomes.has(b.key):
		return b.id
	var chain := {"water": ["ocean", "plains"], "cold": ["snowy_plains", "taiga", "plains"],
		"hot": ["savanna", "desert", "plains"], "mountain": ["mountains", "plains"],
		"special": ["forest", "plains"], "temperate": ["plains", "forest"]}
	for k in chain.get(b.category, ["plains"]):
		if not settings.disabled_biomes.has(k):
			return B[k]
	return B["plains"]


static func _spline(x: float) -> float:
	if x <= SPLINE_X[0]:
		return SPLINE_Y[0]
	for i in range(1, SPLINE_X.size()):
		if x <= SPLINE_X[i]:
			var t: float = (x - SPLINE_X[i - 1]) / (SPLINE_X[i] - SPLINE_X[i - 1])
			return lerpf(SPLINE_Y[i - 1], SPLINE_Y[i], t)
	return SPLINE_Y[SPLINE_Y.size() - 1]


## Returns Vector2i(surface_height, biome_id) for a world column.
func column(wx: int, wz: int) -> Vector2i:
	var c := _cont.get_noise_2d(wx, wz) * 1.15
	var e := _eros.get_noise_2d(wx, wz)
	var w := _weird.get_noise_2d(wx, wz)
	var pv := 1.0 - absf(_peaks.get_noise_2d(wx, wz))
	var base := _spline(c)
	var mount := smoothstep(0.0, 0.5, c) * (1.0 - smoothstep(-0.45, 0.3, e))
	var land := smoothstep(-0.2, -0.05, c)
	var h := base
	h += _hills.get_noise_2d(wx, wz) * (4.0 + 9.0 * (1.0 - smoothstep(-0.2, 0.6, e))) * land
	h += mount * pv * pv * 115.0 * settings.terrain_scale
	# Mushroom islands rise out of the deep ocean where "weirdness" peaks.
	var mushroom := c < -0.35 and w > 0.72
	if mushroom:
		h = maxf(h, VC.SEA_LEVEL + 2.0 + (w - 0.72) * 70.0)
	# Rivers: a thin band of the river noise carves a smooth valley.
	var river := false
	var rv := absf(_river.get_noise_2d(wx, wz))
	var rw := 0.032
	if c > -0.15 and mount < 0.55 and rv < rw and not mushroom:
		var t := 1.0 - rv / rw
		t = t * t * (3.0 - 2.0 * t)
		h = lerpf(h, VC.SEA_LEVEL - 3.0, t)
		river = rv < rw * 0.5
	# Lakes: occasional inland depressions that fill to sea level.
	var lake := false
	var ln := _lake.get_noise_2d(wx, wz)
	if not river and c > 0.0 and mount < 0.2 and ln > 0.62:
		var t2 := clampf((ln - 0.62) / 0.15, 0.0, 1.0)
		h = lerpf(h, VC.SEA_LEVEL - 4.0, t2)
		lake = h < VC.SEA_LEVEL
	var temp := _temp.get_noise_2d(wx, wz) * 1.25 - maxf(0.0, h - 110.0) / 120.0
	var humid := _humid.get_noise_2d(wx, wz) * 1.25
	var hi := int(h)
	var biome := _pick(hi, c, e, w, temp, humid, mount, river, lake, mushroom)
	biome = _fallback[biome]
	# Biome-specific shaping (terraced mesas).
	if biome == B["badlands"] or biome == B["dry_plateaus"]:
		var plateau := smoothstep(0.35, 0.8, temp) * smoothstep(0.2, -0.4, humid)
		var terr := floorf(h / 7.0) * 7.0 + smoothstep(0.0, 1.0, fposmod(h, 7.0) / 7.0) * 2.0
		hi = int(lerpf(h, terr + 10.0 * plateau, plateau))
	return Vector2i(clampi(hi, 6, VC.WORLD_HEIGHT - 24), biome)


func _pick(h: int, c: float, e: float, w: float, t: float, hu: float, mount: float,
		river: bool, lake: bool, mushroom: bool) -> int:
	var sea := VC.SEA_LEVEL
	if mushroom and h >= sea:
		return B["mushroom_island"]
	if river and h < sea:
		return B["frozen_river"] if t < -0.45 else B["river"]
	if lake:
		return B["lakes"]
	if h < sea - 16:
		return B["frozen_ocean"] if t < -0.5 else B["deep_ocean"]
	if h < sea - 1:
		if t < -0.5:
			return B["frozen_ocean"]
		if t > 0.45:
			return B["coral_reef"] if (w > 0.25 and h > sea - 12) else B["warm_ocean"]
		return B["ocean"]
	if h <= sea + 2 and c < 0.0:
		return B["snowy_beach"] if t < -0.45 else B["beach"]
	# Volcanic regions in hot, weird, high continentalness.
	if w > 0.62 and t > 0.25 and c > 0.3:
		return B["volcanic"]
	if h > 118 or mount > 0.6:
		if h > 165:
			if t > 0.55 and hu < -0.2:
				return B["desert_mountains"]
			return B["jagged_peaks"] if t < 0.1 else B["stony_peaks"]
		if t < -0.35:
			return B["snowy_mountains"]
		if t > 0.55 and hu < -0.2:
			return B["desert_mountains"]
		if hu > 0.15 and e > -0.1:
			return B["meadow"]
		if w > 0.3 and w < 0.55 and t > -0.1 and t < 0.4:
			return B["cherry_blossom"]
		return B["mountains"]
	if t < -0.5:
		if hu < -0.3 and w > 0.35:
			return B["ice_spikes"]
		return B["snowy_forest"] if hu > 0.1 else B["snowy_plains"]
	if t < -0.15:
		return B["taiga"] if hu > -0.25 else B["plains"]
	if t < 0.35:
		if hu < -0.35:
			return B["plains"]
		if hu < -0.05:
			return B["flower_forest"] if w > 0.45 else B["plains"]
		if hu < 0.25:
			if w < -0.35:
				return B["birch_forest"]
			if h > 82 and w > 0.3 and w < 0.55:
				return B["cherry_blossom"]
			return B["forest"]
		if hu < 0.5:
			if w > 0.6:
				return B["ancient_forest"]
			return B["dark_forest"] if w > 0.15 else B["dense_forest"]
		return B["swamp"] if h <= sea + 5 else B["dark_forest"]
	if t < 0.6:
		if hu < -0.3:
			return B["savanna"]
		if hu < 0.2:
			return B["plains"] if w < 0.0 else B["savanna"]
		return B["bamboo_jungle"] if w > 0.4 else B["jungle"]
	if hu < -0.1:
		if c > 0.3 and hu < -0.4:
			return B["badlands"]
		if h > 88:
			return B["dry_plateaus"]
		return B["desert"]
	if hu < 0.2:
		return B["savanna"]
	return B["bamboo_jungle"] if w > 0.4 else B["jungle"]
