@tool
class_name MolotokWallBrush
extends StaticBody3D
## Procedural parametric wall brush supporting cuts, extrusions, niches, openings, and arches.

## Default grid material assigned when [member wall_material] is null.
const DEFAULT_WALL_MATERIAL: Material = preload("res://prefabs/materials/prefab_grid_grey.tres")

## Geometric comparison tolerance in meters for cut edges and bounds.
const GEOM_EPS: float = 0.0005

## Minimum valid cut dimension in meters.
const MIN_CUT_SIZE: float = 0.01

## Wall width along local X in meters (spans [-wall_width*0.5, +wall_width*0.5]).
@export var wall_width: float = 4.0:
	set(value):
		wall_width = maxf(value, 0.25)
		if is_inside_tree():
			rebuild_mesh()

## Wall height along local Y in meters (spans [0.0, wall_height]).
@export var wall_height: float = 3.0:
	set(value):
		wall_height = maxf(value, 0.25)
		if is_inside_tree():
			rebuild_mesh()

## Wall thickness along local Z in meters (spans [-wall_depth*0.5, +wall_depth*0.5]).
@export var wall_depth: float = 0.25:
	set(value):
		wall_depth = maxf(value, 0.05)
		if is_inside_tree():
			rebuild_mesh()

## Material applied to surface 0 of the generated brush mesh.
@export var wall_material: Material = null:
	set(value):
		wall_material = value
		if is_inside_tree():
			rebuild_mesh()

## Rectangular and arched cuts with keys: u0, u1, v0, v1, extrude, arch_height, arch_steps.
@export var cuts: Array[Dictionary] = []:
	set(value):
		cuts = value
		if is_inside_tree():
			rebuild_mesh()

var _cached_tri_mesh: TriangleMesh = null


## Builds the procedural mesh and collision shape when entering the scene tree.
func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	rebuild_mesh()


## Adds a flush rectangular cut in local (u, v) wall coordinates and returns its cut index.
func add_cut(u0: float, u1: float, v0: float, v1: float) -> int:
	var half_w: float = wall_width * 0.5
	var min_u: float = clampf(minf(u0, u1), -half_w, half_w)
	var max_u: float = clampf(maxf(u0, u1), -half_w, half_w)
	var min_v: float = clampf(minf(v0, v1), 0.0, wall_height)
	var max_v: float = clampf(maxf(v0, v1), 0.0, wall_height)
	if (max_u - min_u) < MIN_CUT_SIZE or (max_v - min_v) < MIN_CUT_SIZE:
		return -1
	var entry: Dictionary = {
		"u0": min_u,
		"u1": max_u,
		"v0": min_v,
		"v1": max_v,
		"extrude": 0.0,
		"arch_height": 0.0,
		"arch_steps": 8,
	}
	cuts.append(entry)
	rebuild_mesh()
	return cuts.size() - 1


## Updates the extrusion depth of cut [param cut_idx] and rebuilds mesh and collision.
func set_cut_extrude(cut_idx: int, extrude_val: float) -> void:
	if cut_idx < 0 or cut_idx >= cuts.size():
		return
	var cut_dict: Dictionary = cuts[cut_idx]
	cut_dict["extrude"] = extrude_val
	cuts[cut_idx] = cut_dict
	rebuild_mesh()


## Updates the arch height and segment count of cut [param cut_idx] and rebuilds geometry.
func set_cut_arch(cut_idx: int, arch_height: float, arch_steps: int) -> void:
	if cut_idx < 0 or cut_idx >= cuts.size():
		return
	var cut_dict: Dictionary = cuts[cut_idx]
	var v1_val: float = _get_float(cut_dict, "v1", wall_height)
	var max_arch: float = maxf(0.0, wall_height - v1_val)
	cut_dict["arch_height"] = clampf(arch_height, 0.0, max_arch)
	cut_dict["arch_steps"] = clampi(arch_steps, 2, 64)
	cuts[cut_idx] = cut_dict
	rebuild_mesh()


## Removes cut at [param cut_idx] and rebuilds mesh and collision; returns true if removed.
func remove_cut(cut_idx: int) -> bool:
	if cut_idx < 0 or cut_idx >= cuts.size():
		return false
	cuts.remove_at(cut_idx)
	rebuild_mesh()
	return true


## Returns the cached [TriangleMesh] for editor viewport click picking.
func get_mesh_triangle_mesh() -> TriangleMesh:
	if not is_instance_valid(_cached_tri_mesh):
		var mesh_inst: MeshInstance3D = get_node_or_null("BrushMesh") as MeshInstance3D
		if is_instance_valid(mesh_inst) and is_instance_valid(mesh_inst.mesh):
			_cached_tri_mesh = mesh_inst.mesh.generate_triangle_mesh()
	return _cached_tri_mesh


## Ray-tests the front face and extruded cut caps; returns hit, local_uv, cut_index, near_top_edge.
func hit_test_front_face(ray_origin: Vector3, ray_dir: Vector3) -> Dictionary:
	var empty_result: Dictionary = {
		"hit": false,
		"local_uv": Vector2.ZERO,
		"cut_index": -1,
		"near_top_edge": false,
		"distance": INF,
		"point": Vector3.ZERO,
	}
	var inv_xf: Transform3D = (
		global_transform.affine_inverse() if is_inside_tree() else transform.affine_inverse()
	)
	var local_origin: Vector3 = inv_xf * ray_origin
	var local_dir: Vector3 = (inv_xf.basis * ray_dir).normalized()
	if local_dir.z >= -0.0001:
		return empty_result

	var half_w: float = wall_width * 0.5
	var z_front: float = wall_depth * 0.5
	var best_t: float = INF
	var best_uv: Vector2 = Vector2.ZERO
	var best_cut: int = -1
	var best_near_top: bool = false
	var best_pt: Vector3 = Vector3.ZERO
	var norm_cuts: Array[Dictionary] = _build_non_overlapping_cuts()

	for cut_data: Dictionary in norm_cuts:
		var raw_idx: int = _get_int(cut_data, "raw_index", -1)
		var u0: float = _get_float(cut_data, "u0", 0.0)
		var u1: float = _get_float(cut_data, "u1", 0.0)
		var v0: float = _get_float(cut_data, "v0", 0.0)
		var v1: float = _get_float(cut_data, "v1", 0.0)
		var extrude: float = _get_float(cut_data, "extrude", 0.0)
		var arch_h: float = _get_float(cut_data, "arch_height", 0.0)
		var v_top: float = v1 + arch_h
		var is_through: bool = extrude <= -wall_depth + GEOM_EPS
		var plane_z: float = z_front
		if not is_through:
			plane_z = z_front + extrude
		var t_val: float = (plane_z - local_origin.z) / local_dir.z
		if t_val < 0.0 or t_val >= best_t:
			continue
		var hit_pt: Vector3 = local_origin + local_dir * t_val
		if hit_pt.x < u0 - GEOM_EPS or hit_pt.x > u1 + GEOM_EPS:
			continue
		if hit_pt.y < v0 - GEOM_EPS or hit_pt.y > v_top + GEOM_EPS:
			continue
		if is_through:
			var on_spandrel: bool = (
				arch_h > 0.001 and hit_pt.y >= _eval_arch_y(u0, u1, v1, arch_h, hit_pt.x) - GEOM_EPS
			)
			if not on_spandrel:
				continue
		best_t = t_val
		best_uv = Vector2(hit_pt.x, hit_pt.y)
		best_cut = raw_idx
		best_near_top = _is_near_top_edge(hit_pt.y, v0, v1, v_top)
		best_pt = hit_pt

	var wall_t: float = (z_front - local_origin.z) / local_dir.z
	if wall_t >= 0.0 and wall_t < best_t:
		var wall_pt: Vector3 = local_origin + local_dir * wall_t
		if (
			wall_pt.x >= -half_w - GEOM_EPS
			and wall_pt.x <= half_w + GEOM_EPS
			and wall_pt.y >= -GEOM_EPS
			and wall_pt.y <= wall_height + GEOM_EPS
		):
			var found_cut: int = -1
			var near_top: bool = false
			var in_empty_through: bool = false
			for cut_data: Dictionary in norm_cuts:
				var u0: float = _get_float(cut_data, "u0", 0.0)
				var u1: float = _get_float(cut_data, "u1", 0.0)
				var v0: float = _get_float(cut_data, "v0", 0.0)
				var v1: float = _get_float(cut_data, "v1", 0.0)
				var extrude: float = _get_float(cut_data, "extrude", 0.0)
				var arch_h: float = _get_float(cut_data, "arch_height", 0.0)
				var v_top: float = v1 + arch_h
				if (
					wall_pt.x >= u0 - GEOM_EPS
					and wall_pt.x <= u1 + GEOM_EPS
					and wall_pt.y >= v0 - GEOM_EPS
					and wall_pt.y <= v_top + GEOM_EPS
				):
					if extrude <= -wall_depth + GEOM_EPS:
						var on_spandrel: bool = (
							arch_h > 0.001
							and wall_pt.y >= _eval_arch_y(u0, u1, v1, arch_h, wall_pt.x) - GEOM_EPS
						)
						if not on_spandrel:
							in_empty_through = true
							break
					found_cut = _get_int(cut_data, "raw_index", -1)
					near_top = _is_near_top_edge(wall_pt.y, v0, v1, v_top)
					break
			if not in_empty_through:
				best_t = wall_t
				best_uv = Vector2(
					clampf(wall_pt.x, -half_w, half_w),
					clampf(wall_pt.y, 0.0, wall_height),
				)
				best_cut = found_cut
				best_near_top = near_top
				best_pt = wall_pt

	if best_t == INF:
		return empty_result

	return {
		"hit": true,
		"local_uv": best_uv,
		"cut_index": best_cut,
		"near_top_edge": best_near_top,
		"distance": best_t,
		"point": best_pt,
	}


## Rebuilds the procedural [MeshInstance3D] and convex [CollisionShape3D] children.
func rebuild_mesh() -> void:
	var mesh_inst: MeshInstance3D = _ensure_mesh_instance()
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat: Material = wall_material if is_instance_valid(wall_material) else DEFAULT_WALL_MATERIAL
	if is_instance_valid(mat):
		st.set_material(mat)

	var norm_cuts: Array[Dictionary] = _build_non_overlapping_cuts()
	_emit_solid_wall_cells(st, norm_cuts)
	for cut_data: Dictionary in norm_cuts:
		_emit_cut_geometry(st, cut_data, norm_cuts)

	var mesh: ArrayMesh = st.commit()
	mesh_inst.mesh = mesh
	mesh_inst.layers = 1
	if is_instance_valid(mat):
		mesh_inst.set_surface_override_material(0, mat)

	_rebuild_convex_collisions(mesh, norm_cuts)
	if is_instance_valid(mesh) and mesh.get_surface_count() > 0:
		_cached_tri_mesh = mesh.generate_triangle_mesh()
	else:
		_cached_tri_mesh = null
	update_gizmos()


## Ensures child MeshInstance3D "BrushMesh" exists and returns it.
func _ensure_mesh_instance() -> MeshInstance3D:
	var existing: Node = get_node_or_null("BrushMesh")
	if existing is MeshInstance3D:
		return existing as MeshInstance3D
	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = &"BrushMesh"
	mesh_inst.layers = 1
	add_child(mesh_inst)
	return mesh_inst


## Ensures child CollisionShape3D "BrushCollision" exists and returns it.
func _ensure_collision_shape() -> CollisionShape3D:
	var existing: Node = get_node_or_null("BrushCollision")
	if existing is CollisionShape3D:
		return existing as CollisionShape3D
	var col_shape: CollisionShape3D = CollisionShape3D.new()
	col_shape.name = &"BrushCollision"
	add_child(col_shape)
	return col_shape


## Returns true if [param y_val] lies near the top edge or arch header of a cut.
func _is_near_top_edge(y_val: float, v0: float, v1: float, v_top: float) -> bool:
	var band: float = minf(0.25, (v1 - v0) * 0.35)
	return y_val >= (v1 - band) and y_val <= (v_top + 0.15)


## Normalizes a single cut dictionary to clamped wall bounds without overlap resolution.
func _normalize_single_cut(raw_cut: Dictionary) -> Dictionary:
	var half_w: float = wall_width * 0.5
	var raw_u0: float = _get_float(raw_cut, "u0", 0.0)
	var raw_u1: float = _get_float(raw_cut, "u1", 0.0)
	var raw_v0: float = _get_float(raw_cut, "v0", 0.0)
	var raw_v1: float = _get_float(raw_cut, "v1", 0.0)
	var u0: float = clampf(minf(raw_u0, raw_u1), -half_w, half_w)
	var u1: float = clampf(maxf(raw_u0, raw_u1), -half_w, half_w)
	var v0: float = clampf(minf(raw_v0, raw_v1), 0.0, wall_height)
	var v1: float = clampf(maxf(raw_v0, raw_v1), 0.0, wall_height)
	if (u1 - u0) < MIN_CUT_SIZE or (v1 - v0) < MIN_CUT_SIZE:
		return {}
	var extrude: float = _get_float(raw_cut, "extrude", 0.0)
	var raw_arch: float = maxf(0.0, _get_float(raw_cut, "arch_height", 0.0))
	var arch_h: float = clampf(raw_arch, 0.0, maxf(0.0, wall_height - v1))
	var arch_steps: int = clampi(_get_int(raw_cut, "arch_steps", 8), 2, 64)
	if arch_h <= 0.001:
		arch_h = 0.0
	return {
		"u0": u0,
		"u1": u1,
		"v0": v0,
		"v1": v1,
		"v_top": v1 + arch_h,
		"extrude": extrude,
		"arch_height": arch_h,
		"arch_steps": arch_steps,
	}


## Normalizes all cuts and clamps overlapping bounds safely against earlier cuts.
func _build_non_overlapping_cuts() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for idx: int in range(cuts.size()):
		var raw_cut: Dictionary = cuts[idx]
		var cand: Dictionary = _normalize_single_cut(raw_cut)
		if cand.is_empty():
			continue
		cand["raw_index"] = idx
		for prev: Dictionary in result:
			cand = _clamp_cut_against_existing(cand, prev)
			if cand.is_empty():
				break
		if not cand.is_empty():
			result.append(cand)
	return result


## Evaluates the elliptical arch height at horizontal coordinate [param u].
func _eval_arch_y(u0: float, u1: float, v1: float, arch_h: float, u: float) -> float:
	var rx: float = (u1 - u0) * 0.5
	if rx <= GEOM_EPS:
		return v1
	var cx: float = (u0 + u1) * 0.5
	var norm_x: float = clampf((u - cx) / rx, -1.0, 1.0)
	return v1 + arch_h * sqrt(maxf(0.0, 1.0 - norm_x * norm_x))


## Builds convex-only collision shapes (single hull if convex, decomposed hulls otherwise).
func _rebuild_convex_collisions(mesh: ArrayMesh, norm_cuts: Array[Dictionary]) -> void:
	var shapes: Array[Shape3D] = []
	if is_instance_valid(mesh) and mesh.get_surface_count() > 0:
		var has_depth_cut: bool = false
		for cut_data: Dictionary in norm_cuts:
			if absf(_get_float(cut_data, "extrude", 0.0)) > GEOM_EPS:
				has_depth_cut = true
				break
		if not has_depth_cut:
			var hull: ConvexPolygonShape3D = mesh.create_convex_shape(true, true)
			if is_instance_valid(hull):
				shapes.append(hull)
		else:
			shapes = _decompose_convex_shapes(mesh)

	var primary: CollisionShape3D = _ensure_collision_shape()
	if shapes.is_empty():
		primary.shape = null
	else:
		primary.shape = shapes[0]

	var needed_extra: int = maxi(0, shapes.size() - 1)
	for idx: int in range(needed_extra):
		var col_name: String = "BrushCollision_%d" % (idx + 1)
		var extra: CollisionShape3D = get_node_or_null(col_name) as CollisionShape3D
		if not is_instance_valid(extra):
			extra = CollisionShape3D.new()
			extra.name = StringName(col_name)
			add_child(extra)
		extra.shape = shapes[idx + 1]

	var stale_idx: int = needed_extra + 1
	while true:
		var stale_name: String = "BrushCollision_%d" % stale_idx
		var stale_node: Node = get_node_or_null(stale_name)
		if not is_instance_valid(stale_node):
			break
		remove_child(stale_node)
		if is_inside_tree():
			stale_node.queue_free()
		else:
			stale_node.free()
		stale_idx += 1


## Runs VHACD convex decomposition via a temporary [MeshInstance3D] and returns convex shapes.
func _decompose_convex_shapes(mesh: ArrayMesh) -> Array[Shape3D]:
	var shapes: Array[Shape3D] = []
	var temp_mi: MeshInstance3D = MeshInstance3D.new()
	temp_mi.mesh = mesh
	var settings: MeshConvexDecompositionSettings = MeshConvexDecompositionSettings.new()
	settings.max_concavity = 0.01
	settings.resolution = 200000
	settings.min_volume_per_convex_hull = 0.0001
	settings.max_convex_hulls = 16
	temp_mi.create_multiple_convex_collisions(settings)
	for child: Node in temp_mi.get_children():
		if child is StaticBody3D:
			for sub: Node in child.get_children():
				if sub is CollisionShape3D:
					var cs: CollisionShape3D = sub as CollisionShape3D
					if cs.shape is ConvexPolygonShape3D:
						shapes.append(cs.shape)
	temp_mi.free()
	if shapes.is_empty():
		var fallback: ConvexPolygonShape3D = mesh.create_convex_shape(true, true)
		if is_instance_valid(fallback):
			shapes.append(fallback)
	return shapes


## Clamps [param cand] outside [param prev] along the axis of smallest overlap, or returns empty.
func _clamp_cut_against_existing(cand: Dictionary, prev: Dictionary) -> Dictionary:
	var cu0: float = _get_float(cand, "u0", 0.0)
	var cu1: float = _get_float(cand, "u1", 0.0)
	var cv0: float = _get_float(cand, "v0", 0.0)
	var cv1: float = _get_float(cand, "v1", 0.0)
	var cvt: float = _get_float(cand, "v_top", cv1)
	var pu0: float = _get_float(prev, "u0", 0.0)
	var pu1: float = _get_float(prev, "u1", 0.0)
	var pv0: float = _get_float(prev, "v0", 0.0)
	var pvt: float = _get_float(prev, "v_top", 0.0)

	var ox: float = minf(cu1, pu1) - maxf(cu0, pu0)
	var oy: float = minf(cvt, pvt) - maxf(cv0, pv0)
	if ox <= GEOM_EPS or oy <= GEOM_EPS:
		return cand

	var new_u0: float = cu0
	var new_u1: float = cu1
	var new_v0: float = cv0
	var new_v1: float = cv1
	var new_arch: float = _get_float(cand, "arch_height", 0.0)

	var try_x_first: bool = ox <= oy
	var resolved: bool = false
	for attempt: int in range(2):
		var use_x: bool = try_x_first if attempt == 0 else not try_x_first
		if use_x:
			var tx0: float = cu0
			var tx1: float = cu1
			if (cu1 - pu1) >= (pu0 - cu0):
				tx0 = maxf(cu0, pu1)
			else:
				tx1 = minf(cu1, pu0)
			if (tx1 - tx0) >= MIN_CUT_SIZE:
				new_u0 = tx0
				new_u1 = tx1
				resolved = true
				break
		else:
			var tv0: float = cv0
			var tv1: float = cv1
			var t_arch: float = new_arch
			if (cvt - pvt) >= (pv0 - cv0):
				tv0 = maxf(cv0, pvt)
			else:
				var max_top: float = minf(cvt, pv0)
				if max_top < tv1:
					tv1 = max_top
					t_arch = 0.0
				else:
					t_arch = maxf(0.0, max_top - tv1)
					if t_arch <= 0.001:
						t_arch = 0.0
			if (tv1 - tv0) >= MIN_CUT_SIZE:
				new_v0 = tv0
				new_v1 = tv1
				new_arch = t_arch
				resolved = true
				break

	if not resolved:
		return {}

	var out: Dictionary = cand.duplicate()
	out["u0"] = new_u0
	out["u1"] = new_u1
	out["v0"] = new_v0
	out["v1"] = new_v1
	out["arch_height"] = new_arch
	out["v_top"] = new_v1 + new_arch
	return out


## Partitions [-W/2, W/2] x [0, H] around [param norm_cuts] and emits solid wall cells.
func _emit_solid_wall_cells(st: SurfaceTool, norm_cuts: Array[Dictionary]) -> void:
	var half_w: float = wall_width * 0.5
	var half_d: float = wall_depth * 0.5
	var z_back: float = -half_d
	var z_front: float = half_d

	var xs: Array[float] = [-half_w, half_w]
	var ys: Array[float] = [0.0, wall_height]
	for cut_data: Dictionary in norm_cuts:
		_append_unique_coord(xs, _get_float(cut_data, "u0", 0.0))
		_append_unique_coord(xs, _get_float(cut_data, "u1", 0.0))
		_append_unique_coord(ys, _get_float(cut_data, "v0", 0.0))
		_append_unique_coord(ys, _get_float(cut_data, "v_top", 0.0))
	xs.sort()
	ys.sort()

	var nx: int = xs.size() - 1
	var ny: int = ys.size() - 1
	for ix: int in range(nx):
		var x0: float = xs[ix]
		var x1: float = xs[ix + 1]
		if (x1 - x0) < GEOM_EPS:
			continue
		var cx: float = (x0 + x1) * 0.5
		for iy: int in range(ny):
			var y0: float = ys[iy]
			var y1: float = ys[iy + 1]
			if (y1 - y0) < GEOM_EPS:
				continue
			var cy: float = (y0 + y1) * 0.5
			if _find_cut_at(norm_cuts, cx, cy) >= 0:
				continue

			_add_quad(
				st,
				Vector3(x0, y0, z_front),
				Vector3(x0, y1, z_front),
				Vector3(x1, y1, z_front),
				Vector3(x1, y0, z_front),
				Vector3.BACK,
			)
			_add_quad(
				st,
				Vector3(x1, y0, z_back),
				Vector3(x1, y1, z_back),
				Vector3(x0, y1, z_back),
				Vector3(x0, y0, z_back),
				Vector3.FORWARD,
			)
			if ix == 0:
				_add_quad(
					st,
					Vector3(x0, y0, z_back),
					Vector3(x0, y1, z_back),
					Vector3(x0, y1, z_front),
					Vector3(x0, y0, z_front),
					Vector3.LEFT,
				)
			if ix == nx - 1:
				_add_quad(
					st,
					Vector3(x1, y0, z_front),
					Vector3(x1, y1, z_front),
					Vector3(x1, y1, z_back),
					Vector3(x1, y0, z_back),
					Vector3.RIGHT,
				)
			if iy == 0:
				_add_quad(
					st,
					Vector3(x0, y0, z_back),
					Vector3(x0, y0, z_front),
					Vector3(x1, y0, z_front),
					Vector3(x1, y0, z_back),
					Vector3.DOWN,
				)
			if iy == ny - 1:
				_add_quad(
					st,
					Vector3(x0, y1, z_front),
					Vector3(x0, y1, z_back),
					Vector3(x1, y1, z_back),
					Vector3(x1, y1, z_front),
					Vector3.UP,
				)


## Emits front, back, spandrel, jamb, sill, and lintel/arch faces for a single cut.
func _emit_cut_geometry(
	st: SurfaceTool,
	cut_data: Dictionary,
	all_cuts: Array[Dictionary],
) -> void:
	var half_w: float = wall_width * 0.5
	var half_d: float = wall_depth * 0.5
	var z_back: float = -half_d
	var z_front: float = half_d

	var u0: float = _get_float(cut_data, "u0", 0.0)
	var u1: float = _get_float(cut_data, "u1", 0.0)
	var v0: float = _get_float(cut_data, "v0", 0.0)
	var v1: float = _get_float(cut_data, "v1", 0.0)
	var v_top: float = _get_float(cut_data, "v_top", v1)
	var extrude: float = _get_float(cut_data, "extrude", 0.0)
	var arch_h: float = _get_float(cut_data, "arch_height", 0.0)
	var arch_steps: int = _get_int(cut_data, "arch_steps", 8)
	var has_arch: bool = arch_h > 0.001 and arch_steps >= 2
	var arch_pts: PackedVector2Array = (
		_sample_arch_points(u0, u1, v1, arch_h, arch_steps) if has_arch else PackedVector2Array()
	)

	if absf(extrude) <= GEOM_EPS:
		_emit_flush_cut(st, u0, u1, v0, v_top, z_back, z_front, half_w)
		return

	if extrude > 0.0:
		var z_ext: float = z_front + extrude
		_add_quad(
			st,
			Vector3(u1, v0, z_back),
			Vector3(u1, v_top, z_back),
			Vector3(u0, v_top, z_back),
			Vector3(u0, v0, z_back),
			Vector3.FORWARD,
		)
		_emit_outer_rim_for_solid_back(st, u0, u1, v0, v_top, z_back, z_front, half_w)
		if has_arch:
			_emit_spandrel_faces(st, arch_pts, v_top, z_front, Vector3.BACK)
			_emit_arch_cap_faces(st, arch_pts, u0, u1, v0, v1, z_ext, Vector3.BACK)
			_emit_arch_soffit_quads(st, arch_pts, z_front, z_ext, true)
		else:
			_add_quad(
				st,
				Vector3(u0, v0, z_ext),
				Vector3(u0, v1, z_ext),
				Vector3(u1, v1, z_ext),
				Vector3(u1, v0, z_ext),
				Vector3.BACK,
			)
			_add_quad(
				st,
				Vector3(u0, v1, z_ext),
				Vector3(u0, v1, z_front),
				Vector3(u1, v1, z_front),
				Vector3(u1, v1, z_ext),
				Vector3.UP,
			)
		_add_quad(
			st,
			Vector3(u0, v0, z_front),
			Vector3(u0, v1, z_front),
			Vector3(u0, v1, z_ext),
			Vector3(u0, v0, z_ext),
			Vector3.LEFT,
		)
		_add_quad(
			st,
			Vector3(u1, v0, z_ext),
			Vector3(u1, v1, z_ext),
			Vector3(u1, v1, z_front),
			Vector3(u1, v0, z_front),
			Vector3.RIGHT,
		)
		_add_quad(
			st,
			Vector3(u0, v0, z_front),
			Vector3(u0, v0, z_ext),
			Vector3(u1, v0, z_ext),
			Vector3(u1, v0, z_front),
			Vector3.DOWN,
		)
		return

	if extrude > -wall_depth + GEOM_EPS:
		var z_niche: float = z_front + extrude
		_add_quad(
			st,
			Vector3(u1, v0, z_back),
			Vector3(u1, v_top, z_back),
			Vector3(u0, v_top, z_back),
			Vector3(u0, v0, z_back),
			Vector3.FORWARD,
		)
		_emit_outer_rim_for_niche(
			st, u0, u1, v0, v1, v_top, z_back, z_niche, z_front, half_w, has_arch
		)
		if has_arch:
			_emit_spandrel_faces(st, arch_pts, v_top, z_front, Vector3.BACK)
			_emit_arch_cap_faces(st, arch_pts, u0, u1, v0, v1, z_niche, Vector3.BACK)
			_emit_arch_soffit_quads(st, arch_pts, z_niche, z_front, false)
		else:
			_add_quad(
				st,
				Vector3(u0, v0, z_niche),
				Vector3(u0, v1, z_niche),
				Vector3(u1, v1, z_niche),
				Vector3(u1, v0, z_niche),
				Vector3.BACK,
			)
			if v1 < wall_height - 0.001:
				_add_quad(
					st,
					Vector3(u0, v1, z_niche),
					Vector3(u0, v1, z_front),
					Vector3(u1, v1, z_front),
					Vector3(u1, v1, z_niche),
					Vector3.DOWN,
				)
		if u0 > -half_w + GEOM_EPS:
			_add_quad(
				st,
				Vector3(u0, v0, z_front),
				Vector3(u0, v1, z_front),
				Vector3(u0, v1, z_niche),
				Vector3(u0, v0, z_niche),
				Vector3.RIGHT,
			)
		if u1 < half_w - GEOM_EPS:
			_add_quad(
				st,
				Vector3(u1, v0, z_niche),
				Vector3(u1, v1, z_niche),
				Vector3(u1, v1, z_front),
				Vector3(u1, v0, z_front),
				Vector3.LEFT,
			)
		if v0 > GEOM_EPS:
			_add_quad(
				st,
				Vector3(u0, v0, z_niche),
				Vector3(u0, v0, z_front),
				Vector3(u1, v0, z_front),
				Vector3(u1, v0, z_niche),
				Vector3.UP,
			)
		return

	if has_arch:
		_emit_spandrel_faces(st, arch_pts, v_top, z_front, Vector3.BACK)
		_emit_spandrel_faces(st, arch_pts, v_top, z_back, Vector3.FORWARD)
		_emit_arch_soffit_quads(st, arch_pts, z_back, z_front, false)
		if u0 <= -half_w + GEOM_EPS:
			_add_quad(
				st,
				Vector3(u0, v1, z_back),
				Vector3(u0, v_top, z_back),
				Vector3(u0, v_top, z_front),
				Vector3(u0, v1, z_front),
				Vector3.LEFT,
			)
		if u1 >= half_w - GEOM_EPS:
			_add_quad(
				st,
				Vector3(u1, v1, z_front),
				Vector3(u1, v_top, z_front),
				Vector3(u1, v_top, z_back),
				Vector3(u1, v1, z_back),
				Vector3.RIGHT,
			)
		if v_top >= wall_height - GEOM_EPS:
			_add_quad(
				st,
				Vector3(u0, v_top, z_front),
				Vector3(u0, v_top, z_back),
				Vector3(u1, v_top, z_back),
				Vector3(u1, v_top, z_front),
				Vector3.UP,
			)
	elif (
		v_top < wall_height - GEOM_EPS
		and not _is_through_cut_at(all_cuts, (u0 + u1) * 0.5, v_top + 0.005)
	):
		_add_quad(
			st,
			Vector3(u0, v1, z_back),
			Vector3(u0, v1, z_front),
			Vector3(u1, v1, z_front),
			Vector3(u1, v1, z_back),
			Vector3.DOWN,
		)

	var cy: float = (v0 + v1) * 0.5
	if u0 > -half_w + GEOM_EPS and not _is_through_cut_at(all_cuts, u0 - 0.005, cy):
		_add_quad(
			st,
			Vector3(u0, v0, z_front),
			Vector3(u0, v1, z_front),
			Vector3(u0, v1, z_back),
			Vector3(u0, v0, z_back),
			Vector3.RIGHT,
		)
	if u1 < half_w - GEOM_EPS and not _is_through_cut_at(all_cuts, u1 + 0.005, cy):
		_add_quad(
			st,
			Vector3(u1, v0, z_back),
			Vector3(u1, v1, z_back),
			Vector3(u1, v1, z_front),
			Vector3(u1, v0, z_front),
			Vector3.LEFT,
		)
	if v0 > GEOM_EPS and not _is_through_cut_at(all_cuts, (u0 + u1) * 0.5, v0 - 0.005):
		_add_quad(
			st,
			Vector3(u0, v0, z_back),
			Vector3(u0, v0, z_front),
			Vector3(u1, v0, z_front),
			Vector3(u1, v0, z_back),
			Vector3.UP,
		)


## Emits flush front, back, and outer wall rim faces for a cut with extrude == 0.
func _emit_flush_cut(
	st: SurfaceTool,
	u0: float,
	u1: float,
	v0: float,
	v_top: float,
	z_back: float,
	z_front: float,
	half_w: float,
) -> void:
	_add_quad(
		st,
		Vector3(u0, v0, z_front),
		Vector3(u0, v_top, z_front),
		Vector3(u1, v_top, z_front),
		Vector3(u1, v0, z_front),
		Vector3.BACK,
	)
	_add_quad(
		st,
		Vector3(u1, v0, z_back),
		Vector3(u1, v_top, z_back),
		Vector3(u0, v_top, z_back),
		Vector3(u0, v0, z_back),
		Vector3.FORWARD,
	)
	_emit_outer_rim_for_solid_back(st, u0, u1, v0, v_top, z_back, z_front, half_w)


## Emits outer wall perimeter faces when a solid-backed cut touches the wall boundary.
func _emit_outer_rim_for_solid_back(
	st: SurfaceTool,
	u0: float,
	u1: float,
	v0: float,
	v_top: float,
	z_back: float,
	z_front: float,
	half_w: float,
) -> void:
	if u0 <= -half_w + GEOM_EPS:
		_add_quad(
			st,
			Vector3(u0, v0, z_back),
			Vector3(u0, v_top, z_back),
			Vector3(u0, v_top, z_front),
			Vector3(u0, v0, z_front),
			Vector3.LEFT,
		)
	if u1 >= half_w - GEOM_EPS:
		_add_quad(
			st,
			Vector3(u1, v0, z_front),
			Vector3(u1, v_top, z_front),
			Vector3(u1, v_top, z_back),
			Vector3(u1, v0, z_back),
			Vector3.RIGHT,
		)
	if v0 <= GEOM_EPS:
		_add_quad(
			st,
			Vector3(u0, v0, z_back),
			Vector3(u0, v0, z_front),
			Vector3(u1, v0, z_front),
			Vector3(u1, v0, z_back),
			Vector3.DOWN,
		)
	if v_top >= wall_height - GEOM_EPS:
		_add_quad(
			st,
			Vector3(u0, v_top, z_front),
			Vector3(u0, v_top, z_back),
			Vector3(u1, v_top, z_back),
			Vector3(u1, v_top, z_front),
			Vector3.UP,
		)


## Emits outer wall perimeter faces for a recessed niche touching any wall boundary.
func _emit_outer_rim_for_niche(
	st: SurfaceTool,
	u0: float,
	u1: float,
	v0: float,
	v1: float,
	v_top: float,
	z_back: float,
	z_niche: float,
	z_front: float,
	half_w: float,
	has_arch: bool,
) -> void:
	if u0 <= -half_w + GEOM_EPS:
		_add_quad(
			st,
			Vector3(u0, v0, z_back),
			Vector3(u0, v1, z_back),
			Vector3(u0, v1, z_niche),
			Vector3(u0, v0, z_niche),
			Vector3.LEFT,
		)
		if has_arch:
			_add_quad(
				st,
				Vector3(u0, v1, z_back),
				Vector3(u0, v_top, z_back),
				Vector3(u0, v_top, z_front),
				Vector3(u0, v1, z_front),
				Vector3.LEFT,
			)
	if u1 >= half_w - GEOM_EPS:
		_add_quad(
			st,
			Vector3(u1, v0, z_niche),
			Vector3(u1, v1, z_niche),
			Vector3(u1, v1, z_back),
			Vector3(u1, v0, z_back),
			Vector3.RIGHT,
		)
		if has_arch:
			_add_quad(
				st,
				Vector3(u1, v1, z_front),
				Vector3(u1, v_top, z_front),
				Vector3(u1, v_top, z_back),
				Vector3(u1, v1, z_back),
				Vector3.RIGHT,
			)
	if v0 <= GEOM_EPS:
		_add_quad(
			st,
			Vector3(u0, v0, z_back),
			Vector3(u0, v0, z_niche),
			Vector3(u1, v0, z_niche),
			Vector3(u1, v0, z_back),
			Vector3.DOWN,
		)
	if v_top >= wall_height - GEOM_EPS:
		var z_top_front: float = z_front if has_arch else z_niche
		_add_quad(
			st,
			Vector3(u0, v_top, z_top_front),
			Vector3(u0, v_top, z_back),
			Vector3(u1, v_top, z_back),
			Vector3(u1, v_top, z_top_front),
			Vector3.UP,
		)


## Samples [param arch_steps]+1 elliptical arc points from (u0, v1) to (u1, v1) over crown.
func _sample_arch_points(
	u0: float,
	u1: float,
	v1: float,
	arch_h: float,
	arch_steps: int,
) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	var cx: float = (u0 + u1) * 0.5
	var rx: float = (u1 - u0) * 0.5
	for step_i: int in range(arch_steps + 1):
		var frac: float = float(step_i) / float(arch_steps)
		var theta: float = PI * (1.0 - frac)
		var px: float = cx + rx * cos(theta)
		var py: float = v1 + arch_h * sin(theta)
		pts.append(Vector2(px, py))
	return pts


## Emits spandrel faces between elliptical [param arch_pts] and header line y = [param v_top].
func _emit_spandrel_faces(
	st: SurfaceTool,
	arch_pts: PackedVector2Array,
	v_top: float,
	z_plane: float,
	expected_normal: Vector3,
) -> void:
	for idx: int in range(arch_pts.size() - 1):
		var p0: Vector2 = arch_pts[idx]
		var p1: Vector2 = arch_pts[idx + 1]
		var a: Vector3 = Vector3(p0.x, p0.y, z_plane)
		var b: Vector3 = Vector3(p0.x, v_top, z_plane)
		var c: Vector3 = Vector3(p1.x, v_top, z_plane)
		var d: Vector3 = Vector3(p1.x, p1.y, z_plane)
		_add_quad(st, a, b, c, d, expected_normal)


## Emits front cap of an arched cut (rectangular body plus arch fill) at [param z_plane].
func _emit_arch_cap_faces(
	st: SurfaceTool,
	arch_pts: PackedVector2Array,
	u0: float,
	u1: float,
	v0: float,
	v1: float,
	z_plane: float,
	expected_normal: Vector3,
) -> void:
	_add_quad(
		st,
		Vector3(u0, v0, z_plane),
		Vector3(u0, v1, z_plane),
		Vector3(u1, v1, z_plane),
		Vector3(u1, v0, z_plane),
		expected_normal,
	)
	for idx: int in range(arch_pts.size() - 1):
		var p0: Vector2 = arch_pts[idx]
		var p1: Vector2 = arch_pts[idx + 1]
		var a: Vector3 = Vector3(p0.x, v1, z_plane)
		var b: Vector3 = Vector3(p0.x, p0.y, z_plane)
		var c: Vector3 = Vector3(p1.x, p1.y, z_plane)
		var d: Vector3 = Vector3(p1.x, v1, z_plane)
		_add_quad(st, a, b, c, d, expected_normal)


## Emits curved arch extrados (outward=true) or soffit/intrados quads spanning [z_a, z_b].
func _emit_arch_soffit_quads(
	st: SurfaceTool,
	arch_pts: PackedVector2Array,
	z_a: float,
	z_b: float,
	outward: bool,
) -> void:
	for idx: int in range(arch_pts.size() - 1):
		var p0: Vector2 = arch_pts[idx]
		var p1: Vector2 = arch_pts[idx + 1]
		var seg: Vector2 = p1 - p0
		if seg.length_squared() < 1e-10:
			continue
		var tangent: Vector2 = seg.normalized()
		var out_2d: Vector2 = Vector2(-tangent.y, tangent.x)
		if out_2d.y < 0.0:
			out_2d = -out_2d
		var exp_dir: Vector2 = out_2d if outward else -out_2d
		var expected_normal: Vector3 = Vector3(exp_dir.x, exp_dir.y, 0.0).normalized()
		var a: Vector3 = Vector3(p0.x, p0.y, z_a)
		var b: Vector3 = Vector3(p0.x, p0.y, z_b)
		var c: Vector3 = Vector3(p1.x, p1.y, z_b)
		var d: Vector3 = Vector3(p1.x, p1.y, z_a)
		_add_quad(st, a, b, c, d, expected_normal)


## Appends [param value] to [param coords] if no existing element is within GEOM_EPS.
func _append_unique_coord(coords: Array[float], value: float) -> void:
	for existing: float in coords:
		if absf(existing - value) <= GEOM_EPS:
			return
	coords.append(value)


## Returns the index of the first normalized cut containing (x, y), or -1.
func _find_cut_at(norm_cuts: Array[Dictionary], x: float, y: float) -> int:
	for idx: int in range(norm_cuts.size()):
		var cut_data: Dictionary = norm_cuts[idx]
		var u0: float = _get_float(cut_data, "u0", 0.0)
		var u1: float = _get_float(cut_data, "u1", 0.0)
		var v0: float = _get_float(cut_data, "v0", 0.0)
		var v_top: float = _get_float(cut_data, "v_top", 0.0)
		if x >= u0 and x <= u1 and y >= v0 and y <= v_top:
			return idx
	return -1


## Returns true if (x, y) lies inside a through-wall cutout (extrude <= -wall_depth).
func _is_through_cut_at(norm_cuts: Array[Dictionary], x: float, y: float) -> bool:
	var cut_idx: int = _find_cut_at(norm_cuts, x, y)
	if cut_idx < 0:
		return false
	var extrude: float = _get_float(norm_cuts[cut_idx], "extrude", 0.0)
	return extrude <= -wall_depth + GEOM_EPS


## Adds a quad split into two clockwise triangles oriented to match [param expected_normal].
func _add_quad(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	expected_normal: Vector3,
) -> void:
	_add_oriented_triangle(st, a, b, c, expected_normal)
	_add_oriented_triangle(st, a, c, d, expected_normal)


## Adds one non-degenerate triangle oriented to [param expected_normal] with box UVs.
func _add_oriented_triangle(
	st: SurfaceTool,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	expected_normal: Vector3,
) -> void:
	var cross_n: Vector3 = (v2 - v0).cross(v1 - v0)
	if cross_n.length_squared() < 1e-10:
		return
	var norm: Vector3 = cross_n.normalized()
	var p0: Vector3 = v0
	var p1: Vector3 = v1
	var p2: Vector3 = v2
	if norm.dot(expected_normal) < 0.0:
		p1 = v2
		p2 = v1
		norm = -norm

	st.set_normal(norm)
	st.set_uv(_box_uv(p0, norm))
	st.add_vertex(p0)

	st.set_normal(norm)
	st.set_uv(_box_uv(p1, norm))
	st.add_vertex(p1)

	st.set_normal(norm)
	st.set_uv(_box_uv(p2, norm))
	st.add_vertex(p2)


## Computes 1m = 1 UV unit world-metric box coordinates from [param pos] and [param norm].
func _box_uv(pos: Vector3, norm: Vector3) -> Vector2:
	var ax: float = absf(norm.x)
	var ay: float = absf(norm.y)
	var az: float = absf(norm.z)
	if az >= ax and az >= ay:
		return Vector2(pos.x, -pos.y)
	if ax >= ay and ax >= az:
		return Vector2(pos.z, -pos.y)
	return Vector2(pos.x, pos.z)


## Safely reads a float field from a cut dictionary without Variant cast warnings.
func _get_float(dict: Dictionary, key: String, fallback: float) -> float:
	var raw: Variant = dict.get(key, fallback)
	if raw is float:
		return raw
	if raw is int:
		return float(raw)
	return fallback


## Safely reads an int field from a cut dictionary without Variant cast warnings.
func _get_int(dict: Dictionary, key: String, fallback: int) -> int:
	var raw: Variant = dict.get(key, fallback)
	if raw is int:
		return raw
	if raw is float:
		return int(raw)
	return fallback
