@tool
class_name MolotokTopologyOps
extends RefCounted
## Stateless B-Rep topology ops for MolotokBrush (Dissolve, Detach, Merge, Connect/Loop, Bridge).

## Collinearity dot-product threshold for pruning redundant 2-valence vertices.
const COLLINEAR_DOT: float = 0.9999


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
	var work_faces: Array[Dictionary] = _clone_faces(faces)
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
		var idx0: PackedInt32Array = _get_face_indices(f0)
		var idx1: PackedInt32Array = _get_face_indices(f1)
		var n0: Vector3 = _compute_face_normal(work_verts, idx0)
		var n1: Vector3 = _compute_face_normal(work_verts, idx1)
		if n0.length_squared() < 1e-10 or n1.length_squared() < 1e-10:
			last_error = "Adjacent face is degenerate."
			continue
		if n0.dot(n1) < MolotokBrush.COPLANAR_DOT:
			last_error = "Cannot dissolve edge between non-coplanar faces."
			continue

		var merged_loop: PackedInt32Array = _splice_face_loops(idx0, idx1, edge.x, edge.y)
		if merged_loop.size() < 3 or _count_unique_indices(merged_loop) < 3:
			last_error = "Dissolving edge would produce a degenerate face."
			continue
		var merged_norm: Vector3 = _compute_face_normal(work_verts, merged_loop)
		if merged_norm.length_squared() < 1e-10:
			last_error = "Dissolving edge would produce a zero-area face."
			continue

		var merged_face: Dictionary = _clone_face_with_indices(f0, merged_loop)
		var hi_idx: int = maxi(f0_idx, f1_idx)
		var lo_idx: int = mini(f0_idx, f1_idx)
		work_faces[lo_idx] = merged_face
		work_faces.remove_at(hi_idx)
		dissolved_count += 1

	if dissolved_count == 0:
		return _fail(last_error)

	work_faces = _remove_collinear_two_valence_verts(work_verts, work_faces)
	var pruned: Dictionary = _prune_unused_vertices(work_verts, work_faces)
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

	var rem_pruned: Dictionary = _prune_unused_vertices(vertices, rem_faces)
	var det_pruned: Dictionary = _prune_unused_vertices(vertices, det_faces)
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
		var src_faces: Array[Dictionary] = _to_typed_faces(raw_f)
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
			var welded_idx: int = _weld_spatial_vertex(local_pt, merged_verts, spatial_grid, eps)
			if merged_verts.size() == prev_count:
				welded_count += 1
			remap[i] = welded_idx

		for f_dict: Dictionary in src_faces:
			var old_idx: PackedInt32Array = _get_face_indices(f_dict)
			var new_idx: PackedInt32Array = PackedInt32Array()
			for vi: int in old_idx:
				if vi >= 0 and vi < remap.size():
					new_idx.append(remap[vi])
			if flip_winding:
				new_idx = _reverse_indices(new_idx)
			new_idx = _dedup_consecutive(new_idx)
			if _count_unique_indices(new_idx) < 3:
				continue
			var cloned: Dictionary = _clone_face_with_indices(f_dict, new_idx)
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

	var pruned: Dictionary = _prune_unused_vertices(merged_verts, merged_faces)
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
	var uv_scale: Vector2 = _get_vec2(ref_face, "uv_scale", Vector2.ONE)
	var uv_offset: Vector2 = _get_vec2(ref_face, "uv_offset", Vector2.ZERO)
	var uv_rot: float = _get_float(ref_face, "uv_rotation", 0.0)

	var out_verts: PackedVector3Array = vertices.duplicate()
	var out_faces: Array[Dictionary] = _clone_faces(faces)
	var seg_count: int = components[0].size()
	var created: int = 0

	for i: int in range(seg_count):
		var a0: int = pts_a[i]
		var a1: int = pts_a[(i + 1) % pts_a.size()]
		var b0: int = pts_b[i]
		var b1: int = pts_b[(i + 1) % pts_b.size()]
		var quad: PackedInt32Array = _dedup_consecutive(PackedInt32Array([a1, a0, b0, b1]))
		if _count_unique_indices(quad) < 3:
			continue
		if _compute_face_normal(out_verts, quad).length_squared() < 1e-10:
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
	var work_faces: Array[Dictionary] = _clone_faces(faces)
	var new_edges: Array[Vector2i] = []
	var last_error: String = "Selected vertices do not share a face."

	for p_i: int in range(unique_verts.size() - 1):
		var va: int = unique_verts[p_i]
		var vb: int = unique_verts[p_i + 1]
		var split_any: bool = false
		var f_idx: int = 0
		while f_idx < work_faces.size():
			var f_dict: Dictionary = work_faces[f_idx]
			var loop: PackedInt32Array = _get_face_indices(f_dict)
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
				_count_unique_indices(loop1) >= 3
				and _count_unique_indices(loop2) >= 3
				and _compute_face_normal(work_verts, loop1).length_squared() >= 1e-10
				and _compute_face_normal(work_verts, loop2).length_squared() >= 1e-10
			):
				work_faces[f_idx] = _clone_face_with_indices(f_dict, loop1)
				work_faces.insert(f_idx + 1, _clone_face_with_indices(f_dict, loop2))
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
			var loop: PackedInt32Array = _get_face_indices(faces[cur_f])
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
		var loop: PackedInt32Array = _get_face_indices(f_dict)
		if ring_quads.has(f_idx):
			var split_res: Dictionary = _split_ring_quad(loop, ring_quads[f_idx], edge_mids)
			var q1: PackedInt32Array = split_res["q1"] as PackedInt32Array
			var q2: PackedInt32Array = split_res["q2"] as PackedInt32Array
			var cut_edge: Vector2i = split_res["cut_edge"] as Vector2i
			out_faces.append(_clone_face_with_indices(f_dict, q1))
			out_faces.append(_clone_face_with_indices(f_dict, q2))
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
			out_faces.append(_clone_face_with_indices(f_dict, updated))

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
	var out_faces: Array[Dictionary] = _clone_faces(faces)
	var changed: bool = true
	while changed:
		changed = false
		var neighbors: Dictionary[int, Array] = {}
		for f_dict: Dictionary in out_faces:
			var loop: PackedInt32Array = _get_face_indices(f_dict)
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
			var loop: PackedInt32Array = _get_face_indices(f_dict)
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
		var loop: PackedInt32Array = _get_face_indices(faces[i])
		var norm: Vector3 = _compute_face_normal(verts, loop)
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


## Welds [param pos] into [param verts] within [param eps] using a 3D spatial hash grid.
static func _weld_spatial_vertex(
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
static func _prune_unused_vertices(
	verts: PackedVector3Array,
	faces: Array[Dictionary],
) -> Dictionary:
	var used: Array[bool] = []
	used.resize(verts.size())
	used.fill(false)
	for f_dict: Dictionary in faces:
		for vi: int in _get_face_indices(f_dict):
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
		var old_idx: PackedInt32Array = _get_face_indices(f_dict)
		var new_idx: PackedInt32Array = PackedInt32Array()
		for vi: int in old_idx:
			if vi >= 0 and vi < remap.size() and remap[vi] >= 0:
				new_idx.append(remap[vi])
		if new_idx.size() >= 3:
			remapped_faces.append(_clone_face_with_indices(f_dict, new_idx))

	return {"vertices": compacted, "faces": remapped_faces}


## Returns all face indices containing undirected edge ([param u], [param v]).
static func _find_incident_faces(faces: Array[Dictionary], u: int, v: int) -> Array[int]:
	var out: Array[int] = []
	for f_idx: int in range(faces.size()):
		var loop: PackedInt32Array = _get_face_indices(faces[f_idx])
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
		var loop: PackedInt32Array = _get_face_indices(faces[f_idx])
		var n: int = loop.size()
		for i: int in range(n):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % n]
			if (a == u and b == v) or (a == v and b == u):
				out.append({"face_idx": f_idx, "a": a, "b": b})
	return out


## Computes Godot CW-winding outward polygon normal via Newell's method.
static func _compute_face_normal(verts: PackedVector3Array, loop: PackedInt32Array) -> Vector3:
	var n: Vector3 = Vector3.ZERO
	var count: int = loop.size()
	if count < 3:
		return Vector3.ZERO
	for i: int in range(count):
		var curr: Vector3 = verts[loop[i]]
		var nxt: Vector3 = verts[loop[(i + 1) % count]]
		n.x += (nxt.y - curr.y) * (curr.z + nxt.z)
		n.y += (nxt.z - curr.z) * (curr.x + nxt.x)
		n.z += (nxt.x - curr.x) * (curr.y + nxt.y)
	var len_sq: float = n.length_squared()
	if len_sq < 1e-12:
		return Vector3.ZERO
	return n / sqrt(len_sq)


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


## Removes consecutive duplicate vertex indices from a loop.
static func _dedup_consecutive(loop: PackedInt32Array) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for vi: int in loop:
		if out.is_empty() or out[out.size() - 1] != vi:
			out.append(vi)
	if out.size() > 1 and out[0] == out[out.size() - 1]:
		out.remove_at(out.size() - 1)
	return out


## Returns the count of distinct vertex indices in [param loop].
static func _count_unique_indices(loop: PackedInt32Array) -> int:
	var seen: Dictionary[int, bool] = {}
	for vi: int in loop:
		seen[vi] = true
	return seen.size()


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


## Deep-clones an Array[Dictionary] of faces.
static func _clone_faces(src: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f_dict: Dictionary in src:
		out.append(f_dict.duplicate(true))
	return out


## Duplicates a face dictionary while replacing its vertex index array.
static func _clone_face_with_indices(src: Dictionary, new_indices: PackedInt32Array) -> Dictionary:
	var raw_mat: Variant = src.get("material", null)
	var mat: Material = (
		raw_mat as Material
		if raw_mat is Material and is_instance_valid(raw_mat as Material)
		else null
	)
	return {
		"indices": new_indices,
		"material": mat,
		"uv_scale": _get_vec2(src, "uv_scale", Vector2.ONE),
		"uv_offset": _get_vec2(src, "uv_offset", Vector2.ZERO),
		"uv_rotation": _get_float(src, "uv_rotation", 0.0),
	}


## Converts an untyped Variant face list into Array[Dictionary].
static func _to_typed_faces(raw_list: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw_list is Array:
		for item: Variant in raw_list as Array:
			if item is Dictionary:
				out.append(item as Dictionary)
	return out


## Safely reads vertex indices from a face dictionary.
static func _get_face_indices(f_dict: Dictionary) -> PackedInt32Array:
	var raw: Variant = f_dict.get("indices", PackedInt32Array())
	if raw is PackedInt32Array:
		return raw
	return PackedInt32Array()


## Safely reads a Vector2 field from a dictionary.
static func _get_vec2(dict: Dictionary, key: String, fallback: Vector2) -> Vector2:
	var raw: Variant = dict.get(key, fallback)
	if raw is Vector2:
		return raw
	return fallback


## Safely reads a float field from a dictionary.
static func _get_float(dict: Dictionary, key: String, fallback: float) -> float:
	var raw: Variant = dict.get(key, fallback)
	if raw is float:
		return raw
	if raw is int:
		return float(raw)
	return fallback


## Builds a standardized failure dictionary with a user-readable error message.
static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}
