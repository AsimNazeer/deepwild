class_name MeshUtil
extends RefCounted
## Small procedural meshes shared by gameplay visuals.

static var _cube: ArrayMesh
static var _block_textures: Dictionary = {}


## Unit cube spanning (0,0,0)-(1,1,1) with a full 0..1 UV square on every face.
static func unit_cube() -> ArrayMesh:
	if _cube != null:
		return _cube
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for face in 6:
		var n := Vector3(VC.FACE_NORMALS[face])
		var axis := face >> 1
		var ua := 2 if axis == 0 else 0
		var va := 2 if axis == 1 else 1
		var plane := 1.0 if (face & 1) == 0 else 0.0
		var base := verts.size()
		for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			var p := Vector3()
			p[axis] = plane
			p[ua] = c.x
			p[va] = c.y
			verts.append(p)
			normals.append(n)
			uvs.append(Vector2(c.x, 1.0 - c.y))
		# Winding chosen per face so outward faces are front faces (see ChunkMesher).
		var s_uv := 1 if axis == 2 else -1
		var sg := 1 if (face & 1) == 0 else -1
		if s_uv * sg > 0:
			idx.append_array(PackedInt32Array([base, base + 2, base + 1, base, base + 3, base + 2]))
		else:
			idx.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	_cube = ArrayMesh.new()
	_cube.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _cube


## Side texture of a block as a standalone texture (for dropped items).
static func block_side_texture(block_id: int) -> Texture2D:
	if _block_textures.has(block_id):
		return _block_textures[block_id]
	var d := BlockRegistry.get_def(block_id)
	var img: Image = BlockRegistry.texture_images[d.tex_layers[VC.Face.POS_X]].duplicate()
	img.clear_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_block_textures[block_id] = tex
	return tex
