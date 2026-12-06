class_name StatusBars
extends Control
## Survival status above the hotbar: 10 hearts (20 half hearts) on the left,
## 10 food icons (20 hunger points) on the right, armour above the hearts and,
## while the head is under water, air bubbles above the food. Drawn with
## pixel shapes so no image assets are needed.

const PX := 2.0            # screen pixels per heart pixel
const STEP := 20.0         # distance between icons
## 9x8 heart mask ('#' outline, 'o' fill).
const HEART := [
	".##...##.",
	"#oo#.#oo#",
	"#ooo#ooo#",
	"#ooooooo#",
	".#ooooo#.",
	"..#ooo#..",
	"...#o#...",
	"....#....",
]
const OUTLINE := Color(0.08, 0.05, 0.06)
const FULL := Color(0.86, 0.12, 0.16)
const FULL_HI := Color(1.0, 0.45, 0.45)
const EMPTY := Color(0.22, 0.16, 0.17, 0.85)
const BUBBLE := Color(0.55, 0.8, 1.0)
## 9x9 food icon: a roasted chunk on a bone ('o' meat, 'b' bone).
const FOOD := [
	"...####..",
	"..#oooo#.",
	".#oooooo#",
	".#oooooo#",
	".#ooooo#.",
	"..#ooo#..",
	"..#bb#...",
	".#b##....",
	"#b#......",
]
const FOOD_FULL := Color(0.78, 0.45, 0.2)
const FOOD_HI := Color(0.95, 0.66, 0.35)
const BONE := Color(0.92, 0.88, 0.78)
## Armour icon (chest-plate silhouette).
const SHIELD := [
	".##...##.",
	"#oo###oo#",
	"#ooooooo#",
	".#ooooo#.",
	".#ooooo#.",
	".#ooooo#.",
	".#######.",
]
const ARMOR_FULL := Color(0.8, 0.82, 0.88)
## Width of the whole bar row (the HUD sets it to the hotbar width).
var span := 400.0

var vitals: Vitals
var _flash := 0.0
var _last_health := -1
var _time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(STEP * 10, 40)
	size = custom_minimum_size


func bind(v: Vitals) -> void:
	vitals = v
	_last_health = v.health


func _process(dt: float) -> void:
	_time += dt
	if vitals == null:
		return
	custom_minimum_size = Vector2(span, 40)
	size = custom_minimum_size
	if vitals.health < _last_health:
		_flash = 0.6
	_last_health = vitals.health
	_flash = maxf(0.0, _flash - dt)
	queue_redraw()


func _draw() -> void:
	if vitals == null:
		return
	var hp := vitals.health
	var low := hp <= 4
	var blink := _flash > 0.0 and int(_flash * 10.0) % 2 == 0
	for i in 10:
		var x := i * STEP
		var y := 20.0
		if low:
			y += round(sin(_time * 18.0 + i * 1.7) * 1.5)
		var fill := 0  # 0 empty, 1 half, 2 full
		if hp >= (i + 1) * 2:
			fill = 2
		elif hp == i * 2 + 1:
			fill = 1
		_draw_heart(Vector2(x, y), fill, blink)
	if vitals.hunger_enabled:
		var hg := vitals.hunger
		var starving := hg <= 0
		for i in 10:
			# Right-aligned, filling from the right like the hearts fill from the left.
			var x := span - (i + 1) * STEP
			var y := 20.0
			if hg <= 6:
				y += round(sin(_time * (20.0 if starving else 8.0) + i * 1.3) * 1.5)
			var fill := 0
			if hg >= (i + 1) * 2:
				fill = 2
			elif hg == i * 2 + 1:
				fill = 1
			_draw_food(Vector2(x, y), fill)
	if vitals.defense > 0:
		var pts := vitals.defense
		for i in 10:
			var f := 2 if pts >= (i + 1) * 2 else (1 if pts == i * 2 + 1 else 0)
			if f == 0:
				continue
			_draw_mask(SHIELD, Vector2(i * STEP, 2.0), ARMOR_FULL if f == 2 else ARMOR_FULL.darkened(0.45))
	if vitals.air < Vitals.MAX_AIR - 0.01:
		var bubbles := ceili(vitals.air / Vitals.MAX_AIR * 10.0)
		for i in bubbles:
			var c := Vector2(span - i * STEP - 9.0, 6.0)
			draw_circle(c, 7.0, OUTLINE)
			draw_circle(c, 5.5, BUBBLE)
			draw_circle(c + Vector2(-2, -2), 1.6, Color(1, 1, 1, 0.9))


func _draw_heart(o: Vector2, fill: int, blink: bool) -> void:
	for row in HEART.size():
		var line: String = HEART[row]
		for col in line.length():
			var ch := line[col]
			if ch == ".":
				continue
			var c := OUTLINE
			if blink and ch == "#":
				c = Color(1, 1, 1)
			if ch == "o":
				var filled := fill == 2 or (fill == 1 and col < 4)
				c = FULL if filled else EMPTY
				if filled and row == 1 and (col == 1 or col == 6):
					c = FULL_HI
			draw_rect(Rect2(o + Vector2(col, row) * PX, Vector2(PX, PX)), c)


func _draw_food(o: Vector2, fill: int) -> void:
	for row in FOOD.size():
		var line: String = FOOD[row]
		for col in line.length():
			var ch := line[col]
			if ch == ".":
				continue
			var c := OUTLINE
			if ch == "b":
				c = BONE if fill > 0 else EMPTY
			elif ch == "o":
				# Half icon: only the right half is filled.
				var filled := fill == 2 or (fill == 1 and col >= 4)
				c = FOOD_FULL if filled else EMPTY
				if filled and row == 1:
					c = FOOD_HI
			draw_rect(Rect2(o + Vector2(col, row) * PX, Vector2(PX, PX)), c)


func _draw_mask(mask: Array, o: Vector2, col: Color) -> void:
	for row in mask.size():
		var line: String = mask[row]
		for c in line.length():
			var ch := line[c]
			if ch == ".":
				continue
			draw_rect(Rect2(o + Vector2(c, row) * 1.6, Vector2(1.6, 1.6)), OUTLINE if ch == "#" else col)
