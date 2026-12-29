@tool
class_name MolotokTopologyOps
extends RefCounted
## Stateless B-Rep topology ops for MolotokBrush (Dissolve, Detach, Merge, Connect/Loop, Bridge).

## Collinearity dot-product threshold for pruning redundant 2-valence vertices.
const COLLINEAR_DOT: float = 0.9999

## Minimum allowed divisions per axis for Quad Slice.
const QUAD_SLICE_MIN_DIVS: int = 1

## Maximum allowed divisions per axis for Quad Slice.
const QUAD_SLICE_MAX_DIVS: int = 16

## Vertex snap tolerance (meters) for knife cut endpoints on face boundaries.
const KNIFE_VERT_SNAP_EPS: float = 0.005

## Boundary edge snap tolerance (meters) for knife cut endpoints.
const KNIFE_EDGE_SNAP_EPS: float = 0.025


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
	var stopped_non_quad_faces: Array[int] = []
	var stopped_ngon_faces: Array[int] = []

	for start_f: int in seed_faces:
		if ring_quads.has(start_f):
			continue
		var cur_f: int = start_f
		var cur_e: Vector2i = canon_seed
		while cur_f >= 0 and not ring_quads.has(cur_f):
			var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[cur_f])
			if loop.size() != 4:
				if not stopped_non_quad_faces.has(cur_f):
					stopped_non_quad_faces.append(cur_f)
				if loop.size() > 4 and not stopped_ngon_faces.has(cur_f):
					stopped_ngon_faces.append(cur_f)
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
		var err_msg: String = (
			"Loop cut blocked by N-gon face(s) (>4 vertices)."
			if not stopped_ngon_faces.is_empty()
			else "Loop cut requires an edge belonging to at least one quad face."
		)
		return {
			"ok": false,
			"error": err_msg,
			"stopped_non_quad_faces": stopped_non_quad_faces,
			"stopped_ngon_faces": stopped_ngon_faces,
		}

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
		"stopped_non_quad_faces": stopped_non_quad_faces,
		"stopped_ngon_faces": stopped_ngon_faces,
		"error": "",
	}


## Subdivides selected 4-vertex quad faces into [param cols] x [param rows] sub-quads via
## bilinear interpolation, splitting shared neighbor border edges to prevent T-junctions.
static func quad_slice_faces(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	face_indices: Array[int],
	cols: int,
	rows: int,
) -> Dictionary:
	if vertices.is_empty() or faces.is_empty():
		return _fail("Brush has no geometry to quad slice.")

	var clamped_cols: int = clampi(cols, QUAD_SLICE_MIN_DIVS, QUAD_SLICE_MAX_DIVS)
	var clamped_rows: int = clampi(rows, QUAD_SLICE_MIN_DIVS, QUAD_SLICE_MAX_DIVS)
	if clamped_cols <= 1 and clamped_rows <= 1:
		return _fail("Quad slice requires at least 2 columns or 2 rows.")

	var unique_targets: Array[int] = []
	for f_idx: int in face_indices:
		if f_idx >= 0 and f_idx < faces.size() and not unique_targets.has(f_idx):
			unique_targets.append(f_idx)

	if unique_targets.is_empty():
		return _fail("Select at least one quad face to quad slice.")

	var quad_set: Dictionary[int, bool] = {}
	var skipped_non_quads: int = 0
	for f_idx: int in unique_targets:
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(faces[f_idx])
		if (
			loop.size() == 4
			and MolotokGeometryUtils.count_unique_indices(loop) == 4
			and MolotokGeometryUtils.compute_face_normal(vertices, loop).length_squared() >= 1e-10
		):
			quad_set[f_idx] = true
		else:
			skipped_non_quads += 1

	if quad_set.is_empty():
		return {
			"ok": false,
			"error": "Select at least one quad face (4 vertices) to quad slice.",
			"skipped_non_quads": skipped_non_quads,
		}

	var work_verts: PackedVector3Array = vertices.duplicate()
	var edge_splits: Dictionary[Vector2i, Array] = {}
	var sliced_subfaces: Dictionary[int, Array] = {}

	for f_idx: int in range(faces.size()):
		if not quad_set.has(f_idx):
			continue
		var orig_face: Dictionary = faces[f_idx]
		var loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(orig_face)
		var v0: int = loop[0]
		var v1: int = loop[1]
		var v2: int = loop[2]
		var v3: int = loop[3]
		var p0: Vector3 = work_verts[v0]
		var p1: Vector3 = work_verts[v1]
		var p2: Vector3 = work_verts[v2]
		var p3: Vector3 = work_verts[v3]

		var grid: Array[PackedInt32Array] = []
		grid.resize(clamped_rows + 1)
		for iy: int in range(clamped_rows + 1):
			var row_arr: PackedInt32Array = PackedInt32Array()
			row_arr.resize(clamped_cols + 1)
			var ty: float = float(iy) / float(clamped_rows)
			for ix: int in range(clamped_cols + 1):
				var tx: float = float(ix) / float(clamped_cols)
				if ix == 0 and iy == 0:
					row_arr[ix] = v0
				elif ix == clamped_cols and iy == 0:
					row_arr[ix] = v1
				elif ix == clamped_cols and iy == clamped_rows:
					row_arr[ix] = v2
				elif ix == 0 and iy == clamped_rows:
					row_arr[ix] = v3
				elif iy == 0:
					row_arr[ix] = _get_or_create_edge_split(work_verts, edge_splits, v0, v1, tx)
				elif iy == clamped_rows:
					row_arr[ix] = _get_or_create_edge_split(work_verts, edge_splits, v3, v2, tx)
				elif ix == 0:
					row_arr[ix] = _get_or_create_edge_split(work_verts, edge_splits, v0, v3, ty)
				elif ix == clamped_cols:
					row_arr[ix] = _get_or_create_edge_split(work_verts, edge_splits, v1, v2, ty)
				else:
					var p_bot: Vector3 = p0.lerp(p1, tx)
					var p_top: Vector3 = p3.lerp(p2, tx)
					var new_vi: int = work_verts.size()
					work_verts.append(p_bot.lerp(p_top, ty))
					row_arr[ix] = new_vi
			grid[iy] = row_arr

		var sub_list: Array[Dictionary] = []
		for iy: int in range(clamped_rows):
			for ix: int in range(clamped_cols):
				var sub_loop: PackedInt32Array = PackedInt32Array(
					[
						grid[iy][ix],
						grid[iy][ix + 1],
						grid[iy + 1][ix + 1],
						grid[iy + 1][ix],
					]
				)
				sub_list.append(MolotokGeometryUtils.clone_face_with_indices(orig_face, sub_loop))
		sliced_subfaces[f_idx] = sub_list

	var out_faces: Array[Dictionary] = []
	var new_face_indices: Array[int] = []
	for f_idx: int in range(faces.size()):
		if sliced_subfaces.has(f_idx):
			var sub_list: Array = sliced_subfaces[f_idx]
			for raw_sub: Variant in sub_list:
				new_face_indices.append(out_faces.size())
				out_faces.append(raw_sub as Dictionary)
		else:
			var orig_face: Dictionary = faces[f_idx]
			var orig_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(orig_face)
			var updated_loop: PackedInt32Array = _insert_edge_splits_into_loop(
				orig_loop, edge_splits
			)
			out_faces.append(MolotokGeometryUtils.clone_face_with_indices(orig_face, updated_loop))

	return {
		"ok": true,
		"vertices": work_verts,
		"faces": out_faces,
		"sliced_count": quad_set.size(),
		"created_faces": new_face_indices.size(),
		"new_face_indices": new_face_indices,
		"skipped_non_quads": skipped_non_quads,
		"cols": clamped_cols,
		"rows": clamped_rows,
		"error": "",
	}


## Splits [param face_idx] along a multi-point local path [param points_local].
## Snaps start/end points to existing face vertices or splits boundary edges on adjacent faces.
static func knife_cut_face(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	face_idx: int,
	points_local: PackedVector3Array,
) -> Dictionary:
	if vertices.is_empty() or faces.is_empty():
		return _fail("Brush has no geometry to knife cut.")
	if face_idx < 0 or face_idx >= faces.size():
		return _fail("Invalid target face for knife cut.")
	if points_local.size() < 2:
		return _fail("Knife cut requires at least two points.")

	var orig_face: Dictionary = faces[face_idx]
	var orig_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(orig_face)
	if orig_loop.size() < 3 or MolotokGeometryUtils.count_unique_indices(orig_loop) < 3:
		return _fail("Target face is degenerate.")
	var orig_norm: Vector3 = MolotokGeometryUtils.compute_face_normal(vertices, orig_loop)
	if orig_norm.length_squared() < 1e-10:
		return _fail("Target face has zero normal.")
	var orig_area: float = _compute_face_area(vertices, orig_loop, orig_norm)
	if orig_area < 1e-6:
		return _fail("Target face has zero area.")

	var center: Vector3 = _compute_face_center(vertices, orig_loop)
	var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(orig_norm)
	var u_axis: Vector3 = axes[0]
	var v_axis: Vector3 = axes[1]

	# Project path onto face plane and deduplicate consecutive near-identical points.
	var clean_pts_3d: PackedVector3Array = PackedVector3Array()
	var clean_pts_2d: PackedVector2Array = PackedVector2Array()
	for raw_p: Vector3 in points_local:
		var rel: Vector3 = raw_p - center
		var proj_3d: Vector3 = raw_p - orig_norm * rel.dot(orig_norm)
		var p2: Vector2 = Vector2((proj_3d - center).dot(u_axis), (proj_3d - center).dot(v_axis))
		if clean_pts_2d.is_empty() or clean_pts_2d[clean_pts_2d.size() - 1].distance_to(p2) > 1e-4:
			clean_pts_3d.append(proj_3d)
			clean_pts_2d.append(p2)

	if clean_pts_2d.size() < 2:
		return _fail("Knife cut requires at least two distinct points.")

	# Reject self-intersecting or fold-back paths before mutating geometry.
	if _polyline_self_intersects_or_folds(clean_pts_2d):
		return _fail("Knife path cannot self-intersect or fold back on itself.")

	var start_snap: Dictionary = _snap_point_to_face_boundary(
		vertices, orig_loop, clean_pts_3d[0], KNIFE_VERT_SNAP_EPS, KNIFE_EDGE_SNAP_EPS
	)
	var end_snap: Dictionary = _snap_point_to_face_boundary(
		vertices,
		orig_loop,
		clean_pts_3d[clean_pts_3d.size() - 1],
		KNIFE_VERT_SNAP_EPS,
		KNIFE_EDGE_SNAP_EPS,
	)
	if not bool(start_snap.get("ok", false)) or not bool(end_snap.get("ok", false)):
		return _fail("Knife cut start and end points must lie on the face boundary.")

	# Reject 2-point cuts that lie along an existing boundary edge or connect identical vertices.
	if clean_pts_2d.size() == 2:
		var same_vert: bool = (
			str(start_snap["kind"]) == "vertex"
			and str(end_snap["kind"]) == "vertex"
			and int(start_snap["vert_idx"]) == int(end_snap["vert_idx"])
		)
		if same_vert:
			return _fail("Knife cut start and end points cannot be the same vertex.")
		if _endpoints_lie_on_same_boundary_edge(orig_loop, start_snap, end_snap):
			return _fail("Knife cut lies collinearly along an existing face edge.")

	var work_verts: PackedVector3Array = vertices.duplicate()
	var edge_splits: Dictionary[Vector2i, Array] = {}
	var v_start: int = _resolve_knife_boundary_vertex(work_verts, edge_splits, start_snap)
	var v_end: int = _resolve_knife_boundary_vertex(work_verts, edge_splits, end_snap)
	if v_start < 0 or v_end < 0 or v_start == v_end:
		return _fail("Knife cut endpoints must be distinct boundary points.")

	var inner_vis: PackedInt32Array = PackedInt32Array()
	for i: int in range(1, clean_pts_3d.size() - 1):
		var new_vi: int = work_verts.size()
		work_verts.append(clean_pts_3d[i])
		inner_vis.append(new_vi)

	var updated_target_loop: PackedInt32Array = _insert_edge_splits_into_loop(
		orig_loop, edge_splits
	)
	var pos_a: int = _find_index_in_loop(updated_target_loop, v_start)
	var pos_b: int = _find_index_in_loop(updated_target_loop, v_end)
	if pos_a < 0 or pos_b < 0 or pos_a == pos_b:
		return _fail("Could not locate knife cut endpoints on face boundary.")

	var n_loop: int = updated_target_loop.size()
	if inner_vis.is_empty() and ((pos_a + 1) % n_loop == pos_b or (pos_b + 1) % n_loop == pos_a):
		return _fail("Knife cut lies along an existing face edge.")

	# Build the two resulting polygon loops preserving original CW outward winding.
	var loop1: PackedInt32Array = PackedInt32Array()
	var cur_pos: int = pos_a
	while true:
		loop1.append(updated_target_loop[cur_pos])
		if cur_pos == pos_b:
			break
		cur_pos = (cur_pos + 1) % n_loop
	for i: int in range(inner_vis.size() - 1, -1, -1):
		loop1.append(inner_vis[i])

	var loop2: PackedInt32Array = PackedInt32Array()
	cur_pos = pos_b
	while true:
		loop2.append(updated_target_loop[cur_pos])
		if cur_pos == pos_a:
			break
		cur_pos = (cur_pos + 1) % n_loop
	for i: int in range(inner_vis.size()):
		loop2.append(inner_vis[i])

	loop1 = MolotokGeometryUtils.dedup_consecutive(loop1)
	loop2 = MolotokGeometryUtils.dedup_consecutive(loop2)

	if not _validate_split_loops(
		work_verts, loop1, loop2, orig_norm, orig_area, center, u_axis, v_axis
	):
		return _fail("Knife cut would produce degenerate or self-intersecting face geometry.")

	var work_faces: Array[Dictionary] = []
	var new_face_indices: Array[int] = []
	for f_idx: int in range(faces.size()):
		var f_dict: Dictionary = faces[f_idx]
		if f_idx == face_idx:
			new_face_indices.append(work_faces.size())
			work_faces.append(MolotokGeometryUtils.clone_face_with_indices(orig_face, loop1))
			new_face_indices.append(work_faces.size())
			work_faces.append(MolotokGeometryUtils.clone_face_with_indices(orig_face, loop2))
		else:
			var nb_loop: PackedInt32Array = MolotokGeometryUtils.get_face_indices(f_dict)
			var updated_nb: PackedInt32Array = _insert_edge_splits_into_loop(nb_loop, edge_splits)
			work_faces.append(MolotokGeometryUtils.clone_face_with_indices(f_dict, updated_nb))

	var new_edges: Array[Vector2i] = []
	var path_vis: PackedInt32Array = PackedInt32Array([v_start])
	for vi: int in inner_vis:
		path_vis.append(vi)
	path_vis.append(v_end)
	for i: int in range(path_vis.size() - 1):
		new_edges.append(_canon_edge(path_vis[i], path_vis[i + 1]))

	return {
		"ok": true,
		"vertices": work_verts,
		"faces": work_faces,
		"new_edges": new_edges,
		"new_face_indices": new_face_indices,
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


## Gets or creates a vertex along directed edge ([param a], [param b]) at parameter [param t_dir].
static func _get_or_create_edge_split(
	verts: PackedVector3Array,
	edge_splits: Dictionary[Vector2i, Array],
	a: int,
	b: int,
	t_dir: float,
) -> int:
	var canon: Vector2i = _canon_edge(a, b)
	var t_canon: float = t_dir if a < b else (1.0 - t_dir)
	if edge_splits.has(canon):
		var entries: Array = edge_splits[canon]
		for raw_entry: Variant in entries:
			var entry: Dictionary = raw_entry as Dictionary
			if absf(float(entry["t"]) - t_canon) <= 1e-4:
				return int(entry["vi"])
	else:
		edge_splits[canon] = []

	var pos: Vector3 = verts[canon.x].lerp(verts[canon.y], t_canon)
	var new_vi: int = verts.size()
	verts.append(pos)
	(edge_splits[canon] as Array).append({"t": t_canon, "vi": new_vi})
	return new_vi


## Inserts all recorded split vertices from [param edge_splits] into [param loop] in edge order.
static func _insert_edge_splits_into_loop(
	loop: PackedInt32Array,
	edge_splits: Dictionary[Vector2i, Array],
) -> PackedInt32Array:
	if edge_splits.is_empty():
		return loop.duplicate()
	var updated: PackedInt32Array = PackedInt32Array()
	var count: int = loop.size()
	for i: int in range(count):
		var a: int = loop[i]
		var b: int = loop[(i + 1) % count]
		updated.append(a)
		var canon: Vector2i = _canon_edge(a, b)
		if not edge_splits.has(canon):
			continue
		var entries: Array = (edge_splits[canon] as Array).duplicate()
		var ascending: bool = a < b
		entries.sort_custom(
			func(ea: Variant, eb: Variant) -> bool:
				var ta: float = float((ea as Dictionary)["t"])
				var tb: float = float((eb as Dictionary)["t"])
				return ta < tb if ascending else ta > tb
		)
		for raw_entry: Variant in entries:
			var vi: int = int((raw_entry as Dictionary)["vi"])
			if vi != a and vi != b:
				updated.append(vi)
	return updated


## Snaps [param pt] to an existing vertex or boundary edge of [param loop] within tolerances.
static func _snap_point_to_face_boundary(
	verts: PackedVector3Array,
	loop: PackedInt32Array,
	pt: Vector3,
	vert_eps: float,
	edge_eps: float,
) -> Dictionary:
	var best_vi: int = -1
	var best_v_dist: float = vert_eps
	for vi: int in loop:
		var d: float = verts[vi].distance_to(pt)
		if d <= best_v_dist:
			best_v_dist = d
			best_vi = vi
	if best_vi >= 0:
		return {"ok": true, "kind": "vertex", "vert_idx": best_vi}

	var best_a: int = -1
	var best_b: int = -1
	var best_t: float = 0.0
	var best_e_dist: float = edge_eps
	var n: int = loop.size()
	for i: int in range(n):
		var a: int = loop[i]
		var b: int = loop[(i + 1) % n]
		var pa: Vector3 = verts[a]
		var pb: Vector3 = verts[b]
		var ab: Vector3 = pb - pa
		var len_sq: float = ab.length_squared()
		if len_sq < 1e-10:
			continue
		var t: float = clampf((pt - pa).dot(ab) / len_sq, 0.0, 1.0)
		var closest: Vector3 = pa + ab * t
		var d: float = closest.distance_to(pt)
		if d <= best_e_dist:
			best_e_dist = d
			best_a = a
			best_b = b
			best_t = t

	if best_a < 0:
		return {"ok": false}
	if best_t <= 1e-3:
		return {"ok": true, "kind": "vertex", "vert_idx": best_a}
	if best_t >= 1.0 - 1e-3:
		return {"ok": true, "kind": "vertex", "vert_idx": best_b}
	return {"ok": true, "kind": "edge", "a": best_a, "b": best_b, "t": best_t}


## Resolves a snapped knife boundary point into an existing or newly split vertex index.
static func _resolve_knife_boundary_vertex(
	verts: PackedVector3Array,
	edge_splits: Dictionary[Vector2i, Array],
	snap: Dictionary,
) -> int:
	if str(snap.get("kind", "")) == "vertex":
		return int(snap.get("vert_idx", -1))
	var a: int = int(snap.get("a", -1))
	var b: int = int(snap.get("b", -1))
	var t: float = float(snap.get("t", 0.5))
	if a < 0 or b < 0:
		return -1
	return _get_or_create_edge_split(verts, edge_splits, a, b, t)


## Returns true if two boundary snap results lie on the same boundary edge of [param loop].
static func _endpoints_lie_on_same_boundary_edge(
	loop: PackedInt32Array,
	snap_a: Dictionary,
	snap_b: Dictionary,
) -> bool:
	var n: int = loop.size()
	for i: int in range(n):
		var ea: int = loop[i]
		var eb: int = loop[(i + 1) % n]
		var on_a: bool = _snap_is_on_edge(snap_a, ea, eb)
		var on_b: bool = _snap_is_on_edge(snap_b, ea, eb)
		if on_a and on_b:
			return true
	return false


## Returns true if [param snap] lies on undirected edge ({ea, eb}).
static func _snap_is_on_edge(snap: Dictionary, ea: int, eb: int) -> bool:
	if str(snap.get("kind", "")) == "vertex":
		var vi: int = int(snap.get("vert_idx", -1))
		return vi == ea or vi == eb
	var sa: int = int(snap.get("a", -1))
	var sb: int = int(snap.get("b", -1))
	return (sa == ea and sb == eb) or (sa == eb and sb == ea)


## Returns true if a 2D polyline self-intersects or doubles back 180 degrees.
static func _polyline_self_intersects_or_folds(pts: PackedVector2Array) -> bool:
	var count: int = pts.size()
	if count < 3:
		return false
	for i: int in range(count - 2):
		var d0: Vector2 = pts[i + 1] - pts[i]
		var d1: Vector2 = pts[i + 2] - pts[i + 1]
		if d0.length_squared() < 1e-10 or d1.length_squared() < 1e-10:
			return true
		if d0.normalized().dot(d1.normalized()) < -0.999:
			return true
	var seg_count: int = count - 1
	for i: int in range(seg_count):
		for j: int in range(i + 2, seg_count):
			if _segments_intersect_2d(pts[i], pts[i + 1], pts[j], pts[j + 1]):
				return true
	return false


## Returns true if 2D closed polygon [param poly] has any non-adjacent intersecting edges.
static func _polygon_self_intersects_2d(poly: PackedVector2Array) -> bool:
	var n: int = poly.size()
	if n < 4:
		return false
	for i: int in range(n):
		var a0: Vector2 = poly[i]
		var a1: Vector2 = poly[(i + 1) % n]
		for j: int in range(i + 2, n):
			if i == 0 and j == n - 1:
				continue
			var b0: Vector2 = poly[j]
			var b1: Vector2 = poly[(j + 1) % n]
			if _segments_intersect_2d(a0, a1, b0, b1):
				return true
	return false


## Returns true if 2D line segments (a0, a1) and (b0, b1) intersect (including collinear overlap).
static func _segments_intersect_2d(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> bool:
	var o1: float = (a1 - a0).cross(b0 - a0)
	var o2: float = (a1 - a0).cross(b1 - a0)
	var o3: float = (b1 - b0).cross(a0 - b0)
	var o4: float = (b1 - b0).cross(a1 - b0)
	var eps: float = 1e-6
	if (
		((o1 > eps and o2 < -eps) or (o1 < -eps and o2 > eps))
		and ((o3 > eps and o4 < -eps) or (o3 < -eps and o4 > eps))
	):
		return true
	if absf(o1) <= eps and _point_on_segment_2d(b0, a0, a1, eps):
		return true
	if absf(o2) <= eps and _point_on_segment_2d(b1, a0, a1, eps):
		return true
	if absf(o3) <= eps and _point_on_segment_2d(a0, b0, b1, eps):
		return true
	if absf(o4) <= eps and _point_on_segment_2d(a1, b0, b1, eps):
		return true
	return false


## Returns true if [param p] lies within the bounding box of segment ([param a], [param b]).
static func _point_on_segment_2d(p: Vector2, a: Vector2, b: Vector2, eps: float) -> bool:
	return (
		p.x >= minf(a.x, b.x) - eps
		and p.x <= maxf(a.x, b.x) + eps
		and p.y >= minf(a.y, b.y) - eps
		and p.y <= maxf(a.y, b.y) + eps
	)


## Validates two split face loops for orientation, simplicity, and area conservation.
static func _validate_split_loops(
	verts: PackedVector3Array,
	loop1: PackedInt32Array,
	loop2: PackedInt32Array,
	orig_norm: Vector3,
	orig_area: float,
	center: Vector3,
	u_axis: Vector3,
	v_axis: Vector3,
) -> bool:
	if (
		MolotokGeometryUtils.count_unique_indices(loop1) < 3
		or MolotokGeometryUtils.count_unique_indices(loop2) < 3
	):
		return false
	var n1: Vector3 = MolotokGeometryUtils.compute_face_normal(verts, loop1)
	var n2: Vector3 = MolotokGeometryUtils.compute_face_normal(verts, loop2)
	if n1.length_squared() < 1e-10 or n2.length_squared() < 1e-10:
		return false
	if n1.dot(orig_norm) < 0.5 or n2.dot(orig_norm) < 0.5:
		return false

	var a1: float = _compute_face_area(verts, loop1, orig_norm)
	var a2: float = _compute_face_area(verts, loop2, orig_norm)
	if a1 < 1e-5 or a2 < 1e-5:
		return false
	var area_tol: float = maxf(1e-3, orig_area * 0.02)
	if absf((a1 + a2) - orig_area) > area_tol:
		return false

	var p2_1: PackedVector2Array = PackedVector2Array()
	for vi: int in loop1:
		var rel: Vector3 = verts[vi] - center
		p2_1.append(Vector2(rel.dot(u_axis), rel.dot(v_axis)))
	if _polygon_self_intersects_2d(p2_1):
		return false

	var p2_2: PackedVector2Array = PackedVector2Array()
	for vi: int in loop2:
		var rel: Vector3 = verts[vi] - center
		p2_2.append(Vector2(rel.dot(u_axis), rel.dot(v_axis)))
	if _polygon_self_intersects_2d(p2_2):
		return false

	return true
