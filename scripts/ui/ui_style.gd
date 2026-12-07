class_name UiStyle
extends RefCounted
## Shared look for Deepwild's interface (dark glass panels, teal accent).

const ACCENT := Color("3fd0c8")
const PANEL_BG := Color(0.07, 0.09, 0.12, 0.86)
const SLOT_BG := Color(0.13, 0.16, 0.2, 0.9)
const TEXT := Color(0.93, 0.95, 0.97)
const TEXT_DIM := Color(0.62, 0.68, 0.74)


static func panel(radius: int = 10, bg: Color = PANEL_BG) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(12)
	sb.border_color = Color(1, 1, 1, 0.08)
	sb.set_border_width_all(1)
	return sb


static func slot(selected: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = SLOT_BG
	sb.set_corner_radius_all(6)
	sb.border_color = ACCENT if selected else Color(1, 1, 1, 0.1)
	sb.set_border_width_all(3 if selected else 1)
	return sb


static func button(b: Button) -> void:
	b.pressed.connect(Sfx.ui_click)
	var normal := panel(8, Color(0.14, 0.18, 0.23, 0.95))
	normal.set_content_margin_all(10)
	var hover := panel(8, Color(0.18, 0.25, 0.31, 0.98))
	hover.set_content_margin_all(10)
	hover.border_color = ACCENT
	var pressed := panel(8, Color(0.1, 0.3, 0.32, 1.0))
	pressed.set_content_margin_all(10)
	var disabled := panel(8, Color(0.12, 0.13, 0.15, 0.6))
	disabled.set_content_margin_all(10)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", hover)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_font_size_override("font_size", 18)


static func label(text: String, size: int = 16, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


static var _unchecked_icon: ImageTexture

## A visible outlined box for unticked check boxes (the default one is
## nearly invisible on the dark panels).
static func unchecked_icon() -> ImageTexture:
	if _unchecked_icon == null:
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		for i in 16:
			for t in 2:
				for p in [Vector2i(i, t), Vector2i(i, 15 - t), Vector2i(t, i), Vector2i(15 - t, i)]:
					img.set_pixelv(p, Color(0.8, 0.85, 0.9))
		_unchecked_icon = ImageTexture.create_from_image(img)
	return _unchecked_icon


## Scales a centred panel down (never up) so it fits the screen; for
## small phone screens and long translations. Call while it is visible.
static func fit(c: Control, margin: float = 16.0) -> void:
	var need := c.get_combined_minimum_size()
	var vp := c.get_viewport_rect().size
	var k := minf(1.0, minf((vp.x - margin) / maxf(1.0, need.x), (vp.y - margin) / maxf(1.0, need.y)))
	c.pivot_offset = c.size * 0.5
	c.scale = Vector2(k, k)
