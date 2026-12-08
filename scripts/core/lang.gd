class_name Lang
extends RefCounted
## Language choice (Phase 11). Menus and screens are translated from
## data/lang/<code>.json (English text -> translated text); Godot controls
## pick the translation up by themselves. Urdu text uses the bundled Noto
## Naskh Arabic font (SIL Open Font License, assets/fonts).

## Asim (2026-12-08): the game is English only for now. With this false the
## Language page is hidden and every player gets English; the Urdu and
## Spanish files stay in data/lang so the choice can be switched back on.
const CHOICE_ENABLED := false
const LANGS := [["en", "English"], ["ur", "اردو"], ["es", "Español"]]
const URDU_FONT := "res://assets/fonts/NotoNaskhArabic-Regular.ttf"

static var _loaded := {}
static var _font_done := false


static func codes() -> PackedStringArray:
	var out := PackedStringArray()
	for l in LANGS:
		out.append(l[0])
	return out


## Switches every screen to `code` ("en", "ur" or "es").
static func apply(code: String) -> void:
	if not code in codes():
		code = "en"
	_ensure_font()
	if code != "en" and not _loaded.has(code):
		var t := Translation.new()
		t.locale = code
		# <code>.json holds menus and messages; <code>_names.json holds the
		# names of blocks, items, creatures and places (tools/lang/make_names.py).
		for path in ["res://data/lang/%s.json" % code, "res://data/lang/%s_names.json" % code]:
			if not FileAccess.file_exists(path):
				continue
			var d = JSON.parse_string(FileAccess.get_file_as_string(path))
			if typeof(d) == TYPE_DICTIONARY:
				for k in d:
					t.add_message(String(k), String(d[k]))
		TranslationServer.add_translation(t)
		_loaded[code] = t
	TranslationServer.set_locale(code)


static func current() -> String:
	var l := TranslationServer.get_locale().substr(0, 2)
	return l if l in codes() else "en"


## Plain lookup (for text built in code).
static func t(text: String) -> String:
	return TranslationServer.translate(text)


## Translated message with values put in: the template is looked up first,
## then every text value (an item or creature name, say) is looked up too,
## e.g. f("Ate %s", ["Apple"]) -> "سیب کھایا". Numbers go in as they are.
static func f(template: String, args: Array = []) -> String:
	var out := []
	for a in args:
		out.append(t(a) if a is String or a is StringName else a)
	var tmpl := t(template)
	if out.is_empty():
		return tmpl
	return tmpl % out


## True when `code`'s files have a translation for `text`.
static func has(code: String, text: String) -> bool:
	apply_keep(code)
	var tr_obj: Translation = _loaded.get(code)
	return tr_obj != null and tr_obj.get_message(text) != StringName()


## Loads a language without switching to it.
static func apply_keep(code: String) -> void:
	if code == "en" or _loaded.has(code):
		return
	var cur := current()
	apply(code)
	apply(cur)


## Adds the Urdu font as a fallback of the default font so every label can
## draw Urdu letters.
static func _ensure_font() -> void:
	if _font_done:
		return
	_font_done = true
	var urdu := load(URDU_FONT) as FontFile
	if urdu == null:
		return
	var base: Font = ThemeDB.fallback_font
	var fv := FontVariation.new()
	fv.base_font = base
	fv.fallbacks = [urdu]
	ThemeDB.fallback_font = fv
	var th := ThemeDB.get_default_theme()
	if th != null:
		th.default_font = fv
