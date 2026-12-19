@tool
class_name MolotokBrush
extends StaticBody3D
## Indexed Face-Vertex B-Rep brush supporting n-gons, convex collision, and CSG/editing ops.

## Default grid material assigned when a face or brush has no material.
const DEFAULT_BRUSH_MATERIAL: Material = preload("res://prefabs/materials/prefab_grid_grey.tres")

## Clip mode keeping both front and back split halves.
const KEEP_BOTH: int = 0

## Clip mode keeping only the front half-space of the cut plane.
const KEEP_FRONT: int = 1

## Clip mode keeping only the back half-space of the cut plane.
const KEEP_BACK: int = 2

## Distance tolerance in meters for vertex welding and coplanar checks.
const WELD_EPS: float = 0.001

## Dot product threshold for coplanar / parallel face normal matching.
const COPLANAR_DOT: float = 0.999

## Distance threshold in meters for auto-dissolving a face pushed flush to an opposite face.
const FLUSH_DISSOLVE_EPS: float = 0.01

## Geometric epsilon in meters for polygon checks and plane clipping.
const GEOM_EPS: float = 0.0005

## Outward extrusion thickness in meters for per-face convex wall slabs on hollow shells.
const SHELL_COLLIDER_THICKNESS: float = 0.05

## Local-space vertex positions referenced by [member faces].
@export var vertices: PackedVector3Array = PackedVector3Array():
	set(value):
		vertices = value
		invalidate_half_edge_cache()
		if is_inside_tree():
			rebuild_mesh()

## Face dictionaries: indices, material, uv_scale, uv_offset, uv_rotation.
@export var faces: Array[Dictionary] = []:
	set(value):
		faces = value
		invalidate_half_edge_cache()
		if is_inside_tree():
			rebuild_mesh()

## Fallback material applied to faces that specify no custom material.
@export var brush_material: Material = DEFAULT_BRUSH_MATERIAL:
	set(value):
		brush_material = value
		if is_inside_tree():
			rebuild_mesh()

## When true, generated MeshInstance3D and CollisionShape3D children are owned for .tscn saving.
@export var serialize_children: bool = false:
	set(value):
		serialize_children = value
		if is_inside_tree():
			_sync_child_owners()

var _cached_tri_mesh: TriangleMesh = null
var _he_dirty: bool = true
var _he_edges: Array[Dictionary] = []
var _he_face_start: PackedInt32Array = PackedInt32Array()
var _he_vert_edges: Dictionary[int, PackedInt32Array] = {}
var _he_undirected: Dictionary[Vector2i, PackedInt32Array] = {}
var _he_non_manifold: Dictionary[Vector2i, bool] = {}


## Initializes physics layer conventions for environment geometry.
func _init() -> void:
	collision_layer = 1
	collision_mask = 0


## Ensures collision layers and mesh/collision children are initialized when entering tree.
func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	var existing_mesh: MeshInstance3D = get_node_or_null("BrushMesh") as MeshInstance3D
	if (
		serialize_children
		and not scene_file_path.is_empty()
		and is_instance_valid(existing_mesh)
		and is_instance_valid(existing_mesh.mesh)
	):
		_cached_tri_mesh = existing_mesh.mesh.generate_triangle_mesh()
		update_gizmos()
		return
	if not vertices.is_empty() and not faces.is_empty():
		rebuild_mesh()


## Rebuilds per-material [ArrayMesh], convex [CollisionShape3D] children, and TriangleMesh cache.
func rebuild_mesh() -> void:
	invalidate_half_edge_cache()
	var mesh_inst: MeshInstance3D = _ensure_mesh_instance()
	var surf_mats: Array[Material] = []
	var surf_face_lists: Array[Array] = []
	var fallback_mat: Material = (
		brush_material if is_instance_valid(brush_material) else DEFAULT_BRUSH_MATERIAL
	)

	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var mat: Material = _get_face_material(f_dict, fallback_mat)
		var group_idx: int = surf_mats.find(mat)
		if group_idx < 0:
			group_idx = surf_mats.size()
			surf_mats.append(mat)
			surf_face_lists.append([])
		var bucket: Array = surf_face_lists[group_idx]
		bucket.append(f_dict)

	var array_mesh: ArrayMesh = null
	for s_idx: int in range(surf_mats.size()):
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var s_mat: Material = surf_mats[s_idx]
		if is_instance_valid(s_mat):
			st.set_material(s_mat)
		var f_list: Array = surf_face_lists[s_idx]
		var emitted_any: bool = false
		for raw_f: Variant in f_list:
			if raw_f is Dictionary:
				if _emit_face_triangles(st, raw_f as Dictionary):
					emitted_any = true
		if emitted_any:
			array_mesh = st.commit(array_mesh)

	mesh_inst.mesh = array_mesh
	mesh_inst.layers = 1
	_rebuild_convex_collisions(array_mesh)
	_sync_child_owners()

	if is_instance_valid(array_mesh) and array_mesh.get_surface_count() > 0:
		_cached_tri_mesh = array_mesh.generate_triangle_mesh()
	else:
		_cached_tri_mesh = null
	update_gizmos()


## Returns the outward unit normal of face [param face_idx], or Vector3.ZERO if invalid.
func get_face_normal(face_idx: int) -> Vector3:
	if face_idx < 0 or face_idx >= faces.size():
		return Vector3.ZERO
	var poly: PackedVector3Array = get_face_polygon(face_idx)
	if poly.size() < 3:
		return Vector3.ZERO
	return _compute_polygon_normal(poly)


## Returns the vertex centroid of face [param face_idx], or Vector3.ZERO if invalid.
func get_face_center(face_idx: int) -> Vector3:
	if face_idx < 0 or face_idx >= faces.size():
		return Vector3.ZERO
	var poly: PackedVector3Array = get_face_polygon(face_idx)
	if poly.is_empty():
		return Vector3.ZERO
	var sum: Vector3 = Vector3.ZERO
	for pt: Vector3 in poly:
		sum += pt
	return sum / float(poly.size())


## Returns the ordered local-space polygon vertices of face [param face_idx].
func get_face_polygon(face_idx: int) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if face_idx < 0 or face_idx >= faces.size():
		return out
	var indices: PackedInt32Array = _get_face_indices(faces[face_idx])
	var v_count: int = vertices.size()
	for v_idx: int in indices:
		if v_idx >= 0 and v_idx < v_count:
			out.append(vertices[v_idx])
	return out


## Returns deduplicated n-gon perimeter edges as sorted [Vector2i] vertex index pairs.
func get_unique_edges() -> Array[Vector2i]:
	var edges: Array[Vector2i] = []
	var seen: Dictionary[Vector2i, bool] = {}
	var v_count: int = vertices.size()
	for f_dict: Dictionary in faces:
		var indices: PackedInt32Array = _get_face_indices(f_dict)
		var count: int = indices.size()
		if count < 2:
			continue
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			if a < 0 or a >= v_count or b < 0 or b >= v_count or a == b:
				continue
			var key: Vector2i = Vector2i(mini(a, b), maxi(a, b))
			if not seen.has(key):
				seen[key] = true
				edges.append(key)
	return edges


## Returns the cached [TriangleMesh] for editor viewport click picking.
func get_mesh_triangle_mesh() -> TriangleMesh:
	if not is_instance_valid(_cached_tri_mesh):
		var mesh_inst: MeshInstance3D = get_node_or_null("BrushMesh") as MeshInstance3D
		if is_instance_valid(mesh_inst) and is_instance_valid(mesh_inst.mesh):
			_cached_tri_mesh = mesh_inst.mesh.generate_triangle_mesh()
	return _cached_tri_mesh


## Raycasts against all front-facing n-gon faces in local space; returns closest hit dictionary.
func raycast_face(local_origin: Vector3, local_dir: Vector3) -> Dictionary:
	var empty_hit: Dictionary = {
		"hit": false,
		"face_idx": -1,
		"point": Vector3.ZERO,
		"normal": Vector3.ZERO,
		"distance": INF,
	}
	var dir_len_sq: float = local_dir.length_squared()
	if dir_len_sq < 1e-10:
		return empty_hit
	var dir: Vector3 = local_dir / sqrt(dir_len_sq)

	var best_t: float = INF
	var best_face: int = -1
	var best_pt: Vector3 = Vector3.ZERO
	var best_norm: Vector3 = Vector3.ZERO

	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var norm: Vector3 = _compute_polygon_normal(poly)
		if norm.length_squared() < 1e-10:
			continue
		var denom: float = dir.dot(norm)
		if denom >= -0.0001:
			continue
		var t_val: float = (poly[0] - local_origin).dot(norm) / denom
		if t_val < 0.0 or t_val >= best_t:
			continue
		var hit_pt: Vector3 = local_origin + dir * t_val
		if _point_in_polygon_3d(hit_pt, poly, norm):
			best_t = t_val
			best_face = f_idx
			best_pt = hit_pt
			best_norm = norm

	if best_face < 0:
		return empty_hit
	return {
		"hit": true,
		"face_idx": best_face,
		"point": best_pt,
		"normal": best_norm,
		"distance": best_t,
	}


## Moves vertex [param vert_idx] to [param new_local_pos] and rebuilds mesh and collision.
func move_vertex(vert_idx: int, new_local_pos: Vector3) -> void:
	if vert_idx < 0 or vert_idx >= vertices.size():
		return
	vertices[vert_idx] = new_local_pos
	rebuild_mesh()


## Offsets both endpoints of edge ([param v0], [param v1]) by [param delta_local] and rebuilds.
func move_edge(v0: int, v1: int, delta_local: Vector3) -> void:
	var v_count: int = vertices.size()
	if v0 < 0 or v0 >= v_count or v1 < 0 or v1 >= v_count or v0 == v1:
		return
	vertices[v0] = vertices[v0] + delta_local
	vertices[v1] = vertices[v1] + delta_local
	rebuild_mesh()


## Splits edge ([param v0], [param v1]) at [param t] across all incident faces; returns new index.
func subdivide_edge(v0: int, v1: int, t: float = 0.5) -> int:
	var v_count: int = vertices.size()
	if v0 < 0 or v0 >= v_count or v1 < 0 or v1 >= v_count or v0 == v1:
		return -1
	var clamped_t: float = clampf(t, 0.01, 0.99)
	var new_pos: Vector3 = vertices[v0].lerp(vertices[v1], clamped_t)
	var new_idx: int = vertices.size()
	vertices.append(new_pos)

	var inserted_any: bool = false
	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = _get_face_indices(f_dict)
		var updated: PackedInt32Array = PackedInt32Array()
		var count: int = indices.size()
		var modified: bool = false
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			updated.append(a)
			if (a == v0 and b == v1) or (a == v1 and b == v0):
				updated.append(new_idx)
				modified = true
		if modified:
			f_dict["indices"] = updated
			faces[f_idx] = f_dict
			inserted_any = true

	if not inserted_any:
		vertices.remove_at(new_idx)
		return -1
	rebuild_mesh()
	return new_idx


## Insets a rectangle ([param uv_min], [param uv_max]) centered on face [param face_idx].
func inset_face(face_idx: int, uv_min: Vector2, uv_max: Vector2) -> int:
	if face_idx < 0 or face_idx >= faces.size():
		return -1
	var orig_dict: Dictionary = faces[face_idx]
	var outer_idx: PackedInt32Array = _get_face_indices(orig_dict)
	if outer_idx.size() < 3:
		return -1
	var norm: Vector3 = get_face_normal(face_idx)
	if norm.length_squared() < 1e-10:
		return -1
	var center: Vector3 = get_face_center(face_idx)
	var axes: Array[Vector3] = _compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]

	var min_u: float = INF
	var max_u: float = -INF
	var min_v: float = INF
	var max_v: float = -INF
	var outer_2d: PackedVector2Array = PackedVector2Array()
	for v_idx: int in outer_idx:
		var rel: Vector3 = vertices[v_idx] - center
		var p2: Vector2 = Vector2(rel.dot(u_axis), rel.dot(v_axis))
		outer_2d.append(p2)
		min_u = minf(min_u, p2.x)
		max_u = maxf(max_u, p2.x)
		min_v = minf(min_v, p2.y)
		max_v = maxf(max_v, p2.y)

	var u0: float = clampf(minf(uv_min.x, uv_max.x), min_u, max_u)
	var u1: float = clampf(maxf(uv_min.x, uv_max.x), min_u, max_u)
	var v0: float = clampf(minf(uv_min.y, uv_max.y), min_v, max_v)
	var v1: float = clampf(maxf(uv_min.y, uv_max.y), min_v, max_v)
	if (u1 - u0) < 0.005 or (v1 - v0) < 0.005:
		return -1

	var rect_center_2d: Vector2 = Vector2((u0 + u1) * 0.5, (v0 + v1) * 0.5)
	if not _point_in_polygon_2d(rect_center_2d, outer_2d):
		return -1

	var corners_2d: Array[Vector2] = [
		Vector2(u0, v0),
		Vector2(u0, v1),
		Vector2(u1, v1),
		Vector2(u1, v0),
	]
	var inner_idx: PackedInt32Array = PackedInt32Array()
	for c2: Vector2 in corners_2d:
		var p3: Vector3 = center + u_axis * c2.x + v_axis * c2.y
		var vi: int = _find_or_insert_face_vertex(p3, face_idx)
		inner_idx.append(vi)

	inner_idx = _orient_indices_to_normal(inner_idx, norm)
	var ring_polys: Array[PackedInt32Array] = _split_outer_ring(
		_get_face_indices(faces[face_idx]), inner_idx, norm
	)

	faces.remove_at(face_idx)
	for ring_poly: PackedInt32Array in ring_polys:
		faces.append(_clone_face_with_indices(orig_dict, ring_poly))
	var new_inner_face: Dictionary = _clone_face_with_indices(orig_dict, inner_idx)
	faces.append(new_inner_face)
	var inner_face_idx: int = faces.size() - 1
	rebuild_mesh()
	return inner_face_idx


## Extrudes face [param face_idx] by [param distance]; dissolves on flush push to opposite face.
func extrude_face(face_idx: int, distance: float) -> int:
	if face_idx < 0 or face_idx >= faces.size():
		return -1
	if absf(distance) < GEOM_EPS:
		return face_idx

	var orig_dict: Dictionary = faces[face_idx]
	var orig_idx: PackedInt32Array = _get_face_indices(orig_dict)
	if orig_idx.size() < 3:
		return -1
	var norm: Vector3 = get_face_normal(face_idx)
	if norm.length_squared() < 1e-10:
		return -1
	var center: Vector3 = get_face_center(face_idx)

	if distance < 0.0:
		var opp_info: Dictionary = _find_opposite_flush_target(face_idx, norm, center, distance)
		var raw_found: Variant = opp_info.get("found", false)
		if raw_found is bool and raw_found:
			var raw_opp_idx: Variant = opp_info.get("opp_idx", -1)
			var raw_opp_d: Variant = opp_info.get("opp_d", distance)
			var opp_idx: int = raw_opp_idx if raw_opp_idx is int else -1
			var opp_d: float = raw_opp_d if raw_opp_d is float else distance
			_dissolve_through_extrude(face_idx, opp_idx, norm, opp_d)
			rebuild_mesh()
			return -1

	var ext_idx: PackedInt32Array = PackedInt32Array()
	for v_idx: int in orig_idx:
		var new_pt: Vector3 = vertices[v_idx] + norm * distance
		ext_idx.append(_find_or_add_vertex(new_pt))

	orig_dict["indices"] = ext_idx
	faces[face_idx] = orig_dict

	var count: int = orig_idx.size()
	for i: int in range(count):
		var next_i: int = (i + 1) % count
		var side_poly: PackedInt32Array = PackedInt32Array(
			[orig_idx[i], orig_idx[next_i], ext_idx[next_i], ext_idx[i]]
		)
		if _has_unique_indices(side_poly) >= 3:
			faces.append(_clone_face_with_indices(orig_dict, side_poly))

	rebuild_mesh()
	return face_idx


## Deletes face [param face_idx], prunes orphan vertices, and rebuilds mesh and collision.
func delete_face(face_idx: int) -> bool:
	if face_idx < 0 or face_idx >= faces.size():
		return false
	faces.remove_at(face_idx)
	_prune_unused_vertices()
	rebuild_mesh()
	return true


## Reverses vertex winding on [param face_indices] (or all faces when empty) and rebuilds.
func flip_faces(face_indices: PackedInt32Array = PackedInt32Array()) -> bool:
	if faces.is_empty():
		return false

	var targets: Array[int] = _resolve_target_face_indices(face_indices)
	if targets.is_empty():
		return false

	var flipped_any: bool = false
	for f_idx: int in targets:
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = _get_face_indices(f_dict)
		if indices.size() < 3:
			continue
		var reversed: PackedInt32Array = _reverse_int_array(indices)
		faces[f_idx] = _clone_face_with_indices(f_dict, reversed)
		flipped_any = true

	if not flipped_any:
		return false
	rebuild_mesh()
	return true


## Offsets [param face_indices] (or all faces if empty) along averaged normals by [param thickness].
func thicken_faces(
	face_indices: PackedInt32Array,
	thickness: float,
	delete_backfaces: bool = false,
) -> bool:
	if faces.is_empty() or absf(thickness) < GEOM_EPS:
		return false

	var targets: Array[int] = _resolve_target_face_indices(face_indices)
	if targets.is_empty():
		return false

	var target_set: Dictionary[int, bool] = {}
	var vert_norm_sum: Dictionary[int, Vector3] = {}
	var vert_fallback_norm: Dictionary[int, Vector3] = {}
	var edge_counts: Dictionary[Vector2i, int] = {}
	var edge_sources: Array[Dictionary] = []
	var valid_targets: Array[int] = []
	var v_count: int = vertices.size()

	for f_idx: int in targets:
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = _get_face_indices(f_dict)
		if indices.size() < 3:
			continue
		var norm: Vector3 = get_face_normal(f_idx)
		if norm.length_squared() < 1e-10:
			continue
		valid_targets.append(f_idx)
		target_set[f_idx] = true
		var count: int = indices.size()
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			if a < 0 or a >= v_count or b < 0 or b >= v_count or a == b:
				continue
			if vert_norm_sum.has(a):
				vert_norm_sum[a] = vert_norm_sum[a] + norm
			else:
				vert_norm_sum[a] = norm
				vert_fallback_norm[a] = norm
			var edge_key: Vector2i = Vector2i(mini(a, b), maxi(a, b))
			if edge_counts.has(edge_key):
				edge_counts[edge_key] = edge_counts[edge_key] + 1
			else:
				edge_counts[edge_key] = 1
			edge_sources.append({"a": a, "b": b, "key": edge_key, "face": f_dict})

	if valid_targets.is_empty():
		return false

	var offset_map: Dictionary[int, int] = {}
	for v_idx: int in vert_norm_sum.keys():
		var avg_norm: Vector3 = vert_norm_sum[v_idx]
		if avg_norm.length_squared() < 1e-10:
			avg_norm = vert_fallback_norm[v_idx]
		else:
			avg_norm = avg_norm.normalized()
		var offset_pos: Vector3 = vertices[v_idx] + avg_norm * thickness
		offset_map[v_idx] = _find_or_add_vertex(offset_pos)

	var is_positive: bool = thickness > 0.0
	var new_faces: Array[Dictionary] = []

	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		if not target_set.has(f_idx):
			new_faces.append(f_dict)
			continue
		var orig_idx: PackedInt32Array = _get_face_indices(f_dict)
		if not delete_backfaces:
			if is_positive:
				new_faces.append(_clone_face_with_indices(f_dict, _reverse_int_array(orig_idx)))
			else:
				new_faces.append(_clone_face_with_indices(f_dict, orig_idx.duplicate()))

		var offset_idx: PackedInt32Array = PackedInt32Array()
		for v_idx: int in orig_idx:
			if offset_map.has(v_idx):
				offset_idx.append(offset_map[v_idx])
		if offset_idx.size() >= 3:
			if not is_positive:
				offset_idx = _reverse_int_array(offset_idx)
			new_faces.append(_clone_face_with_indices(f_dict, offset_idx))

	for edge_entry: Dictionary in edge_sources:
		var raw_key: Variant = edge_entry.get("key", Vector2i(-1, -1))
		if not (raw_key is Vector2i):
			continue
		var edge_key: Vector2i = raw_key
		if not edge_counts.has(edge_key) or edge_counts[edge_key] != 1:
			continue
		var raw_a: Variant = edge_entry.get("a", -1)
		var raw_b: Variant = edge_entry.get("b", -1)
		var raw_face: Variant = edge_entry.get("face", {})
		if not (raw_a is int and raw_b is int and raw_face is Dictionary):
			continue
		var a: int = raw_a
		var b: int = raw_b
		if not offset_map.has(a) or not offset_map.has(b):
			continue
		var oa: int = offset_map[a]
		var ob: int = offset_map[b]
		var side_poly: PackedInt32Array = (
			PackedInt32Array([a, b, ob, oa]) if is_positive else PackedInt32Array([b, a, oa, ob])
		)
		if _has_unique_indices(side_poly) >= 3:
			new_faces.append(_clone_face_with_indices(raw_face as Dictionary, side_poly))

	faces = new_faces
	if delete_backfaces:
		_prune_unused_vertices()
	rebuild_mesh()
	return true


## Converts edge ([param v0], [param v1]) into an elliptical arch with [param steps] segments.
func arch_edge(v0: int, v1: int, height: float, steps: int) -> bool:
	var v_count: int = vertices.size()
	if v0 < 0 or v0 >= v_count or v1 < 0 or v1 >= v_count or v0 == v1:
		return false
	var clamped_steps: int = clampi(steps, 2, 64)
	var p0: Vector3 = vertices[v0]
	var p1: Vector3 = vertices[v1]
	var chord: Vector3 = p1 - p0
	var chord_len: float = chord.length()
	if chord_len < WELD_EPS:
		return false

	var incident_faces: Array[int] = []
	for f_idx: int in range(faces.size()):
		var indices: PackedInt32Array = _get_face_indices(faces[f_idx])
		if (
			_face_contains_directed_edge(indices, v0, v1)
			or _face_contains_directed_edge(indices, v1, v0)
		):
			incident_faces.append(f_idx)
	if incident_faces.is_empty():
		return false

	var chord_dir: Vector3 = chord / chord_len
	var up_dir: Vector3 = Vector3.UP
	if absf(chord_dir.dot(Vector3.UP)) > 0.9:
		var ref_norm: Vector3 = get_face_normal(incident_faces[0])
		up_dir = ref_norm.cross(chord_dir).normalized()
	else:
		up_dir = (Vector3.UP - chord_dir * Vector3.UP.dot(chord_dir)).normalized()
	if up_dir.length_squared() < 1e-8:
		up_dir = Vector3.UP

	var mid: Vector3 = (p0 + p1) * 0.5
	var arc_indices: PackedInt32Array = PackedInt32Array()
	for step_i: int in range(1, clamped_steps):
		var frac: float = float(step_i) / float(clamped_steps)
		var theta: float = PI * frac
		var arc_pt: Vector3 = mid - chord * 0.5 * cos(theta) + up_dir * (height * sin(theta))
		var arc_vi: int = vertices.size()
		vertices.append(arc_pt)
		arc_indices.append(arc_vi)

	for f_idx: int in incident_faces:
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = _get_face_indices(f_dict)
		var updated: PackedInt32Array = PackedInt32Array()
		var count: int = indices.size()
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			updated.append(a)
			if a == v0 and b == v1:
				for arc_vi: int in arc_indices:
					updated.append(arc_vi)
			elif a == v1 and b == v0:
				for k: int in range(arc_indices.size() - 1, -1, -1):
					updated.append(arc_indices[k])
		f_dict["indices"] = updated
		faces[f_idx] = f_dict

	rebuild_mesh()
	return true


## Bisects the brush by [param local_plane] using Sutherland-Hodgman + cap loop.
func clip_by_plane(local_plane: Plane, keep_mode: int) -> Dictionary:
	var plane_n: Vector3 = local_plane.normal.normalized()
	if plane_n.length_squared() < 1e-8:
		return {"ok": false, "front": null, "back": null}
	var clean_plane: Plane = Plane(plane_n, local_plane.d)

	var front_data: Dictionary = _build_clipped_half(clean_plane, true)
	var back_data: Dictionary = _build_clipped_half(clean_plane, false)
	var raw_f_ok: Variant = front_data.get("ok", false)
	var raw_b_ok: Variant = back_data.get("ok", false)
	var f_ok: bool = raw_f_ok if raw_f_ok is bool else false
	var b_ok: bool = raw_b_ok if raw_b_ok is bool else false

	if keep_mode == KEEP_FRONT:
		if not f_ok:
			return {"ok": false, "front": null, "back": null}
		_apply_clip_data(front_data)
		return {"ok": true, "front": self, "back": null}

	if keep_mode == KEEP_BACK:
		if not b_ok:
			return {"ok": false, "front": null, "back": null}
		_apply_clip_data(back_data)
		return {"ok": true, "front": null, "back": self}

	if not f_ok or not b_ok:
		return {"ok": false, "front": null, "back": null}

	_apply_clip_data(front_data)
	var back_brush: MolotokBrush = MolotokBrush.new()
	var base_name: String = String(name) if not String(name).is_empty() else "MolotokBrush"
	back_brush.name = StringName(base_name + "_Back")
	back_brush.transform = transform
	back_brush.brush_material = brush_material
	back_brush.serialize_children = serialize_children
	back_brush._apply_clip_data(back_data)
	return {"ok": true, "front": self, "back": back_brush}


## Invalidates the runtime-only half-edge adjacency cache so the next query rebuilds it.
func invalidate_half_edge_cache() -> void:
	_he_dirty = true
	_he_edges.clear()
	_he_face_start = PackedInt32Array()
	_he_vert_edges.clear()
	_he_undirected.clear()
	_he_non_manifold.clear()


## Returns true if the runtime half-edge adjacency cache is currently built and valid.
func is_half_edge_cache_valid() -> bool:
	return not _he_dirty


## Returns all distinct face indices incident to undirected edge ([param v0], [param v1]).
func get_edge_adjacent_faces(v0: int, v1: int) -> PackedInt32Array:
	_ensure_half_edge_cache()
	var ek: Vector2i = _canonical_edge(v0, v1)
	var out: PackedInt32Array = PackedInt32Array()
	if not _he_undirected.has(ek):
		return out
	var he_list: PackedInt32Array = _he_undirected[ek]
	for he_idx: int in he_list:
		var f_idx: int = _he_int(_he_edges[he_idx], "face", -1)
		if f_idx >= 0 and not out.has(f_idx):
			out.append(f_idx)
	return out


## Returns true if edge ([param v0], [param v1]) is non-manifold (>2 faces or flipped winding).
func is_edge_non_manifold(v0: int, v1: int) -> bool:
	_ensure_half_edge_cache()
	return _he_non_manifold.has(_canonical_edge(v0, v1))


## Returns true if edge ([param v0], [param v1]) is a manifold open boundary edge (1 face).
func is_edge_open_boundary(v0: int, v1: int) -> bool:
	_ensure_half_edge_cache()
	var ek: Vector2i = _canonical_edge(v0, v1)
	if not _he_undirected.has(ek) or _he_non_manifold.has(ek):
		return false
	return _he_undirected[ek].size() == 1


## Returns true if edge ([param v0], [param v1]) is a manifold interior edge between coplanar faces.
func is_edge_dissolvable(v0: int, v1: int) -> bool:
	_ensure_half_edge_cache()
	var ek: Vector2i = _canonical_edge(v0, v1)
	if not _he_undirected.has(ek) or _he_non_manifold.has(ek):
		return false
	var he_list: PackedInt32Array = _he_undirected[ek]
	if he_list.size() != 2:
		return false
	var h0: Dictionary = _he_edges[he_list[0]]
	var h1: Dictionary = _he_edges[he_list[1]]
	if _he_int(h0, "twin", -1) != he_list[1]:
		return false
	var f0: int = _he_int(h0, "face", -1)
	var f1: int = _he_int(h1, "face", -1)
	if f0 < 0 or f1 < 0 or f0 == f1:
		return false
	var n0: Vector3 = get_face_normal(f0)
	var n1: Vector3 = get_face_normal(f1)
	return (
		n0.length_squared() > 1e-10 and n1.length_squared() > 1e-10 and n0.dot(n1) >= COPLANAR_DOT
	)


## Traverses the quad edge ring containing ([param v0], [param v1]) in O(1) per step.
func get_edge_ring(v0: int, v1: int) -> Array[Vector2i]:
	_ensure_half_edge_cache()
	var ek: Vector2i = _canonical_edge(v0, v1)
	var ring: Array[Vector2i] = []
	if not _he_undirected.has(ek) or _he_non_manifold.has(ek):
		return ring

	var he_list: PackedInt32Array = _he_undirected[ek]
	var visited: Dictionary[Vector2i, bool] = {ek: true}

	var forward: Array[Vector2i] = []
	if he_list.size() >= 1:
		_walk_edge_ring_direction(he_list[0], visited, forward)

	var backward: Array[Vector2i] = []
	if he_list.size() == 2:
		_walk_edge_ring_direction(he_list[1], visited, backward)

	for i: int in range(backward.size() - 1, -1, -1):
		ring.append(backward[i])
	ring.append(ek)
	for edge_item: Vector2i in forward:
		ring.append(edge_item)
	return ring


## Traces the contiguous open boundary edge loop containing ([param v0], [param v1]).
func get_open_border_loop(v0: int, v1: int) -> Array[Vector2i]:
	_ensure_half_edge_cache()
	var ek: Vector2i = _canonical_edge(v0, v1)
	var loop: Array[Vector2i] = []
	if not _he_undirected.has(ek) or _he_non_manifold.has(ek):
		return loop
	var he_list: PackedInt32Array = _he_undirected[ek]
	if he_list.size() != 1:
		return loop

	var start_he: int = he_list[0]
	var curr_he: int = start_he
	var visited_he: Dictionary[int, bool] = {}
	var max_steps: int = _he_edges.size() + 1
	for _step: int in range(max_steps):
		if visited_he.has(curr_he):
			break
		visited_he[curr_he] = true
		var he_dict: Dictionary = _he_edges[curr_he]
		var orig_v: int = _he_int(he_dict, "origin", -1)
		var dest_v: int = _he_int(he_dict, "dest", -1)
		loop.append(Vector2i(orig_v, dest_v))

		var next_boundary: int = _find_next_open_boundary_he(dest_v, curr_he)
		if next_boundary < 0 or next_boundary == start_he:
			break
		curr_he = next_boundary
	return loop


## Dissolves interior coplanar edges by merging their two adjacent faces cleanly.
func dissolve_edges(edges: Array[Vector2i]) -> bool:
	if edges.is_empty():
		return false
	var dissolved_any: bool = false
	for edge: Vector2i in edges:
		if edge.x < 0 or edge.y < 0 or edge.x == edge.y:
			continue
		if _dissolve_single_edge(edge.x, edge.y):
			dissolved_any = true
			invalidate_half_edge_cache()
	if not dissolved_any:
		return false
	_prune_unused_vertices()
	rebuild_mesh()
	return true


## Detaches [param face_indices] into a new [MolotokBrush] at the same transform.
func detach_faces(face_indices: PackedInt32Array) -> MolotokBrush:
	var unique_set: Dictionary[int, bool] = {}
	var valid_indices: Array[int] = []
	for fi: int in face_indices:
		if fi >= 0 and fi < faces.size() and not unique_set.has(fi):
			unique_set[fi] = true
			valid_indices.append(fi)
	if valid_indices.is_empty() or valid_indices.size() >= faces.size():
		return null
	valid_indices.sort()

	var new_verts: PackedVector3Array = PackedVector3Array()
	var v_remap: Dictionary[int, int] = {}
	var detached_faces: Array[Dictionary] = []
	for fi: int in valid_indices:
		var src_dict: Dictionary = faces[fi]
		var src_idx: PackedInt32Array = _get_face_indices(src_dict)
		var dst_idx: PackedInt32Array = PackedInt32Array()
		for vi: int in src_idx:
			if vi < 0 or vi >= vertices.size():
				continue
			if not v_remap.has(vi):
				v_remap[vi] = new_verts.size()
				new_verts.append(vertices[vi])
			dst_idx.append(v_remap[vi])
		if dst_idx.size() >= 3:
			detached_faces.append(_clone_face_with_indices(src_dict, dst_idx))

	if detached_faces.is_empty():
		return null

	var detached: MolotokBrush = MolotokBrush.new()
	var base_name: String = String(name) if not String(name).is_empty() else "MolotokBrush"
	detached.name = StringName(base_name + "_Detached")
	detached.transform = transform
	detached.brush_material = brush_material
	detached.serialize_children = serialize_children
	detached.vertices = new_verts
	detached.faces = detached_faces
	detached.rebuild_mesh()

	for i: int in range(valid_indices.size() - 1, -1, -1):
		faces.remove_at(valid_indices[i])
	_prune_unused_vertices()
	rebuild_mesh()
	return detached


## Merges [param other_brushes] into self, welding vertices within 0.001m and removing seam faces.
func merge_brushes(other_brushes: Array[MolotokBrush]) -> bool:
	var valid_others: Array[MolotokBrush] = []
	for other: MolotokBrush in other_brushes:
		if is_instance_valid(other) and other != self and not other.faces.is_empty():
			if not valid_others.has(other):
				valid_others.append(other)
	if valid_others.is_empty():
		return false

	var merged_verts: PackedVector3Array = PackedVector3Array()
	var spatial_grid: Dictionary[Vector3i, Array] = {}
	var merged_faces: Array[Dictionary] = []

	var self_remap: PackedInt32Array = PackedInt32Array()
	self_remap.resize(vertices.size())
	for i: int in range(vertices.size()):
		self_remap[i] = _weld_spatial_vertex(vertices[i], merged_verts, spatial_grid)
	for f_dict: Dictionary in faces:
		var remapped: PackedInt32Array = _remap_face_indices(_get_face_indices(f_dict), self_remap)
		if _has_unique_indices(remapped) >= 3:
			merged_faces.append(_clone_face_with_indices(f_dict, remapped))

	var self_xf: Transform3D = global_transform if is_inside_tree() else transform
	var inv_self_xf: Transform3D = self_xf.affine_inverse()
	for other: MolotokBrush in valid_others:
		var other_xf: Transform3D = (
			other.global_transform if other.is_inside_tree() else other.transform
		)
		var rel_xf: Transform3D = inv_self_xf * other_xf
		var other_remap: PackedInt32Array = PackedInt32Array()
		other_remap.resize(other.vertices.size())
		for i: int in range(other.vertices.size()):
			var local_pt: Vector3 = rel_xf * other.vertices[i]
			other_remap[i] = _weld_spatial_vertex(local_pt, merged_verts, spatial_grid)
		for f_dict: Dictionary in other.faces:
			var remapped: PackedInt32Array = _remap_face_indices(
				_get_face_indices(f_dict), other_remap
			)
			if _has_unique_indices(remapped) < 3:
				continue
			var cloned: Dictionary = _clone_face_with_indices(f_dict, remapped)
			if _get_face_material(cloned, null) == null and other.brush_material != brush_material:
				cloned["material"] = other.brush_material
			merged_faces.append(cloned)

	var filtered_faces: Array[Dictionary] = _remove_interior_seam_faces(merged_verts, merged_faces)
	vertices = merged_verts
	faces = filtered_faces
	_prune_unused_vertices()
	rebuild_mesh()
	return true


## Connects two vertices across a shared face, or cuts a quad edge ring at midpoints.
func connect_vertices_or_loop_cut(
	vert_indices: PackedInt32Array,
	edges: Array[Vector2i],
) -> bool:
	if vert_indices.size() >= 2:
		return _connect_selected_vertices(vert_indices)
	if not edges.is_empty():
		var seed_edge: Vector2i = edges[0]
		if seed_edge.x >= 0 and seed_edge.y >= 0 and seed_edge.x != seed_edge.y:
			return _loop_cut_edge_ring(seed_edge.x, seed_edge.y)
	return false


## Bridges two open boundary edges with an outward-facing quad (or triangle if sharing a vertex).
func bridge_edges(edge_a: Vector2i, edge_b: Vector2i) -> bool:
	_ensure_half_edge_cache()
	var ek_a: Vector2i = _canonical_edge(edge_a.x, edge_a.y)
	var ek_b: Vector2i = _canonical_edge(edge_b.x, edge_b.y)
	if ek_a.x < 0 or ek_b.x < 0 or ek_a == ek_b:
		return false
	if not is_edge_open_boundary(ek_a.x, ek_a.y) or not is_edge_open_boundary(ek_b.x, ek_b.y):
		return false

	var he_a_idx: int = _he_undirected[ek_a][0]
	var he_b_idx: int = _he_undirected[ek_b][0]
	var he_a: Dictionary = _he_edges[he_a_idx]
	var he_b: Dictionary = _he_edges[he_b_idx]
	var a0: int = _he_int(he_a, "origin", -1)
	var a1: int = _he_int(he_a, "dest", -1)
	var b0: int = _he_int(he_b, "origin", -1)
	var b1: int = _he_int(he_b, "dest", -1)
	if a0 < 0 or a1 < 0 or b0 < 0 or b1 < 0:
		return false

	var bridge_loop: PackedInt32Array = _dedup_consecutive(PackedInt32Array([a1, a0, b1, b0]))
	if _has_unique_indices(bridge_loop) < 3:
		return false
	var bridge_poly: PackedVector3Array = PackedVector3Array()
	for vi: int in bridge_loop:
		bridge_poly.append(vertices[vi])
	if _compute_polygon_normal(bridge_poly).length_squared() < 1e-10:
		return false

	var src_face_idx: int = _he_int(he_a, "face", -1)
	var new_face: Dictionary = (
		_clone_face_with_indices(faces[src_face_idx], bridge_loop)
		if src_face_idx >= 0 and src_face_idx < faces.size()
		else make_face(bridge_loop, brush_material)
	)
	faces.append(new_face)
	rebuild_mesh()
	return true


## Lazily builds the half-edge adjacency tables from [member vertices] and [member faces].
func _ensure_half_edge_cache() -> void:
	if not _he_dirty:
		return
	_he_edges.clear()
	_he_vert_edges.clear()
	_he_undirected.clear()
	_he_non_manifold.clear()

	var f_count: int = faces.size()
	var v_count: int = vertices.size()
	_he_face_start = PackedInt32Array()
	_he_face_start.resize(f_count)
	_he_face_start.fill(-1)

	for f_idx: int in range(f_count):
		var raw_idx: PackedInt32Array = _get_face_indices(faces[f_idx])
		var clean_idx: PackedInt32Array = PackedInt32Array()
		for vi: int in raw_idx:
			if vi >= 0 and vi < v_count:
				clean_idx.append(vi)
		var n: int = clean_idx.size()
		if n < 3:
			continue
		var start_he: int = _he_edges.size()
		_he_face_start[f_idx] = start_he
		for i: int in range(n):
			var u: int = clean_idx[i]
			var v: int = clean_idx[(i + 1) % n]
			var he_idx: int = start_he + i
			var next_he: int = start_he + ((i + 1) % n)
			var prev_he: int = start_he + ((i - 1 + n) % n)
			(
				_he_edges
				. append(
					{
						"origin": u,
						"dest": v,
						"face": f_idx,
						"next": next_he,
						"prev": prev_he,
						"twin": -1,
						"non_manifold": false,
					}
				)
			)
			var v_arr: PackedInt32Array = (
				_he_vert_edges[u] if _he_vert_edges.has(u) else PackedInt32Array()
			)
			v_arr.append(he_idx)
			_he_vert_edges[u] = v_arr

			if u != v:
				var ek: Vector2i = _canonical_edge(u, v)
				var e_arr: PackedInt32Array = (
					_he_undirected[ek] if _he_undirected.has(ek) else PackedInt32Array()
				)
				e_arr.append(he_idx)
				_he_undirected[ek] = e_arr

	for ek: Vector2i in _he_undirected:
		var he_list: PackedInt32Array = _he_undirected[ek]
		if he_list.size() == 2:
			var h0: int = he_list[0]
			var h1: int = he_list[1]
			var d0: Dictionary = _he_edges[h0]
			var d1: Dictionary = _he_edges[h1]
			var opp_dir: bool = (
				_he_int(d0, "origin", -1) == _he_int(d1, "dest", -2)
				and _he_int(d0, "dest", -1) == _he_int(d1, "origin", -2)
				and _he_int(d0, "face", -1) != _he_int(d1, "face", -2)
			)
			if opp_dir:
				d0["twin"] = h1
				d1["twin"] = h0
				_he_edges[h0] = d0
				_he_edges[h1] = d1
			else:
				_he_non_manifold[ek] = true
				d0["non_manifold"] = true
				d1["non_manifold"] = true
				_he_edges[h0] = d0
				_he_edges[h1] = d1
		elif he_list.size() > 2:
			_he_non_manifold[ek] = true
			for h_idx: int in he_list:
				var dh: Dictionary = _he_edges[h_idx]
				dh["non_manifold"] = true
				_he_edges[h_idx] = dh

	_he_dirty = false


## Walks one direction of a quad edge ring starting from half-edge [param start_he].
func _walk_edge_ring_direction(
	start_he: int,
	visited: Dictionary[Vector2i, bool],
	out_edges: Array[Vector2i],
) -> void:
	var curr_he: int = start_he
	var max_steps: int = _he_edges.size() + 1
	for _step: int in range(max_steps):
		if curr_he < 0 or curr_he >= _he_edges.size():
			break
		var h0: Dictionary = _he_edges[curr_he]
		var n1: int = _he_int(h0, "next", -1)
		if n1 < 0:
			break
		var n2: int = _he_int(_he_edges[n1], "next", -1)
		if n2 < 0 or n2 == curr_he:
			break
		var n3: int = _he_int(_he_edges[n2], "next", -1)
		if n3 < 0:
			break
		var n4: int = _he_int(_he_edges[n3], "next", -1)
		if n4 != curr_he:
			break

		var opp_dict: Dictionary = _he_edges[n2]
		var opp_ek: Vector2i = _canonical_edge(
			_he_int(opp_dict, "origin", -1), _he_int(opp_dict, "dest", -1)
		)
		if _he_non_manifold.has(opp_ek):
			break
		if visited.has(opp_ek):
			break
		visited[opp_ek] = true
		out_edges.append(opp_ek)

		var twin_he: int = _he_int(opp_dict, "twin", -1)
		if twin_he < 0:
			break
		curr_he = twin_he


## Finds the unique outgoing open-boundary half-edge leaving [param vert_idx], or -1.
func _find_next_open_boundary_he(vert_idx: int, prev_he: int) -> int:
	if not _he_vert_edges.has(vert_idx):
		return -1
	var outgoing: PackedInt32Array = _he_vert_edges[vert_idx]
	var candidate: int = -1
	for he_idx: int in outgoing:
		if he_idx == prev_he:
			continue
		var hd: Dictionary = _he_edges[he_idx]
		if _he_int(hd, "twin", -1) >= 0:
			continue
		var ek: Vector2i = _canonical_edge(_he_int(hd, "origin", -1), _he_int(hd, "dest", -1))
		if _he_non_manifold.has(ek):
			continue
		if candidate >= 0:
			return -1
		candidate = he_idx
	return candidate


## Dissolves a single interior coplanar edge ([param v0], [param v1]) without rebuilding mesh.
func _dissolve_single_edge(v0: int, v1: int) -> bool:
	_ensure_half_edge_cache()
	if not is_edge_dissolvable(v0, v1):
		return false
	var ek: Vector2i = _canonical_edge(v0, v1)
	var he_list: PackedInt32Array = _he_undirected[ek]
	var h0_idx: int = he_list[0]
	var h1_idx: int = he_list[1]
	var f0: int = _he_int(_he_edges[h0_idx], "face", -1)
	var f1: int = _he_int(_he_edges[h1_idx], "face", -1)
	var norm0: Vector3 = get_face_normal(f0)

	var merged: Array[int] = []
	var cur: int = _he_int(_he_edges[h0_idx], "next", -1)
	var safety: int = 0
	while cur >= 0 and cur != h0_idx and safety <= _he_edges.size():
		merged.append(_he_int(_he_edges[cur], "origin", -1))
		cur = _he_int(_he_edges[cur], "next", -1)
		safety += 1

	cur = _he_int(_he_edges[h1_idx], "next", -1)
	safety = 0
	while cur >= 0 and cur != h1_idx and safety <= _he_edges.size():
		merged.append(_he_int(_he_edges[cur], "origin", -1))
		cur = _he_int(_he_edges[cur], "next", -1)
		safety += 1

	var cleaned: PackedInt32Array = _clean_dissolved_loop(merged, f0, f1)
	if cleaned.size() < 3 or _has_unique_indices(cleaned) != cleaned.size():
		return false
	if _polygon_area_3d(cleaned, norm0) <= 1e-5:
		return false

	var keep_idx: int = mini(f0, f1)
	var drop_idx: int = maxi(f0, f1)
	faces[keep_idx] = _clone_face_with_indices(faces[f0], cleaned)
	faces.remove_at(drop_idx)
	return true


## Cancels backtracks and drops collinear degree-2 vertices not shared by other faces.
func _clean_dissolved_loop(loop: Array[int], f0: int, f1: int) -> PackedInt32Array:
	var current: Array[int] = loop.duplicate()
	var changed: bool = true
	while changed and current.size() > 3:
		changed = false
		var count: int = current.size()
		for i: int in range(count):
			var prev_v: int = current[(i - 1 + count) % count]
			var curr_v: int = current[i]
			var next_v: int = current[(i + 1) % count]
			if curr_v == prev_v or curr_v == next_v:
				current.remove_at(i)
				changed = true
				break
			if prev_v == next_v:
				current.remove_at(i)
				changed = true
				break
			if not _vertex_used_by_other_face(curr_v, f0, f1):
				var d0: Vector3 = vertices[curr_v] - vertices[prev_v]
				var d1: Vector3 = vertices[next_v] - vertices[curr_v]
				if d0.length_squared() < 1e-10 or d1.length_squared() < 1e-10:
					current.remove_at(i)
					changed = true
					break
				if d0.normalized().dot(d1.normalized()) > 0.99995:
					current.remove_at(i)
					changed = true
					break
	return PackedInt32Array(current)


## Returns true if vertex [param vert_idx] appears on any face other than [param f0] or [param f1].
func _vertex_used_by_other_face(vert_idx: int, f0: int, f1: int) -> bool:
	if not _he_vert_edges.has(vert_idx):
		return false
	for he_idx: int in _he_vert_edges[vert_idx]:
		var f_idx: int = _he_int(_he_edges[he_idx], "face", -1)
		if f_idx >= 0 and f_idx != f0 and f_idx != f1:
			return true
	return false


## Connects consecutive selected vertex pairs across their shared face(s).
func _connect_selected_vertices(vert_indices: PackedInt32Array) -> bool:
	var connected_any: bool = false
	for p_i: int in range(vert_indices.size() - 1):
		var va: int = vert_indices[p_i]
		var vb: int = vert_indices[p_i + 1]
		if _connect_two_vertices(va, vb):
			connected_any = true
			invalidate_half_edge_cache()
	if not connected_any:
		return false
	rebuild_mesh()
	return true


## Splits a shared face between non-adjacent vertices [param va] and [param vb].
func _connect_two_vertices(va: int, vb: int) -> bool:
	var v_count: int = vertices.size()
	if va < 0 or va >= v_count or vb < 0 or vb >= v_count or va == vb:
		return false
	_ensure_half_edge_cache()
	if _he_undirected.has(_canonical_edge(va, vb)):
		return false
	if not _he_vert_edges.has(va):
		return false

	var shared_face: int = -1
	var ia: int = -1
	var ib: int = -1
	for he_idx: int in _he_vert_edges[va]:
		var f_idx: int = _he_int(_he_edges[he_idx], "face", -1)
		if f_idx < 0 or f_idx >= faces.size():
			continue
		var f_indices: PackedInt32Array = _get_face_indices(faces[f_idx])
		var pos_a: int = f_indices.find(va)
		var pos_b: int = f_indices.find(vb)
		var n: int = f_indices.size()
		if pos_a >= 0 and pos_b >= 0 and n >= 4:
			if (pos_a + 1) % n != pos_b and (pos_b + 1) % n != pos_a:
				shared_face = f_idx
				ia = pos_a
				ib = pos_b
				break

	if shared_face < 0:
		return false

	var orig_dict: Dictionary = faces[shared_face]
	var indices: PackedInt32Array = _get_face_indices(orig_dict)
	var n: int = indices.size()
	var loop_a: PackedInt32Array = PackedInt32Array()
	var idx: int = ia
	while true:
		loop_a.append(indices[idx])
		if idx == ib:
			break
		idx = (idx + 1) % n

	var loop_b: PackedInt32Array = PackedInt32Array()
	idx = ib
	while true:
		loop_b.append(indices[idx])
		if idx == ia:
			break
		idx = (idx + 1) % n

	if loop_a.size() < 3 or loop_b.size() < 3:
		return false

	faces[shared_face] = _clone_face_with_indices(orig_dict, loop_a)
	faces.append(_clone_face_with_indices(orig_dict, loop_b))
	return true


## Splits every edge in the quad ring of ([param v0], [param v1]) and divides crossed quads.
func _loop_cut_edge_ring(v0: int, v1: int) -> bool:
	var ring: Array[Vector2i] = get_edge_ring(v0, v1)
	if ring.is_empty():
		return false

	var ring_mid: Dictionary[Vector2i, int] = {}
	for re: Vector2i in ring:
		var ek: Vector2i = _canonical_edge(re.x, re.y)
		if ek.x < 0 or ring_mid.has(ek):
			continue
		var mid_pos: Vector3 = vertices[ek.x].lerp(vertices[ek.y], 0.5)
		var mid_vi: int = vertices.size()
		vertices.append(mid_pos)
		ring_mid[ek] = mid_vi

	if ring_mid.is_empty():
		return false

	var orig_face_count: int = faces.size()
	var split_any: bool = false
	for f_idx: int in range(orig_face_count):
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = _get_face_indices(f_dict)
		var n: int = indices.size()
		if n < 3:
			continue
		var hit_edges: Array[int] = []
		for i: int in range(n):
			var ek: Vector2i = _canonical_edge(indices[i], indices[(i + 1) % n])
			if ring_mid.has(ek):
				hit_edges.append(i)
		if hit_edges.is_empty():
			continue

		if n == 4 and hit_edges.size() == 2 and (hit_edges[0] + 2) % 4 == hit_edges[1]:
			var i0: int = hit_edges[0]
			var i1: int = hit_edges[1]
			var a: int = indices[i0]
			var b: int = indices[(i0 + 1) % 4]
			var c: int = indices[i1]
			var d: int = indices[(i1 + 1) % 4]
			var m0: int = ring_mid[_canonical_edge(a, b)]
			var m1: int = ring_mid[_canonical_edge(c, d)]
			var quad_a: PackedInt32Array = PackedInt32Array([a, m0, m1, d])
			var quad_b: PackedInt32Array = PackedInt32Array([m0, b, c, m1])
			faces[f_idx] = _clone_face_with_indices(f_dict, quad_a)
			faces.append(_clone_face_with_indices(f_dict, quad_b))
			split_any = true
		else:
			var updated: PackedInt32Array = PackedInt32Array()
			for i: int in range(n):
				var a: int = indices[i]
				var b: int = indices[(i + 1) % n]
				updated.append(a)
				var ek: Vector2i = _canonical_edge(a, b)
				if ring_mid.has(ek):
					updated.append(ring_mid[ek])
			f_dict["indices"] = updated
			faces[f_idx] = f_dict
			split_any = true

	if not split_any:
		_prune_unused_vertices()
		return false
	rebuild_mesh()
	return true


## Remaps face vertex indices through [param remap] and removes consecutive duplicates.
func _remap_face_indices(indices: PackedInt32Array, remap: PackedInt32Array) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for vi: int in indices:
		if vi >= 0 and vi < remap.size():
			out.append(remap[vi])
	return _dedup_consecutive(out)


## Removes pairs of coincident opposite-facing interior seam faces after welding.
func _remove_interior_seam_faces(
	verts: PackedVector3Array,
	face_list: Array[Dictionary],
) -> Array[Dictionary]:
	var f_count: int = face_list.size()
	var normals: Array[Vector3] = []
	var centers: Array[Vector3] = []
	var areas: Array[float] = []
	var sigs: Array[String] = []
	normals.resize(f_count)
	centers.resize(f_count)
	areas.resize(f_count)
	sigs.resize(f_count)

	for i: int in range(f_count):
		var indices: PackedInt32Array = _get_face_indices(face_list[i])
		var poly: PackedVector3Array = PackedVector3Array()
		var center: Vector3 = Vector3.ZERO
		var sorted_idx: Array[int] = []
		for vi: int in indices:
			poly.append(verts[vi])
			center += verts[vi]
			sorted_idx.append(vi)
		sorted_idx.sort()
		var norm: Vector3 = _compute_polygon_normal(poly)
		normals[i] = norm
		centers[i] = center / float(maxi(1, poly.size()))
		areas[i] = _raw_polygon_area_3d(poly, norm)
		sigs[i] = str(sorted_idx)

	var removed: Array[bool] = []
	removed.resize(f_count)
	removed.fill(false)
	for i: int in range(f_count):
		if removed[i] or normals[i].length_squared() < 1e-10:
			continue
		for j: int in range(i + 1, f_count):
			if removed[j] or normals[j].length_squared() < 1e-10:
				continue
			if normals[i].dot(normals[j]) > -COPLANAR_DOT:
				continue
			var exact_verts: bool = sigs[i] == sigs[j]
			var same_footprint: bool = (
				absf((centers[j] - centers[i]).dot(normals[i])) <= WELD_EPS
				and centers[i].distance_to(centers[j]) <= WELD_EPS
				and absf(areas[i] - areas[j]) <= 1e-4
			)
			if exact_verts or same_footprint:
				removed[i] = true
				removed[j] = true
				break

	var out: Array[Dictionary] = []
	for i: int in range(f_count):
		if not removed[i]:
			out.append(face_list[i])
	return out


## Computes unsigned 2D area of [param poly] projected onto plane [param norm].
func _raw_polygon_area_3d(poly: PackedVector3Array, norm: Vector3) -> float:
	if poly.size() < 3 or norm.length_squared() < 1e-10:
		return 0.0
	var axes: Array[Vector3] = _compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]
	var area2: float = 0.0
	var count: int = poly.size()
	for i: int in range(count):
		var a3: Vector3 = poly[i]
		var b3: Vector3 = poly[(i + 1) % count]
		var a2: Vector2 = Vector2(a3.dot(u_axis), a3.dot(v_axis))
		var b2: Vector2 = Vector2(b3.dot(u_axis), b3.dot(v_axis))
		area2 += a2.x * b2.y - b2.x * a2.y
	return absf(area2) * 0.5


## Returns canonical undirected edge key (min, max), or Vector2i(-1, -1) if invalid.
static func _canonical_edge(v0: int, v1: int) -> Vector2i:
	if v0 < 0 or v1 < 0 or v0 == v1:
		return Vector2i(-1, -1)
	return Vector2i(mini(v0, v1), maxi(v0, v1))


## Safely reads an int field from a half-edge dictionary without Variant warnings.
static func _he_int(dict: Dictionary, key: String, fallback: int) -> int:
	var raw: Variant = dict.get(key, fallback)
	if raw is int:
		return raw
	return fallback


## Converts a legacy [MolotokWallBrush] into a B-Rep [MolotokBrush] preserving transform.
static func from_wall_brush(wall: MolotokWallBrush) -> MolotokBrush:
	if not is_instance_valid(wall):
		return null
	wall.rebuild_mesh()
	var mesh_inst: MeshInstance3D = wall.get_node_or_null("BrushMesh") as MeshInstance3D
	if not is_instance_valid(mesh_inst) or not is_instance_valid(mesh_inst.mesh):
		return null
	var mat: Material = (
		wall.wall_material
		if is_instance_valid(wall.wall_material)
		else MolotokWallBrush.DEFAULT_WALL_MATERIAL
	)
	var brush: MolotokBrush = from_mesh(mesh_inst.mesh, mat)
	if not is_instance_valid(brush):
		return null
	brush.name = wall.name if not String(wall.name).is_empty() else &"MolotokBrush"
	brush.transform = wall.transform
	return brush


## Imports any [Mesh] into a [MolotokBrush], welding at 0.001m and merging coplanar triangles.
static func from_mesh(mesh: Mesh, mat: Material = null) -> MolotokBrush:
	if not is_instance_valid(mesh) or mesh.get_surface_count() == 0:
		return null

	var brush: MolotokBrush = MolotokBrush.new()
	var welded_verts: PackedVector3Array = PackedVector3Array()
	var spatial_grid: Dictionary[Vector3i, Array] = {}
	var raw_tris: Array[Dictionary] = []
	var first_mat: Material = mat

	for s_idx: int in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s_idx)
		if arrays.size() <= Mesh.ARRAY_VERTEX:
			continue
		var raw_v: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not (raw_v is PackedVector3Array):
			continue
		var src_verts: PackedVector3Array = raw_v
		if src_verts.is_empty():
			continue

		var surf_mat: Material = mat if is_instance_valid(mat) else mesh.surface_get_material(s_idx)
		if not is_instance_valid(surf_mat):
			surf_mat = DEFAULT_BRUSH_MATERIAL
		if not is_instance_valid(first_mat):
			first_mat = surf_mat

		var remap: PackedInt32Array = PackedInt32Array()
		remap.resize(src_verts.size())
		for i: int in range(src_verts.size()):
			remap[i] = _weld_spatial_vertex(src_verts[i], welded_verts, spatial_grid)

		var src_idx: PackedInt32Array = PackedInt32Array()
		var raw_i: Variant = arrays[Mesh.ARRAY_INDEX]
		if raw_i is PackedInt32Array and not (raw_i as PackedInt32Array).is_empty():
			src_idx = raw_i
		else:
			src_idx.resize(src_verts.size())
			for i: int in range(src_verts.size()):
				src_idx[i] = i

		var tri_count: int = int(src_idx.size() / 3.0)
		for t_i: int in range(tri_count):
			var a: int = remap[src_idx[t_i * 3]]
			var b: int = remap[src_idx[t_i * 3 + 1]]
			var c: int = remap[src_idx[t_i * 3 + 2]]
			if a == b or b == c or a == c:
				continue
			var pa: Vector3 = welded_verts[a]
			var pb: Vector3 = welded_verts[b]
			var pc: Vector3 = welded_verts[c]
			var cross_n: Vector3 = (pc - pa).cross(pb - pa)
			if cross_n.length_squared() < 1e-10:
				continue
			var norm: Vector3 = cross_n.normalized()
			(
				raw_tris
				. append(
					{
						"indices": PackedInt32Array([a, b, c]),
						"normal": norm,
						"d": norm.dot(pa),
						"material": surf_mat,
					}
				)
			)

	if welded_verts.is_empty() or raw_tris.is_empty():
		brush.free()
		return null

	var merged_faces: Array[Dictionary] = _merge_coplanar_triangles(raw_tris, welded_verts)
	brush.brush_material = first_mat if is_instance_valid(first_mat) else DEFAULT_BRUSH_MATERIAL
	brush.vertices = welded_verts
	brush.faces = merged_faces
	brush.rebuild_mesh()
	return brush


## Builds a standard face dictionary with default UV transform.
static func make_face(
	indices: PackedInt32Array,
	mat: Material = null,
	uv_scale: Vector2 = Vector2.ONE,
	uv_offset: Vector2 = Vector2.ZERO,
	uv_rotation: float = 0.0,
) -> Dictionary:
	return {
		"indices": indices,
		"material": mat,
		"uv_scale": uv_scale,
		"uv_offset": uv_offset,
		"uv_rotation": uv_rotation,
	}


## Welds [param pos] into [param verts] within [constant WELD_EPS] using a spatial grid.
static func _weld_spatial_vertex(
	pos: Vector3,
	verts: PackedVector3Array,
	grid: Dictionary[Vector3i, Array],
) -> int:
	var cell: Vector3i = Vector3i(
		roundi(pos.x / WELD_EPS),
		roundi(pos.y / WELD_EPS),
		roundi(pos.z / WELD_EPS),
	)
	var eps_sq: float = WELD_EPS * WELD_EPS
	for dx: int in range(-1, 2):
		for dy: int in range(-1, 2):
			for dz: int in range(-1, 2):
				var key: Vector3i = cell + Vector3i(dx, dy, dz)
				if not grid.has(key):
					continue
				var bucket: Array = grid[key]
				for raw_idx: Variant in bucket:
					if raw_idx is int:
						var v_idx: int = raw_idx
						if verts[v_idx].distance_squared_to(pos) <= eps_sq:
							return v_idx
	var new_idx: int = verts.size()
	verts.append(pos)
	if not grid.has(cell):
		grid[cell] = []
	var cell_bucket: Array = grid[cell]
	cell_bucket.append(new_idx)
	return new_idx


## Greedily merges adjacent coplanar triangles into simple single-loop n-gon faces.
static func _merge_coplanar_triangles(
	tris: Array[Dictionary],
	verts: PackedVector3Array,
) -> Array[Dictionary]:
	var used: Array[bool] = []
	used.resize(tris.size())
	used.fill(false)
	var out_faces: Array[Dictionary] = []

	for seed_i: int in range(tris.size()):
		if used[seed_i]:
			continue
		used[seed_i] = true
		var seed_tri: Dictionary = tris[seed_i]
		var seed_idx: PackedInt32Array = _get_face_indices(seed_tri)
		var poly: Array[int] = [seed_idx[0], seed_idx[1], seed_idx[2]]
		var raw_norm: Variant = seed_tri.get("normal", Vector3.UP)
		var norm: Vector3 = raw_norm if raw_norm is Vector3 else Vector3.UP
		var raw_d: Variant = seed_tri.get("d", 0.0)
		var plane_d: float = raw_d if raw_d is float else 0.0
		var raw_mat: Variant = seed_tri.get("material", null)
		var mat: Material = raw_mat as Material if raw_mat is Material else null

		var grew: bool = true
		while grew:
			grew = false
			for cand_i: int in range(tris.size()):
				if used[cand_i]:
					continue
				var cand: Dictionary = tris[cand_i]
				var raw_cn: Variant = cand.get("normal", Vector3.ZERO)
				var cn: Vector3 = raw_cn if raw_cn is Vector3 else Vector3.ZERO
				if cn.dot(norm) < COPLANAR_DOT:
					continue
				var raw_cd: Variant = cand.get("d", 0.0)
				var cd: float = raw_cd if raw_cd is float else 0.0
				if absf(cd - plane_d) > WELD_EPS:
					continue
				var raw_cm: Variant = cand.get("material", null)
				var cm: Material = raw_cm as Material if raw_cm is Material else null
				if cm != mat:
					continue

				var c_idx: PackedInt32Array = _get_face_indices(cand)
				var merged_poly: Array[int] = _try_splice_triangle(poly, c_idx)
				if not merged_poly.is_empty():
					poly = merged_poly
					used[cand_i] = true
					grew = true

		var cleaned: PackedInt32Array = _remove_collinear_loop_verts(poly, verts)
		out_faces.append(make_face(cleaned, mat))

	return out_faces


## Splices a coplanar triangle into [param poly] if they share exactly one opposite edge cleanly.
static func _try_splice_triangle(poly: Array[int], tri: PackedInt32Array) -> Array[int]:
	var p_len: int = poly.size()
	var match_edge: int = -1
	var third_v: int = -1
	var shared_edges: int = 0

	for p_i: int in range(p_len):
		var u: int = poly[p_i]
		var v: int = poly[(p_i + 1) % p_len]
		for t_i: int in range(3):
			var ta: int = tri[t_i]
			var tb: int = tri[(t_i + 1) % 3]
			if ta == v and tb == u:
				shared_edges += 1
				match_edge = p_i
				third_v = tri[(t_i + 2) % 3]

	if shared_edges != 1 or match_edge < 0 or third_v < 0:
		return []
	if poly.has(third_v):
		return []

	var out: Array[int] = []
	for i: int in range(p_len):
		out.append(poly[i])
		if i == match_edge:
			out.append(third_v)
	return out


## Removes strictly collinear middle vertices from a merged polygon loop.
static func _remove_collinear_loop_verts(
	poly: Array[int], verts: PackedVector3Array
) -> PackedInt32Array:
	var current: Array[int] = poly.duplicate()
	var changed: bool = true
	while changed and current.size() > 3:
		changed = false
		var count: int = current.size()
		for i: int in range(count):
			var prev_v: Vector3 = verts[current[(i - 1 + count) % count]]
			var curr_v: Vector3 = verts[current[i]]
			var next_v: Vector3 = verts[current[(i + 1) % count]]
			var d0: Vector3 = curr_v - prev_v
			var d1: Vector3 = next_v - curr_v
			if d0.length_squared() < 1e-10 or d1.length_squared() < 1e-10:
				current.remove_at(i)
				changed = true
				break
			if d0.normalized().dot(d1.normalized()) > 0.99995:
				current.remove_at(i)
				changed = true
				break
	return PackedInt32Array(current)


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


## Updates child node owners according to [member serialize_children].
func _sync_child_owners() -> void:
	var target_owner: Node = null
	if serialize_children:
		target_owner = owner if is_instance_valid(owner) else self
	for child: Node in get_children():
		if child.name == &"BrushMesh" or String(child.name).begins_with("BrushCol_"):
			child.owner = target_owner


## Rebuilds direct convex-only BrushCol_0..N [CollisionShape3D] children from [param mesh].
func _rebuild_convex_collisions(mesh: ArrayMesh) -> void:
	var shapes: Array[Shape3D] = []
	if is_instance_valid(mesh) and mesh.get_surface_count() > 0:
		if _is_inward_hollow_shell() or _is_zero_thickness_sheet():
			shapes = _build_per_face_slab_shapes()
		elif _is_mesh_convex():
			var hull: ConvexPolygonShape3D = mesh.create_convex_shape(true, true)
			if is_instance_valid(hull):
				shapes.append(hull)
		else:
			shapes = _decompose_convex_shapes(mesh)

	for idx: int in range(shapes.size()):
		var col_name: String = "BrushCol_%d" % idx
		var col_node: CollisionShape3D = get_node_or_null(col_name) as CollisionShape3D
		if not is_instance_valid(col_node):
			col_node = CollisionShape3D.new()
			col_node.name = StringName(col_name)
			add_child(col_node)
		col_node.shape = shapes[idx]

	var stale_idx: int = shapes.size()
	while true:
		var stale_name: String = "BrushCol_%d" % stale_idx
		var stale_node: Node = get_node_or_null(stale_name)
		if not is_instance_valid(stale_node):
			break
		remove_child(stale_node)
		if is_inside_tree():
			stale_node.queue_free()
		else:
			stale_node.free()
		stale_idx += 1


## Returns true if all vertices lie behind or on every face plane (convex polyhedron).
func _is_mesh_convex() -> bool:
	if faces.size() < 4 or vertices.size() < 4:
		return false
	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var norm: Vector3 = _compute_polygon_normal(poly)
		if norm.length_squared() < 1e-10:
			continue
		var p0: Vector3 = poly[0]
		for vert: Vector3 in vertices:
			if (vert - p0).dot(norm) > WELD_EPS:
				return false
	return true


## Returns true if the brush normals enclose an empty interior (negative signed volume).
func _is_inward_hollow_shell() -> bool:
	if faces.is_empty() or vertices.size() < 3:
		return false
	return _compute_signed_volume() < -GEOM_EPS


## Returns true if the brush is a zero-thickness open sheet (fewer than 4 faces or all coplanar).
func _is_zero_thickness_sheet() -> bool:
	if faces.is_empty() or vertices.size() < 3:
		return false
	if faces.size() < 4:
		return true
	var ref_norm: Vector3 = Vector3.ZERO
	var ref_pt: Vector3 = Vector3.ZERO
	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var norm: Vector3 = _compute_polygon_normal(poly)
		if norm.length_squared() >= 1e-10:
			ref_norm = norm
			ref_pt = poly[0]
			break
	if ref_norm.length_squared() < 1e-10:
		return true
	var coplanar_eps: float = WELD_EPS * 2.0
	for v: Vector3 in vertices:
		if absf((v - ref_pt).dot(ref_norm)) > coplanar_eps:
			return false
	return true


## Computes signed volume relative to vertex centroid (positive=outward, negative=inward).
func _compute_signed_volume() -> float:
	if vertices.is_empty() or faces.is_empty():
		return 0.0
	var centroid: Vector3 = Vector3.ZERO
	for v: Vector3 in vertices:
		centroid += v
	centroid /= float(vertices.size())

	var vol6: float = 0.0
	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var a: Vector3 = poly[0]
		var rel_a: Vector3 = a - centroid
		for i: int in range(1, poly.size() - 1):
			var b: Vector3 = poly[i]
			var c: Vector3 = poly[i + 1]
			var cross_n: Vector3 = (c - a).cross(b - a)
			vol6 += rel_a.dot(cross_n)
	return vol6 / 6.0


## Builds thin outward-extruded [ConvexPolygonShape3D] wall slabs behind each face.
func _build_per_face_slab_shapes() -> Array[Shape3D]:
	var shapes: Array[Shape3D] = []
	for f_idx: int in range(faces.size()):
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue
		var norm: Vector3 = _compute_polygon_normal(poly)
		if norm.length_squared() < 1e-10:
			continue
		var extrude_vec: Vector3 = -norm * SHELL_COLLIDER_THICKNESS
		var axes: Array[Vector3] = _compute_face_axes(norm)
		var u_axis: Vector3 = axes[0]
		var v_axis: Vector3 = axes[1]
		var poly_2d: PackedVector2Array = PackedVector2Array()
		for pt: Vector3 in poly:
			poly_2d.append(Vector2(pt.dot(u_axis), pt.dot(v_axis)))

		if poly.size() == 3 or _is_polygon_convex_2d(poly_2d):
			var slab_pts: PackedVector3Array = PackedVector3Array()
			for pt: Vector3 in poly:
				slab_pts.append(pt)
				slab_pts.append(pt + extrude_vec)
			var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
			hull.points = slab_pts
			shapes.append(hull)
		else:
			var tri_indices: PackedInt32Array = Geometry2D.triangulate_polygon(poly_2d)
			var tri_count: int = int(tri_indices.size() / 3.0)
			for t_i: int in range(tri_count):
				var p0: Vector3 = poly[tri_indices[t_i * 3]]
				var p1: Vector3 = poly[tri_indices[t_i * 3 + 1]]
				var p2: Vector3 = poly[tri_indices[t_i * 3 + 2]]
				if (p2 - p0).cross(p1 - p0).length_squared() < 1e-10:
					continue
				var tri_slab: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
				tri_slab.points = PackedVector3Array(
					[
						p0,
						p1,
						p2,
						p0 + extrude_vec,
						p1 + extrude_vec,
						p2 + extrude_vec,
					]
				)
				shapes.append(tri_slab)
	return shapes


## Resolves deduplicated valid face indices, defaulting to all faces when empty.
func _resolve_target_face_indices(face_indices: PackedInt32Array) -> Array[int]:
	var targets: Array[int] = []
	var face_count: int = faces.size()
	if face_indices.is_empty():
		for i: int in range(face_count):
			targets.append(i)
		return targets
	var seen: Dictionary[int, bool] = {}
	for f_idx: int in face_indices:
		if f_idx >= 0 and f_idx < face_count and not seen.has(f_idx):
			seen[f_idx] = true
			targets.append(f_idx)
	return targets


## Returns a reversed copy of [param indices].
func _reverse_int_array(indices: PackedInt32Array) -> PackedInt32Array:
	var rev: PackedInt32Array = PackedInt32Array()
	rev.resize(indices.size())
	var last: int = indices.size() - 1
	for i: int in range(indices.size()):
		rev[i] = indices[last - i]
	return rev


## Decomposes a concave [ArrayMesh] into compound [ConvexPolygonShape3D] shapes via BSP + VHACD.
func _decompose_convex_shapes(mesh: ArrayMesh) -> Array[Shape3D]:
	var bsp_shapes: Array[Shape3D] = []
	_collect_bsp_convex_shapes(vertices, faces, 0, bsp_shapes)
	if bsp_shapes.size() > 1:
		return bsp_shapes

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


## Recursively splits concave polyhedra along reflex face planes into exact convex hulls.
func _collect_bsp_convex_shapes(
	part_verts: PackedVector3Array,
	part_faces: Array[Dictionary],
	depth: int,
	out_shapes: Array[Shape3D],
) -> void:
	if out_shapes.size() >= 16 or part_verts.size() < 4 or part_faces.size() < 4:
		return
	var split_plane: Plane = _find_reflex_split_plane(part_verts, part_faces)
	if split_plane.normal.length_squared() < 0.5 or depth >= 6:
		var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		hull.points = part_verts
		out_shapes.append(hull)
		return

	var front_half: Dictionary = _clip_raw_part(part_verts, part_faces, split_plane, true)
	var back_half: Dictionary = _clip_raw_part(part_verts, part_faces, split_plane, false)
	var raw_f_ok: Variant = front_half.get("ok", false)
	var raw_b_ok: Variant = back_half.get("ok", false)
	var f_ok: bool = raw_f_ok if raw_f_ok is bool else false
	var b_ok: bool = raw_b_ok if raw_b_ok is bool else false

	if not f_ok or not b_ok:
		var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		hull.points = part_verts
		out_shapes.append(hull)
		return

	var f_verts: PackedVector3Array = (
		front_half.get("vertices", PackedVector3Array()) as PackedVector3Array
	)
	var f_faces: Array[Dictionary] = _to_typed_faces(front_half.get("faces", []))
	var b_verts: PackedVector3Array = (
		back_half.get("vertices", PackedVector3Array()) as PackedVector3Array
	)
	var b_faces: Array[Dictionary] = _to_typed_faces(back_half.get("faces", []))
	_collect_bsp_convex_shapes(f_verts, f_faces, depth + 1, out_shapes)
	_collect_bsp_convex_shapes(b_verts, b_faces, depth + 1, out_shapes)


## Finds the first face plane with vertices strictly in front (indicating concavity).
func _find_reflex_split_plane(
	part_verts: PackedVector3Array,
	part_faces: Array[Dictionary],
) -> Plane:
	for f_dict: Dictionary in part_faces:
		var poly: PackedVector3Array = _polygon_from_raw(part_verts, f_dict)
		if poly.size() < 3:
			continue
		var norm: Vector3 = _compute_polygon_normal(poly)
		if norm.length_squared() < 1e-10:
			continue
		var p0: Vector3 = poly[0]
		var has_front: bool = false
		var has_back: bool = false
		for v: Vector3 in part_verts:
			var signed_d: float = (v - p0).dot(norm)
			if signed_d > WELD_EPS * 2.0:
				has_front = true
			elif signed_d < -WELD_EPS * 2.0:
				has_back = true
			if has_front and has_back:
				return Plane(norm, norm.dot(p0))
	return Plane(Vector3.ZERO, 0.0)


## Extracts polygon vertices from [param part_verts] and [param f_dict].
func _polygon_from_raw(part_verts: PackedVector3Array, f_dict: Dictionary) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var v_count: int = part_verts.size()
	for v_idx: int in _get_face_indices(f_dict):
		if v_idx >= 0 and v_idx < v_count:
			out.append(part_verts[v_idx])
	return out


## Clips a raw (vertices, faces) part to one side of [param plane] without mutating self.
func _clip_raw_part(
	part_verts: PackedVector3Array,
	part_faces: Array[Dictionary],
	plane: Plane,
	keep_front: bool,
) -> Dictionary:
	var saved_v: PackedVector3Array = vertices
	var saved_f: Array[Dictionary] = faces
	vertices = part_verts
	faces = part_faces
	var res: Dictionary = _build_clipped_half(plane, keep_front)
	vertices = saved_v
	faces = saved_f
	return res


## Converts an untyped Variant face list into Array[Dictionary].
func _to_typed_faces(raw_list: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw_list is Array:
		for item: Variant in raw_list as Array:
			if item is Dictionary:
				out.append(item as Dictionary)
	return out


## Triangulates a single n-gon face dictionary into [param st] with planar UVs.
func _emit_face_triangles(st: SurfaceTool, f_dict: Dictionary) -> bool:
	var indices: PackedInt32Array = _get_face_indices(f_dict)
	if indices.size() < 3:
		return false
	var poly: PackedVector3Array = PackedVector3Array()
	var v_count: int = vertices.size()
	for v_idx: int in indices:
		if v_idx >= 0 and v_idx < v_count:
			poly.append(vertices[v_idx])
	if poly.size() < 3:
		return false

	var norm: Vector3 = _compute_polygon_normal(poly)
	if norm.length_squared() < 1e-10:
		return false

	var uv_scale: Vector2 = _get_vec2(f_dict, "uv_scale", Vector2.ONE)
	var uv_offset: Vector2 = _get_vec2(f_dict, "uv_offset", Vector2.ZERO)
	var uv_rot: float = _get_float(f_dict, "uv_rotation", 0.0)
	var axes: Array[Vector3] = _compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]

	if poly.size() == 3:
		return _add_oriented_triangle(
			st, poly[0], poly[1], poly[2], norm, u_axis, v_axis, uv_scale, uv_offset, uv_rot
		)

	var poly_2d: PackedVector2Array = PackedVector2Array()
	for pt: Vector3 in poly:
		poly_2d.append(Vector2(pt.dot(u_axis), pt.dot(v_axis)))

	var emitted: bool = false
	if _is_polygon_convex_2d(poly_2d):
		for i: int in range(1, poly.size() - 1):
			if _add_oriented_triangle(
				st,
				poly[0],
				poly[i],
				poly[i + 1],
				norm,
				u_axis,
				v_axis,
				uv_scale,
				uv_offset,
				uv_rot,
			):
				emitted = true
		return emitted

	var tri_indices: PackedInt32Array = Geometry2D.triangulate_polygon(poly_2d)
	if tri_indices.is_empty():
		for i: int in range(1, poly.size() - 1):
			if _add_oriented_triangle(
				st,
				poly[0],
				poly[i],
				poly[i + 1],
				norm,
				u_axis,
				v_axis,
				uv_scale,
				uv_offset,
				uv_rot,
			):
				emitted = true
		return emitted

	var tri_count: int = int(tri_indices.size() / 3.0)
	for t_i: int in range(tri_count):
		var a: Vector3 = poly[tri_indices[t_i * 3]]
		var b: Vector3 = poly[tri_indices[t_i * 3 + 1]]
		var c: Vector3 = poly[tri_indices[t_i * 3 + 2]]
		if _add_oriented_triangle(st, a, b, c, norm, u_axis, v_axis, uv_scale, uv_offset, uv_rot):
			emitted = true
	return emitted


## Emits one oriented triangle into [param st] with planar UV transform.
func _add_oriented_triangle(
	st: SurfaceTool,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	expected_normal: Vector3,
	u_axis: Vector3,
	v_axis: Vector3,
	uv_scale: Vector2,
	uv_offset: Vector2,
	uv_rot: float,
) -> bool:
	var cross_n: Vector3 = (v2 - v0).cross(v1 - v0)
	if cross_n.length_squared() < 1e-10:
		return false
	var norm: Vector3 = cross_n.normalized()
	var p0: Vector3 = v0
	var p1: Vector3 = v1
	var p2: Vector3 = v2
	if norm.dot(expected_normal) < 0.0:
		p1 = v2
		p2 = v1
		norm = -norm

	for pt: Vector3 in [p0, p1, p2]:
		var uv: Vector2 = Vector2(pt.dot(u_axis), pt.dot(v_axis))
		if absf(uv_rot) > 1e-6:
			uv = uv.rotated(uv_rot)
		uv = uv * uv_scale + uv_offset
		st.set_normal(norm)
		st.set_uv(uv)
		st.add_vertex(pt)
	return true


## Computes Godot CW-winding outward polygon normal via Newell's method.
func _compute_polygon_normal(poly: PackedVector3Array) -> Vector3:
	var n: Vector3 = Vector3.ZERO
	var count: int = poly.size()
	for i: int in range(count):
		var curr: Vector3 = poly[i]
		var nxt: Vector3 = poly[(i + 1) % count]
		n.x += (nxt.y - curr.y) * (curr.z + nxt.z)
		n.y += (nxt.z - curr.z) * (curr.x + nxt.x)
		n.z += (nxt.x - curr.x) * (curr.y + nxt.y)
	var len_sq: float = n.length_squared()
	if len_sq < 1e-12:
		return Vector3.ZERO
	return n / sqrt(len_sq)


## Returns orthonormal planar tangent axes [u_axis, v_axis] for a face with [param norm].
func _compute_face_axes(norm: Vector3) -> Array[Vector3]:
	var u_axis: Vector3 = Vector3.RIGHT
	var v_axis: Vector3 = Vector3.BACK
	if absf(norm.y) <= 0.9:
		u_axis = Vector3.UP.cross(norm).normalized()
		v_axis = u_axis.cross(norm).normalized()
	else:
		u_axis = Vector3.RIGHT
		v_axis = norm.cross(u_axis).normalized()
	return [u_axis, v_axis]


## Returns true if a 2D polygon loop is strictly convex with consistent turn sign.
func _is_polygon_convex_2d(pts: PackedVector2Array) -> bool:
	var count: int = pts.size()
	if count < 4:
		return true
	var sign_val: float = 0.0
	for i: int in range(count):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % count]
		var c: Vector2 = pts[(i + 2) % count]
		var cross_z: float = (b - a).cross(c - b)
		if absf(cross_z) < 1e-6:
			continue
		if sign_val == 0.0:
			sign_val = cross_z
		elif sign_val * cross_z < 0.0:
			return false
	return true


## Returns true if 3D point [param pt] lies inside [param poly] on plane [param norm].
func _point_in_polygon_3d(pt: Vector3, poly: PackedVector3Array, norm: Vector3) -> bool:
	var axes: Array[Vector3] = _compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]
	var pt_2d: Vector2 = Vector2(pt.dot(u_axis), pt.dot(v_axis))
	var poly_2d: PackedVector2Array = PackedVector2Array()
	for v3: Vector3 in poly:
		poly_2d.append(Vector2(v3.dot(u_axis), v3.dot(v_axis)))
	return _point_in_polygon_2d(pt_2d, poly_2d)


## Returns true if 2D point [param pt] is inside [param poly] or within boundary epsilon.
func _point_in_polygon_2d(pt: Vector2, poly: PackedVector2Array) -> bool:
	if Geometry2D.is_point_in_polygon(pt, poly):
		return true
	var count: int = poly.size()
	for i: int in range(count):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % count]
		var seg: Vector2 = b - a
		var seg_len_sq: float = seg.length_squared()
		if seg_len_sq < 1e-10:
			continue
		var proj: float = clampf((pt - a).dot(seg) / seg_len_sq, 0.0, 1.0)
		if a.lerp(b, proj).distance_to(pt) <= GEOM_EPS:
			return true
	return false


## Finds or adds a welded vertex at [param pos] and returns its index.
func _find_or_add_vertex(pos: Vector3) -> int:
	var eps_sq: float = WELD_EPS * WELD_EPS
	for idx: int in range(vertices.size()):
		if vertices[idx].distance_squared_to(pos) <= eps_sq:
			return idx
	var new_idx: int = vertices.size()
	vertices.append(pos)
	return new_idx


## Finds an existing vertex or splits an edge of [param face_idx] if [param pos] lies on it.
func _find_or_insert_face_vertex(pos: Vector3, face_idx: int) -> int:
	var eps_sq: float = WELD_EPS * WELD_EPS
	for idx: int in range(vertices.size()):
		if vertices[idx].distance_squared_to(pos) <= eps_sq:
			return idx
	var indices: PackedInt32Array = _get_face_indices(faces[face_idx])
	var count: int = indices.size()
	for i: int in range(count):
		var v0: int = indices[i]
		var v1: int = indices[(i + 1) % count]
		var p0: Vector3 = vertices[v0]
		var p1: Vector3 = vertices[v1]
		var seg: Vector3 = p1 - p0
		var seg_len_sq: float = seg.length_squared()
		if seg_len_sq < 1e-8:
			continue
		var t_val: float = (pos - p0).dot(seg) / seg_len_sq
		if t_val > 0.005 and t_val < 0.995:
			var proj: Vector3 = p0 + seg * t_val
			if proj.distance_to(pos) <= WELD_EPS * 2.0:
				return _insert_vertex_on_edge_no_rebuild(v0, v1, proj)
	var new_idx: int = vertices.size()
	vertices.append(pos)
	return new_idx


## Inserts [param pos] onto edge ([param v0], [param v1]) in all faces without rebuilding.
func _insert_vertex_on_edge_no_rebuild(v0: int, v1: int, pos: Vector3) -> int:
	var new_idx: int = vertices.size()
	vertices.append(pos)
	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var indices: PackedInt32Array = _get_face_indices(f_dict)
		var updated: PackedInt32Array = PackedInt32Array()
		var count: int = indices.size()
		var modified: bool = false
		for i: int in range(count):
			var a: int = indices[i]
			var b: int = indices[(i + 1) % count]
			updated.append(a)
			if (a == v0 and b == v1) or (a == v1 and b == v0):
				updated.append(new_idx)
				modified = true
		if modified:
			f_dict["indices"] = updated
			faces[f_idx] = f_dict
	return new_idx


## Reverses [param indices] if their polygon normal opposes [param target_norm].
func _orient_indices_to_normal(indices: PackedInt32Array, target_norm: Vector3) -> PackedInt32Array:
	var poly: PackedVector3Array = PackedVector3Array()
	for v_idx: int in indices:
		poly.append(vertices[v_idx])
	var norm: Vector3 = _compute_polygon_normal(poly)
	if norm.dot(target_norm) >= 0.0:
		return indices
	var rev: PackedInt32Array = PackedInt32Array()
	for i: int in range(indices.size() - 1, -1, -1):
		rev.append(indices[i])
	return rev


## Splits an outer face loop around a 4-corner inner loop into non-overlapping ring quads/ngons.
func _split_outer_ring(
	outer: PackedInt32Array,
	inner: PackedInt32Array,
	norm: Vector3,
) -> Array[PackedInt32Array]:
	var out_polys: Array[PackedInt32Array] = []
	var n_out: int = outer.size()
	var n_in: int = inner.size()
	if n_out < 3 or n_in < 3:
		return out_polys

	var anchors: Array[int] = []
	var best_start: int = 0
	var best_dist: float = INF
	for i: int in range(n_out):
		var d: float = vertices[outer[i]].distance_squared_to(vertices[inner[0]])
		if d < best_dist:
			best_dist = d
			best_start = i
	anchors.append(best_start)

	var prev_offset: int = 0
	for k: int in range(1, n_in):
		var best_off: int = prev_offset
		var best_d: float = INF
		for off: int in range(prev_offset, n_out):
			var idx: int = (best_start + off) % n_out
			var d: float = vertices[outer[idx]].distance_squared_to(vertices[inner[k]])
			if d < best_d:
				best_d = d
				best_off = off
		anchors.append((best_start + best_off) % n_out)
		prev_offset = best_off

	for k: int in range(n_in):
		var a0: int = anchors[k]
		var a1: int = anchors[(k + 1) % n_in]
		var ring: PackedInt32Array = PackedInt32Array()
		var cur: int = a0
		var safety: int = 0
		ring.append(outer[cur])
		while cur != a1 and safety <= n_out:
			cur = (cur + 1) % n_out
			ring.append(outer[cur])
			safety += 1
		var q_next: int = inner[(k + 1) % n_in]
		var q_curr: int = inner[k]
		if ring[ring.size() - 1] != q_next:
			ring.append(q_next)
		if q_curr != ring[0] and q_curr != q_next:
			ring.append(q_curr)
		var unique_ring: PackedInt32Array = _dedup_consecutive(ring)
		if _has_unique_indices(unique_ring) >= 3 and _polygon_area_3d(unique_ring, norm) > 1e-5:
			out_polys.append(unique_ring)
	return out_polys


## Removes consecutive duplicate vertex indices from a loop.
func _dedup_consecutive(loop: PackedInt32Array) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for v_idx: int in loop:
		if out.is_empty() or out[out.size() - 1] != v_idx:
			out.append(v_idx)
	if out.size() > 1 and out[0] == out[out.size() - 1]:
		out.remove_at(out.size() - 1)
	return out


## Returns the count of distinct vertex indices in [param loop].
func _has_unique_indices(loop: PackedInt32Array) -> int:
	var seen: Dictionary[int, bool] = {}
	for v_idx: int in loop:
		seen[v_idx] = true
	return seen.size()


## Computes the signed 2D area of [param loop] projected onto plane [param norm].
func _polygon_area_3d(loop: PackedInt32Array, norm: Vector3) -> float:
	if loop.size() < 3:
		return 0.0
	var axes: Array[Vector3] = _compute_face_axes(norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]
	var area2: float = 0.0
	var count: int = loop.size()
	for i: int in range(count):
		var a3: Vector3 = vertices[loop[i]]
		var b3: Vector3 = vertices[loop[(i + 1) % count]]
		var a2: Vector2 = Vector2(a3.dot(u_axis), a3.dot(v_axis))
		var b2: Vector2 = Vector2(b3.dot(u_axis), b3.dot(v_axis))
		area2 += a2.x * b2.y - b2.x * a2.y
	return absf(area2) * 0.5


## Searches for an opposite parallel face hit when pushing [param face_idx] inward.
func _find_opposite_flush_target(
	face_idx: int,
	norm: Vector3,
	center: Vector3,
	distance: float,
) -> Dictionary:
	var best_idx: int = -1
	var best_d: float = -INF
	for j: int in range(faces.size()):
		if j == face_idx:
			continue
		var opp_poly: PackedVector3Array = get_face_polygon(j)
		if opp_poly.size() < 3:
			continue
		var opp_norm: Vector3 = _compute_polygon_normal(opp_poly)
		if opp_norm.dot(norm) > -0.99:
			continue
		var opp_d: float = (opp_poly[0] - center).dot(norm)
		if opp_d > 0.001:
			continue
		if distance > opp_d + FLUSH_DISSOLVE_EPS:
			continue
		var projected_center: Vector3 = center + norm * opp_d
		if _point_in_polygon_3d(projected_center, opp_poly, opp_norm):
			if opp_d > best_d:
				best_d = opp_d
				best_idx = j
	if best_idx < 0:
		return {"found": false, "opp_idx": -1, "opp_d": 0.0}
	return {"found": true, "opp_idx": best_idx, "opp_d": best_d}


## Dissolves pushed face [param face_idx] into [param opp_idx], punching an open tunnel.
func _dissolve_through_extrude(
	face_idx: int,
	opp_idx: int,
	norm: Vector3,
	opp_d: float,
) -> void:
	var orig_dict: Dictionary = faces[face_idx]
	var orig_idx: PackedInt32Array = _get_face_indices(orig_dict)
	var opp_dict: Dictionary = faces[opp_idx]
	var opp_norm: Vector3 = get_face_normal(opp_idx)
	var opp_center: Vector3 = get_face_center(opp_idx)

	var hole_idx: PackedInt32Array = PackedInt32Array()
	for v_idx: int in orig_idx:
		var pt_on_opp: Vector3 = vertices[v_idx] + norm * opp_d
		hole_idx.append(_find_or_insert_face_vertex(pt_on_opp, opp_idx))

	var hole_oriented_for_opp: PackedInt32Array = _orient_indices_to_normal(hole_idx, opp_norm)
	var opp_ring: Array[PackedInt32Array] = _split_outer_ring(
		_get_face_indices(faces[opp_idx]), hole_oriented_for_opp, opp_norm
	)

	var orig_area: float = _polygon_area_3d(orig_idx, norm)
	var opp_area: float = _polygon_area_3d(_get_face_indices(faces[opp_idx]), opp_norm)
	var fully_covers_opp: bool = (
		orig_area >= opp_area - 1e-4
		and (get_face_center(face_idx) + norm * opp_d).distance_to(opp_center) < FLUSH_DISSOLVE_EPS
	)

	var hi_idx: int = maxi(face_idx, opp_idx)
	var lo_idx: int = mini(face_idx, opp_idx)
	faces.remove_at(hi_idx)
	faces.remove_at(lo_idx)

	if not fully_covers_opp:
		for ring_poly: PackedInt32Array in opp_ring:
			faces.append(_clone_face_with_indices(opp_dict, ring_poly))

	var count: int = orig_idx.size()
	for i: int in range(count):
		var next_i: int = (i + 1) % count
		var side_poly: PackedInt32Array = PackedInt32Array(
			[orig_idx[i], orig_idx[next_i], hole_idx[next_i], hole_idx[i]]
		)
		if _has_unique_indices(side_poly) < 3:
			continue
		var side_norm: Vector3 = _compute_polygon_normal(
			PackedVector3Array(
				[
					vertices[side_poly[0]],
					vertices[side_poly[1]],
					vertices[side_poly[2]],
					vertices[side_poly[3]],
				]
			)
		)
		if side_norm.length_squared() < 1e-10:
			continue
		var side_mid: Vector3 = (
			(
				vertices[side_poly[0]]
				+ vertices[side_poly[1]]
				+ vertices[side_poly[2]]
				+ vertices[side_poly[3]]
			)
			* 0.25
		)
		if _dissolve_overlapping_boundary_face(side_mid, side_norm, side_poly):
			continue
		faces.append(_clone_face_with_indices(orig_dict, side_poly))

	_prune_unused_vertices()


## Checks if a tunnel side quad overlaps an opposite exterior boundary face (e.g. floor).
func _dissolve_overlapping_boundary_face(
	side_mid: Vector3,
	side_norm: Vector3,
	side_poly: PackedInt32Array,
) -> bool:
	for f_idx: int in range(faces.size()):
		var f_poly: PackedVector3Array = get_face_polygon(f_idx)
		if f_poly.size() < 3:
			continue
		var f_norm: Vector3 = _compute_polygon_normal(f_poly)
		if f_norm.dot(side_norm) > -0.99:
			continue
		if absf((side_mid - f_poly[0]).dot(f_norm)) > FLUSH_DISSOLVE_EPS:
			continue
		if not _point_in_polygon_3d(side_mid, f_poly, f_norm):
			continue
		var f_dict: Dictionary = faces[f_idx]
		var hole_oriented: PackedInt32Array = _orient_indices_to_normal(side_poly, f_norm)
		var ring_polys: Array[PackedInt32Array] = _split_outer_ring(
			_get_face_indices(f_dict), hole_oriented, f_norm
		)
		faces.remove_at(f_idx)
		for ring_poly: PackedInt32Array in ring_polys:
			faces.append(_clone_face_with_indices(f_dict, ring_poly))
		return true
	return false


## Clips all faces to one side of [param plane] and builds the planar cap face(s).
func _build_clipped_half(plane: Plane, keep_front: bool) -> Dictionary:
	var new_verts: PackedVector3Array = PackedVector3Array()
	var new_faces: Array[Dictionary] = []
	var cap_segments: Array[Array] = []

	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var poly: PackedVector3Array = get_face_polygon(f_idx)
		if poly.size() < 3:
			continue

		var has_kept: bool = false
		var has_culled: bool = false
		for pt: Vector3 in poly:
			var dist: float = plane.distance_to(pt)
			var signed_d: float = dist if keep_front else -dist
			if signed_d > WELD_EPS:
				has_kept = true
			elif signed_d < -WELD_EPS:
				has_culled = true

		var clipped: PackedVector3Array = _clip_polygon_to_halfspace(poly, plane, keep_front)
		if clipped.size() >= 3:
			var poly_indices: PackedInt32Array = PackedInt32Array()
			for pt: Vector3 in clipped:
				poly_indices.append(_weld_linear_vertex(pt, new_verts))
			poly_indices = _dedup_consecutive(poly_indices)
			if _has_unique_indices(poly_indices) >= 3:
				new_faces.append(_clone_face_with_indices(f_dict, poly_indices))

		if has_kept and has_culled and clipped.size() >= 2:
			for i: int in range(clipped.size()):
				var a: Vector3 = clipped[i]
				var b: Vector3 = clipped[(i + 1) % clipped.size()]
				if (
					absf(plane.distance_to(a)) <= WELD_EPS
					and absf(plane.distance_to(b)) <= WELD_EPS
				):
					if a.distance_squared_to(b) > WELD_EPS * WELD_EPS:
						cap_segments.append([b, a])

	if new_faces.is_empty():
		return {"ok": false}

	var cap_normal: Vector3 = -plane.normal if keep_front else plane.normal
	var cap_loops: Array[PackedVector3Array] = _chain_cap_segments(cap_segments)
	for loop_pts: PackedVector3Array in cap_loops:
		if loop_pts.size() < 3:
			continue
		var cap_indices: PackedInt32Array = PackedInt32Array()
		for pt: Vector3 in loop_pts:
			cap_indices.append(_weld_linear_vertex(pt, new_verts))
		cap_indices = _dedup_consecutive(cap_indices)
		if _has_unique_indices(cap_indices) >= 3:
			var poly_norm: Vector3 = _compute_polygon_normal(loop_pts)
			if poly_norm.dot(cap_normal) < 0.0:
				var rev: PackedInt32Array = PackedInt32Array()
				for k: int in range(cap_indices.size() - 1, -1, -1):
					rev.append(cap_indices[k])
				cap_indices = rev
			new_faces.append(make_face(cap_indices, brush_material))

	return {"ok": true, "vertices": new_verts, "faces": new_faces}


## Clips 3D polygon [param poly] against half-space defined by [param plane] and [param keep_front].
func _clip_polygon_to_halfspace(
	poly: PackedVector3Array,
	plane: Plane,
	keep_front: bool,
) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var count: int = poly.size()
	for i: int in range(count):
		var a: Vector3 = poly[i]
		var b: Vector3 = poly[(i + 1) % count]
		var da: float = plane.distance_to(a)
		var db: float = plane.distance_to(b)
		if not keep_front:
			da = -da
			db = -db
		var a_in: bool = da >= -GEOM_EPS
		var b_in: bool = db >= -GEOM_EPS
		if a_in:
			out.append(a)
			if not b_in:
				var denom: float = da - db
				if absf(denom) > 1e-8:
					out.append(a.lerp(b, clampf(da / denom, 0.0, 1.0)))
		elif b_in:
			var denom: float = da - db
			if absf(denom) > 1e-8:
				out.append(a.lerp(b, clampf(da / denom, 0.0, 1.0)))
	return out


## Chains unordered directed cap plane segments into closed polygon loops.
func _chain_cap_segments(segments: Array[Array]) -> Array[PackedVector3Array]:
	var loops: Array[PackedVector3Array] = []
	var used: Array[bool] = []
	used.resize(segments.size())
	used.fill(false)

	for start_i: int in range(segments.size()):
		if used[start_i]:
			continue
		used[start_i] = true
		var seg0: Array = segments[start_i]
		var start_pt: Vector3 = seg0[0] as Vector3
		var curr_pt: Vector3 = seg0[1] as Vector3
		var loop_pts: PackedVector3Array = PackedVector3Array([start_pt, curr_pt])

		var closed: bool = false
		for _step: int in range(segments.size()):
			if curr_pt.distance_to(start_pt) <= WELD_EPS * 2.0 and loop_pts.size() >= 3:
				closed = true
				break
			var next_i: int = -1
			var best_d: float = WELD_EPS * 4.0
			for cand_i: int in range(segments.size()):
				if used[cand_i]:
					continue
				var cand_seg: Array = segments[cand_i]
				var cand_a: Vector3 = cand_seg[0] as Vector3
				var d: float = curr_pt.distance_to(cand_a)
				if d < best_d:
					best_d = d
					next_i = cand_i
			if next_i < 0:
				break
			used[next_i] = true
			var next_seg: Array = segments[next_i]
			curr_pt = next_seg[1] as Vector3
			if curr_pt.distance_to(start_pt) <= WELD_EPS * 2.0:
				closed = true
				break
			loop_pts.append(curr_pt)

		if closed and loop_pts.size() >= 3:
			loops.append(loop_pts)
	return loops


## Welds [param pt] into [param verts] within [constant WELD_EPS] linearly.
func _weld_linear_vertex(pt: Vector3, verts: PackedVector3Array) -> int:
	var eps_sq: float = WELD_EPS * WELD_EPS
	for i: int in range(verts.size()):
		if verts[i].distance_squared_to(pt) <= eps_sq:
			return i
	var idx: int = verts.size()
	verts.append(pt)
	return idx


## Applies clipped vertices and faces from [param clip_data] and rebuilds mesh.
func _apply_clip_data(clip_data: Dictionary) -> void:
	var raw_v: Variant = clip_data.get("vertices", PackedVector3Array())
	var raw_f: Variant = clip_data.get("faces", [])
	vertices = raw_v if raw_v is PackedVector3Array else PackedVector3Array()
	var typed_faces: Array[Dictionary] = []
	if raw_f is Array:
		for item: Variant in raw_f as Array:
			if item is Dictionary:
				typed_faces.append(item as Dictionary)
	faces = typed_faces
	rebuild_mesh()


## Removes unreferenced vertices and remaps face indices cleanly.
func _prune_unused_vertices() -> void:
	var used: Array[bool] = []
	used.resize(vertices.size())
	used.fill(false)
	for f_dict: Dictionary in faces:
		for v_idx: int in _get_face_indices(f_dict):
			if v_idx >= 0 and v_idx < vertices.size():
				used[v_idx] = true

	var remap: PackedInt32Array = PackedInt32Array()
	remap.resize(vertices.size())
	remap.fill(-1)
	var compacted: PackedVector3Array = PackedVector3Array()
	for i: int in range(vertices.size()):
		if used[i]:
			remap[i] = compacted.size()
			compacted.append(vertices[i])

	vertices = compacted
	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var old_idx: PackedInt32Array = _get_face_indices(f_dict)
		var new_idx: PackedInt32Array = PackedInt32Array()
		for v_idx: int in old_idx:
			if v_idx >= 0 and v_idx < remap.size() and remap[v_idx] >= 0:
				new_idx.append(remap[v_idx])
		f_dict["indices"] = new_idx
		faces[f_idx] = f_dict


## Returns true if face [param indices] contains the directed edge ([param a], [param b]).
func _face_contains_directed_edge(indices: PackedInt32Array, a: int, b: int) -> bool:
	var count: int = indices.size()
	for i: int in range(count):
		if indices[i] == a and indices[(i + 1) % count] == b:
			return true
	return false


## Duplicates a face dictionary while replacing its vertex index array.
func _clone_face_with_indices(src: Dictionary, new_indices: PackedInt32Array) -> Dictionary:
	return {
		"indices": new_indices,
		"material": _get_face_material(src, null),
		"uv_scale": _get_vec2(src, "uv_scale", Vector2.ONE),
		"uv_offset": _get_vec2(src, "uv_offset", Vector2.ZERO),
		"uv_rotation": _get_float(src, "uv_rotation", 0.0),
	}


## Safely reads vertex indices from a face dictionary.
static func _get_face_indices(f_dict: Dictionary) -> PackedInt32Array:
	var raw: Variant = f_dict.get("indices", PackedInt32Array())
	if raw is PackedInt32Array:
		return raw
	return PackedInt32Array()


## Safely reads a material from a face dictionary with [param fallback].
func _get_face_material(f_dict: Dictionary, fallback: Material) -> Material:
	var raw: Variant = f_dict.get("material", null)
	if raw is Material and is_instance_valid(raw as Material):
		return raw as Material
	return fallback


## Safely reads a Vector2 field from a face dictionary.
func _get_vec2(dict: Dictionary, key: String, fallback: Vector2) -> Vector2:
	var raw: Variant = dict.get(key, fallback)
	if raw is Vector2:
		return raw
	return fallback


## Safely reads a float field from a face dictionary.
func _get_float(dict: Dictionary, key: String, fallback: float) -> float:
	var raw: Variant = dict.get(key, fallback)
	if raw is float:
		return raw
	if raw is int:
		return float(raw)
	return fallback
