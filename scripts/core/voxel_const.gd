class_name VC
extends RefCounted
## Global voxel-world constants and index helpers.
##
## A chunk is a 16 x 256 x 16 column. Voxels are stored in a PackedInt32Array:
## low 16 bits = block id, high 16 bits = block state (orientation, growth,
## etc., reserved for later phases). Layout is y-major so every 16-high
## "section" is a contiguous 4096-entry slice of the array.

const CHUNK_SIZE := 16
const CHUNK_SHIFT := 4
const CHUNK_MASK := 15
const WORLD_HEIGHT := 256
const SECTION_SIZE := 16
const SECTION_COUNT := 16
const LAYER_SIZE := 256          # CHUNK_SIZE * CHUNK_SIZE
const SECTION_VOLUME := 4096     # LAYER_SIZE * SECTION_SIZE
const COLUMN_VOLUME := 65536     # LAYER_SIZE * WORLD_HEIGHT
const SEA_LEVEL := 64
const ID_MASK := 0xFFFF
const STATE_SHIFT := 16

## Face order used everywhere (mesher, block textures, raycast normals).
enum Face { POS_X, NEG_X, POS_Y, NEG_Y, POS_Z, NEG_Z }

const FACE_NORMALS: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]


static func index(x: int, y: int, z: int) -> int:
	return x | (z << 4) | (y << 8)


static func chunk_of(wx: int, wz: int) -> Vector2i:
	return Vector2i(wx >> CHUNK_SHIFT, wz >> CHUNK_SHIFT)


static func chunk_of_pos(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x) >> CHUNK_SHIFT, floori(p.z) >> CHUNK_SHIFT)


static func block_pos(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x), floori(p.y), floori(p.z))
