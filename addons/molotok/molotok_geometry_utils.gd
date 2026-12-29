@tool
class_name MolotokGeometryUtils
extends RefCounted
## Shared geometry, collider, triangle-orientation, and dictionary helpers for Molotok.


## Runs VHACD convex decomposition via a temporary [MeshInstance3D] and returns convex shapes.
static func decompose_convex_shapes_vhacd(mesh: ArrayMesh) -> Array[Shape3D]:
	var shapes: Array[Shape3D] = []
	if not is_instance_valid(mesh):
		return shapes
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


## Removes excess numbered collider children starting at [param start_idx] with tree-safe freeing.
static func prune_stale_colliders(parent: Node, prefix: String, start_idx: int) -> void:
	if not is_instance_valid(parent):
		return
	var stale_idx: int = start_idx
	while true:
		var stale_name: String = "%s%d" % [prefix, stale_idx]
		var stale_node: Node = parent.get_node_or_null(stale_name)
		if not is_instance_valid(stale_node):
			break
		parent.remove_child(stale_node)
		if parent.is_inside_tree():
			stale_node.queue_free()
		else:
			stale_node.free()
		stale_idx += 1


## Checks triangle degeneracy and orients winding to [param expected_normal].
## Returns an empty [PackedVector3Array] if degenerate, or [p0, p1, p2, normal] otherwise.
static func orient_triangle(
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	expected_normal: Vector3,
) -> PackedVector3Array:
	var cross_n: Vector3 = (v2 - v0).cross(v1 - v0)
	if cross_n.length_squared() < 1e-10:
		return PackedVector3Array()
	var norm: Vector3 = cross_n.normalized()
	var p0: Vector3 = v0
	var p1: Vector3 = v1
	var p2: Vector3 = v2
	if norm.dot(expected_normal) < 0.0:
		p1 = v2
		p2 = v1
		norm = -norm
	return PackedVector3Array([p0, p1, p2, norm])


## Safely reads a float field from [param dict] without Variant cast warnings.
static func get_float(dict: Dictionary, key: String, fallback: float) -> float:
	var raw: Variant = dict.get(key, fallback)
	if raw is float:
		return raw
	if raw is int:
		return float(raw)
	return fallback


## Safely reads an int field from [param dict] without Variant cast warnings.
static func get_int(dict: Dictionary, key: String, fallback: int) -> int:
	var raw: Variant = dict.get(key, fallback)
	if raw is int:
		return raw
	if raw is float:
		return int(raw)
	return fallback


## Safely reads a Vector2 field from [param dict] without Variant cast warnings.
static func get_vec2(dict: Dictionary, key: String, fallback: Vector2) -> Vector2:
	var raw: Variant = dict.get(key, fallback)
	if raw is Vector2:
		return raw
	return fallback


## Safely reads a String field from [param dict] without Variant cast warnings.
static func get_str(dict: Dictionary, key: String, fallback: String = "") -> String:
	var raw: Variant = dict.get(key, fallback)
	if raw is String:
		return raw
	return fallback


## Safely reads a bool field from [param dict] without Variant cast warnings.
static func get_bool(dict: Dictionary, key: String, fallback: bool = false) -> bool:
	var raw: Variant = dict.get(key, fallback)
	if raw is bool:
		return raw
	return fallback


## Welds [param pos] into [param verts] within [param eps] using a 3D spatial hash grid.
static func weld_spatial_vertex(
	pos: Vector3,
	verts: PackedVector3Array,
	grid: Dictionary[Vector3i, Array],
	eps: float,
) -> int:
	var cell: Vector3i = Vector3i(
		roundi(pos.x / eps),
		roundi(pos.y / eps),
		roundi(pos.z / eps),
	)
	var eps_sq: float = eps * eps
	for dx: int in range(-1, 2):
		for dy: int in range(-1, 2):
			for dz: int in range(-1, 2):
				var key: Vector3i = cell + Vector3i(dx, dy, dz)
				if not grid.has(key):
					continue
				var bucket: Array = grid[key]
				for raw_idx: Variant in bucket:
					if raw_idx is int:
						var vi: int = raw_idx
						if verts[vi].distance_squared_to(pos) <= eps_sq:
							return vi
	var new_idx: int = verts.size()
	verts.append(pos)
	if not grid.has(cell):
		grid[cell] = []
	(grid[cell] as Array).append(new_idx)
	return new_idx


## Removes unreferenced vertices and remaps all face indices into a compact vertex array.
## When [param drop_degenerate] is true, remapped faces with fewer than 3 indices are omitted.
## Optional [param soft_edges] are remapped, canonicalized, deduplicated, and filtered to valid
## edges present in the remapped faces.
static func prune_unused_vertices(
	verts: PackedVector3Array,
	faces: Array[Dictionary],
	drop_degenerate: bool = true,
	soft_edges: Array[Vector2i] = [],
) -> Dictionary:
	var used: Array[bool] = []
	used.resize(verts.size())
	used.fill(false)
	for f_dict: Dictionary in faces:
		for vi: int in get_face_indices(f_dict):
			if vi >= 0 and vi < verts.size():
				used[vi] = true

	var remap: PackedInt32Array = PackedInt32Array()
	remap.resize(verts.size())
	remap.fill(-1)
	var compacted: PackedVector3Array = PackedVector3Array()
	for i: int in range(verts.size()):
		if used[i]:
			remap[i] = compacted.size()
			compacted.append(verts[i])

	var remapped_faces: Array[Dictionary] = []
	for f_dict: Dictionary in faces:
		var old_idx: PackedInt32Array = get_face_indices(f_dict)
		var new_idx: PackedInt32Array = PackedInt32Array()
		for vi: int in old_idx:
			if vi >= 0 and vi < remap.size() and remap[vi] >= 0:
				new_idx.append(remap[vi])
		if not drop_degenerate or new_idx.size() >= 3:
			remapped_faces.append(clone_face_with_indices(f_dict, new_idx))

	var remapped_soft_edges: Array[Vector2i] = []
	if not soft_edges.is_empty():
		var valid_edges: Dictionary[Vector2i, bool] = collect_face_edge_set(
			remapped_faces, compacted.size()
		)
		var seen_soft: Dictionary[Vector2i, bool] = {}
		for raw_edge: Vector2i in soft_edges:
			if (
				raw_edge.x < 0
				or raw_edge.x >= remap.size()
				or raw_edge.y < 0
				or raw_edge.y >= remap.size()
			):
				continue
			var na: int = remap[raw_edge.x]
			var nb: int = remap[raw_edge.y]
			if na < 0 or nb < 0 or na == nb:
				continue
			var canon: Vector2i = Vector2i(mini(na, nb), maxi(na, nb))
			if valid_edges.has(canon) and not seen_soft.has(canon):
				seen_soft[canon] = true
				remapped_soft_edges.append(canon)

	return {
		"vertices": compacted,
		"faces": remapped_faces,
		"remap": remap,
		"soft_edges": remapped_soft_edges,
	}


## Computes unnormalized area-weighted CW outward polygon normal (magnitude = 2 * area).
static func compute_polygon_area_weighted_normal(poly: PackedVector3Array) -> Vector3:
	var n: Vector3 = Vector3.ZERO
	var count: int = poly.size()
	if count < 3:
		return Vector3.ZERO
	for i: int in range(count):
		var curr: Vector3 = poly[i]
		var nxt: Vector3 = poly[(i + 1) % count]
		n.x += (nxt.y - curr.y) * (curr.z + nxt.z)
		n.y += (nxt.z - curr.z) * (curr.x + nxt.x)
		n.z += (nxt.x - curr.x) * (curr.y + nxt.y)
	return n


## Computes Godot CW-winding outward polygon normal via Newell's method.
static func compute_polygon_normal(poly: PackedVector3Array) -> Vector3:
	var n: Vector3 = compute_polygon_area_weighted_normal(poly)
	var len_sq: float = n.length_squared()
	if len_sq < 1e-12:
		return Vector3.ZERO
	return n / sqrt(len_sq)


## Computes Godot CW-winding outward normal for indexed polygon [param loop] in [param verts].
static func compute_face_normal(verts: PackedVector3Array, loop: PackedInt32Array) -> Vector3:
	var count: int = loop.size()
	if count < 3:
		return Vector3.ZERO
	var poly: PackedVector3Array = PackedVector3Array()
	poly.resize(count)
	for i: int in range(count):
		var vi: int = loop[i]
		if vi < 0 or vi >= verts.size():
			return Vector3.ZERO
		poly[i] = verts[vi]
	return compute_polygon_normal(poly)


## Returns orthonormal planar tangent axes [u_axis, v_axis] for a face with [param norm].
static func compute_face_axes(norm: Vector3) -> Array[Vector3]:
	var u_axis: Vector3 = Vector3.RIGHT
	var v_axis: Vector3 = Vector3.BACK
	if absf(norm.y) <= 0.9:
		u_axis = Vector3.UP.cross(norm).normalized()
		v_axis = u_axis.cross(norm).normalized()
	else:
		u_axis = Vector3.RIGHT
		v_axis = norm.cross(u_axis).normalized()
	return [u_axis, v_axis]


## Removes consecutive duplicate vertex indices from a loop.
static func dedup_consecutive(loop: PackedInt32Array) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for vi: int in loop:
		if out.is_empty() or out[out.size() - 1] != vi:
			out.append(vi)
	if out.size() > 1 and out[0] == out[out.size() - 1]:
		out.remove_at(out.size() - 1)
	return out


## Returns the count of distinct vertex indices in [param loop].
static func count_unique_indices(loop: PackedInt32Array) -> int:
	var seen: Dictionary[int, bool] = {}
	for vi: int in loop:
		seen[vi] = true
	return seen.size()


## Deep-clones a typed dictionary array preserving the Array[Dictionary] type.
static func clone_dict_array(src: Array[Dictionary]) -> Array[Dictionary]:
	var cloned: Array[Dictionary] = []
	for entry: Dictionary in src:
		cloned.append(entry.duplicate(true))
	return cloned


## Duplicates a face dictionary while replacing its vertex index array.
static func clone_face_with_indices(src: Dictionary, new_indices: PackedInt32Array) -> Dictionary:
	var raw_mat: Variant = src.get("material", null)
	var mat: Material = (
		raw_mat as Material
		if raw_mat is Material and is_instance_valid(raw_mat as Material)
		else null
	)
	return {
		"indices": new_indices,
		"material": mat,
		"uv_scale": get_vec2(src, "uv_scale", Vector2.ONE),
		"uv_offset": get_vec2(src, "uv_offset", Vector2.ZERO),
		"uv_rotation": get_float(src, "uv_rotation", 0.0),
	}


## Converts an untyped Variant face list into Array[Dictionary].
static func to_typed_faces(raw_list: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw_list is Array:
		for item: Variant in raw_list as Array:
			if item is Dictionary:
				out.append(item as Dictionary)
	return out


## Safely reads vertex indices from a face dictionary.
static func get_face_indices(f_dict: Dictionary) -> PackedInt32Array:
	var raw: Variant = f_dict.get("indices", PackedInt32Array())
	if raw is PackedInt32Array:
		return raw
	return PackedInt32Array()


## Returns canonical sorted undirected edge (mini(a, b), maxi(a, b)), or (-1, -1) if invalid.
static func canonical_edge(edge: Vector2i) -> Vector2i:
	if edge.x < 0 or edge.y < 0 or edge.x == edge.y:
		return Vector2i(-1, -1)
	return Vector2i(mini(edge.x, edge.y), maxi(edge.x, edge.y))


## Converts an untyped Variant edge list into canonicalized, deduplicated Array[Vector2i].
static func to_typed_edges(raw_list: Variant) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen: Dictionary[Vector2i, bool] = {}
	if raw_list is Array:
		for item: Variant in raw_list as Array:
			if item is Vector2i:
				var canon: Vector2i = canonical_edge(item as Vector2i)
				if canon.x >= 0 and not seen.has(canon):
					seen[canon] = true
					out.append(canon)
	return out


## Collects the set of all canonical undirected edges referenced by [param faces].
static func collect_face_edge_set(
	faces: Array[Dictionary],
	vert_count: int,
) -> Dictionary[Vector2i, bool]:
	var edge_set: Dictionary[Vector2i, bool] = {}
	for f_dict: Dictionary in faces:
		var loop: PackedInt32Array = get_face_indices(f_dict)
		var count: int = loop.size()
		if count < 2:
			continue
		for i: int in range(count):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % count]
			if a < 0 or a >= vert_count or b < 0 or b >= vert_count or a == b:
				continue
			edge_set[Vector2i(mini(a, b), maxi(a, b))] = true
	return edge_set


## Filters [param raw_edges] to canonical, deduplicated edges that exist in [param faces].
static func sanitize_edges_for_faces(
	raw_edges: Array[Vector2i],
	faces: Array[Dictionary],
	vert_count: int,
) -> Array[Vector2i]:
	if raw_edges.is_empty() or vert_count <= 0 or faces.is_empty():
		return []
	var valid_edges: Dictionary[Vector2i, bool] = collect_face_edge_set(faces, vert_count)
	var out: Array[Vector2i] = []
	var seen: Dictionary[Vector2i, bool] = {}
	for raw_e: Vector2i in raw_edges:
		var canon: Vector2i = canonical_edge(raw_e)
		if canon.x >= 0 and valid_edges.has(canon) and not seen.has(canon):
			seen[canon] = true
			out.append(canon)
	return out
