class_name WorldStorage
extends RefCounted
## On-disk layout of one world:
##
##   user://worlds/<folder>/level.json        world settings, player, time, block palette
##   user://worlds/<folder>/level.json.bak    previous level.json (recovery)
##   user://worlds/<folder>/chunks/<x>_<z>.dwc  modified/visited chunk columns
##
## Chunk file: "DWC1" magic, u32 payload size, u32 raw size, zstd payload of
## the column's PackedInt32Array. Writes go to a .tmp file which is then
## renamed over the old one, so a crash mid-write never leaves a half file.
##
## Rolling backups (Phase 7): user://backups/<folder>/<time>.zip, a copy of
## the whole world made when it is opened (at most every 20 minutes), the
## newest 3 kept. A backup is restored as a new world, never over the old one.

const ROOT := "user://worlds"
const FORMAT_VERSION := 1
const MAGIC := "DWC1"

var folder: String
var path: String
var remap := PackedInt32Array()


## Sub-folder holding chunk files: "chunks" for the overworld,
## "dim_<name>/chunks" for other dimensions.
var chunk_dir := "chunks"


func _init(p_folder: String, dimension: String = "overworld") -> void:
	folder = p_folder
	path = ROOT.path_join(folder)
	if dimension != "overworld" and dimension != "":
		chunk_dir = "dim_%s/chunks" % dimension


# ------------------------------------------------------------------ world list

static func list_worlds() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	DirAccess.make_dir_recursive_absolute(ROOT)
	var d := DirAccess.open(ROOT)
	if d == null:
		return out
	for f in d.get_directories():
		var st := WorldStorage.new(f)
		var lvl := st.load_level()
		if lvl.is_empty():
			continue
		lvl["folder"] = f
		out.append(lvl)
	out.sort_custom(func(a, b): return float(a.get("last_played", 0)) > float(b.get("last_played", 0)))
	return out


static func sanitize(name: String) -> String:
	var s := ""
	for ch in name.strip_edges():
		if ch.is_valid_identifier() or ch.is_valid_int() or ch == "-":
			s += ch
		elif ch == " ":
			s += "_"
	if s == "":
		s = "world"
	return s.left(40)


## Creates a new world folder and level.json. Returns the folder name.
static func create_world(world_name: String, world_seed: int, game_mode: String, world_type: String = "default", gen: Dictionary = {}) -> String:
	DirAccess.make_dir_recursive_absolute(ROOT)
	var base := sanitize(world_name)
	var f := base
	var n := 1
	while DirAccess.dir_exists_absolute(ROOT.path_join(f)):
		n += 1
		f = "%s_%d" % [base, n]
	var st := WorldStorage.new(f)
	DirAccess.make_dir_recursive_absolute(st.path.path_join("chunks"))
	var now := Time.get_unix_time_from_system()
	st.save_level({
		"format_version": FORMAT_VERSION,
		"name": world_name,
		# Stored as a string: JSON numbers are doubles and would silently
		# corrupt 64-bit seeds above 2^53.
		"seed": str(world_seed),
		"game_mode": game_mode,
		"world_type": world_type,
		"gen_version": WorldGen.CURRENT_VERSION,
		"gen": GenSettings.from_dict(gen).to_dict(),
		"dimension": "overworld",
		"created": now,
		"last_played": now,
		"time_of_day": 0.3,
		"palette": Array(BlockRegistry.palette()),
		"player": {},
	})
	return f


## Copies a world (all files) under a new name. Returns the new folder or "".
static func duplicate_world(src_folder: String, new_name: String) -> String:
	var src := WorldStorage.new(src_folder)
	var lvl := src.load_level()
	if lvl.is_empty():
		return ""
	var dst_folder := create_world(new_name, seed_of(lvl), String(lvl.get("game_mode", "survival")), String(lvl.get("world_type", "default")))
	var dst := WorldStorage.new(dst_folder)
	for sub in ["chunks", "dim_emberdeep/chunks", "dim_skylands/chunks", "dim_hollow_reach/chunks"]:
		var d := DirAccess.open(src.path.path_join(sub))
		if d == null:
			continue
		DirAccess.make_dir_recursive_absolute(dst.path.path_join(sub))
		for f in d.get_files():
			if f.ends_with(".dwc"):
				DirAccess.copy_absolute(src.path.path_join(sub).path_join(f), dst.path.path_join(sub).path_join(f))
	lvl["name"] = new_name
	lvl["created"] = Time.get_unix_time_from_system()
	dst.save_level(lvl)
	return dst_folder


static func delete_world(p_folder: String) -> bool:
	if p_folder == "" or p_folder.contains("..") or p_folder.contains("/"):
		return false
	return _remove_recursive(ROOT.path_join(p_folder))


static func _remove_recursive(p: String) -> bool:
	var d := DirAccess.open(p)
	if d == null:
		return false
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_remove_recursive(p.path_join(sub))
	return DirAccess.remove_absolute(p) == OK


# ------------------------------------------------------------------ backups

const BACKUP_ROOT := "user://backups"
const BACKUPS_KEPT := 3
const BACKUP_EVERY_SEC := 20 * 60


static func backups_of(p_folder: String) -> PackedStringArray:
	var d := DirAccess.open(BACKUP_ROOT.path_join(p_folder))
	if d == null:
		return PackedStringArray()
	var out := PackedStringArray()
	for f in d.get_files():
		if f.ends_with(".zip"):
			out.append(BACKUP_ROOT.path_join(p_folder).path_join(f))
	out.sort()
	return out


## Zips the world (newest 3 kept). Returns the backup path or "" (also when
## the last backup is recent enough and `force` is false). Thread-safe.
static func make_backup(p_folder: String, force: bool = false) -> String:
	var src := ROOT.path_join(p_folder)
	if not FileAccess.file_exists(src.path_join("level.json")):
		return ""
	var dir := BACKUP_ROOT.path_join(p_folder)
	DirAccess.make_dir_recursive_absolute(dir)
	var old := backups_of(p_folder)
	if not force and not old.is_empty():
		var last := FileAccess.get_modified_time(old[-1])
		if Time.get_unix_time_from_system() - last < BACKUP_EVERY_SEC:
			return ""
	var stamp := Time.get_datetime_string_from_system(false, false).replace(":", "").replace("-", "").replace("T", "-")
	var out := dir.path_join("%s.zip" % stamp)
	var n := 1
	while FileAccess.file_exists(out):
		out = dir.path_join("%s_%d.zip" % [stamp, n])
		n += 1
	var zp := ZIPPacker.new()
	if zp.open(out) != OK:
		return ""
	_zip_dir(zp, src, "")
	zp.close()
	old = backups_of(p_folder)
	while old.size() > BACKUPS_KEPT:
		DirAccess.remove_absolute(old[0])
		old.remove_at(0)
	return out


static func _zip_dir(zp: ZIPPacker, base: String, rel: String) -> void:
	var d := DirAccess.open(base.path_join(rel))
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".tmp"):
			continue
		var bytes := FileAccess.get_file_as_bytes(base.path_join(rel).path_join(f))
		zp.start_file(rel.path_join(f) if rel != "" else f)
		zp.write_file(bytes)
		zp.close_file()
	for sub in d.get_directories():
		_zip_dir(zp, base, rel.path_join(sub) if rel != "" else sub)


## Restores a backup as a new world "<name> (backup)". Returns its folder.
static func restore_backup(zip_path: String) -> String:
	var zr := ZIPReader.new()
	if zr.open(zip_path) != OK:
		return ""
	var lvl_bytes := zr.read_file("level.json")
	var lvl = JSON.parse_string(lvl_bytes.get_string_from_utf8())
	if typeof(lvl) != TYPE_DICTIONARY:
		zr.close()
		return ""
	var new_name := "%s (backup)" % String(lvl.get("name", "World"))
	var base := sanitize(new_name)
	var folder := base
	var n := 1
	while DirAccess.dir_exists_absolute(ROOT.path_join(folder)):
		n += 1
		folder = "%s_%d" % [base, n]
	var dst := ROOT.path_join(folder)
	DirAccess.make_dir_recursive_absolute(dst)
	for f in zr.get_files():
		if f.ends_with("/"):
			continue
		DirAccess.make_dir_recursive_absolute(dst.path_join(f.get_base_dir()))
		var fa := FileAccess.open(dst.path_join(f), FileAccess.WRITE)
		if fa != null:
			fa.store_buffer(zr.read_file(f))
			fa.close()
	zr.close()
	lvl["name"] = new_name
	WorldStorage.new(folder).save_level(lvl)
	return folder


# ------------------------------------------------------------------ level.json

static func seed_of(level: Dictionary) -> int:
	var v = level.get("seed", 0)
	if v is String:
		return (v as String).to_int()
	return int(v)


func load_level() -> Dictionary:
	for p in [path.path_join("level.json"), path.path_join("level.json.bak")]:
		if not FileAccess.file_exists(p):
			continue
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null:
			continue
		var data = JSON.parse_string(f.get_as_text())
		if typeof(data) == TYPE_DICTIONARY and data.has("seed"):
			if p.ends_with(".bak"):
				push_warning("WorldStorage: level.json unreadable, recovered from backup")
			return data
	return {}


func save_level(data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(path)
	var p := path.path_join("level.json")
	data["palette"] = Array(BlockRegistry.palette())
	data["format_version"] = FORMAT_VERSION
	var text := JSON.stringify(data, "\t")
	if FileAccess.file_exists(p):
		DirAccess.copy_absolute(p, p + ".bak")
	return _atomic_write(p, text.to_utf8_buffer())


## Prepares the id remap table from the palette stored in level.json.
func prepare_palette(level: Dictionary) -> void:
	var pal = level.get("palette", [])
	remap = BlockRegistry.remap_table(PackedStringArray(pal))


# ------------------------------------------------------------------ chunks

func _chunk_path(c: Vector2i) -> String:
	return path.path_join("%s/%d_%d.dwc" % [chunk_dir, c.x, c.y])


func has_column(c: Vector2i) -> bool:
	return FileAccess.file_exists(_chunk_path(c))


## Thread-safe. Returns an empty array when the chunk is not saved or corrupt.
func load_column(c: Vector2i) -> PackedInt32Array:
	var p := _chunk_path(c)
	if not FileAccess.file_exists(p):
		return PackedInt32Array()
	var bytes := FileAccess.get_file_as_bytes(p)
	if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != MAGIC:
		_quarantine(p)
		return PackedInt32Array()
	var payload_size := bytes.decode_u32(4)
	var raw_size := bytes.decode_u32(8)
	if payload_size != bytes.size() - 12 or raw_size != VC.COLUMN_VOLUME * 4:
		_quarantine(p)
		return PackedInt32Array()
	var raw := bytes.slice(12).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		_quarantine(p)
		return PackedInt32Array()
	var blocks := raw.to_int32_array()
	if not remap.is_empty():
		var n := remap.size()
		for i in blocks.size():
			var v := blocks[i]
			var id := v & 0xFFFF
			blocks[i] = (v & ~0xFFFF) | (remap[id] if id < n else 0)
	return blocks


## Thread-safe for distinct chunks.
func save_column(c: Vector2i, blocks: PackedInt32Array) -> bool:
	DirAccess.make_dir_recursive_absolute(path.path_join(chunk_dir))
	var raw := blocks.to_byte_array()
	var payload := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out := PackedByteArray()
	out.append_array(MAGIC.to_ascii_buffer())
	out.resize(12)
	out.encode_u32(4, payload.size())
	out.encode_u32(8, raw.size())
	out.append_array(payload)
	return _atomic_write(_chunk_path(c), out)


func _quarantine(p: String) -> void:
	push_warning("WorldStorage: corrupt chunk file %s, regenerating" % p)
	DirAccess.rename_absolute(p, p + ".corrupt")


# ------------------------------------------------------------------ multiplayer players

## Saved state of a player who joined this world over the network.
func save_player(player_name: String, data: Dictionary) -> bool:
	var dir := path.path_join("players")
	DirAccess.make_dir_recursive_absolute(dir)
	return _atomic_write(dir.path_join(sanitize(player_name) + ".json"), JSON.stringify(data, "\t").to_utf8_buffer())


func load_player(player_name: String) -> Dictionary:
	var p := path.path_join("players").path_join(sanitize(player_name) + ".json")
	if not FileAccess.file_exists(p):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(p))
	return data if typeof(data) == TYPE_DICTIONARY else {}


static func _atomic_write(p: String, bytes: PackedByteArray) -> bool:
	var tmp := p + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("WorldStorage: cannot write %s (%d)" % [tmp, FileAccess.get_open_error()])
		return false
	f.store_buffer(bytes)
	f.flush()
	f.close()
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	return DirAccess.rename_absolute(tmp, p) == OK
