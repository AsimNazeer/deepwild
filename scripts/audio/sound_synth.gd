class_name SoundSynth
extends RefCounted
## Every Deepwild sound is made here from noise and simple waves (no sound
## files), so all of it is original. Sounds are built the first time they
## are needed and kept. 22 kHz mono, 16 bit.

const RATE := 22050

static var _cache := {}


## The sound called `key`, e.g. "step_grass", "break_stone", "explosion".
static func get_sound(key: String) -> AudioStreamWAV:
	if _cache.has(key):
		return _cache[key]
	var s := _make(key)
	_cache[key] = s
	return s


static func has_sound(key: String) -> bool:
	return _make_samples(key, true).size() > 0 or _cache.has(key)


static func _make(key: String) -> AudioStreamWAV:
	var data := _make_samples(key, false)
	var loop := key.begins_with("amb_")
	return to_wav(data, loop)


## Float samples -> 16-bit WAV stream.
static func to_wav(data: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = data.size()
	return w


# ------------------------------------------------------------------ building blocks

static func _rng(key: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash(key)
	return r


static func _buf(sec: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * RATE))
	return b


## Adds a noise burst: `lp` 0..1 smooths it (higher = darker), `hp` removes
## the low end, `attack`/`decay` in seconds.
static func _noise(b: PackedFloat32Array, r: RandomNumberGenerator, start: float, dur: float, amp: float,
		lp: float, hp: float = 0.0, attack: float = 0.003, decay: float = -1.0) -> void:
	var i0 := int(start * RATE)
	var n := int(dur * RATE)
	var y := 0.0
	var prev := 0.0
	if decay < 0.0:
		decay = dur * 0.35
	for i in n:
		var t := float(i) / RATE
		var env := minf(1.0, t / maxf(attack, 0.0001)) * exp(-t / decay)
		y = y * lp + r.randf_range(-1.0, 1.0) * (1.0 - lp)
		var out := y - prev * hp
		prev = y
		var k := i0 + i
		if k < b.size():
			b[k] += out * env * amp


## Adds a tone sliding from f0 to f1 Hz. wave: 0 sine, 1 triangle, 2 square.
static func _tone(b: PackedFloat32Array, start: float, dur: float, f0: float, f1: float, amp: float,
		wave: int = 0, attack: float = 0.005, decay: float = -1.0) -> void:
	var i0 := int(start * RATE)
	var n := int(dur * RATE)
	var ph := 0.0
	if decay < 0.0:
		decay = dur * 0.4
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(f0, f1, t / dur)
		ph += f / RATE
		var x := fmod(ph, 1.0)
		var v := 0.0
		match wave:
			1: v = 4.0 * absf(x - 0.5) - 1.0
			2: v = 1.0 if x < 0.5 else -1.0
			_: v = sin(x * TAU)
		var env := minf(1.0, t / maxf(attack, 0.0001)) * exp(-t / decay)
		var k := i0 + i
		if k < b.size():
			b[k] += v * env * amp


## Plucked string (Karplus-Strong).
static func _pluck(b: PackedFloat32Array, r: RandomNumberGenerator, start: float, freq: float, amp: float, damp: float = 0.996) -> void:
	var period := maxi(2, int(RATE / freq))
	var ring := PackedFloat32Array()
	ring.resize(period)
	for i in period:
		ring[i] = r.randf_range(-1.0, 1.0)
	var i0 := int(start * RATE)
	var idx := 0
	for i in range(i0, b.size()):
		var nxt := (idx + 1) % period
		var v := ring[idx]
		ring[idx] = (ring[idx] + ring[nxt]) * 0.5 * damp
		idx = nxt
		b[i] += v * amp


static func _normalize(b: PackedFloat32Array, peak: float = 0.9) -> PackedFloat32Array:
	var m := 0.0001
	for v in b:
		m = maxf(m, absf(v))
	var k := peak / m
	for i in b.size():
		b[i] *= k
	return b


## Seamless loop: the last half second is blended into the start and cut.
static func _loopify(b: PackedFloat32Array, sec: float = 0.5) -> PackedFloat32Array:
	var n := mini(int(sec * RATE), b.size() / 3)
	var L := b.size()
	for i in n:
		var f := float(i) / n
		b[i] = b[i] * f + b[L - n + i] * (1.0 - f)
	b.resize(L - n)
	return b


## Fades the ends so loops and cut sounds do not click.
static func _fade(b: PackedFloat32Array, sec: float = 0.01) -> PackedFloat32Array:
	var n := mini(int(sec * RATE), b.size() / 2)
	for i in n:
		var f := float(i) / n
		b[i] *= f
		b[b.size() - 1 - i] *= f
	return b


# ------------------------------------------------------------------ materials

## [brightness 0..1 (lp), body thump Hz (0 none), grains, length]
const MATERIALS := {
	"stone":  [0.35, 0.0, 1, 0.09],
	"grass":  [0.75, 0.0, 4, 0.12],
	"wood":   [0.55, 190.0, 1, 0.1],
	"sand":   [0.6, 0.0, 6, 0.13],
	"gravel": [0.3, 0.0, 7, 0.12],
	"snow":   [0.85, 0.0, 5, 0.14],
	"cloth":  [0.92, 0.0, 2, 0.12],
	"glass":  [0.2, 0.0, 1, 0.08],
}


static func _material_sound(kind: String, mat: String, r: RandomNumberGenerator) -> PackedFloat32Array:
	var m: Array = MATERIALS.get(mat, MATERIALS.stone)
	var lp: float = m[0]
	var thump: float = m[1]
	var grains: int = m[2]
	var length: float = m[3]
	var scale: float = {"step": 1.0, "hit": 0.6, "break": 2.4, "place": 1.3}.get(kind, 1.0)
	var b := _buf(length * scale + 0.05)
	var amp: float = {"step": 0.5, "hit": 0.35, "break": 0.8, "place": 0.7}.get(kind, 0.5)
	var hp := 0.6 if mat in ["stone", "gravel", "glass"] else 0.2
	_noise(b, r, 0.0, length * scale, amp, lp, hp, 0.002, length * scale * 0.3)
	for g in grains * (3 if kind == "break" else 1):
		_noise(b, r, r.randf_range(0.0, length * scale * 0.8), 0.02, amp * 0.5, lp * 0.8, hp, 0.001, 0.008)
	if thump > 0.0 or kind == "place":
		var f := thump if thump > 0.0 else 140.0
		_tone(b, 0.0, 0.12, f * 1.2, f * 0.8, amp * 0.8, 0, 0.002, 0.03)
	if mat == "glass":
		for k in (6 if kind == "break" else 1):
			var f2 := r.randf_range(2400.0, 4200.0)
			_tone(b, r.randf_range(0.0, 0.08 * scale), 0.25, f2, f2 * 0.97, 0.25, 0, 0.001, 0.05)
	if kind == "break":
		# A few falling crumbs after the crack.
		for k in 5:
			_noise(b, r, r.randf_range(0.08, length * scale), 0.03, amp * 0.3, lp, hp, 0.001, 0.01)
	return _fade(_normalize(b, {"step": 0.35, "hit": 0.3, "break": 0.75, "place": 0.55}.get(kind, 0.5)), 0.004)


# ------------------------------------------------------------------ the catalogue

static func _make_samples(key: String, probe: bool) -> PackedFloat32Array:
	var r := _rng(key)
	var parts := key.split("_", true, 1)
	if parts.size() == 2 and parts[0] in ["step", "hit", "break", "place"]:
		if not MATERIALS.has(parts[1]):
			return PackedFloat32Array()
		return PackedFloat32Array([0.0]) if probe else _material_sound(parts[0], parts[1], r)
	if probe:
		return PackedFloat32Array([0.0]) if key in KEYS else PackedFloat32Array()
	var b := PackedFloat32Array()
	match key:
		"hurt":
			b = _buf(0.22)
			_tone(b, 0.0, 0.2, 520.0, 260.0, 0.6, 1, 0.004, 0.08)
			_tone(b, 0.0, 0.2, 260.0, 130.0, 0.3, 2, 0.004, 0.06)
			_noise(b, r, 0.0, 0.05, 0.3, 0.5)
		"mob_hurt":
			b = _buf(0.25)
			_tone(b, 0.0, 0.24, 300.0, 170.0, 0.5, 2, 0.004, 0.08)
			_tone(b, 0.0, 0.24, 151.0, 90.0, 0.4, 1, 0.004, 0.1)
			_noise(b, r, 0.0, 0.08, 0.35, 0.6)
		"mob_death":
			b = _buf(0.7)
			_tone(b, 0.0, 0.65, 260.0, 60.0, 0.55, 2, 0.01, 0.25)
			_tone(b, 0.0, 0.65, 131.0, 40.0, 0.4, 1, 0.01, 0.3)
			_noise(b, r, 0.1, 0.5, 0.25, 0.8, 0.0, 0.05, 0.2)
		"grazer_call":
			b = _buf(0.6)
			_tone(b, 0.0, 0.55, 180.0, 150.0, 0.5, 1, 0.05, 0.3)
			_tone(b, 0.0, 0.55, 362.0, 300.0, 0.2, 0, 0.05, 0.3)
		"eat":
			b = _buf(0.5)
			for k in 3:
				_noise(b, r, k * 0.15, 0.08, 0.6, 0.45, 0.4, 0.002, 0.025)
		"burp":
			b = _buf(0.3)
			_tone(b, 0.0, 0.28, 110.0, 80.0, 0.6, 2, 0.02, 0.12)
		"splash":
			b = _buf(0.6)
			_noise(b, r, 0.0, 0.55, 0.8, 0.55, 0.3, 0.005, 0.15)
			for k in 8:
				var f := r.randf_range(500.0, 1400.0)
				_tone(b, r.randf_range(0.05, 0.4), 0.06, f, f * 1.6, 0.15, 0, 0.001, 0.02)
		"explosion":
			b = _buf(1.6)
			_noise(b, r, 0.0, 1.5, 1.0, 0.94, 0.0, 0.004, 0.35)
			_noise(b, r, 0.0, 0.3, 0.6, 0.6, 0.2, 0.001, 0.05)
			_tone(b, 0.0, 1.2, 70.0, 35.0, 0.7, 0, 0.004, 0.4)
		"fuse":
			b = _buf(1.5)
			_noise(b, r, 0.0, 1.5, 0.5, 0.1, 0.8, 0.3, 3.0)
		"bow":
			b = _buf(0.45)
			_pluck(b, r, 0.0, 196.0, 0.5, 0.99)
			_noise(b, r, 0.0, 0.25, 0.25, 0.3, 0.7, 0.03, 0.08)
		"arrow_hit":
			b = _buf(0.15)
			_noise(b, r, 0.0, 0.12, 0.6, 0.5, 0.3, 0.001, 0.03)
			_tone(b, 0.0, 0.12, 240.0, 180.0, 0.4, 1, 0.001, 0.04)
		"pickup":
			b = _buf(0.12)
			_tone(b, 0.0, 0.1, 700.0, 1300.0, 0.5, 0, 0.002, 0.05)
		"click":
			b = _buf(0.04)
			_tone(b, 0.0, 0.035, 1800.0, 1500.0, 0.5, 1, 0.001, 0.01)
		"swing":
			b = _buf(0.18)
			_noise(b, r, 0.0, 0.16, 0.4, 0.5, 0.6, 0.06, 0.05)
		"rift":
			b = _buf(1.6)
			for k in 5:
				var f := 220.0 * pow(1.5, k)
				_tone(b, k * 0.08, 1.4, f, f * 1.02, 0.2, 0, 0.3, 0.5)
			_noise(b, r, 0.0, 1.5, 0.2, 0.9, 0.0, 0.4, 0.6)
		"amb_wind":
			b = _amb_wind(r, 0.97, 0.5)
		"amb_breeze":
			b = _amb_wind(r, 0.985, 0.3)
		"amb_water":
			b = _buf(6.0)
			_noise(b, r, 0.0, 6.0, 0.6, 0.7, 0.4, 0.5, 100.0)
			for k in 60:
				var f := r.randf_range(300.0, 900.0)
				_tone(b, r.randf_range(0.0, 5.8), 0.05, f, f * 1.5, 0.06, 0, 0.002, 0.015)
			b = _loopify(_normalize(b, 0.5))
		"amb_birds":
			b = _amb_wind(r, 0.985, 0.15)
			for k in 10:
				var t0 := r.randf_range(0.2, 5.4)
				var f := r.randf_range(2200.0, 3800.0)
				for j in r.randi_range(2, 5):
					_tone(b, t0 + j * 0.09, 0.07, f, f * r.randf_range(1.1, 1.4), 0.12, 0, 0.005, 0.03)
			b = _loopify(_normalize(b, 0.5))
		"amb_night":
			b = _amb_wind(r, 0.985, 0.12)
			for k in 22:
				var t0 := r.randf_range(0.0, 5.6)
				for j in 4:
					_tone(b, t0 + j * 0.035, 0.025, 4300.0, 4300.0, 0.05, 2, 0.002, 0.008)
			b = _loopify(_normalize(b, 0.4))
		"amb_cave":
			b = _buf(6.0)
			_noise(b, r, 0.0, 6.0, 0.25, 0.995, 0.0, 1.0, 100.0)
			for k in 4:
				var f := r.randf_range(1100.0, 1800.0)
				_tone(b, r.randf_range(0.3, 5.6), 0.12, f, f * 0.6, 0.25, 0, 0.001, 0.03)
			b = _loopify(_normalize(b, 0.45))
		"amb_lava":
			b = _buf(6.0)
			_noise(b, r, 0.0, 6.0, 0.4, 0.99, 0.0, 1.0, 100.0)
			for k in 30:
				var f := r.randf_range(60.0, 140.0)
				_tone(b, r.randf_range(0.0, 5.7), 0.18, f, f * 1.8, 0.2, 0, 0.01, 0.05)
			b = _loopify(_normalize(b, 0.5))
		"amb_rain":
			b = _buf(6.0)
			_noise(b, r, 0.0, 6.0, 0.5, 0.55, 0.3, 0.5, 100.0)
			_noise(b, r, 0.0, 6.0, 0.35, 0.97, 0.0, 0.5, 100.0)
			for k in 160:
				var f := r.randf_range(1800.0, 4200.0)
				_tone(b, r.randf_range(0.0, 5.9), 0.02, f, f * 0.7, r.randf_range(0.03, 0.09), 0, 0.001, 0.006)
			b = _loopify(_normalize(b, 0.55))
		"thunder":
			b = _buf(4.5)
			_noise(b, r, 0.0, 0.25, 0.9, 0.4, 0.1, 0.002, 0.08)
			_noise(b, r, 0.05, 4.3, 1.0, 0.996, 0.0, 0.08, 1.3)
			for k in 6:
				_noise(b, r, r.randf_range(0.2, 2.5), 1.2, 0.6, 0.993, 0.0, 0.05, 0.4)
		"till":
			b = _buf(0.3)
			_noise(b, r, 0.0, 0.25, 0.7, 0.6, 0.2, 0.003, 0.07)
			_noise(b, r, 0.05, 0.2, 0.4, 0.85, 0.0, 0.01, 0.06)
		"cast":
			b = _buf(0.5)
			_noise(b, r, 0.0, 0.45, 0.4, 0.3, 0.7, 0.15, 0.12)
		"bobber":
			b = _buf(0.35)
			_noise(b, r, 0.0, 0.3, 0.6, 0.55, 0.3, 0.003, 0.08)
			_tone(b, 0.0, 0.2, 500.0, 900.0, 0.2, 0, 0.002, 0.05)
		"reel":
			b = _buf(0.4)
			for k in 8:
				_noise(b, r, k * 0.045, 0.03, 0.4, 0.3, 0.6, 0.001, 0.01)
		"animal_call":
			b = _buf(0.5)
			_tone(b, 0.0, 0.45, 330.0, 290.0, 0.45, 1, 0.03, 0.2)
			_tone(b, 0.0, 0.45, 662.0, 580.0, 0.15, 0, 0.03, 0.2)
		"bird_call":
			b = _buf(0.35)
			for j in 3:
				_tone(b, j * 0.1, 0.07, 1500.0, 2200.0, 0.3, 0, 0.004, 0.03)
		"love":
			b = _buf(0.6)
			for k in 4:
				var f := 660.0 * pow(1.25, k)
				_tone(b, k * 0.1, 0.25, f, f, 0.25, 0, 0.01, 0.1)
		"anvil":
			b = _buf(0.9)
			_tone(b, 0.0, 0.85, 1180.0, 1175.0, 0.5, 0, 0.001, 0.25)
			_tone(b, 0.0, 0.6, 2710.0, 2700.0, 0.25, 0, 0.001, 0.12)
			_noise(b, r, 0.0, 0.05, 0.6, 0.3, 0.6, 0.001, 0.02)
		"enchant":
			b = _buf(1.2)
			for k in 7:
				var f2 := 520.0 * pow(1.122, [0, 4, 7, 11, 7, 12, 16][k])
				_tone(b, k * 0.11, 0.5, f2, f2, 0.18, 0, 0.02, 0.2)
		"raid_horn":
			b = _buf(2.6)
			_tone(b, 0.0, 2.4, 147.0, 140.0, 0.45, 1, 0.25, 0.8)
			_tone(b, 0.0, 2.4, 220.0, 210.0, 0.25, 1, 0.3, 0.8)
			_tone(b, 0.0, 2.4, 294.0, 282.0, 0.12, 0, 0.3, 0.8)
		"brew":
			b = _buf(0.8)
			for k in 9:
				var f3 := r.randf_range(300.0, 700.0)
				_tone(b, r.randf_range(0.0, 0.6), 0.08, f3, f3 * 1.6, 0.2, 0, 0.005, 0.03)
		_:
			return PackedFloat32Array([0.0])
	if not key.begins_with("amb_"):
		b = _fade(_normalize(b, 0.7), 0.004)
	return b


static func _amb_wind(r: RandomNumberGenerator, lp: float, amp: float) -> PackedFloat32Array:
	var b := _buf(6.0)
	var y := 0.0
	var y2 := 0.0
	for i in b.size():
		var t := float(i) / RATE
		y = y * lp + r.randf_range(-1.0, 1.0) * (1.0 - lp)
		y2 = y2 * 0.9 + y * 0.1
		# Slow gusts that line up at the loop point (6 s).
		var gust := 0.6 + 0.4 * sin(t / 6.0 * TAU) * sin(t / 3.0 * TAU + 1.0)
		b[i] = y2 * gust
	_normalize(b, amp)
	return _loopify(b)


const KEYS := ["hurt", "mob_hurt", "mob_death", "grazer_call", "eat", "burp", "splash", "explosion", "fuse",
		"bow", "arrow_hit", "pickup", "click", "swing", "rift",
		"thunder", "till", "cast", "bobber", "reel", "animal_call", "bird_call", "love", "raid_horn",
		"amb_wind", "amb_breeze", "amb_water", "amb_birds", "amb_night", "amb_cave", "amb_lava", "amb_rain"]


# ------------------------------------------------------------------ music

## Scales (semitones from the root) and root notes (MIDI) per mood.
const MOODS := {
	"overworld": {"scale": [0, 2, 4, 7, 9], "root": 48, "tempo": 1.1, "bright": 1.0},
	"night": {"scale": [0, 3, 5, 7, 10], "root": 45, "tempo": 1.4, "bright": 0.7},
	"emberdeep": {"scale": [0, 1, 5, 7, 8], "root": 38, "tempo": 1.6, "bright": 0.5},
	"skylands": {"scale": [0, 2, 4, 6, 7, 11], "root": 53, "tempo": 0.9, "bright": 1.2},
	"hollow_reach": {"scale": [0, 2, 3, 6, 7], "root": 40, "tempo": 1.8, "bright": 0.4},
	"menu": {"scale": [0, 2, 4, 7, 9], "root": 50, "tempo": 1.2, "bright": 0.9},
}


static func _hz(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


## A calm piece of about `sec` seconds: slow pad chords, a sparse bell
## melody and an echo. Safe to call from a worker thread.
static func make_music(mood: String, seed_v: int, sec: float = 40.0) -> AudioStreamWAV:
	var md: Dictionary = MOODS.get(mood, MOODS.overworld)
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var scale: Array = md.scale
	var root: int = md.root
	var n := int(sec * RATE)
	var b := PackedFloat32Array()
	b.resize(n)
	# Pad: 4 or 5 chords built from the scale.
	var chords := r.randi_range(4, 5)
	var clen := sec / chords
	for c in chords:
		var deg := r.randi_range(0, scale.size() - 1)
		var notes := [root + scale[deg], root + scale[(deg + 2) % scale.size()] + (12 if deg + 2 >= scale.size() else 0),
				root + scale[(deg + 1) % scale.size()] + 12]
		var i0 := int(c * clen * RATE)
		var i1 := mini(n, int((c + 1) * clen * RATE + 2.0 * RATE))
		for note in notes:
			var f := _hz(note)
			var ph := 0.0
			var ph3 := 0.0
			for i in range(i0, i1):
				var t := float(i - i0) / RATE
				var env := minf(1.0, t / 2.0) * minf(1.0, maxf(0.0, (i1 - i) / (2.0 * RATE)))
				ph += f / RATE
				ph3 += f * 2.0 / RATE
				b[i] += (sin(ph * TAU) + 0.15 * sin(ph3 * TAU)) * env * 0.12
	# Melody: bell notes on a slow grid.
	var step: float = md.tempo
	var t := 2.0
	var last := r.randi_range(0, scale.size() - 1)
	while t < sec - 3.0:
		if r.randf() < 0.55:
			last = clampi(last + r.randi_range(-2, 2), 0, scale.size() * 2 - 1)
			var note: int = root + 24 + scale[last % scale.size()] + 12 * (last / scale.size())
			var f := _hz(note)
			var amp := r.randf_range(0.10, 0.18) * float(md.bright)
			var i0 := int(t * RATE)
			var i1 := mini(n, i0 + int(2.5 * RATE))
			for i in range(i0, i1):
				var tt := float(i - i0) / RATE
				var env := minf(1.0, tt / 0.01) * exp(-tt / 0.9)
				b[i] += (sin(tt * f * TAU) + 0.3 * sin(tt * f * 2.0 * TAU) * exp(-tt * 3.0)) * env * amp
		t += step * (0.5 if r.randf() < 0.2 else 1.0)
	# Echo.
	var d := int(0.45 * RATE)
	for i in range(d, n):
		b[i] += b[i - d] * 0.3
	_normalize(b, 0.5)
	# Gentle fade in and out.
	var fn := mini(int(3.0 * RATE), n / 2)
	for i in fn:
		var f2 := float(i) / fn
		b[i] *= f2
		b[n - 1 - i] *= f2
	return to_wav(b, false)
