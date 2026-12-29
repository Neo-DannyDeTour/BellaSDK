@tool
class_name MolotokPrimitives
extends RefCounted
## Stateless B-Rep primitive generator producing vertices and n-gon faces for [MolotokBrush].

## Supported primitive brush geometry types.
enum ShapeType { WALL, FLOOR_CEILING, BOX, WEDGE_RAMP, CYLINDER, ARCH, SPHERE_DOME, STAIRS }

## Welding epsilon in meters for generated primitive vertices.
const WELD_EPS: float = 0.0005


## Generates `{"vertices": PackedVector3Array, "faces": Array[Dictionary]}` for [param shape].
static func generate(shape: ShapeType, params: Dictionary = {}) -> Dictionary:
	if shape == ShapeType.WALL:
		var w: float = MolotokGeometryUtils.get_float(params, "width", 4.0)
		var h: float = MolotokGeometryUtils.get_float(params, "height", 3.0)
		var d: float = MolotokGeometryUtils.get_float(params, "depth", 0.25)
		return _make_box_data(w, h, d, false)
	if shape == ShapeType.FLOOR_CEILING:
		var w: float = MolotokGeometryUtils.get_float(params, "width", 4.0)
		var d: float = MolotokGeometryUtils.get_float(params, "depth", 4.0)
		var t: float = MolotokGeometryUtils.get_float(
			params, "thickness", MolotokGeometryUtils.get_float(params, "height", 0.25)
		)
		return _make_box_data(w, t, d, false)
	if shape == ShapeType.BOX:
		var raw_size: Variant = params.get("size", null)
		var w: float = MolotokGeometryUtils.get_float(params, "width", 1.0)
		var h: float = MolotokGeometryUtils.get_float(params, "height", 1.0)
		var d: float = MolotokGeometryUtils.get_float(params, "depth", 1.0)
		if raw_size is Vector3:
			var sz: Vector3 = raw_size
			w = sz.x
			h = sz.y
			d = sz.z
		var centered_y: bool = MolotokGeometryUtils.get_bool(params, "centered_y", false)
		return _make_box_data(w, h, d, centered_y)
	if shape == ShapeType.WEDGE_RAMP:
		var w: float = MolotokGeometryUtils.get_float(params, "width", 2.0)
		var h: float = MolotokGeometryUtils.get_float(params, "height", 1.0)
		var d: float = MolotokGeometryUtils.get_float(params, "depth", 2.0)
		return _make_wedge_data(w, h, d)
	if shape == ShapeType.CYLINDER:
		var r: float = MolotokGeometryUtils.get_float(params, "radius", 0.5)
		var h: float = MolotokGeometryUtils.get_float(params, "height", 2.0)
		var sides: int = MolotokGeometryUtils.get_int(
			params, "sides", MolotokGeometryUtils.get_int(params, "segments", 16)
		)
		return _make_cylinder_data(r, h, sides)
	if shape == ShapeType.ARCH:
		var w: float = MolotokGeometryUtils.get_float(params, "width", 3.0)
		var h: float = MolotokGeometryUtils.get_float(params, "height", 3.0)
		var d: float = MolotokGeometryUtils.get_float(params, "depth", 0.5)
		var open_w: float = MolotokGeometryUtils.get_float(params, "arch_width", w * 0.6)
		var open_h: float = MolotokGeometryUtils.get_float(params, "arch_height", h * 0.75)
		var steps: int = MolotokGeometryUtils.get_int(
			params, "arch_steps", MolotokGeometryUtils.get_int(params, "steps", 8)
		)
		return _make_arch_data(w, h, d, open_w, open_h, steps)
	if shape == ShapeType.SPHERE_DOME:
		var r: float = MolotokGeometryUtils.get_float(params, "radius", 1.0)
		var rings: int = MolotokGeometryUtils.get_int(params, "rings", 6)
		var segs: int = MolotokGeometryUtils.get_int(params, "segments", 12)
		var is_dome: bool = MolotokGeometryUtils.get_bool(params, "is_dome", false)
		var centered: bool = MolotokGeometryUtils.get_bool(params, "centered", false)
		return _make_sphere_data(r, rings, segs, is_dome, centered)
	var sw: float = MolotokGeometryUtils.get_float(params, "width", 2.0)
	var sh: float = MolotokGeometryUtils.get_float(params, "height", 2.0)
	var sd: float = MolotokGeometryUtils.get_float(params, "depth", 3.0)
	var s_steps: int = MolotokGeometryUtils.get_int(params, "steps", 8)
	return _make_stairs_data(sw, sh, sd, s_steps)


## Generates [param shape] and returns a built [MolotokBrush] with optional [param mat].
static func create_brush(
	shape: ShapeType,
	params: Dictionary = {},
	mat: Material = null,
) -> MolotokBrush:
	var data: Dictionary = generate(shape, params)
	var brush: MolotokBrush = MolotokBrush.new()
	if is_instance_valid(mat):
		brush.brush_material = mat
	var raw_v: Variant = data.get("vertices", PackedVector3Array())
	var raw_f: Variant = data.get("faces", [])
	brush.vertices = raw_v if raw_v is PackedVector3Array else PackedVector3Array()
	var typed_faces: Array[Dictionary] = []
	if raw_f is Array:
		for item: Variant in raw_f as Array:
			if item is Dictionary:
				typed_faces.append(item as Dictionary)
	brush.faces = typed_faces
	brush.soft_edges = MolotokGeometryUtils.to_typed_edges(data.get("soft_edges", []))
	brush.rebuild_mesh()
	return brush


## Builds a solid wall with rectangular through-openings defined by [param openings] in (u, v).
static func make_opening_wall(
	width: float,
	height: float,
	depth: float,
	openings: Array[Rect2],
) -> Dictionary:
	var w: float = maxf(width, 0.1)
	var h: float = maxf(height, 0.1)
	var d: float = maxf(depth, 0.05)
	var hw: float = w * 0.5
	var hd: float = d * 0.5

	var xs: Array[float] = [-hw, hw]
	var ys: Array[float] = [0.0, h]
	var clamped_rects: Array[Rect2] = []
	for rect: Rect2 in openings:
		var u0: float = clampf(minf(rect.position.x, rect.position.x + rect.size.x), -hw, hw)
		var u1: float = clampf(maxf(rect.position.x, rect.position.x + rect.size.x), -hw, hw)
		var v0: float = clampf(minf(rect.position.y, rect.position.y + rect.size.y), 0.0, h)
		var v1: float = clampf(maxf(rect.position.y, rect.position.y + rect.size.y), 0.0, h)
		if (u1 - u0) < 0.01 or (v1 - v0) < 0.01:
			continue
		clamped_rects.append(Rect2(u0, v0, u1 - u0, v1 - v0))
		_append_unique_coord(xs, u0)
		_append_unique_coord(xs, u1)
		_append_unique_coord(ys, v0)
		_append_unique_coord(ys, v1)
	xs.sort()
	ys.sort()

	var nx: int = xs.size() - 1
	var ny: int = ys.size() - 1
	var solid: Array[Array] = []
	for ix: int in range(nx):
		var col: Array[bool] = []
		var cx: float = (xs[ix] + xs[ix + 1]) * 0.5
		for iy: int in range(ny):
			var cy: float = (ys[iy] + ys[iy + 1]) * 0.5
			col.append(not _point_in_any_rect(cx, cy, clamped_rects))
		solid.append(col)

	var verts: PackedVector3Array = PackedVector3Array()
	var faces: Array[Dictionary] = []

	for ix: int in range(nx):
		var x0: float = xs[ix]
		var x1: float = xs[ix + 1]
		if (x1 - x0) < WELD_EPS:
			continue
		for iy: int in range(ny):
			var y0: float = ys[iy]
			var y1: float = ys[iy + 1]
			if (y1 - y0) < WELD_EPS:
				continue
			if not bool(solid[ix][iy]):
				continue

			_add_quad_pts(
				verts,
				faces,
				Vector3(x0, y0, hd),
				Vector3(x0, y1, hd),
				Vector3(x1, y1, hd),
				Vector3(x1, y0, hd),
			)
			_add_quad_pts(
				verts,
				faces,
				Vector3(x1, y0, -hd),
				Vector3(x1, y1, -hd),
				Vector3(x0, y1, -hd),
				Vector3(x0, y0, -hd),
			)
			if ix == 0 or not bool(solid[ix - 1][iy]):
				_add_quad_pts(
					verts,
					faces,
					Vector3(x0, y0, -hd),
					Vector3(x0, y1, -hd),
					Vector3(x0, y1, hd),
					Vector3(x0, y0, hd),
				)
			if ix == nx - 1 or not bool(solid[ix + 1][iy]):
				_add_quad_pts(
					verts,
					faces,
					Vector3(x1, y0, hd),
					Vector3(x1, y1, hd),
					Vector3(x1, y1, -hd),
					Vector3(x1, y0, -hd),
				)
			if iy == 0 or not bool(solid[ix][iy - 1]):
				_add_quad_pts(
					verts,
					faces,
					Vector3(x0, y0, -hd),
					Vector3(x0, y0, hd),
					Vector3(x1, y0, hd),
					Vector3(x1, y0, -hd),
				)
			if iy == ny - 1 or not bool(solid[ix][iy + 1]):
				_add_quad_pts(
					verts,
					faces,
					Vector3(x0, y1, hd),
					Vector3(x0, y1, -hd),
					Vector3(x1, y1, -hd),
					Vector3(x1, y1, hd),
				)

	return {"vertices": verts, "faces": faces}


## Generates an axis-aligned box with bottom at y=0 (or centered in Y).
static func _make_box_data(w: float, h: float, d: float, centered_y: bool) -> Dictionary:
	var hw: float = maxf(w, 0.05) * 0.5
	var hh: float = maxf(h, 0.05)
	var hd: float = maxf(d, 0.05) * 0.5
	var y0: float = -hh * 0.5 if centered_y else 0.0
	var y1: float = hh * 0.5 if centered_y else hh

	var verts: PackedVector3Array = PackedVector3Array(
		[
			Vector3(-hw, y0, -hd),
			Vector3(hw, y0, -hd),
			Vector3(hw, y1, -hd),
			Vector3(-hw, y1, -hd),
			Vector3(-hw, y0, hd),
			Vector3(hw, y0, hd),
			Vector3(hw, y1, hd),
			Vector3(-hw, y1, hd),
		]
	)
	var faces: Array[Dictionary] = [
		MolotokBrush.make_face(PackedInt32Array([4, 7, 6, 5])),
		MolotokBrush.make_face(PackedInt32Array([1, 2, 3, 0])),
		MolotokBrush.make_face(PackedInt32Array([0, 3, 7, 4])),
		MolotokBrush.make_face(PackedInt32Array([5, 6, 2, 1])),
		MolotokBrush.make_face(PackedInt32Array([0, 4, 5, 1])),
		MolotokBrush.make_face(PackedInt32Array([7, 3, 2, 6])),
	]
	return {"vertices": verts, "faces": faces}


## Generates a triangular ramp rising from +Z (y=0) to -Z (y=h).
static func _make_wedge_data(w: float, h: float, d: float) -> Dictionary:
	var hw: float = maxf(w, 0.05) * 0.5
	var hh: float = maxf(h, 0.05)
	var hd: float = maxf(d, 0.05) * 0.5
	var verts: PackedVector3Array = PackedVector3Array(
		[
			Vector3(-hw, 0.0, -hd),
			Vector3(hw, 0.0, -hd),
			Vector3(hw, hh, -hd),
			Vector3(-hw, hh, -hd),
			Vector3(-hw, 0.0, hd),
			Vector3(hw, 0.0, hd),
		]
	)
	var faces: Array[Dictionary] = [
		MolotokBrush.make_face(PackedInt32Array([1, 2, 3, 0])),
		MolotokBrush.make_face(PackedInt32Array([0, 4, 5, 1])),
		MolotokBrush.make_face(PackedInt32Array([4, 3, 2, 5])),
		MolotokBrush.make_face(PackedInt32Array([0, 3, 4])),
		MolotokBrush.make_face(PackedInt32Array([5, 2, 1])),
	]
	return {"vertices": verts, "faces": faces}


## Generates a vertical cylinder with n-gon top/bottom caps and quad sides.
static func _make_cylinder_data(radius: float, height: float, sides: int) -> Dictionary:
	var r: float = maxf(radius, 0.05)
	var h: float = maxf(height, 0.05)
	var n: int = clampi(sides, 3, 32)
	var verts: PackedVector3Array = PackedVector3Array()
	var faces: Array[Dictionary] = []

	for i: int in range(n):
		var theta: float = TAU * float(i) / float(n)
		verts.append(Vector3(cos(theta) * r, 0.0, sin(theta) * r))
	for i: int in range(n):
		var theta: float = TAU * float(i) / float(n)
		verts.append(Vector3(cos(theta) * r, h, sin(theta) * r))

	for i: int in range(n):
		var nxt: int = (i + 1) % n
		faces.append(MolotokBrush.make_face(PackedInt32Array([nxt, n + nxt, n + i, i])))

	var top_cap: PackedInt32Array = PackedInt32Array()
	var bot_cap: PackedInt32Array = PackedInt32Array()
	for i: int in range(n):
		top_cap.append(n + i)
		bot_cap.append(n - 1 - i)
	faces.append(MolotokBrush.make_face(top_cap))
	faces.append(MolotokBrush.make_face(bot_cap))

	var soft_edges: Array[Vector2i] = []
	for i: int in range(n):
		soft_edges.append(Vector2i(i, n + i))
	return {"vertices": verts, "faces": faces, "soft_edges": soft_edges}


## Generates a freestanding arched opening wall block with welded quad/spandrel faces.
static func _make_arch_data(
	width: float,
	height: float,
	depth: float,
	open_width: float,
	open_height: float,
	steps: int,
) -> Dictionary:
	var w: float = maxf(width, 0.5)
	var h: float = maxf(height, 0.5)
	var d: float = maxf(depth, 0.05)
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var ow: float = clampf(open_width, 0.2, w - 0.2)
	var oh: float = clampf(open_height, 0.3, h - 0.15)
	var u0: float = -ow * 0.5
	var u1: float = ow * 0.5
	var arch_rise: float = minf(ow * 0.5, oh * 0.6)
	var v_spring: float = oh - arch_rise
	var clamped_steps: int = clampi(steps, 2, 32)

	var verts: PackedVector3Array = PackedVector3Array()
	var faces: Array[Dictionary] = []

	_add_box_section(verts, faces, -hw, u0, 0.0, h, -hd, hd, true, true, true, true)
	_add_box_section(verts, faces, u1, hw, 0.0, h, -hd, hd, true, true, true, true)

	var arc_pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(clamped_steps + 1):
		var frac: float = float(i) / float(clamped_steps)
		var theta: float = PI * (1.0 - frac)
		arc_pts.append(Vector2(cos(theta) * (ow * 0.5), v_spring + arch_rise * sin(theta)))

	for i: int in range(clamped_steps):
		var p0: Vector2 = arc_pts[i]
		var p1: Vector2 = arc_pts[i + 1]
		_add_quad_pts(
			verts,
			faces,
			Vector3(p0.x, p0.y, hd),
			Vector3(p0.x, h, hd),
			Vector3(p1.x, h, hd),
			Vector3(p1.x, p1.y, hd),
		)
		_add_quad_pts(
			verts,
			faces,
			Vector3(p1.x, p1.y, -hd),
			Vector3(p1.x, h, -hd),
			Vector3(p0.x, h, -hd),
			Vector3(p0.x, p0.y, -hd),
		)
		_add_quad_pts(
			verts,
			faces,
			Vector3(p0.x, p0.y, -hd),
			Vector3(p0.x, p0.y, hd),
			Vector3(p1.x, p1.y, hd),
			Vector3(p1.x, p1.y, -hd),
		)
		_add_quad_pts(
			verts,
			faces,
			Vector3(p0.x, h, hd),
			Vector3(p0.x, h, -hd),
			Vector3(p1.x, h, -hd),
			Vector3(p1.x, h, hd),
		)

	var soft_edges: Array[Vector2i] = []
	for i: int in range(1, clamped_steps):
		var pt: Vector2 = arc_pts[i]
		var back_vi: int = _weld_pt(verts, Vector3(pt.x, pt.y, -hd))
		var front_vi: int = _weld_pt(verts, Vector3(pt.x, pt.y, hd))
		if back_vi != front_vi:
			soft_edges.append(Vector2i(mini(back_vi, front_vi), maxi(back_vi, front_vi)))

	return {"vertices": verts, "faces": faces, "soft_edges": soft_edges}


## Generates a UV sphere or hemisphere dome with base at y=0 (unless [param centered]).
static func _make_sphere_data(
	radius: float,
	rings: int,
	segments: int,
	is_dome: bool,
	centered: bool,
) -> Dictionary:
	var r: float = maxf(radius, 0.05)
	var r_cnt: int = clampi(rings, 3, 24)
	var s_cnt: int = clampi(segments, 4, 32)
	var cy: float = 0.0 if (is_dome or centered) else r

	var verts: PackedVector3Array = PackedVector3Array()
	var faces: Array[Dictionary] = []

	var top_idx: int = verts.size()
	verts.append(Vector3(0.0, cy + r, 0.0))

	var max_phi: float = PI * 0.5 if is_dome else PI
	var ring_loops: Array[PackedInt32Array] = []
	var ring_end: int = r_cnt if is_dome else r_cnt - 1
	for ring_i: int in range(1, ring_end + 1):
		var phi: float = max_phi * float(ring_i) / float(r_cnt)
		var ring_y: float = cy + cos(phi) * r
		var ring_r: float = sin(phi) * r
		var loop: PackedInt32Array = PackedInt32Array()
		for seg_i: int in range(s_cnt):
			var theta: float = TAU * float(seg_i) / float(s_cnt)
			loop.append(verts.size())
			verts.append(Vector3(cos(theta) * ring_r, ring_y, sin(theta) * ring_r))
		ring_loops.append(loop)

	var first_loop: PackedInt32Array = ring_loops[0]
	for seg_i: int in range(s_cnt):
		var nxt: int = (seg_i + 1) % s_cnt
		faces.append(
			MolotokBrush.make_face(PackedInt32Array([top_idx, first_loop[seg_i], first_loop[nxt]]))
		)

	for lr_i: int in range(ring_loops.size() - 1):
		var up_loop: PackedInt32Array = ring_loops[lr_i]
		var dn_loop: PackedInt32Array = ring_loops[lr_i + 1]
		for seg_i: int in range(s_cnt):
			var nxt: int = (seg_i + 1) % s_cnt
			faces.append(
				MolotokBrush.make_face(
					PackedInt32Array([dn_loop[nxt], up_loop[nxt], up_loop[seg_i], dn_loop[seg_i]])
				)
			)

	var last_loop: PackedInt32Array = ring_loops[ring_loops.size() - 1]
	var soft_edges: Array[Vector2i] = []
	for seg_i: int in range(s_cnt):
		soft_edges.append(
			Vector2i(mini(top_idx, first_loop[seg_i]), maxi(top_idx, first_loop[seg_i]))
		)

	for lr_i: int in range(ring_loops.size()):
		var loop: PackedInt32Array = ring_loops[lr_i]
		var is_dome_base_rim: bool = is_dome and lr_i == ring_loops.size() - 1
		if not is_dome_base_rim:
			for seg_i: int in range(s_cnt):
				var nxt: int = (seg_i + 1) % s_cnt
				soft_edges.append(
					Vector2i(mini(loop[seg_i], loop[nxt]), maxi(loop[seg_i], loop[nxt]))
				)
		if lr_i < ring_loops.size() - 1:
			var next_loop: PackedInt32Array = ring_loops[lr_i + 1]
			for seg_i: int in range(s_cnt):
				soft_edges.append(
					Vector2i(
						mini(loop[seg_i], next_loop[seg_i]),
						maxi(loop[seg_i], next_loop[seg_i]),
					)
				)

	if is_dome:
		var bot_ngon: PackedInt32Array = PackedInt32Array()
		for seg_i: int in range(s_cnt - 1, -1, -1):
			bot_ngon.append(last_loop[seg_i])
		faces.append(MolotokBrush.make_face(bot_ngon))
	else:
		var bot_idx: int = verts.size()
		verts.append(Vector3(0.0, cy - r, 0.0))
		for seg_i: int in range(s_cnt):
			var nxt: int = (seg_i + 1) % s_cnt
			faces.append(
				MolotokBrush.make_face(
					PackedInt32Array([bot_idx, last_loop[nxt], last_loop[seg_i]])
				)
			)
			soft_edges.append(
				Vector2i(mini(bot_idx, last_loop[seg_i]), maxi(bot_idx, last_loop[seg_i]))
			)

	return {"vertices": verts, "faces": faces, "soft_edges": soft_edges}


## Generates a solid stepped staircase rising from +Z (y=0) to -Z (y=height).
static func _make_stairs_data(width: float, height: float, depth: float, steps: int) -> Dictionary:
	var w: float = maxf(width, 0.1)
	var h: float = maxf(height, 0.1)
	var d: float = maxf(depth, 0.1)
	var s_cnt: int = clampi(steps, 1, 32)
	var hw: float = w * 0.5
	var hd: float = d * 0.5
	var step_h: float = h / float(s_cnt)
	var step_d: float = d / float(s_cnt)

	var verts: PackedVector3Array = PackedVector3Array()
	var faces: Array[Dictionary] = []

	var left_profile: PackedInt32Array = PackedInt32Array()
	var right_profile: PackedInt32Array = PackedInt32Array()

	left_profile.append(_weld_pt(verts, Vector3(-hw, 0.0, -hd)))
	right_profile.append(_weld_pt(verts, Vector3(hw, 0.0, -hd)))

	for i: int in range(s_cnt):
		var y_lo: float = float(i) * step_h
		var y_hi: float = float(i + 1) * step_h
		var z_f: float = hd - float(i) * step_d
		var z_b: float = hd - float(i + 1) * step_d
		_add_quad_pts(
			verts,
			faces,
			Vector3(-hw, y_lo, z_f),
			Vector3(-hw, y_hi, z_f),
			Vector3(hw, y_hi, z_f),
			Vector3(hw, y_lo, z_f),
		)
		_add_quad_pts(
			verts,
			faces,
			Vector3(-hw, y_hi, z_f),
			Vector3(-hw, y_hi, z_b),
			Vector3(hw, y_hi, z_b),
			Vector3(hw, y_hi, z_f),
		)
		left_profile.append(_weld_pt(verts, Vector3(-hw, y_lo, z_f)))
		left_profile.append(_weld_pt(verts, Vector3(-hw, y_hi, z_f)))
		right_profile.append(_weld_pt(verts, Vector3(hw, y_lo, z_f)))
		right_profile.append(_weld_pt(verts, Vector3(hw, y_hi, z_f)))

	left_profile.append(_weld_pt(verts, Vector3(-hw, h, -hd)))
	right_profile.append(_weld_pt(verts, Vector3(hw, h, -hd)))

	_add_quad_pts(
		verts,
		faces,
		Vector3(hw, 0.0, -hd),
		Vector3(hw, h, -hd),
		Vector3(-hw, h, -hd),
		Vector3(-hw, 0.0, -hd),
	)
	_add_quad_pts(
		verts,
		faces,
		Vector3(-hw, 0.0, -hd),
		Vector3(-hw, 0.0, hd),
		Vector3(hw, 0.0, hd),
		Vector3(hw, 0.0, -hd),
	)

	var left_rev: PackedInt32Array = PackedInt32Array()
	for i: int in range(left_profile.size() - 1, -1, -1):
		left_rev.append(left_profile[i])
	faces.append(MolotokBrush.make_face(left_rev))
	faces.append(MolotokBrush.make_face(right_profile))
	return {"vertices": verts, "faces": faces}


## Emits a rectangular prism section into [param verts] and [param faces].
static func _add_box_section(
	verts: PackedVector3Array,
	faces: Array[Dictionary],
	x0: float,
	x1: float,
	y0: float,
	y1: float,
	z0: float,
	z1: float,
	emit_left: bool,
	emit_right: bool,
	emit_bottom: bool,
	emit_top: bool,
) -> void:
	_add_quad_pts(
		verts,
		faces,
		Vector3(x0, y0, z1),
		Vector3(x0, y1, z1),
		Vector3(x1, y1, z1),
		Vector3(x1, y0, z1)
	)
	_add_quad_pts(
		verts,
		faces,
		Vector3(x1, y0, z0),
		Vector3(x1, y1, z0),
		Vector3(x0, y1, z0),
		Vector3(x0, y0, z0)
	)
	if emit_left:
		_add_quad_pts(
			verts,
			faces,
			Vector3(x0, y0, z0),
			Vector3(x0, y1, z0),
			Vector3(x0, y1, z1),
			Vector3(x0, y0, z1),
		)
	if emit_right:
		_add_quad_pts(
			verts,
			faces,
			Vector3(x1, y0, z1),
			Vector3(x1, y1, z1),
			Vector3(x1, y1, z0),
			Vector3(x1, y0, z0),
		)
	if emit_bottom:
		_add_quad_pts(
			verts,
			faces,
			Vector3(x0, y0, z0),
			Vector3(x0, y0, z1),
			Vector3(x1, y0, z1),
			Vector3(x1, y0, z0),
		)
	if emit_top:
		_add_quad_pts(
			verts,
			faces,
			Vector3(x0, y1, z1),
			Vector3(x0, y1, z0),
			Vector3(x1, y1, z0),
			Vector3(x1, y1, z1),
		)


## Welds four 3D corner points into [param verts] and appends a quad face to [param faces].
static func _add_quad_pts(
	verts: PackedVector3Array,
	faces: Array[Dictionary],
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
) -> void:
	var ia: int = _weld_pt(verts, a)
	var ib: int = _weld_pt(verts, b)
	var ic: int = _weld_pt(verts, c)
	var id: int = _weld_pt(verts, d)
	faces.append(MolotokBrush.make_face(PackedInt32Array([ia, ib, ic, id])))


## Returns existing vertex index within [constant WELD_EPS] or appends [param pt] to [param verts].
static func _weld_pt(verts: PackedVector3Array, pt: Vector3) -> int:
	var eps_sq: float = WELD_EPS * WELD_EPS
	for i: int in range(verts.size()):
		if verts[i].distance_squared_to(pt) <= eps_sq:
			return i
	var idx: int = verts.size()
	verts.append(pt)
	return idx


## Appends [param value] to [param coords] if not already present within [constant WELD_EPS].
static func _append_unique_coord(coords: Array[float], value: float) -> void:
	for existing: float in coords:
		if absf(existing - value) <= WELD_EPS:
			return
	coords.append(value)


## Returns true if (x, y) lies inside any rectangle of [param rects].
static func _point_in_any_rect(x: float, y: float, rects: Array[Rect2]) -> bool:
	for rect: Rect2 in rects:
		if (
			x >= rect.position.x
			and x <= rect.position.x + rect.size.x
			and y >= rect.position.y
			and y <= rect.position.y + rect.size.y
		):
			return true
	return false
