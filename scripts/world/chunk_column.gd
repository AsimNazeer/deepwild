class_name ChunkColumn
extends RefCounted
## One 16 x 256 x 16 column of voxels plus its per-section render state.

enum State { GENERATING, READY }

var coord: Vector2i
var state: int = State.GENERATING
var blocks: PackedInt32Array
## Non-air / opaque voxel counts per 16-high section (for skipping work).
var sec_nonair := PackedInt32Array()
var sec_opaque := PackedInt32Array()
## Incremented each time a section mesh job is dispatched; stale results are dropped.
var sec_version := PackedInt32Array()
var sec_nodes: Array = []
var mesh_requested := false
var modified := false
## Biome id per (x, z): index x | z << 4. Empty for pre-biome worlds.
var biomes := PackedByteArray()
## Lighting (Phase 5). `heightmap` = highest opaque y per (x, z); sky light
## is 15 above it. `sky_light` / `block_light` are 65536 bytes once lit.
var heightmap := PackedInt32Array()
## The height map the current light arrays were computed with.
var light_hm := PackedInt32Array()
var emitters := PackedInt32Array()
var sky_light := PackedByteArray()
var block_light := PackedByteArray()
var lit := false
var light_version := 0
var light_inflight := false
var next_relight := 0


func _init(c: Vector2i) -> void:
	coord = c
	sec_nonair.resize(VC.SECTION_COUNT)
	sec_opaque.resize(VC.SECTION_COUNT)
	sec_version.resize(VC.SECTION_COUNT)
	sec_nodes.resize(VC.SECTION_COUNT)


func set_data(p_blocks: PackedInt32Array, stats: PackedInt32Array, p_biomes: PackedByteArray = PackedByteArray()) -> void:
	blocks = p_blocks
	biomes = p_biomes
	for s in VC.SECTION_COUNT:
		sec_nonair[s] = stats[s]
		sec_opaque[s] = stats[VC.SECTION_COUNT + s]
	state = State.READY


## Counts non-air / opaque blocks per section. Thread-safe (pure function).
static func compute_stats(b: PackedInt32Array) -> PackedInt32Array:
	var stats := PackedInt32Array()
	stats.resize(VC.SECTION_COUNT * 2)
	var opaque := BlockRegistry.opaque_tbl
	for s in VC.SECTION_COUNT:
		var nonair := 0
		var opq := 0
		var start := s * VC.SECTION_VOLUME
		for i in range(start, start + VC.SECTION_VOLUME):
			var id := b[i] & 0xFFFF
			if id != 0:
				nonair += 1
				opq += opaque[id]
		stats[s] = nonair
		stats[VC.SECTION_COUNT + s] = opq
	return stats


func get_local(x: int, y: int, z: int) -> int:
	return blocks[x | (z << 4) | (y << 8)] & 0xFFFF


## Sets a block and keeps section statistics in sync. Returns the old id.
func set_local(x: int, y: int, z: int, id: int) -> int:
	var i := x | (z << 4) | (y << 8)
	var old := blocks[i] & 0xFFFF
	if blocks[i] == id:
		return old
	blocks[i] = id
	var s := y >> 4
	var opaque := BlockRegistry.opaque_tbl
	sec_nonair[s] += (1 if id != 0 else 0) - (1 if old != 0 else 0)
	sec_opaque[s] += opaque[id] - opaque[old]
	modified = true
	return old


func get_raw_local(x: int, y: int, z: int) -> int:
	return blocks[x | (z << 4) | (y << 8)]


## Sets a full raw value (id + state bits). Returns the old raw value.
func set_raw_local(x: int, y: int, z: int, raw: int) -> int:
	var i := x | (z << 4) | (y << 8)
	var old_raw := blocks[i]
	if old_raw == raw:
		return old_raw
	var old := old_raw & 0xFFFF
	var id := raw & 0xFFFF
	blocks[i] = raw
	var s := y >> 4
	var opaque := BlockRegistry.opaque_tbl
	sec_nonair[s] += (1 if id != 0 else 0) - (1 if old != 0 else 0)
	sec_opaque[s] += opaque[id] - opaque[old]
	modified = true
	return old_raw


func free_nodes() -> void:
	for s in VC.SECTION_COUNT:
		var n: Node = sec_nodes[s]
		if n != null and is_instance_valid(n):
			n.queue_free()
		sec_nodes[s] = null
