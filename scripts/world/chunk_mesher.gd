class_name ChunkMesher
extends RefCounted
## Greedy mesher for one 16x16x16 section. Runs on worker threads: it only
## reads packed arrays and returns plain mesh arrays (no Objects/Nodes).
##
## * Faces between two opaque blocks are culled.
## * Coplanar faces with the same texture and uniform ambient occlusion are
##   merged into larger quads (greedy meshing). Faces with non-uniform AO are
##   emitted 1x1 so the AO gradient stays correct.
## * Textures come from a Texture2DArray; UVs are in block units and the shader
##   wraps them, so a merged 5x3 quad shows the texture tiled 5x3 times.
## * Three surfaces: 0 opaque, 1 cutout (leaves/glass), 2 liquid (water).

const P := 18      # padded edge (16 + 1 on each side)
const P2 := 324    # P * P
const AO_CURVE: Array[float] = [0.45, 0.64, 0.82, 1.0]
const LIQUID_DROP := 0.125
const IDX_CW: Array[int] = [0, 1, 2, 0, 2, 3]
const IDX_CW_FLIP: Array[int] = [0, 1, 3, 1, 2, 3]
const IDX_CCW: Array[int] = [0, 2, 1, 0, 3, 2]
const IDX_CCW_FLIP: Array[int] = [0, 3, 1, 1, 3, 2]


class Buf:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func to_arrays() -> Array:
		if verts.is_empty():
			return []
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_TEX_UV] = uvs
		a[Mesh.ARRAY_TEX_UV2] = uv2s
		a[Mesh.ARRAY_COLOR] = colors
		a[Mesh.ARRAY_INDEX] = indices
		return a


## Copies the section plus a 1-voxel border from the 3x3 column neighbourhood
## into an 18^3 array of block ids. `cols[(dz + 1) * 3 + (dx + 1)]`.
static func build_padded(cols: Array, section: int, below_id: int) -> PackedInt32Array:
	var pd := PackedInt32Array()
	pd.resize(P * P2)
	var y0 := section * 16 - 1
	for py in P:
		var wy := y0 + py
		var base := py * P2
		if wy < 0:
			for i in P2:
				pd[base + i] = below_id
			continue
		if wy >= VC.WORLD_HEIGHT:
			continue
		var yoff := wy << 8
		for pz in P:
			var row_c := 0 if pz == 0 else (2 if pz == 17 else 1)
			var lz := (pz - 1) & 15
			var c_l: PackedInt32Array = cols[row_c * 3]
			var c_c: PackedInt32Array = cols[row_c * 3 + 1]
			var c_r: PackedInt32Array = cols[row_c * 3 + 2]
			var zoff := yoff | (lz << 4)
			var row := base + pz * P
			pd[row] = c_l[zoff | 15] & 0xFFFF
			for lx in 16:
				pd[row + 1 + lx] = c_c[zoff | lx] & 0xFFFF
			pd[row + 17] = c_r[zoff] & 0xFFFF
	return pd


## Returns [opaque_arrays, cutout_arrays, liquid_arrays]; an entry is [] when
## that surface is empty.
static func build(pd: PackedInt32Array) -> Array:
	var bufs: Array[Buf] = [Buf.new(), Buf.new(), Buf.new()]
	var render := BlockRegistry.render_tbl
	var opaque := BlockRegistry.opaque_tbl
	var cull_self := BlockRegistry.cull_self_tbl
	var ftex := BlockRegistry.face_tex
	var mask := PackedInt32Array()
	mask.resize(256)
	var strides := [1, P2, P]
	for face in 6:
		var axis := face >> 1
		var sg := 1 if (face & 1) == 0 else -1
		var ua := 2
		var va := 1
		if axis == 1:
			ua = 0
			va = 2
		elif axis == 2:
			ua = 0
			va = 1
		var sa: int = strides[axis]
		var su: int = strides[ua]
		var sv: int = strides[va]
		var nofs := sg * sa
		var normal := Vector3(VC.FACE_NORMALS[face])
		for slice in 16:
			var slice_base := (slice + 1) * sa + su + sv
			var any := false
			var n := 0
			for v in 16:
				var row_base := slice_base + v * sv
				for u in 16:
					var pi := row_base + u * su
					var b := pd[pi]
					var key := 0
					if b != 0:
						var r := render[b]
						var nb := pd[pi + nofs]
						if r == BlockDef.Render.LIQUID:
							if nb != b and opaque[nb] == 0:
								key = (ftex[b * 6 + face] + 1) | (0xFF << 16) | (2 << 24)
						elif opaque[nb] == 0 and not (cull_self[b] == 1 and nb == b):
							var q := pi + nofs
							var s_um := opaque[pd[q - su]]
							var s_up := opaque[pd[q + su]]
							var s_vm := opaque[pd[q - sv]]
							var s_vp := opaque[pd[q + sv]]
							var a0 := 0 if (s_um == 1 and s_vm == 1) else 3 - s_um - s_vm - opaque[pd[q - su - sv]]
							var a1 := 0 if (s_up == 1 and s_vm == 1) else 3 - s_up - s_vm - opaque[pd[q + su - sv]]
							var a2 := 0 if (s_up == 1 and s_vp == 1) else 3 - s_up - s_vp - opaque[pd[q + su + sv]]
							var a3 := 0 if (s_um == 1 and s_vp == 1) else 3 - s_um - s_vp - opaque[pd[q - su + sv]]
							var surf := 1 if r == BlockDef.Render.CUTOUT else 0
							key = (ftex[b * 6 + face] + 1) | (a0 << 16) | (a1 << 18) | (a2 << 20) | (a3 << 22) | (surf << 24)
						if key != 0:
							any = true
					mask[n] = key
					n += 1
			if not any:
				continue
			var plane := slice + (1 if sg > 0 else 0)
			for v in 16:
				var u := 0
				while u < 16:
					var key := mask[v * 16 + u]
					if key == 0:
						u += 1
						continue
					var aob := (key >> 16) & 0xFF
					var w := 1
					var h := 1
					if aob == 0xFF or aob == 0 or aob == 0x55 or aob == 0xAA:
						while u + w < 16 and mask[v * 16 + u + w] == key:
							w += 1
						var blocked := false
						while v + h < 16 and not blocked:
							var row := (v + h) * 16 + u
							for k in w:
								if mask[row + k] != key:
									blocked = true
									break
							if not blocked:
								h += 1
					for dv in h:
						var row2 := (v + dv) * 16 + u
						for du in w:
							mask[row2 + du] = 0
					var surf_i := (key >> 24) & 3
					var p := float(plane)
					if surf_i == 2 and face == VC.Face.POS_Y:
						p -= LIQUID_DROP
					_emit(bufs[surf_i], axis, ua, va, sg, p, u, v, w, h,
							(key & 0xFFFF) - 1, aob, normal)
					u += w
	return [bufs[0].to_arrays(), bufs[1].to_arrays(), bufs[2].to_arrays()]


static func _uv(axis: int, sg: int, u: float, v: float) -> Vector2:
	if axis == 1:
		return Vector2(u, v)
	if axis == 0:
		return Vector2(-u if sg > 0 else u, -v)
	return Vector2(u if sg > 0 else -u, -v)


static func _emit(buf: Buf, axis: int, ua: int, va: int, sg: int, plane: float,
		u0: int, v0: int, w: int, h: int, layer: int, aob: int, normal: Vector3) -> void:
	var p0 := Vector3()
	p0[axis] = plane
	p0[ua] = u0
	p0[va] = v0
	var p1 := p0
	p1[ua] = u0 + w
	var p2 := p1
	p2[va] = v0 + h
	var p3 := p0
	p3[va] = v0 + h
	var base := buf.verts.size()
	buf.verts.append(p0)
	buf.verts.append(p1)
	buf.verts.append(p2)
	buf.verts.append(p3)
	buf.uvs.append(_uv(axis, sg, u0, v0))
	buf.uvs.append(_uv(axis, sg, u0 + w, v0))
	buf.uvs.append(_uv(axis, sg, u0 + w, v0 + h))
	buf.uvs.append(_uv(axis, sg, u0, v0 + h))
	var a0 := aob & 3
	var a1 := (aob >> 2) & 3
	var a2 := (aob >> 4) & 3
	var a3 := (aob >> 6) & 3
	for a in [a0, a1, a2, a3]:
		var c: float = AO_CURVE[a]
		buf.colors.append(Color(c, c, c, 1.0))
		buf.normals.append(normal)
		buf.uv2s.append(Vector2(layer, 0.0))
	# Godot treats clockwise triangles as front faces. For corner order
	# p0..p3, cross(p1-p0, p2-p0) points along (U x V); that is -A for the
	# X and Y axes and +A for Z. Flip winding when it would face inward.
	var s_uv := 1 if axis == 2 else -1
	var ccw := s_uv * sg > 0
	var flip_diag := a0 + a2 > a1 + a3
	var idx: Array[int] = IDX_CW
	if not ccw:
		if flip_diag:
			idx = IDX_CW_FLIP
	elif flip_diag:
		idx = IDX_CCW_FLIP
	else:
		idx = IDX_CCW
	for i in idx:
		buf.indices.append(base + i)
