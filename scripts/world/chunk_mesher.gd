class_name ChunkMesher
extends RefCounted
## Greedy mesher for one 16x16x16 section. Runs on worker threads: it only
## reads packed arrays and returns plain mesh arrays (no Objects/Nodes).
##
## * Faces between two opaque blocks are culled.
## * Coplanar faces with the same texture, uniform ambient occlusion and the
##   same biome tint are merged into larger quads (greedy meshing). Faces with
##   non-uniform AO are emitted 1x1 so the AO gradient stays correct.
## * Textures come from a Texture2DArray; UVs are in block units and the shader
##   wraps them, so a merged 5x3 quad shows the texture tiled 5x3 times.
## * Liquids: the top layer is lowered according to its flow level.
## * Plants (CROSS render) are two diagonal quads.
## * Four surfaces: 0 opaque, 1 cutout (leaves/glass/plants), 2 water, 3 lava.
## * Lighting (Phase 5): every vertex gets smooth sky and block light, the
##   average of the four open cells around that corner of the face. Sky light
##   goes in COLOR.a, block light in UV2.y (liquids add 2.0 there when the
##   liquid is moving). Faces only merge when their light is uniform.

const P := 18      # padded edge (16 + 1 on each side)
const P2 := 324    # P * P
const SURFACES := 4
const AO_CURVE: Array[float] = [0.45, 0.64, 0.82, 1.0]
const IDX_CW: Array[int] = [0, 1, 2, 0, 2, 3]
const IDX_CW_FLIP: Array[int] = [0, 1, 3, 1, 2, 3]
const IDX_CCW: Array[int] = [0, 2, 1, 0, 3, 2]
const IDX_CCW_FLIP: Array[int] = [0, 3, 1, 1, 3, 2]
## Packed corner light for "full daylight, no block light" (4 x sky 60).
const LIGHT_FULL := 0x03C03C03C03C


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


## Liquid surface drop below the full block for a flow level (0 = source).
static func liquid_drop(level: int) -> float:
	return 0.125 + level * 0.1


## Copies the section plus a 1-voxel border from the 3x3 column neighbourhood.
## Returns [ids: PackedInt32Array 18^3, liquid_levels: PackedByteArray 18^3,
## light: PackedByteArray 18^3 (sky << 4 | block), empty without `light`].
## `cols[(dz + 1) * 3 + (dx + 1)]`. `light` is [skies, blocks, heightmaps],
## each an Array of 9 in the same order.
static func build_padded(cols: Array, section: int, below_id: int, light: Array = []) -> Array:
	var pd := PackedInt32Array()
	pd.resize(P * P2)
	var pl := PackedByteArray()
	pl.resize(P * P2)
	var plt := PackedByteArray()
	var has_lt := light.size() == 3
	if has_lt:
		plt.resize(P * P2)
	var render := BlockRegistry.render_tbl
	var y0 := section * 16 - 1
	for py in P:
		var wy := y0 + py
		var base := py * P2
		if wy < 0:
			for i in P2:
				pd[base + i] = below_id
			continue
		if wy >= VC.WORLD_HEIGHT:
			if has_lt:
				for i in P2:
					plt[base + i] = 0xF0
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
			for px in P:
				var v: int
				if px == 0:
					v = c_l[zoff | 15]
				elif px == 17:
					v = c_r[zoff]
				else:
					v = c_c[zoff | (px - 1)]
				var id := v & 0xFFFF
				pd[row + px] = id
				if v > 0xFFFF and render[id] == BlockDef.Render.LIQUID:
					pl[row + px] = FluidSim.level_of(v)
				elif v > 0xFFFF and render[id] == BlockDef.Render.SHAPE:
					pl[row + px] = (v >> 16) & 0xFF
				if has_lt:
					var cx := 0 if px == 0 else (2 if px == 17 else 1)
					var ci := row_c * 3 + cx
					var li := ((px - 1) & 15) | (lz << 4)
					var hm: PackedInt32Array = light[2][ci]
					var sk: PackedByteArray = light[0][ci]
					var bl: PackedByteArray = light[1][ci]
					var s := 15
					if wy <= hm[li]:
						s = sk[li | yoff] if sk.size() == VC.COLUMN_VOLUME else 0
					var b := bl[li | yoff] if bl.size() == VC.COLUMN_VOLUME else 0
					plt[row + px] = (s << 4) | b
	return [pd, pl, plt]


## Biome ids for the 18x18 padded column area. `bios` mirrors `cols`.
static func build_padded_biomes(bios: Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(P * P)
	for pz in P:
		var row_c := 0 if pz == 0 else (2 if pz == 17 else 1)
		var lz := (pz - 1) & 15
		for px in P:
			var col_c := 0 if px == 0 else (2 if px == 17 else 1)
			var bm: PackedByteArray = bios[row_c * 3 + col_c]
			if bm.size() == 256:
				out[pz * P + px] = bm[((px - 1) & 15) | (lz << 4)]
	return out


static func _tint(tint: int, biome: int) -> Color:
	if tint == BlockDef.Tint.NONE:
		return Color(1, 1, 1)
	var arr := BiomeRegistry.grass_colors if tint == BlockDef.Tint.GRASS else BiomeRegistry.foliage_colors
	if biome < arr.size():
		return arr[biome]
	return BlockRegistry.ICON_TINT[tint]


## Smooth light for the four corners of a face that looks into cell `q`.
## Each corner is the average of up to four open cells (like the AO), as
## sky * 4 (6 bits) | block * 4 (6 bits) << 6; corner k sits at bits 12k.
static func _corner_light(plt: PackedByteArray, pd: PackedInt32Array, opaque: PackedByteArray, q: int, su: int, sv: int, glow: int) -> int:
	var c := plt[q]
	var cs := c >> 4
	var cb := c & 15
	var out := 0
	var shift := 0
	for k in 4:
		var du := su if (k == 1 or k == 2) else -su
		var dv := sv if k >= 2 else -sv
		var s := cs
		var b := cb
		var n := 1
		var o1 := opaque[pd[q + du]]
		var o2 := opaque[pd[q + dv]]
		if o1 == 0:
			var l := plt[q + du]
			s += l >> 4
			b += l & 15
			n += 1
		if o2 == 0:
			var l := plt[q + dv]
			s += l >> 4
			b += l & 15
			n += 1
		if (o1 == 0 or o2 == 0) and opaque[pd[q + du + dv]] == 0:
			var l := plt[q + du + dv]
			s += l >> 4
			b += l & 15
			n += 1
		var s4 := (s * 4 + (n >> 1)) / n
		var b4 := maxi((b * 4 + (n >> 1)) / n, glow * 4)
		out |= (s4 | (b4 << 6)) << shift
		shift += 12
	return out


## Uniform corner light from one packed cell value (sky << 4 | block).
static func _flat_light(l: int, glow: int = 0) -> int:
	var one := ((l >> 4) * 4) | (maxi(l & 15, glow) * 4 << 6)
	return one | (one << 12) | (one << 24) | (one << 36)


## Returns one array-of-arrays per surface ([] when that surface is empty).
## `pl` (liquid levels), `pbio` (padded biomes) and `plt` (padded light) may
## be empty; without light every face is fully sky lit.
static func build(pd: PackedInt32Array, pl: PackedByteArray = PackedByteArray(), pbio: PackedByteArray = PackedByteArray(), plt: PackedByteArray = PackedByteArray()) -> Array:
	var bufs: Array[Buf] = [Buf.new(), Buf.new(), Buf.new(), Buf.new()]
	var render := BlockRegistry.render_tbl
	var opaque := BlockRegistry.opaque_tbl
	var wet := BlockRegistry.wet_tbl
	var water := BlockRegistry.WATER
	var cull_self := BlockRegistry.cull_self_tbl
	var ftex := BlockRegistry.face_tex
	var tint_tbl := BlockRegistry.tint_tbl
	var surf_tbl := BlockRegistry.surface_tbl
	var has_pl := pl.size() == pd.size()
	var has_bio := pbio.size() == P * P
	var has_lt := plt.size() == pd.size()
	var emit := LightEngine.emit_tbl
	if emit.size() != render.size():
		LightEngine.init_tables()
		emit = LightEngine.emit_tbl
	var sway := LightEngine.sway_tbl
	var mask := PackedInt64Array()
	mask.resize(256)
	var lmask := PackedInt64Array()
	lmask.resize(256)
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
					var lk := LIGHT_FULL
					if b != 0:
						var r := render[b]
						var nb := pd[pi + nofs]
						if r == BlockDef.Render.LIQUID:
							var above := pd[pi + P2]
							var top := 1 if (above != b and not (b == water and wet[above] == 1)) else 0
							var lvl := pl[pi] & 7 if (has_pl and top == 1 and (pl[pi] & 8) == 0) else 0
							var show := nb != b and opaque[nb] == 0 and not (b == water and wet[nb] == 1)
							if not show and nb == b and axis != 1 and top == 1 and has_pl:
								# Step down to a thinner neighbouring flow: draw the side.
								var q := pi + nofs
								if pd[q + P2] != b:
									var nl := pl[q] & 7 if (pl[q] & 8) == 0 else 0
									show = nl > lvl
							if show:
								key = (ftex[b * 6 + face] + 1) | (0xFF << 16) | (surf_tbl[b] << 24) | (top << 26) | (lvl << 27)
								if has_pl and pl[pi] != 0:
									key |= 1 << 30  # moving liquid: the shader animates the current
								if has_lt:
									lk = _flat_light(plt[pi + nofs], emit[b])
						elif r != BlockDef.Render.CROSS and r != BlockDef.Render.SHAPE and opaque[nb] == 0 and not (cull_self[b] == 1 and nb == b):
							var q := pi + nofs
							var s_um := opaque[pd[q - su]]
							var s_up := opaque[pd[q + su]]
							var s_vm := opaque[pd[q - sv]]
							var s_vp := opaque[pd[q + sv]]
							var a0 := 0 if (s_um == 1 and s_vm == 1) else 3 - s_um - s_vm - opaque[pd[q - su - sv]]
							var a1 := 0 if (s_up == 1 and s_vm == 1) else 3 - s_up - s_vm - opaque[pd[q + su - sv]]
							var a2 := 0 if (s_up == 1 and s_vp == 1) else 3 - s_up - s_vp - opaque[pd[q + su + sv]]
							var a3 := 0 if (s_um == 1 and s_vp == 1) else 3 - s_um - s_vp - opaque[pd[q - su + sv]]
							key = (ftex[b * 6 + face] + 1) | (a0 << 16) | (a1 << 18) | (a2 << 20) | (a3 << 22) | (surf_tbl[b] << 24)
							if tint_tbl[b] == BlockDef.Tint.FOLIAGE or (tint_tbl[b] == BlockDef.Tint.GRASS and face == VC.Face.POS_Y):
								var bio := 0
								if has_bio:
									bio = pbio[(pi % P2)]
								key |= (tint_tbl[b] << 30) | ((bio + 1) << 32)
							if sway[b] == 1:
								key |= 1 << 48
							if has_lt:
								lk = _corner_light(plt, pd, opaque, q, su, sv, emit[b])
						if key != 0:
							any = true
					mask[n] = key
					lmask[n] = lk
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
					var lk := lmask[v * 16 + u]
					var w := 1
					var h := 1
					var l_uniform := lk == (lk & 0xFFF) * 0x001001001001
					if l_uniform and (aob == 0xFF or aob == 0 or aob == 0x55 or aob == 0xAA):
						while u + w < 16 and mask[v * 16 + u + w] == key and lmask[v * 16 + u + w] == lk:
							w += 1
						var blocked := false
						while v + h < 16 and not blocked:
							var row := (v + h) * 16 + u
							for k in w:
								if mask[row + k] != key or lmask[row + k] != lk:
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
					var top_drop := 0.0
					if surf_i >= 2 and ((key >> 26) & 1) == 1:
						var drop := liquid_drop((key >> 27) & 7)
						if face == VC.Face.POS_Y:
							p -= drop
						elif axis != 1:
							top_drop = drop
					var tint := Color(1, 1, 1)
					var flow := 0.0
					var tt := (key >> 30) & 3
					if surf_i >= 2:
						flow = float((key >> 30) & 1)
						tt = 0
					elif (key >> 48) & 1 == 1:
						flow = 4.0  # leaves: UV2.y + 8 tells the shader to sway
					if tt != 0:
						tint = _tint(tt, ((key >> 32) & 0xFF) - 1) if has_bio else BlockRegistry.ICON_TINT[tt]
					_emit(bufs[surf_i], axis, ua, va, sg, p, u, v, w, h,
							(key & 0xFFFF) - 1, aob, normal, tint, top_drop, flow, lk)
					u += w
	_emit_plants(pd, pbio, has_bio, bufs[1], plt if has_lt else PackedByteArray())
	_emit_shapes(pd, pl if has_pl else PackedByteArray(), bufs, plt if has_lt else PackedByteArray())
	var out := []
	for b in bufs:
		out.append(b.to_arrays())
	return out


static func _emit_plants(pd: PackedInt32Array, pbio: PackedByteArray, has_bio: bool, buf: Buf, plt: PackedByteArray = PackedByteArray()) -> void:
	var render := BlockRegistry.render_tbl
	var has_lt := plt.size() == pd.size()
	for y in 16:
		for z in 16:
			var row := (y + 1) * P2 + (z + 1) * P + 1
			for x in 16:
				var b := pd[row + x]
				if b == 0 or render[b] != BlockDef.Render.CROSS:
					continue
				var tint := Color(1, 1, 1)
				var tt := BlockRegistry.tint_tbl[b]
				if tt != 0:
					tint = _tint(tt, pbio[(z + 1) * P + x + 1]) if has_bio else BlockRegistry.ICON_TINT[tt]
				var layer := float(BlockRegistry.face_tex[b * 6])
				var sky := 1.0
				var bl := 0.0
				if has_lt:
					var l := plt[row + x]
					sky = (l >> 4) / 15.0
					bl = maxf((l & 15) / 15.0, LightEngine.emit_tbl[b] / 15.0)
				# Plants sway in the wind: UV2.y + 4 marks the top vertices.
				var i := 0.12
				var j := 0.88
				for diag in 2:
					var a := Vector3(x + i, y, z + i) if diag == 0 else Vector3(x + i, y, z + j)
					var c := Vector3(x + j, y, z + j) if diag == 0 else Vector3(x + j, y, z + i)
					var base := buf.verts.size()
					buf.verts.append(a)
					buf.verts.append(c)
					buf.verts.append(c + Vector3.UP)
					buf.verts.append(a + Vector3.UP)
					buf.uvs.append(Vector2(0.001, 0.999))
					buf.uvs.append(Vector2(0.999, 0.999))
					buf.uvs.append(Vector2(0.999, 0.001))
					buf.uvs.append(Vector2(0.001, 0.001))
					for k in 4:
						buf.normals.append(Vector3.UP)
						buf.colors.append(Color(tint.r, tint.g, tint.b, sky))
						buf.uv2s.append(Vector2(layer, bl + (4.0 if k >= 2 else 0.0)))
					for k in IDX_CW:
						buf.indices.append(base + k)


## Slabs, stairs, fences and doors: their boxes, with faces on the cell
## edge hidden when an opaque block covers them. Flat cell light, no AO.
static func _emit_shapes(pd: PackedInt32Array, pl: PackedByteArray, bufs: Array, plt: PackedByteArray) -> void:
	var render := BlockRegistry.render_tbl
	var opaque := BlockRegistry.opaque_tbl
	var ftex := BlockRegistry.face_tex
	var has_lt := plt.size() == pd.size()
	var has_pl := pl.size() == pd.size()
	var strides := [1, P2, P]
	for y in 16:
		for z in 16:
			var row := (y + 1) * P2 + (z + 1) * P + 1
			for x in 16:
				var pi := row + x
				var b := pd[pi]
				if b == 0 or render[b] != BlockDef.Render.SHAPE:
					continue
				var sh := BlockShapes.shape_tbl[b]
				var st := pl[pi] if has_pl else 0
				var conn := 0
				if sh == BlockShapes.Shape.FENCE:
					var nbs := [pi - P, pi + 1, pi + P, pi - 1]
					for f in 4:
						if BlockShapes.connects_to(pd[nbs[f]]):
							conn |= 1 << f
				elif sh == BlockShapes.Shape.TRAIL:
					var nbs2 := [pi - P, pi + 1, pi + P, pi - 1]
					for f in 4:
						var nb: int = nbs2[f]
						if BlockShapes._links(pd[nb]) or BlockShapes._is_trail(pd[nb - P2]) or BlockShapes._is_trail(pd[nb + P2]):
							conn |= 1 << f
				var lk := _flat_light(plt[pi], LightEngine.emit_tbl[b]) if has_lt else LIGHT_FULL
				var buf: Buf = bufs[BlockRegistry.surface_tbl[b]]
				var o := Vector3(x, y, z)
				for box: AABB in BlockShapes.boxes(sh, st, conn):
					var mn := box.position
					var mx := box.position + box.size
					for face in 6:
						var axis := face >> 1
						var sg := 1 if (face & 1) == 0 else -1
						var edge := mx[axis] if sg > 0 else mn[axis]
						var on_edge := (sg > 0 and edge >= 0.999) or (sg < 0 and edge <= 0.001)
						if on_edge and opaque[pd[pi + sg * int(strides[axis])]] == 1:
							continue
						var ua := 2
						var va := 1
						if axis == 1:
							ua = 0
							va = 2
						elif axis == 2:
							ua = 0
							va = 1
						var flk := lk
						if on_edge and has_lt:
							flk = _flat_light(plt[pi + sg * int(strides[axis])], LightEngine.emit_tbl[b])
						_emit_box_face(buf, axis, ua, va, sg, o[axis] + edge,
								o[ua] + mn[ua], o[va] + mn[va], o[ua] + mx[ua], o[va] + mx[va],
								ftex[b * 6 + face], Vector3(VC.FACE_NORMALS[face]), flk)


static func _emit_box_face(buf: Buf, axis: int, ua: int, va: int, sg: int, plane: float,
		u0: float, v0: float, u1: float, v1: float, layer: int, normal: Vector3, lk: int) -> void:
	var p0 := Vector3()
	p0[axis] = plane
	p0[ua] = u0
	p0[va] = v0
	var p1 := p0
	p1[ua] = u1
	var p2 := p1
	p2[va] = v1
	var p3 := p0
	p3[va] = v1
	var base := buf.verts.size()
	buf.verts.append(p0)
	buf.verts.append(p1)
	buf.verts.append(p2)
	buf.verts.append(p3)
	buf.uvs.append(_uv(axis, sg, u0, v0))
	buf.uvs.append(_uv(axis, sg, u1, v0))
	buf.uvs.append(_uv(axis, sg, u1, v1))
	buf.uvs.append(_uv(axis, sg, u0, v1))
	for corner in 4:
		var l := (lk >> (corner * 12)) & 0xFFF
		buf.colors.append(Color(1, 1, 1, (l & 63) / 60.0))
		buf.normals.append(normal)
		buf.uv2s.append(Vector2(layer, (l >> 6) / 60.0))
	var s_uv := 1 if axis == 2 else -1
	var idx: Array[int] = IDX_CCW if s_uv * sg > 0 else IDX_CW
	for i in idx:
		buf.indices.append(base + i)


static func _uv(axis: int, sg: int, u: float, v: float) -> Vector2:
	if axis == 1:
		return Vector2(u, v)
	if axis == 0:
		return Vector2(-u if sg > 0 else u, -v)
	return Vector2(u if sg > 0 else -u, -v)


static func _emit(buf: Buf, axis: int, ua: int, va: int, sg: int, plane: float,
		u0: int, v0: int, w: int, h: int, layer: int, aob: int, normal: Vector3,
		tint: Color, top_drop: float, flow: float = 0.0, lk: int = LIGHT_FULL) -> void:
	var p0 := Vector3()
	p0[axis] = plane
	p0[ua] = u0
	p0[va] = v0
	var p1 := p0
	p1[ua] = u0 + w
	var p2 := p1
	p2[va] = v0 + h - top_drop
	var p3 := p0
	p3[va] = v0 + h - top_drop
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
	var corner := 0
	for a in [a0, a1, a2, a3]:
		var c: float = AO_CURVE[a]
		var l := (lk >> (corner * 12)) & 0xFFF
		corner += 1
		buf.colors.append(Color(tint.r * c, tint.g * c, tint.b * c, (l & 63) / 60.0))
		buf.normals.append(normal)
		buf.uv2s.append(Vector2(layer, (l >> 6) / 60.0 + flow * 2.0))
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
