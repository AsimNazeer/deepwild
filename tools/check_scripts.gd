extends SceneTree
## Loads every script in the project so parse/compile errors surface in CI.
## Usage: godot --headless --path . -s res://tools/check_scripts.gd

func _initialize() -> void:
	var failed := 0
	var files := _collect("res://")
	for f in files:
		var s = load(f)
		if s == null or (s is GDScript and not s.can_instantiate() and not f.contains("/tools/")):
			print("FAIL ", f)
			failed += 1
	for sh in _collect("res://", ".gdshader"):
		if load(sh) == null:
			print("FAIL ", sh)
			failed += 1
	print("checked %d scripts, %d failed" % [files.size(), failed])
	quit(1 if failed > 0 else 0)


func _collect(dir: String, ext: String = ".gd") -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(ext):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		if sub.begins_with("."):
			continue
		out.append_array(_collect(dir.path_join(sub), ext))
	return out
