@tool
class_name MolotokTopologyOps
extends RefCounted
## Stateless B-Rep topology ops for MolotokBrush (Dissolve, Detach, Merge, Connect, Bridge, Fill, Inset, Bevel).

## Collinearity dot-product threshold for pruning redundant 2-valence vertices.
const COLLINEAR_DOT: float = 0.9999

## Maximum miter-length multiplier relative to inset width to prevent sharp-corner spikes.
const INSET_MITER_LIMIT: float = 4.0

## Minimum positive offset/bevel width in meters.
const MIN_OP_WIDTH: float = 0.0001

## Maximum supported segment count for edge bevel arcs.
const MAX_BEVEL_SEGMENTS: int = 8


## Dissolves interior coplanar edges, merges adjacent faces, and prunes collinear 2-valence verts.
static func dissolve_edges(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	edges: Array[Vector2i],
) -> Dictionary:
	if edges.is_empty():
		return _fail("Select at least one interior edge to dissolve.")
	if vertices.is_empty() or faces.is_empty():
		return _fail("Brush has no geometry to dissolve.")

	var work_verts: PackedVector3Array = vertices.duplicate()
	var work_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(faces)
	var unique_edges: Array[Vector2i] = _dedup_edges(edges)
	var dissolved_count: int = 0
	var last_error: String = "No valid coplanar interior edges to dissolve."

	for edge: Vector2i in unique_edges:
		if edge.x < 0 or edge.y < 0 or edge.x >= work_verts.size() or edge.y >= work_verts.size():
			last_error = "Selected edge references an invalid vertex."
			continue
		var incident: Array[int] = _find_incident_faces(work_faces, edge.x, edge.y)
		if incident.size() == 1:
			last_error = "Cannot dissolve boundary edge."
			continue
		if incident.size() != 2:
			last_error = "Edge must be shared by exactly two faces to dissolve."
			continue

		var f0_idx: int = incident[0]
		var f1_idx: int = incident[1]
		var f0: Dictionary = work_faces[f0_idx]
		var f1: Dictionary = work_faces[f1_idx]
		var idx0: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f0)
		var idx1: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f1)
		var n0: Vector3 = MolotokGeometryUtils.compute_face_normal(work_verts, idx0)
		var n1: Vector3 = MolotokGeometryUtils.compute_face_normal(work_verts, idx1)
		if n0.length_squared() < 1e-10 or n1.length_squared() < 1e-10:
			last_error = "Adjacent face is degenerate."
			continue
		if n0.dot(n1) < MolotokBrush.COPLANAR_DOT:
			last_error = "Cannot dissolve edge between non-coplanar faces."
			continue

		var merged_loop: PackedInt32Array = _splice_face_loops(idx0, idx1, edge.x, edge.y)
		if merged_loop.size() < 3 or MolotokGeometryUtils.count_unique_indices(merged_loop) < 3:
			last_error = "Dissolving edge would produce a degenerate face."
			continue
		var merged_norm: Vector3 = MolotokGeometryUtils.compute_face_normal(work_verts, merged_loop)
		if merged_norm.length_squared() < 1e-10:
			last_error = "Dissolving edge would produce a zero-area face."
			continue

		var merged_face: Dictionary = MolotokGeometryUtils.clone_face_with_indices(f0, merged_loop)
		var hi_idx: int = maxi(f0_idx, f1_idx)
		var lo_idx: int = mini(f0_idx, f1_idx)
		work_faces[lo_idx] = merged_face
		work_faces.remove_at(hi_idx)
		dissolved_count += 1

	if dissolved_count == 0:
		return _fail(last_error)

	work_faces = _remove_collinear_two_valence_verts(work_verts, work_faces)
	var pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(work_verts, work_faces)
	return {
		"ok": true,
		"vertices": pruned["vertices"],
		"faces": pruned["faces"],
		"dissolved_count": dissolved_count,
		"error": "",
	}


## Partitions selected face indices into remaining and detached (vertices, faces) payloads.
static func detach_faces(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	face_indices: Array[int],
) -> Dictionary:
	if faces.is_empty():
		return _fail("Brush has no faces to detach.")

	var selected_set: Dictionary[int, bool] = {}
	for f_idx: int in face_indices:
		if f_idx >= 0 and f_idx < faces.size():
			selected_set[f_idx] = true

	if selected_set.is_empty():
		return _fail("Select at least one face to detach.")
	if selected_set.size() >= faces.size():
		return _fail("Cannot detach all faces from a brush.")

	var rem_faces: Array[Dictionary] = []
	var det_faces: Array[Dictionary] = []
	for f_idx: int in range(faces.size()):
		if selected_set.has(f_idx):
			det_faces.append(faces[f_idx].duplicate(true))
		else:
			rem_faces.append(faces[f_idx].duplicate(true))

	var rem_pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(vertices, rem_faces)
	var det_pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(vertices, det_faces)
	return {
		"ok": true,
		"remaining_vertices": rem_pruned["vertices"],
		"remaining_faces": rem_pruned["faces"],
		"detached_vertices": det_pruned["vertices"],
		"detached_faces": det_pruned["faces"],
		"error": "",
	}


## Combines multiple brush payloads into [param primary_transform] space, welding seams.
static func merge_brushes(
	primary_transform: Transform3D,
	brush_payloads: Array[Dictionary],
	weld_eps: float = MolotokBrush.WELD_EPS,
) -> Dictionary:
	if brush_payloads.size() < 2:
		return _fail("Select at least two MolotokBrush nodes to merge.")

	var eps: float = maxf(weld_eps, 1e-6)
	var inv_primary: Transform3D = primary_transform.affine_inverse()
	var merged_verts: PackedVector3Array = PackedVector3Array()
	var spatial_grid: Dictionary[Vector3i, Array] = {}
	var merged_faces: Array[Dictionary] = []
	var face_sources: Array[int] = []
	var welded_count: int = 0
	var valid_payloads: int = 0

	for p_idx: int in range(brush_payloads.size()):
		var payload: Dictionary = brush_payloads[p_idx]
		var raw_xf: Variant = payload.get("transform", Transform3D.IDENTITY)
		var payload_xf: Transform3D = raw_xf if raw_xf is Transform3D else Transform3D.IDENTITY
		var raw_v: Variant = payload.get("vertices", PackedVector3Array())
		var src_verts: PackedVector3Array = (
			raw_v if raw_v is PackedVector3Array else PackedVector3Array()
		)
		var raw_f: Variant = payload.get("faces", [])
		var src_faces: Array[Dictionary] = MolotokGeometryUtils.to_typed_faces(raw_f)
		var raw_def_mat: Variant = payload.get("default_material", null)
		var def_mat: Material = raw_def_mat as Material if raw_def_mat is Material else null
		if src_verts.is_empty() or src_faces.is_empty():
			continue
		valid_payloads += 1

		var rel_xf: Transform3D = inv_primary * payload_xf
		var flip_winding: bool = rel_xf.basis.determinant() < 0.0
		var remap: PackedInt32Array = PackedInt32Array()
		remap.resize(src_verts.size())
		for i: int in range(src_verts.size()):
			var local_pt: Vector3 = rel_xf * src_verts[i]
			var prev_count: int = merged_verts.size()
			var welded_idx: int = MolotokGeometryUtils.weld_spatial_vertex(
				local_pt, merged_verts, spatial_grid, eps
			)
			if merged_verts.size() == prev_count:
				welded_count += 1
			remap[i] = welded_idx

		for f_dict: Dictionary in src_faces:
			var old_idx: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
			var new_idx: PackedInt32Array = PackedInt32Array()
			for vi: int in old_idx:
				if vi >= 0 and vi < remap.size():
					new_idx.append(remap[vi])
			if flip_winding:
				new_idx = _reverse_indices(new_idx)
			new_idx = MolotokGeometryUtils.dedup_consecutive(new_idx)
			if MolotokGeometryUtils.count_unique_indices(new_idx) < 3:
				continue
			var cloned: Dictionary = MolotokGeometryUtils.clone_face_with_indices(f_dict, new_idx)
			var raw_fm: Variant = cloned.get("material", null)
			if not (raw_fm is Material and is_instance_valid(raw_fm as Material)):
				if is_instance_valid(def_mat):
					cloned["material"] = def_mat
			merged_faces.append(cloned)
			face_sources.append(p_idx)

	if valid_payloads < 2 or merged_faces.is_empty():
		return _fail("Select at least two non-empty MolotokBrush nodes to merge.")

	var seam_removed: int = _remove_coplanar_opposite_seam_faces(
		merged_verts, merged_faces, face_sources, eps
	)
	if merged_faces.is_empty():
		return _fail("Merge removed all faces; brushes overlap identically.")

	var pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(merged_verts, merged_faces)
	return {
		"ok": true,
		"vertices": pruned["vertices"],
		"faces": pruned["faces"],
		"welded_count": welded_count,
		"removed_seam_faces": seam_removed,
		"error": "",
	}


## Connects two vertices across a shared face, or performs a midpoint quad-ring loop cut on an edge.
static func connect_vertices_or_loop_cut(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	selected_verts: Array[int],
	selected_edges: Array[Vector2i],
) -> Dictionary:
	if vertices.is_empty() or faces.is_empty():
		return _fail("Brush has no geometry.")

	if not selected_verts.is_empty():
		return _connect_selected_vertices(vertices, faces, selected_verts)

	if not selected_edges.is_empty():
		return _loop_cut_from_edge(vertices, faces, selected_edges[0])

	return _fail("Select two vertices on a face to connect, or an edge to loop cut.")


## Bridges two open border edges or two equal-length open edge chains with outward quad faces.
static func bridge_edges(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	edges: Array[Vector2i],
	material: Material = null,
) -> Dictionary:
	var unique_edges: Array[Vector2i] = _dedup_edges(edges)
	if unique_edges.size() < 2:
		return _fail("Select two open border edges or matched open edge chains to bridge.")
	if vertices.is_empty() or faces.is_empty():
		return _fail("Brush has no geometry.")

	var border_info: Dictionary[Vector2i, Dictionary] = {}
	for edge: Vector2i in unique_edges:
		if edge.x < 0 or edge.y < 0 or edge.x >= vertices.size() or edge.y >= vertices.size():
			return _fail("Selected edge references an invalid vertex.")
		var inc: Array[Dictionary] = _find_directed_edge_occurrences(faces, edge.x, edge.y)
		if inc.size() != 1:
			return _fail("Bridge requires open border edges (shared by exactly one face).")
		border_info[edge] = inc[0]

	var components: Array[Array] = _group_edges_into_components(unique_edges)
	if components.size() != 2:
		return _fail("Select two separate open border edges or edge chains to bridge.")
	if components[0].size() != components[1].size():
		return _fail("Selected edge chains must have the same number of edges to bridge.")

	var chain_a: Dictionary = _order_edge_chain(components[0], border_info)
	var chain_b: Dictionary = _order_edge_chain(components[1], border_info)
	var raw_a_ok: Variant = chain_a.get("ok", false)
	var raw_b_ok: Variant = chain_b.get("ok", false)
	if not (raw_a_ok is bool and raw_a_ok) or not (raw_b_ok is bool and raw_b_ok):
		return _fail("Selected edges must form two simple non-branching open edge chains.")

	var pts_a: PackedInt32Array = chain_a["verts"] as PackedInt32Array
	var pts_b: PackedInt32Array = chain_b["verts"] as PackedInt32Array
	var is_closed_a: bool = bool(chain_a["closed"])
	var is_closed_b: bool = bool(chain_b["closed"])
	if is_closed_a != is_closed_b:
		return _fail("Cannot bridge a closed loop to an open edge chain.")

	pts_b = _align_chain_vertices(vertices, pts_a, pts_b, is_closed_a)

	var first_edge: Vector2i = components[0][0] as Vector2i
	var ref_info: Dictionary = border_info[first_edge]
	var ref_face_idx: int = int(ref_info["face_idx"])
	var ref_face: Dictionary = faces[ref_face_idx]
	var bridge_mat: Material = material
	if not is_instance_valid(bridge_mat):
		var raw_rm: Variant = ref_face.get("material", null)
		if raw_rm is Material and is_instance_valid(raw_rm as Material):
			bridge_mat = raw_rm as Material
	var uv_scale: Vector2 = MolotokGeometryUtils.get_vec2(ref_face, "uv_scale", Vector2.ONE)
	var uv_offset: Vector2 = MolotokGeometryUtils.get_vec2(ref_face, "uv_offset", Vector2.ZERO)
	var uv_rot: float = MolotokGeometryUtils.get_float(ref_face, "uv_rotation", 0.0)

	var out_verts: PackedVector3Array = vertices.duplicate()
	var out_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(faces)
	var seg_count: int = components[0].size()
	var created: int = 0

	for i: int in range(seg_count):
		var a0: int = pts_a[i]
		var a1: int = pts_a[(i + 1) % pts_a.size()]
		var b0: int = pts_b[i]
		var b1: int = pts_b[(i + 1) % pts_b.size()]
		var quad: PackedInt32Array = MolotokGeometryUtils.dedup_consecutive(
			PackedInt32Array([a1, a0, b0, b1])
		)
		if MolotokGeometryUtils.count_unique_indices(quad) < 3:
			continue
		if MolotokGeometryUtils.compute_face_normal(out_verts, quad).length_squared() < 1e-10:
			continue
		out_faces.append(MolotokBrush.make_face(quad, bridge_mat, uv_scale, uv_offset, uv_rot))
		created += 1

	if created == 0:
		return _fail("Bridge edges produced no valid quad faces.")

	return {
		"ok": true,
		"vertices": out_verts,
		"faces": out_faces,
		"created_faces": created,
		"error": "",
	}


## Caps a closed single-face border loop from selected border edges (auto-walking if partial).
static func fill_hole(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	edges: Array[Vector2i],
	material: Material = null,
) -> Dictionary:
	var unique_edges: Array[Vector2i] = _dedup_edges(edges)
	if unique_edges.is_empty():
		return _fail("Select at least one open border edge to fill hole.")
	if vertices.is_empty() or faces.is_empty():
		return _fail("Brush has no geometry.")

	var edge_counts: Dictionary[Vector2i, int] = {}
	var edge_first_occ: Dictionary[Vector2i, Dictionary] = {}
	for f_idx: int in range(faces.size()):
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
		var count: int = loop.size()
		for i: int in range(count):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % count]
			if a < 0 or b < 0 or a >= vertices.size() or b >= vertices.size() or a == b:
				continue
			var ek: Vector2i = _canon_edge(a, b)
			edge_counts[ek] = edge_counts.get(ek, 0) + 1
			if not edge_first_occ.has(ek):
				edge_first_occ[ek] = {"face_idx": f_idx, "a": a, "b": b}

	var border_info: Dictionary[Vector2i, Dictionary] = {}
	var out_adj: Dictionary[int, Array] = {}
	for ek: Vector2i in edge_counts.keys():
		if edge_counts[ek] == 1:
			var occ: Dictionary = edge_first_occ[ek]
			border_info[ek] = occ
			var a: int = int(occ["a"])
			var b: int = int(occ["b"])
			if not out_adj.has(a):
				out_adj[a] = []
			(out_adj[a] as Array).append(b)

	for edge: Vector2i in unique_edges:
		if edge.x < 0 or edge.y < 0 or edge.x >= vertices.size() or edge.y >= vertices.size():
			return _fail("Selected edge references an invalid vertex.")
		if not border_info.has(edge):
			return _fail("Fill Hole requires open border edges (shared by exactly one face).")

	var seed_edge: Vector2i = unique_edges[0]
	var seed_info: Dictionary = border_info[seed_edge]
	var start_v: int = int(seed_info["a"])
	var walked: PackedInt32Array = PackedInt32Array()
	var walked_edges: Dictionary[Vector2i, bool] = {}
	var cur_v: int = start_v
	var max_steps: int = border_info.size() + 1

	for _step: int in range(max_steps):
		walked.append(cur_v)
		if not out_adj.has(cur_v):
			return _fail("Selected border is open and does not form a closed loop.")
		var next_list: Array = out_adj[cur_v]
		if next_list.size() != 1:
			return _fail("Border loop branches at a vertex; cannot determine a single hole.")
		var next_v: int = int(next_list[0])
		walked_edges[_canon_edge(cur_v, next_v)] = true
		if next_v == start_v:
			break
		if _find_index_in_loop(walked, next_v) >= 0:
			return _fail("Border walk encountered an unexpected self-loop.")
		cur_v = next_v

	if walked.size() < 3 or walked_edges.size() != walked.size():
		return _fail("Selected border does not form a valid closed loop.")

	for edge: Vector2i in unique_edges:
		if not walked_edges.has(edge):
			return _fail("Selected edges must belong to a single closed border loop.")

	# Reverse border half-edge direction so the cap face traverses edges opposite to neighbors.
	var cap_loop: PackedInt32Array = MolotokGeometryUtils.dedup_consecutive(
		_reverse_indices(walked)
	)
	if cap_loop.size() < 3 or MolotokGeometryUtils.count_unique_indices(cap_loop) < 3:
		return _fail("Border loop is degenerate.")
	if MolotokGeometryUtils.compute_face_normal(vertices, cap_loop).length_squared() < 1e-10:
		return _fail("Border loop is collinear or zero-area.")

	var ref_face_idx: int = int(seed_info["face_idx"])
	var ref_face: Dictionary = faces[ref_face_idx]
	var cap_mat: Material = material
	if not is_instance_valid(cap_mat):
		var raw_rm: Variant = ref_face.get("material", null)
		if raw_rm is Material and is_instance_valid(raw_rm as Material):
			cap_mat = raw_rm as Material
	var uv_scale: Vector2 = MolotokGeometryUtils.get_vec2(ref_face, "uv_scale", Vector2.ONE)
	var uv_offset: Vector2 = MolotokGeometryUtils.get_vec2(ref_face, "uv_offset", Vector2.ZERO)
	var uv_rot: float = MolotokGeometryUtils.get_float(ref_face, "uv_rotation", 0.0)

	var out_verts: PackedVector3Array = vertices.duplicate()
	var out_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(faces)
	out_faces.append(MolotokBrush.make_face(cap_loop, cap_mat, uv_scale, uv_offset, uv_rot))

	return {
		"ok": true,
		"vertices": out_verts,
		"faces": out_faces,
		"created_face_idx": out_faces.size() - 1,
		"error": "",
	}


## Computes miter-clamped uniform inward inset for convex/concave polygons and coplanar regions.
static func inset_faces_uniform(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	face_indices: Array[int],
	amount: float,
) -> Dictionary:
	if vertices.is_empty() or faces.is_empty():
		return _fail("Brush has no geometry to inset.")
	if amount < MIN_OP_WIDTH:
		return _fail("Inset width must be greater than zero.")

	var selected: Array[int] = []
	var selected_set: Dictionary[int, bool] = {}
	for fi: int in face_indices:
		if fi >= 0 and fi < faces.size() and not selected_set.has(fi):
			selected_set[fi] = true
			selected.append(fi)
	if selected.is_empty():
		return _fail("Select at least one face to inset.")

	var regions: Array[Array] = _partition_coplanar_regions(vertices, faces, selected)
	if regions.is_empty():
		return _fail("Selected faces are degenerate.")

	var out_verts: PackedVector3Array = vertices.duplicate()
	var out_faces: Array[Dictionary] = []
	var replaced_set: Dictionary[int, bool] = {}
	var region_new_faces: Array[Dictionary] = []
	var inner_flags: Array[bool] = []

	for region_arr: Array in regions:
		var reg_faces: Array[int] = []
		for raw_fi: Variant in region_arr:
			var fi: int = int(raw_fi)
			reg_faces.append(fi)
			replaced_set[fi] = true
		var reg_res: Dictionary = _build_coplanar_region_inset(out_verts, faces, reg_faces, amount)
		if not reg_res.get("ok", false):
			return reg_res
		var added_faces: Array[Dictionary] = MolotokGeometryUtils.to_typed_faces(
			reg_res.get("faces", [])
		)
		var inner_local_idx: int = MolotokGeometryUtils.get_int(reg_res, "inner_local_idx", -1)
		for k: int in range(added_faces.size()):
			region_new_faces.append(added_faces[k])
			inner_flags.append(k == inner_local_idx)

	var inner_face_indices: Array[int] = []
	for f_idx: int in range(faces.size()):
		if not replaced_set.has(f_idx):
			out_faces.append(faces[f_idx].duplicate(true))
	for k: int in range(region_new_faces.size()):
		if inner_flags[k]:
			inner_face_indices.append(out_faces.size())
		out_faces.append(region_new_faces[k])

	var pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(out_verts, out_faces, false)
	var final_faces: Array[Dictionary] = MolotokGeometryUtils.to_typed_faces(pruned["faces"])
	return {
		"ok": true,
		"vertices": pruned["vertices"],
		"faces": final_faces,
		"inner_face_indices": inner_face_indices,
		"error": "",
	}


## Splits selected interior edges into chamfer or rounded arc strips (1..8 segs) with corner caps.
static func bevel_edges(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	edges: Array[Vector2i],
	width: float,
	segments: int = 1,
) -> Dictionary:
	if vertices.is_empty() or faces.is_empty():
		return _fail("Brush has no geometry to bevel.")
	if width < MIN_OP_WIDTH:
		return _fail("Bevel width must be greater than zero.")

	var unique_edges: Array[Vector2i] = _dedup_edges(edges)
	if unique_edges.is_empty():
		return _fail("Select at least one interior edge to bevel.")

	var seg_count: int = clampi(segments, 1, MAX_BEVEL_SEGMENTS)
	var beveled_set: Dictionary[Vector2i, bool] = {}
	var edge_occ: Dictionary[Vector2i, Array] = {}
	var affected_verts: Dictionary[int, bool] = {}

	for edge: Vector2i in unique_edges:
		if edge.x < 0 or edge.y < 0 or edge.x >= vertices.size() or edge.y >= vertices.size():
			return _fail("Selected edge references an invalid vertex.")
		var occs: Array[Dictionary] = _find_directed_edge_occurrences(faces, edge.x, edge.y)
		if occs.size() != 2:
			return _fail("Bevel requires interior edges shared by exactly two faces.")
		beveled_set[edge] = true
		edge_occ[edge] = occs
		affected_verts[edge.x] = true
		affected_verts[edge.y] = true

	var min_incident_len: float = _compute_min_incident_edge_length(vertices, faces, affected_verts)
	if min_incident_len < MIN_OP_WIDTH * 2.0:
		return _fail("Selected edge is too short to bevel.")
	var eff_width: float = minf(width, min_incident_len * 0.49)
	if eff_width < MIN_OP_WIDTH:
		return _fail("Bevel width is too small for selected geometry.")

	var face_normals: Array[Vector3] = []
	face_normals.resize(faces.size())
	for f_idx: int in range(faces.size()):
		face_normals[f_idx] = MolotokGeometryUtils.compute_face_normal(
			vertices, MolotokGeometryUtils.get_face_indices(faces[f_idx])
		)

	var out_verts: PackedVector3Array = vertices.duplicate()
	# Maps Vector2i(face_idx, vert_idx) -> new corner vertex index for faces with >=1 beveled edge.
	var face_corner_vert: Dictionary[Vector2i, int] = {}
	# Maps Vector3i(vert_idx, edge.x, edge.y) -> slide vertex index on a non-beveled edge.
	var slide_vert_cache: Dictionary[Vector3i, int] = {}

	for f_idx: int in range(faces.size()):
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
		var n: int = loop.size()
		if n < 3:
			continue
		var f_norm: Vector3 = face_normals[f_idx]
		for i: int in range(n):
			var v: int = loop[i]
			if not affected_verts.has(v):
				continue
			var v_prev: int = loop[(i - 1 + n) % n]
			var v_next: int = loop[(i + 1) % n]
			var e_in: Vector2i = _canon_edge(v_prev, v)
			var e_out: Vector2i = _canon_edge(v, v_next)
			var in_bev: bool = beveled_set.has(e_in)
			var out_bev: bool = beveled_set.has(e_out)
			if not in_bev and not out_bev:
				continue
			var corner_idx: int = -1
			if in_bev and out_bev:
				var p_miter: Vector3 = _compute_bevel_face_miter(
					vertices[v], vertices[v_prev], vertices[v_next], f_norm, eff_width
				)
				corner_idx = out_verts.size()
				out_verts.append(p_miter)
			elif in_bev:
				corner_idx = _get_or_create_slide_vert(
					out_verts, vertices, v, v_next, e_out, eff_width, slide_vert_cache
				)
			else:
				corner_idx = _get_or_create_slide_vert(
					out_verts, vertices, v, v_prev, e_in, eff_width, slide_vert_cache
				)
			face_corner_vert[Vector2i(f_idx, v)] = corner_idx

	# Cache arc vertex sequences between (v, c_a, c_b) so adjacent strips share exact seam verts.
	var arc_cache: Dictionary[Vector3i, PackedInt32Array] = {}
	var edge_arcs: Dictionary[Vector3i, PackedInt32Array] = {}
	for edge: Vector2i in unique_edges:
		var occs: Array = edge_occ[edge]
		var occ0: Dictionary = occs[0] as Dictionary
		var occ1: Dictionary = occs[1] as Dictionary
		var f0: int = int(occ0["face_idx"])
		var f1: int = int(occ1["face_idx"])
		var n0: Vector3 = face_normals[f0]
		var n1: Vector3 = face_normals[f1]
		for end_v: int in [edge.x, edge.y]:
			var c0: int = face_corner_vert.get(Vector2i(f0, end_v), -1)
			var c1: int = face_corner_vert.get(Vector2i(f1, end_v), -1)
			if c0 < 0 or c1 < 0:
				return _fail("Failed to compute bevel corners for selected edge.")
			var arc_seq: PackedInt32Array = _get_or_create_bevel_arc(
				out_verts, vertices[end_v], end_v, c0, c1, n0, n1, seg_count, arc_cache
			)
			edge_arcs[Vector3i(edge.x, edge.y, end_v)] = arc_seq

	# Build per-vertex fan order and determine which affected vertices need corner caps.
	var vert_bevel_count: Dictionary[int, int] = {}
	for edge: Vector2i in unique_edges:
		vert_bevel_count[edge.x] = vert_bevel_count.get(edge.x, 0) + 1
		vert_bevel_count[edge.y] = vert_bevel_count.get(edge.y, 0) + 1

	var out_faces: Array[Dictionary] = []

	# 1. Rebuild original faces with replaced corners.
	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		var n: int = loop.size()
		var new_loop: PackedInt32Array = PackedInt32Array()
		for i: int in range(n):
			var v: int = loop[i]
			if not affected_verts.has(v):
				new_loop.append(v)
				continue
			var key: Vector2i = Vector2i(f_idx, v)
			if face_corner_vert.has(key):
				new_loop.append(face_corner_vert[key])
				continue
			# Neither incident edge in this face is beveled, but v has beveled edge(s).
			var v_prev: int = loop[(i - 1 + n) % n]
			var v_next: int = loop[(i + 1) % n]
			var e_in: Vector2i = _canon_edge(v_prev, v)
			var e_out: Vector2i = _canon_edge(v, v_next)
			var s_in_key: Vector3i = Vector3i(v, e_in.x, e_in.y)
			var s_out_key: Vector3i = Vector3i(v, e_out.x, e_out.y)
			var has_s_in: bool = slide_vert_cache.has(s_in_key)
			var has_s_out: bool = slide_vert_cache.has(s_out_key)
			if has_s_in and has_s_out:
				var s_in: int = slide_vert_cache[s_in_key]
				var s_out: int = slide_vert_cache[s_out_key]
				if vert_bevel_count.get(v, 0) == 1:
					var arc_k: Vector3i = Vector3i(v, mini(s_in, s_out), maxi(s_in, s_out))
					if arc_cache.has(arc_k):
						var cached_arc: PackedInt32Array = arc_cache[arc_k]
						if cached_arc[0] == s_in:
							for av: int in cached_arc:
								new_loop.append(av)
						else:
							for k: int in range(cached_arc.size() - 1, -1, -1):
								new_loop.append(cached_arc[k])
					else:
						new_loop.append(s_in)
						new_loop.append(s_out)
				else:
					new_loop.append(s_in)
					new_loop.append(s_out)
			elif has_s_in:
				new_loop.append(slide_vert_cache[s_in_key])
				new_loop.append(v)
			elif has_s_out:
				new_loop.append(v)
				new_loop.append(slide_vert_cache[s_out_key])
			else:
				new_loop.append(v)

		new_loop = MolotokGeometryUtils.dedup_consecutive(new_loop)
		if new_loop.size() < 3 or MolotokGeometryUtils.count_unique_indices(new_loop) < 3:
			return _fail("Bevel width collapses an adjacent face.")
		var new_norm: Vector3 = MolotokGeometryUtils.compute_face_normal(out_verts, new_loop)
		if new_norm.length_squared() < 1e-10 or new_norm.dot(face_normals[f_idx]) < 0.1:
			return _fail("Bevel width inverts an adjacent face.")
		out_faces.append(MolotokGeometryUtils.clone_face_with_indices(f_dict, new_loop))

	# 2. Emit bevel strip quads for every beveled edge.
	for edge: Vector2i in unique_edges:
		var occs: Array = edge_occ[edge]
		var occ0: Dictionary = occs[0] as Dictionary
		var f0: int = int(occ0["face_idx"])
		var u: int = int(occ0["a"])
		var v: int = int(occ0["b"])
		var arc_u: PackedInt32Array = edge_arcs[Vector3i(edge.x, edge.y, u)]
		var arc_v: PackedInt32Array = edge_arcs[Vector3i(edge.x, edge.y, v)]
		var ref_face: Dictionary = faces[f0]
		for s: int in range(seg_count):
			var quad: PackedInt32Array = MolotokGeometryUtils.dedup_consecutive(
				PackedInt32Array([arc_v[s], arc_u[s], arc_u[s + 1], arc_v[s + 1]])
			)
			if quad.size() < 3 or MolotokGeometryUtils.count_unique_indices(quad) < 3:
				continue
			if MolotokGeometryUtils.compute_face_normal(out_verts, quad).length_squared() < 1e-10:
				continue
			out_faces.append(MolotokGeometryUtils.clone_face_with_indices(ref_face, quad))

	# 3. Emit corner cap polygons where >=2 beveled edges (or high-valence single bevel) leave a hole.
	for v: int in affected_verts.keys():
		var cap_faces: Array[Dictionary] = _build_bevel_corner_caps(
			out_verts,
			vertices,
			faces,
			face_normals,
			v,
			beveled_set,
			face_corner_vert,
			slide_vert_cache,
			edge_arcs,
			seg_count,
			vert_bevel_count.get(v, 0),
		)
		for cf: Dictionary in cap_faces:
			out_faces.append(cf)

	var pruned: Dictionary = MolotokGeometryUtils.prune_unused_vertices(out_verts, out_faces)
	return {
		"ok": true,
		"vertices": pruned["vertices"],
		"faces": pruned["faces"],
		"beveled_count": unique_edges.size(),
		"segments": seg_count,
		"width": eff_width,
		"error": "",
	}


## Partitions selected face indices into edge-connected coplanar regions.
static func _partition_coplanar_regions(
	verts: PackedVector3Array,
	faces: Array[Dictionary],
	selected: Array[int],
) -> Array[Array]:
	var face_norms: Dictionary[int, Vector3] = {}
	var face_centers: Dictionary[int, Vector3] = {}
	var edge_to_sel: Dictionary[Vector2i, Array] = {}
	var valid_sel: Array[int] = []

	for fi: int in selected:
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[fi])
		var n: Vector3 = MolotokGeometryUtils.compute_face_normal(verts, loop)
		if n.length_squared() < 1e-10:
			continue
		valid_sel.append(fi)
		face_norms[fi] = n
		face_centers[fi] = _compute_face_center(verts, loop)
		var cnt: int = loop.size()
		for i: int in range(cnt):
			var ek: Vector2i = _canon_edge(loop[i], loop[(i + 1) % cnt])
			if not edge_to_sel.has(ek):
				edge_to_sel[ek] = []
			(edge_to_sel[ek] as Array).append(fi)

	var visited: Dictionary[int, bool] = {}
	var regions: Array[Array] = []
	for seed: int in valid_sel:
		if visited.has(seed):
			continue
		visited[seed] = true
		var reg: Array[int] = [seed]
		var queue: Array[int] = [seed]
		var head: int = 0
		var seed_n: Vector3 = face_norms[seed]
		var seed_c: Vector3 = face_centers[seed]
		while head < queue.size():
			var cur: int = queue[head]
			head += 1
			var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[cur])
			var cnt: int = loop.size()
			for i: int in range(cnt):
				var ek: Vector2i = _canon_edge(loop[i], loop[(i + 1) % cnt])
				var inc: Array = edge_to_sel.get(ek, [])
				for raw_nb: Variant in inc:
					var nb: int = int(raw_nb)
					if visited.has(nb):
						continue
					if face_norms[nb].dot(seed_n) < MolotokBrush.COPLANAR_DOT:
						continue
					if absf((face_centers[nb] - seed_c).dot(seed_n)) > 0.01:
						continue
					visited[nb] = true
					reg.append(nb)
					queue.append(nb)
		regions.append(reg)
	return regions


## Builds border quads and inner polygon for one connected coplanar face region.
static func _build_coplanar_region_inset(
	out_verts: PackedVector3Array,
	orig_faces: Array[Dictionary],
	reg_faces: Array[int],
	amount: float,
) -> Dictionary:
	var dir_edge_counts: Dictionary[Vector2i, int] = {}
	var dir_edges: Array[Vector2i] = []
	var norm_sum: Vector3 = Vector3.ZERO

	for fi: int in reg_faces:
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(orig_faces[fi])
		norm_sum += MolotokGeometryUtils.compute_face_normal(out_verts, loop)
		var cnt: int = loop.size()
		for i: int in range(cnt):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % cnt]
			if a == b:
				continue
			var ek: Vector2i = _canon_edge(a, b)
			dir_edge_counts[ek] = dir_edge_counts.get(ek, 0) + 1
			dir_edges.append(Vector2i(a, b))

	if norm_sum.length_squared() < 1e-10:
		return _fail("Selected face region is degenerate.")
	var norm: Vector3 = norm_sum.normalized()

	var boundary_out: Dictionary[int, Array] = {}
	var boundary_edge_count: int = 0
	var first_start: int = -1
	for de: Vector2i in dir_edges:
		var ek: Vector2i = _canon_edge(de.x, de.y)
		if dir_edge_counts[ek] == 1:
			if not boundary_out.has(de.x):
				boundary_out[de.x] = []
			(boundary_out[de.x] as Array).append(de.y)
			boundary_edge_count += 1
			if first_start < 0:
				first_start = de.x

	if boundary_edge_count < 3 or first_start < 0:
		return _fail("Selected face region has no valid outer boundary.")

	var outer_loop: PackedInt32Array = PackedInt32Array()
	var cur_v: int = first_start
	for _step: int in range(boundary_edge_count + 1):
		outer_loop.append(cur_v)
		if not boundary_out.has(cur_v):
			return _fail("Selected region has an open or non-manifold boundary.")
		var nbs: Array = boundary_out[cur_v]
		if nbs.size() != 1:
			return _fail("Selected region has a pinched boundary vertex.")
		var nxt_v: int = int(nbs[0])
		if nxt_v == first_start:
			break
		if _find_index_in_loop(outer_loop, nxt_v) >= 0:
			return _fail("Selected region boundary self-intersects.")
		cur_v = nxt_v

	if outer_loop.size() != boundary_edge_count:
		return _fail("Uniform inset requires a simple region without interior holes.")

	var origin: Vector3 = _compute_face_center(out_verts, outer_loop)
	var u_axis: Vector3 = (
		Vector3.UP.cross(norm).normalized() if absf(norm.y) <= 0.9 else Vector3.RIGHT
	)
	var v_axis: Vector3 = norm.cross(u_axis).normalized()

	var k: int = outer_loop.size()
	var outer_2d: PackedVector2Array = PackedVector2Array()
	outer_2d.resize(k)
	for i: int in range(k):
		var rel: Vector3 = out_verts[outer_loop[i]] - origin
		outer_2d[i] = Vector2(rel.dot(u_axis), rel.dot(v_axis))

	var outer_area: float = _signed_area_2d(outer_2d)
	if absf(outer_area) < 1e-6:
		return _fail("Selected face has zero area.")
	var is_ccw: bool = outer_area > 0.0

	var edge_dirs: Array[Vector2] = []
	var edge_in_norms: Array[Vector2] = []
	edge_dirs.resize(k)
	edge_in_norms.resize(k)
	for i: int in range(k):
		var d: Vector2 = outer_2d[(i + 1) % k] - outer_2d[i]
		var d_len: float = d.length()
		if d_len < 1e-6:
			return _fail("Selected face contains a zero-length edge.")
		var du: Vector2 = d / d_len
		edge_dirs[i] = du
		edge_in_norms[i] = Vector2(-du.y, du.x) if is_ccw else Vector2(du.y, -du.x)

	var inner_2d: PackedVector2Array = PackedVector2Array()
	inner_2d.resize(k)
	var max_miter: float = amount * INSET_MITER_LIMIT
	for i: int in range(k):
		var n_prev: Vector2 = edge_in_norms[(i - 1 + k) % k]
		var n_next: Vector2 = edge_in_norms[i]
		var dot_n: float = n_prev.dot(n_next)
		var offset_2d: Vector2 = Vector2.ZERO
		if dot_n > 0.9999:
			offset_2d = n_next * amount
		else:
			var denom: float = maxf(1.0 + dot_n, 0.05)
			offset_2d = (n_prev + n_next) * (amount / denom)
			var off_len: float = offset_2d.length()
			if off_len > max_miter:
				offset_2d = offset_2d * (max_miter / off_len)
		inner_2d[i] = outer_2d[i] + offset_2d

	if not _validate_inset_polygon_2d(outer_2d, inner_2d, edge_dirs, outer_area):
		return _fail("Inset width is too large and causes self-intersection.")

	var inner_loop: PackedInt32Array = PackedInt32Array()
	inner_loop.resize(k)
	for i: int in range(k):
		var p3: Vector3 = origin + u_axis * inner_2d[i].x + v_axis * inner_2d[i].y
		var vi: int = out_verts.size()
		out_verts.append(p3)
		inner_loop[i] = vi

	var ref_face: Dictionary = orig_faces[reg_faces[0]]
	var new_faces: Array[Dictionary] = []
	for i: int in range(k):
		var next_i: int = (i + 1) % k
		var quad: PackedInt32Array = PackedInt32Array(
			[outer_loop[i], outer_loop[next_i], inner_loop[next_i], inner_loop[i]]
		)
		var qn: Vector3 = MolotokGeometryUtils.compute_face_normal(out_verts, quad)
		if qn.length_squared() < 1e-10 or qn.dot(norm) < 0.5:
			return _fail("Inset width produces an inverted or degenerate border quad.")
		new_faces.append(MolotokGeometryUtils.clone_face_with_indices(ref_face, quad))

	var inner_norm: Vector3 = MolotokGeometryUtils.compute_face_normal(out_verts, inner_loop)
	if inner_norm.length_squared() < 1e-10 or inner_norm.dot(norm) < 0.5:
		return _fail("Inset width collapses or inverts the inner face.")
	var inner_local_idx: int = new_faces.size()
	new_faces.append(MolotokGeometryUtils.clone_face_with_indices(ref_face, inner_loop))

	return {"ok": true, "faces": new_faces, "inner_local_idx": inner_local_idx}


## Computes the signed 2D area of a polygon loop (positive for CCW, negative for CW).
static func _signed_area_2d(poly: PackedVector2Array) -> float:
	var n: int = poly.size()
	if n < 3:
		return 0.0
	var area2: float = 0.0
	for i: int in range(n):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		area2 += a.x * b.y - b.x * a.y
	return area2 * 0.5


## Validates that an inset 2D polygon did not invert, reverse edges, or self-intersect.
static func _validate_inset_polygon_2d(
	outer_2d: PackedVector2Array,
	inner_2d: PackedVector2Array,
	outer_dirs: Array[Vector2],
	outer_area: float,
) -> bool:
	var k: int = inner_2d.size()
	var inner_area: float = _signed_area_2d(inner_2d)
	if absf(inner_area) < 1e-6:
		return false
	if (inner_area > 0.0) != (outer_area > 0.0):
		return false
	for i: int in range(k):
		var ie: Vector2 = inner_2d[(i + 1) % k] - inner_2d[i]
		if ie.dot(outer_dirs[i]) <= 1e-4:
			return false
	for i: int in range(k):
		var a0: Vector2 = inner_2d[i]
		var a1: Vector2 = inner_2d[(i + 1) % k]
		for j: int in range(i + 2, k):
			if i == 0 and j == k - 1:
				continue
			if _segments_intersect_2d(a0, a1, inner_2d[j], inner_2d[(j + 1) % k]):
				return false
	for i: int in range(k):
		if not _point_in_polygon_2d(inner_2d[i], outer_2d):
			return false
	return true


## Returns true if closed 2D segments [a0, a1] and [b0, b1] intersect.
static func _segments_intersect_2d(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> bool:
	var r: Vector2 = a1 - a0
	var s: Vector2 = b1 - b0
	var denom: float = r.cross(s)
	var qp: Vector2 = b0 - a0
	if absf(denom) < 1e-8:
		return false
	var t: float = qp.cross(s) / denom
	var u: float = qp.cross(r) / denom
	return t >= -1e-5 and t <= 1.0 + 1e-5 and u >= -1e-5 and u <= 1.0 + 1e-5


## Ray-casting point-in-polygon test in 2D.
static func _point_in_polygon_2d(pt: Vector2, poly: PackedVector2Array) -> bool:
	var inside: bool = false
	var n: int = poly.size()
	var j: int = n - 1
	for i: int in range(n):
		var pi: Vector2 = poly[i]
		var pj: Vector2 = poly[j]
		if (pi.y > pt.y) != (pj.y > pt.y):
			var x_int: float = (pj.x - pi.x) * (pt.y - pi.y) / (pj.y - pi.y) + pi.x
			if pt.x < x_int:
				inside = not inside
		j = i
	return inside


## Returns the shortest edge length incident to any vertex in [param affected_verts].
static func _compute_min_incident_edge_length(
	verts: PackedVector3Array,
	faces: Array[Dictionary],
	affected_verts: Dictionary[int, bool],
) -> float:
	var min_len: float = INF
	for f_dict: Dictionary in faces:
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		var n: int = loop.size()
		for i: int in range(n):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % n]
			if affected_verts.has(a) or affected_verts.has(b):
				var d: float = verts[a].distance_to(verts[b])
				if d < min_len:
					min_len = d
	return 0.0 if min_len == INF else min_len


## Computes the 3D miter-offset corner inside a face plane when both incident edges are beveled.
static func _compute_bevel_face_miter(
	p_v: Vector3,
	p_prev: Vector3,
	p_next: Vector3,
	face_norm: Vector3,
	width: float,
) -> Vector3:
	var d_in: Vector3 = (p_prev - p_v).normalized()
	var d_out: Vector3 = (p_next - p_v).normalized()
	# In Godot right-handed CW winding around face_norm:
	# face_norm.cross(d_in) and d_out.cross(face_norm) point inward into the face.
	var n_in: Vector3 = face_norm.cross(d_in).normalized()
	var n_out: Vector3 = d_out.cross(face_norm).normalized()
	var dot_n: float = n_in.dot(n_out)
	if dot_n > 0.9999:
		return p_v + n_out * width
	var denom: float = maxf(1.0 + dot_n, 0.1)
	var miter: Vector3 = (n_in + n_out) * (width / denom)
	var max_len: float = width * 2.5
	if miter.length() > max_len:
		miter = miter.normalized() * max_len
	return p_v + miter


## Returns or creates the cached slide vertex at distance [param width] along a non-beveled edge.
static func _get_or_create_slide_vert(
	out_verts: PackedVector3Array,
	orig_verts: PackedVector3Array,
	v: int,
	other_v: int,
	edge_key: Vector2i,
	width: float,
	cache: Dictionary[Vector3i, int],
) -> int:
	var k: Vector3i = Vector3i(v, edge_key.x, edge_key.y)
	if cache.has(k):
		return cache[k]
	var dir: Vector3 = orig_verts[other_v] - orig_verts[v]
	var d_len: float = dir.length()
	var dist: float = minf(width, d_len * 0.49)
	var pos: Vector3 = orig_verts[v] + (dir / maxf(d_len, 1e-8)) * dist
	var idx: int = out_verts.size()
	out_verts.append(pos)
	cache[k] = idx
	return idx


## Returns or creates a rational quadratic Bezier arc vertex sequence from [param c0] to [param c1].
static func _get_or_create_bevel_arc(
	out_verts: PackedVector3Array,
	ctrl_pt: Vector3,
	orig_v: int,
	c0: int,
	c1: int,
	n0: Vector3,
	n1: Vector3,
	seg_count: int,
	cache: Dictionary[Vector3i, PackedInt32Array],
) -> PackedInt32Array:
	var lo: int = mini(c0, c1)
	var hi: int = maxi(c0, c1)
	var key: Vector3i = Vector3i(orig_v, lo, hi)
	if cache.has(key):
		var cached: PackedInt32Array = cache[key]
		return cached if cached[0] == c0 else _reverse_indices(cached)

	var seq: PackedInt32Array = PackedInt32Array()
	seq.append(lo)
	if seg_count > 1:
		var p_a: Vector3 = out_verts[lo]
		var p_b: Vector3 = out_verts[hi]
		var cos_dih: float = clampf(n0.dot(n1), -1.0, 1.0)
		var w_ctrl: float = clampf(sqrt((1.0 + cos_dih) * 0.5), 0.25, 1.0)
		for s: int in range(1, seg_count):
			var t: float = float(s) / float(seg_count)
			var omt: float = 1.0 - t
			var w0: float = omt * omt
			var w1: float = 2.0 * omt * t * w_ctrl
			var w2: float = t * t
			var pt: Vector3 = (p_a * w0 + ctrl_pt * w1 + p_b * w2) / (w0 + w1 + w2)
			var vi: int = out_verts.size()
			out_verts.append(pt)
			seq.append(vi)
	seq.append(hi)
	cache[key] = seq
	return seq if seq[0] == c0 else _reverse_indices(seq)


## Builds corner cap polygon(s) at affected vertex [param v] when beveled strips meet at a corner.
static func _build_bevel_corner_caps(
	out_verts: PackedVector3Array,
	orig_verts: PackedVector3Array,
	orig_faces: Array[Dictionary],
	face_normals: Array[Vector3],
	v: int,
	beveled_set: Dictionary[Vector2i, bool],
	face_corner_vert: Dictionary[Vector2i, int],
	slide_vert_cache: Dictionary[Vector3i, int],
	edge_arcs: Dictionary[Vector3i, PackedInt32Array],
	seg_count: int,
	beveled_at_v: int,
) -> Array[Dictionary]:
	var incident_faces: Array[int] = _order_face_fan_around_vertex(orig_faces, v)
	if incident_faces.size() < 3:
		return []
	if beveled_at_v == 1 and incident_faces.size() == 3:
		# Single beveled edge at a 3-valence vertex is capped directly by the 3rd face.
		return []

	var boundary: Array[int] = []
	var distinct_corners: Dictionary[int, bool] = {}
	var avg_norm: Vector3 = Vector3.ZERO

	var fan_count: int = incident_faces.size()
	for i: int in range(fan_count):
		var f_idx: int = incident_faces[i]
		avg_norm += face_normals[f_idx]
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(orig_faces[f_idx])
		var pos: int = _find_index_in_loop(loop, v)
		if pos < 0:
			continue
		var n: int = loop.size()
		var v_prev: int = loop[(pos - 1 + n) % n]
		var v_next: int = loop[(pos + 1) % n]
		var e_in: Vector2i = _canon_edge(v_prev, v)
		var e_out: Vector2i = _canon_edge(v, v_next)
		var corner_key: Vector2i = Vector2i(f_idx, v)

		if face_corner_vert.has(corner_key):
			var c_v: int = face_corner_vert[corner_key]
			distinct_corners[c_v] = true
			boundary.append(c_v)
		else:
			var s_in_k: Vector3i = Vector3i(v, e_in.x, e_in.y)
			var s_out_k: Vector3i = Vector3i(v, e_out.x, e_out.y)
			if slide_vert_cache.has(s_in_k):
				var sv_in: int = slide_vert_cache[s_in_k]
				distinct_corners[sv_in] = true
				boundary.append(sv_in)
			if not slide_vert_cache.has(s_in_k) or not slide_vert_cache.has(s_out_k):
				distinct_corners[v] = true
				boundary.append(v)
			if slide_vert_cache.has(s_out_k):
				var sv_out: int = slide_vert_cache[s_out_k]
				distinct_corners[sv_out] = true
				boundary.append(sv_out)

		if beveled_set.has(e_out):
			var arc_key: Vector3i = Vector3i(e_out.x, e_out.y, v)
			if edge_arcs.has(arc_key):
				var arc: PackedInt32Array = edge_arcs[arc_key]
				var c_start: int = face_corner_vert.get(corner_key, -1)
				if arc[0] == c_start:
					for k: int in range(1, arc.size() - 1):
						boundary.append(arc[k])
				else:
					for k: int in range(arc.size() - 2, 0, -1):
						boundary.append(arc[k])

	if distinct_corners.size() < 3:
		return []

	var cap_loop: PackedInt32Array = _cleanup_spliced_loop(boundary)
	if cap_loop.size() < 3 or MolotokGeometryUtils.count_unique_indices(cap_loop) < 3:
		return []
	if avg_norm.length_squared() < 1e-10:
		return []
	avg_norm = avg_norm.normalized()

	var cap_norm: Vector3 = MolotokGeometryUtils.compute_face_normal(out_verts, cap_loop)
	if cap_norm.length_squared() < 1e-10:
		return []
	if cap_norm.dot(avg_norm) < 0.0:
		cap_loop = _reverse_indices(cap_loop)

	var ref_face: Dictionary = orig_faces[incident_faces[0]]
	if seg_count <= 1 or cap_loop.size() == 3:
		return [MolotokGeometryUtils.clone_face_with_indices(ref_face, cap_loop)]

	# Multi-segment rounded corner: domed center vertex + outward triangle fan.
	var ring_center: Vector3 = _compute_face_center(out_verts, cap_loop)
	var dome_h: float = maxf((orig_verts[v] - ring_center).dot(avg_norm) * 0.42, 0.0)
	var center_pt: Vector3 = ring_center + avg_norm * dome_h
	var center_idx: int = out_verts.size()
	out_verts.append(center_pt)

	var caps: Array[Dictionary] = []
	var m: int = cap_loop.size()
	for i: int in range(m):
		var tri: PackedInt32Array = PackedInt32Array(
			[center_idx, cap_loop[i], cap_loop[(i + 1) % m]]
		)
		var tn: Vector3 = MolotokGeometryUtils.compute_face_normal(out_verts, tri)
		if tn.length_squared() < 1e-10:
			continue
		if tn.dot(avg_norm) < 0.0:
			tri = _reverse_indices(tri)
		caps.append(MolotokGeometryUtils.clone_face_with_indices(ref_face, tri))
	return caps


## Orders faces incident to vertex [param v] in cyclic fan order around [param v].
static func _order_face_fan_around_vertex(faces: Array[Dictionary], v: int) -> Array[int]:
	var incident: Array[int] = []
	var out_edge_to_face: Dictionary[Vector2i, Array] = {}
	var face_out_edge: Dictionary[int, Vector2i] = {}
	var face_in_edge: Dictionary[int, Vector2i] = {}

	for f_idx: int in range(faces.size()):
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
		var pos: int = _find_index_in_loop(loop, v)
		if pos < 0:
			continue
		var n: int = loop.size()
		var e_in: Vector2i = _canon_edge(loop[(pos - 1 + n) % n], v)
		var e_out: Vector2i = _canon_edge(v, loop[(pos + 1) % n])
		incident.append(f_idx)
		face_in_edge[f_idx] = e_in
		face_out_edge[f_idx] = e_out
		if not out_edge_to_face.has(e_in):
			out_edge_to_face[e_in] = []
		(out_edge_to_face[e_in] as Array).append(f_idx)
		if not out_edge_to_face.has(e_out):
			out_edge_to_face[e_out] = []
		(out_edge_to_face[e_out] as Array).append(f_idx)

	if incident.is_empty():
		return []

	var start_f: int = incident[0]
	for f_idx: int in incident:
		var in_list: Array = out_edge_to_face.get(face_in_edge[f_idx], [])
		if in_list.size() == 1:
			start_f = f_idx
			break

	var ordered: Array[int] = []
	var visited: Dictionary[int, bool] = {}
	var cur_f: int = start_f
	while cur_f >= 0 and not visited.has(cur_f):
		visited[cur_f] = true
		ordered.append(cur_f)
		var e_out: Vector2i = face_out_edge[cur_f]
		var next_f: int = -1
		for raw_cand: Variant in out_edge_to_face.get(e_out, []):
			var cand: int = int(raw_cand)
			if cand != cur_f and not visited.has(cand):
				next_f = cand
				break
		cur_f = next_f

	return ordered


## Splits shared face(s) along the chord between selected vertices.
static func _connect_selected_vertices(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	selected_verts: Array[int],
) -> Dictionary:
	var unique_verts: Array[int] = []
	for vi: int in selected_verts:
		if vi >= 0 and vi < vertices.size() and not unique_verts.has(vi):
			unique_verts.append(vi)

	if unique_verts.size() < 2:
		return _fail("Select two vertices on a shared face to connect.")

	var work_verts: PackedVector3Array = vertices.duplicate()
	var work_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(faces)
	var new_edges: Array[Vector2i] = []
	var last_error: String = "Selected vertices do not share a face."

	for p_i: int in range(unique_verts.size() - 1):
		var va: int = unique_verts[p_i]
		var vb: int = unique_verts[p_i + 1]
		var split_any: bool = false
		var f_idx: int = 0
		while f_idx < work_faces.size():
			var f_dict: Dictionary = work_faces[f_idx]
			var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
			var pos_a: int = _find_index_in_loop(loop, va)
			var pos_b: int = _find_index_in_loop(loop, vb)
			if pos_a < 0 or pos_b < 0:
				f_idx += 1
				continue
			var n: int = loop.size()
			if (pos_a + 1) % n == pos_b or (pos_b + 1) % n == pos_a:
				last_error = "Selected vertices are already connected by an edge."
				f_idx += 1
				continue
			var lo: int = mini(pos_a, pos_b)
			var hi: int = maxi(pos_a, pos_b)
			var loop1: PackedInt32Array = PackedInt32Array()
			for k: int in range(lo, hi + 1):
				loop1.append(loop[k])
			var loop2: PackedInt32Array = PackedInt32Array()
			for k: int in range(hi, n):
				loop2.append(loop[k])
			for k: int in range(0, lo + 1):
				loop2.append(loop[k])
			if (
				MolotokGeometryUtils.count_unique_indices(loop1) >= 3
				and MolotokGeometryUtils.count_unique_indices(loop2) >= 3
				and (
					MolotokGeometryUtils.compute_face_normal(work_verts, loop1).length_squared()
					>= 1e-10
				)
				and (
					MolotokGeometryUtils.compute_face_normal(work_verts, loop2).length_squared()
					>= 1e-10
				)
			):
				work_faces[f_idx] = MolotokGeometryUtils.clone_face_with_indices(f_dict, loop1)
				work_faces.insert(
					f_idx + 1, MolotokGeometryUtils.clone_face_with_indices(f_dict, loop2)
				)
				new_edges.append(_canon_edge(va, vb))
				split_any = true
				f_idx += 2
				continue
			f_idx += 1
		if not split_any and unique_verts.size() == 2:
			return _fail(last_error)

	if new_edges.is_empty():
		return _fail(last_error)

	return {
		"ok": true,
		"mode": "connect",
		"vertices": work_verts,
		"faces": work_faces,
		"new_edges": new_edges,
		"error": "",
	}


## Traverses the quad ring of [param seed_edge] and splits every ring quad at edge midpoints.
static func _loop_cut_from_edge(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	seed_edge: Vector2i,
) -> Dictionary:
	var canon_seed: Vector2i = _canon_edge(seed_edge.x, seed_edge.y)
	if (
		canon_seed.x < 0
		or canon_seed.y < 0
		or canon_seed.x >= vertices.size()
		or canon_seed.y >= vertices.size()
		or canon_seed.x == canon_seed.y
	):
		return _fail("Select a valid edge to loop cut.")

	var seed_faces: Array[int] = _find_incident_faces(faces, canon_seed.x, canon_seed.y)
	if seed_faces.is_empty():
		return _fail("Selected edge does not belong to this brush.")

	var ring_quads: Dictionary[int, Vector2i] = {}
	var ring_edges: Dictionary[Vector2i, bool] = {}

	for start_f: int in seed_faces:
		if ring_quads.has(start_f):
			continue
		var cur_f: int = start_f
		var cur_e: Vector2i = canon_seed
		while cur_f >= 0 and not ring_quads.has(cur_f):
			var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[cur_f])
			if loop.size() != 4:
				break
			var opp_e: Vector2i = _find_opposite_quad_edge(loop, cur_e)
			if opp_e.x < 0:
				break
			ring_quads[cur_f] = cur_e
			ring_edges[cur_e] = true
			ring_edges[opp_e] = true
			var next_faces: Array[int] = _find_incident_faces(faces, opp_e.x, opp_e.y)
			var next_f: int = -1
			for cand_f: int in next_faces:
				if cand_f != cur_f:
					next_f = cand_f
					break
			cur_f = next_f
			cur_e = opp_e

	if ring_quads.is_empty():
		return _fail("Loop cut requires an edge belonging to at least one quad face.")

	var out_verts: PackedVector3Array = vertices.duplicate()
	var edge_mids: Dictionary[Vector2i, int] = {}
	for r_edge: Vector2i in ring_edges.keys():
		var mid_pt: Vector3 = out_verts[r_edge.x].lerp(out_verts[r_edge.y], 0.5)
		var mid_idx: int = out_verts.size()
		out_verts.append(mid_pt)
		edge_mids[r_edge] = mid_idx

	var out_faces: Array[Dictionary] = []
	var new_edges: Array[Vector2i] = []

	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
		if ring_quads.has(f_idx):
			var split_res: Dictionary = _split_ring_quad(loop, ring_quads[f_idx], edge_mids)
			var q1: PackedInt32Array = split_res["q1"] as PackedInt32Array
			var q2: PackedInt32Array = split_res["q2"] as PackedInt32Array
			var cut_edge: Vector2i = split_res["cut_edge"] as Vector2i
			out_faces.append(MolotokGeometryUtils.clone_face_with_indices(f_dict, q1))
			out_faces.append(MolotokGeometryUtils.clone_face_with_indices(f_dict, q2))
			new_edges.append(cut_edge)
		else:
			var updated: PackedInt32Array = PackedInt32Array()
			var count: int = loop.size()
			for i: int in range(count):
				var a: int = loop[i]
				var b: int = loop[(i + 1) % count]
				updated.append(a)
				var ek: Vector2i = _canon_edge(a, b)
				if edge_mids.has(ek):
					updated.append(edge_mids[ek])
			out_faces.append(MolotokGeometryUtils.clone_face_with_indices(f_dict, updated))

	return {
		"ok": true,
		"mode": "loop_cut",
		"vertices": out_verts,
		"faces": out_faces,
		"new_edges": new_edges,
		"error": "",
	}


## Splits a 4-vertex quad loop across [param entry_edge] and its opposite edge midpoints.
static func _split_ring_quad(
	loop: PackedInt32Array,
	entry_edge: Vector2i,
	edge_mids: Dictionary[Vector2i, int],
) -> Dictionary:
	var start_i: int = 0
	for i: int in range(4):
		if _canon_edge(loop[i], loop[(i + 1) % 4]) == entry_edge:
			start_i = i
			break
	var v0: int = loop[start_i]
	var v1: int = loop[(start_i + 1) % 4]
	var v2: int = loop[(start_i + 2) % 4]
	var v3: int = loop[(start_i + 3) % 4]
	var m01: int = edge_mids[_canon_edge(v0, v1)]
	var m23: int = edge_mids[_canon_edge(v2, v3)]
	return {
		"q1": PackedInt32Array([v0, m01, m23, v3]),
		"q2": PackedInt32Array([m01, v1, v2, m23]),
		"cut_edge": _canon_edge(m01, m23),
	}


## Returns the canonical opposite edge in a 4-vertex quad loop, or (-1, -1) if not found.
static func _find_opposite_quad_edge(loop: PackedInt32Array, edge: Vector2i) -> Vector2i:
	if loop.size() != 4:
		return Vector2i(-1, -1)
	for i: int in range(4):
		if _canon_edge(loop[i], loop[(i + 1) % 4]) == edge:
			return _canon_edge(loop[(i + 2) % 4], loop[(i + 3) % 4])
	return Vector2i(-1, -1)


## Splices two face loops sharing an opposite directed edge ([param u], [param v]).
static func _splice_face_loops(
	idx0: PackedInt32Array,
	idx1: PackedInt32Array,
	u: int,
	v: int,
) -> PackedInt32Array:
	var n0: int = idx0.size()
	var n1: int = idx1.size()
	var i0: int = -1
	var dir_a: int = -1
	var dir_b: int = -1
	for i: int in range(n0):
		var a: int = idx0[i]
		var b: int = idx0[(i + 1) % n0]
		if (a == u and b == v) or (a == v and b == u):
			i0 = i
			dir_a = a
			dir_b = b
			break
	if i0 < 0:
		return PackedInt32Array()

	var i1: int = -1
	for j: int in range(n1):
		if idx1[j] == dir_b and idx1[(j + 1) % n1] == dir_a:
			i1 = j
			break
	if i1 < 0:
		return PackedInt32Array()

	var out: Array[int] = []
	for step0: int in range(n0):
		out.append(idx0[(i0 + 1 + step0) % n0])
	for step1: int in range(2, n1):
		out.append(idx1[(i1 + step1) % n1])

	return _cleanup_spliced_loop(out)


## Removes consecutive duplicate vertices and back-and-forth edge spikes from a spliced loop.
static func _cleanup_spliced_loop(loop: Array[int]) -> PackedInt32Array:
	var cur: Array[int] = loop.duplicate()
	var changed: bool = true
	while changed and cur.size() >= 3:
		changed = false
		var n: int = cur.size()
		for i: int in range(n):
			if cur[i] == cur[(i + 1) % n]:
				cur.remove_at(i)
				changed = true
				break
		if changed:
			continue
		n = cur.size()
		if n < 4:
			break
		for i: int in range(n):
			if cur[i] == cur[(i + 2) % n]:
				var idx_mid: int = (i + 1) % n
				var idx_dup: int = (i + 2) % n
				if idx_dup > idx_mid:
					cur.remove_at(idx_dup)
					cur.remove_at(idx_mid)
				else:
					cur.remove_at(idx_mid)
					cur.remove_at(idx_dup)
				changed = true
				break
	return PackedInt32Array(cur)


## Removes collinear 2-valence vertices from all remaining face loops.
static func _remove_collinear_two_valence_verts(
	verts: PackedVector3Array,
	faces: Array[Dictionary],
) -> Array[Dictionary]:
	var out_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(faces)
	var changed: bool = true
	while changed:
		changed = false
		var neighbors: Dictionary[int, Array] = {}
		for f_dict: Dictionary in out_faces:
			var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
			var n: int = loop.size()
			for i: int in range(n):
				var a: int = loop[i]
				var b: int = loop[(i + 1) % n]
				if a == b:
					continue
				if not neighbors.has(a):
					neighbors[a] = []
				var nb_a: Array = neighbors[a]
				if not nb_a.has(b):
					nb_a.append(b)
				if not neighbors.has(b):
					neighbors[b] = []
				var nb_b: Array = neighbors[b]
				if not nb_b.has(a):
					nb_b.append(a)

		var remove_set: Dictionary[int, bool] = {}
		for vi: int in neighbors.keys():
			var nb: Array = neighbors[vi]
			if nb.size() != 2:
				continue
			var n0: int = int(nb[0])
			var n1: int = int(nb[1])
			var d0: Vector3 = verts[vi] - verts[n0]
			var d1: Vector3 = verts[n1] - verts[vi]
			if d0.length_squared() < 1e-10 or d1.length_squared() < 1e-10:
				remove_set[vi] = true
				continue
			if d0.normalized().dot(d1.normalized()) > COLLINEAR_DOT:
				remove_set[vi] = true

		if remove_set.is_empty():
			break

		for f_idx: int in range(out_faces.size()):
			var f_dict: Dictionary = out_faces[f_idx]
			var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
			var filtered: PackedInt32Array = PackedInt32Array()
			for vi: int in loop:
				if not remove_set.has(vi):
					filtered.append(vi)
			if filtered.size() != loop.size() and filtered.size() >= 3:
				f_dict["indices"] = filtered
				out_faces[f_idx] = f_dict
				changed = true

	return out_faces


## Removes flush coplanar opposite interior faces between merged brushes; returns removed count.
static func _remove_coplanar_opposite_seam_faces(
	verts: PackedVector3Array,
	faces: Array[Dictionary],
	face_sources: Array[int],
	eps: float,
) -> int:
	var count: int = faces.size()
	var normals: Array[Vector3] = []
	var centers: Array[Vector3] = []
	var vert_sets: Array[PackedInt32Array] = []
	var areas: Array[float] = []
	normals.resize(count)
	centers.resize(count)
	vert_sets.resize(count)
	areas.resize(count)

	for i: int in range(count):
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[i])
		var norm: Vector3 = MolotokGeometryUtils.compute_face_normal(verts, loop)
		normals[i] = norm
		centers[i] = _compute_face_center(verts, loop)
		vert_sets[i] = _sorted_unique_indices(loop)
		areas[i] = _compute_face_area(verts, loop, norm)

	var removed: Array[bool] = []
	removed.resize(count)
	removed.fill(false)
	var removed_count: int = 0

	for i: int in range(count):
		if removed[i] or normals[i].length_squared() < 1e-10:
			continue
		for j: int in range(i + 1, count):
			if removed[j] or face_sources[i] == face_sources[j]:
				continue
			if normals[i].dot(normals[j]) > -MolotokBrush.COPLANAR_DOT:
				continue
			if absf((centers[j] - centers[i]).dot(normals[i])) > eps * 2.0:
				continue
			if centers[i].distance_to(centers[j]) > eps * 4.0:
				continue
			var same_verts: bool = vert_sets[i] == vert_sets[j]
			var same_area: bool = absf(areas[i] - areas[j]) <= maxf(0.001, areas[i] * 0.005)
			if same_verts or same_area:
				removed[i] = true
				removed[j] = true
				removed_count += 2
				break

	if removed_count > 0:
		for i: int in range(count - 1, -1, -1):
			if removed[i]:
				faces.remove_at(i)
				face_sources.remove_at(i)

	return removed_count


## Groups undirected edges into vertex-connected components.
static func _group_edges_into_components(edges: Array[Vector2i]) -> Array[Array]:
	var visited: Array[bool] = []
	visited.resize(edges.size())
	visited.fill(false)
	var comps: Array[Array] = []

	for i: int in range(edges.size()):
		if visited[i]:
			continue
		var comp: Array[Vector2i] = []
		var queue: Array[int] = [i]
		visited[i] = true
		while not queue.is_empty():
			var cur_i: int = queue.pop_front() as int
			var cur_e: Vector2i = edges[cur_i]
			comp.append(cur_e)
			for j: int in range(edges.size()):
				if visited[j]:
					continue
				var other: Vector2i = edges[j]
				if (
					other.x == cur_e.x
					or other.x == cur_e.y
					or other.y == cur_e.x
					or other.y == cur_e.y
				):
					visited[j] = true
					queue.append(j)
		comps.append(comp)
	return comps


## Orders a connected edge component into an oriented vertex sequence following adjacent face flow.
static func _order_edge_chain(
	comp: Array,
	border_info: Dictionary[Vector2i, Dictionary],
) -> Dictionary:
	if comp.is_empty():
		return {"ok": false}
	if comp.size() == 1:
		var e0: Vector2i = comp[0] as Vector2i
		var info0: Dictionary = border_info[e0]
		return {
			"ok": true,
			"verts": PackedInt32Array([int(info0["a"]), int(info0["b"])]),
			"closed": false,
		}

	var adj: Dictionary[int, Array] = {}
	for raw_e: Variant in comp:
		var e: Vector2i = raw_e as Vector2i
		if not adj.has(e.x):
			adj[e.x] = []
		if not adj.has(e.y):
			adj[e.y] = []
		(adj[e.x] as Array).append(e.y)
		(adj[e.y] as Array).append(e.x)

	var endpoints: Array[int] = []
	for vi: int in adj.keys():
		var deg: int = (adj[vi] as Array).size()
		if deg > 2:
			return {"ok": false}
		if deg == 1:
			endpoints.append(vi)

	var is_closed: bool = endpoints.is_empty()
	if not is_closed and endpoints.size() != 2:
		return {"ok": false}

	var start_v: int = endpoints[0] if not is_closed else int((comp[0] as Vector2i).x)
	var ordered: PackedInt32Array = PackedInt32Array([start_v])
	var prev_v: int = -1
	var cur_v: int = start_v
	for _step: int in range(comp.size()):
		var nbs: Array = adj[cur_v]
		var next_v: int = -1
		for raw_nb: Variant in nbs:
			var nb: int = int(raw_nb)
			if nb != prev_v:
				next_v = nb
				break
		if next_v < 0:
			break
		if is_closed and next_v == start_v:
			break
		ordered.append(next_v)
		prev_v = cur_v
		cur_v = next_v

	var expected_verts: int = comp.size() if is_closed else comp.size() + 1
	if ordered.size() != expected_verts:
		return {"ok": false}

	var first_e: Vector2i = _canon_edge(ordered[0], ordered[1])
	var first_info: Dictionary = border_info[first_e]
	if int(first_info["a"]) != ordered[0] or int(first_info["b"]) != ordered[1]:
		ordered = _reverse_indices(ordered)

	return {"ok": true, "verts": ordered, "closed": is_closed}


## Aligns [param pts_b] to [param pts_a] minimizing pairwise distance to avoid twisted bridges.
static func _align_chain_vertices(
	verts: PackedVector3Array,
	pts_a: PackedInt32Array,
	pts_b: PackedInt32Array,
	is_closed: bool,
) -> PackedInt32Array:
	var n: int = pts_a.size()
	if not is_closed:
		var fwd_cost: float = 0.0
		var rev_cost: float = 0.0
		for i: int in range(n):
			fwd_cost += verts[pts_a[i]].distance_squared_to(verts[pts_b[i]])
			rev_cost += verts[pts_a[i]].distance_squared_to(verts[pts_b[n - 1 - i]])
		return _reverse_indices(pts_b) if rev_cost < fwd_cost else pts_b

	var best_seq: PackedInt32Array = pts_b
	var best_cost: float = INF
	var candidates: Array[PackedInt32Array] = [pts_b, _reverse_indices(pts_b)]
	for cand: PackedInt32Array in candidates:
		for shift: int in range(n):
			var cost: float = 0.0
			for i: int in range(n):
				cost += verts[pts_a[i]].distance_squared_to(verts[cand[(i + shift) % n]])
			if cost < best_cost:
				best_cost = cost
				var rotated: PackedInt32Array = PackedInt32Array()
				for i: int in range(n):
					rotated.append(cand[(i + shift) % n])
				best_seq = rotated
	return best_seq


## Returns all face indices containing undirected edge ([param u], [param v]).
static func _find_incident_faces(faces: Array[Dictionary], u: int, v: int) -> Array[int]:
	var out: Array[int] = []
	for f_idx: int in range(faces.size()):
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
		var n: int = loop.size()
		for i: int in range(n):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % n]
			if (a == u and b == v) or (a == v and b == u):
				out.append(f_idx)
				break
	return out


## Returns directed edge occurrences [{face_idx, a, b}] matching undirected edge ({u, v}).
static func _find_directed_edge_occurrences(
	faces: Array[Dictionary], u: int, v: int
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f_idx: int in range(faces.size()):
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
		var n: int = loop.size()
		for i: int in range(n):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % n]
			if (a == u and b == v) or (a == v and b == u):
				out.append({"face_idx": f_idx, "a": a, "b": b})
	return out


## Returns the vertex centroid of a polygon loop.
static func _compute_face_center(verts: PackedVector3Array, loop: PackedInt32Array) -> Vector3:
	if loop.is_empty():
		return Vector3.ZERO
	var sum: Vector3 = Vector3.ZERO
	for vi: int in loop:
		sum += verts[vi]
	return sum / float(loop.size())


## Computes the unsigned area of a planar polygon loop.
static func _compute_face_area(
	verts: PackedVector3Array, loop: PackedInt32Array, norm: Vector3
) -> float:
	if loop.size() < 3 or norm.length_squared() < 1e-10:
		return 0.0
	var p0: Vector3 = verts[loop[0]]
	var cross_sum: Vector3 = Vector3.ZERO
	for i: int in range(1, loop.size() - 1):
		cross_sum += (verts[loop[i + 1]] - p0).cross(verts[loop[i]] - p0)
	return absf(cross_sum.dot(norm)) * 0.5


## Returns canonical undirected edge (min, max).
static func _canon_edge(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


## Deduplicates an edge list into canonical undirected edges.
static func _dedup_edges(edges: Array[Vector2i]) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen: Dictionary[Vector2i, bool] = {}
	for e: Vector2i in edges:
		if e.x < 0 or e.y < 0 or e.x == e.y:
			continue
		var c: Vector2i = _canon_edge(e.x, e.y)
		if not seen.has(c):
			seen[c] = true
			out.append(c)
	return out


## Finds the position of [param vert_idx] inside [param loop], or -1.
static func _find_index_in_loop(loop: PackedInt32Array, vert_idx: int) -> int:
	for i: int in range(loop.size()):
		if loop[i] == vert_idx:
			return i
	return -1


## Reverses a PackedInt32Array.
static func _reverse_indices(indices: PackedInt32Array) -> PackedInt32Array:
	var rev: PackedInt32Array = PackedInt32Array()
	rev.resize(indices.size())
	var n: int = indices.size()
	for i: int in range(n):
		rev[i] = indices[n - 1 - i]
	return rev


## Returns sorted unique vertex indices for fast set equality comparison.
static func _sorted_unique_indices(loop: PackedInt32Array) -> PackedInt32Array:
	var seen: Dictionary[int, bool] = {}
	var arr: Array[int] = []
	for vi: int in loop:
		if not seen.has(vi):
			seen[vi] = true
			arr.append(vi)
	arr.sort()
	return PackedInt32Array(arr)


## Builds a standardized failure dictionary with a user-readable error message.
static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}
