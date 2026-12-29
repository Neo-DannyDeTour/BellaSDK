@tool
class_name MolotokTopologyQuery
extends RefCounted
## Stateless on-demand B-Rep topology queries for MolotokBrush smart selection workflows.

## Default plane distance tolerance in meters for coplanar flood-fill queries.
const COPLANAR_PLANE_EPS: float = 0.005


## Builds temporary vertex/edge/face adjacency maps from [param vertices] and [param faces].
static func build_adjacency(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
) -> Dictionary:
	var v_count: int = vertices.size()
	var f_count: int = faces.size()
	var face_loops: Array[PackedInt32Array] = []
	var face_edges: Array[Array] = []
	var face_normals: Array[Vector3] = []
	var face_centers: Array[Vector3] = []
	var edge_to_faces: Dictionary[Vector2i, Array] = {}
	var vert_to_faces: Dictionary[int, Array] = {}
	var vert_to_edges: Dictionary[int, Array] = {}
	var unique_edges: Array[Vector2i] = []

	for f_idx: int in range(f_count):
		var loop: PackedInt32Array = _get_face_indices(faces[f_idx])
		face_loops.append(loop)
		face_normals.append(_compute_face_normal(vertices, loop))
		face_centers.append(_compute_face_center(vertices, loop))
		var f_edge_list: Array = []
		var count: int = loop.size()
		for i: int in range(count):
			var a: int = loop[i]
			var b: int = loop[(i + 1) % count]
			if a >= 0 and a < v_count:
				if not vert_to_faces.has(a):
					vert_to_faces[a] = []
				if not vert_to_faces[a].has(f_idx):
					vert_to_faces[a].append(f_idx)
			if a < 0 or a >= v_count or b < 0 or b >= v_count or a == b:
				continue
			var canon: Vector2i = Vector2i(mini(a, b), maxi(a, b))
			if not f_edge_list.has(canon):
				f_edge_list.append(canon)
			if not edge_to_faces.has(canon):
				edge_to_faces[canon] = []
				unique_edges.append(canon)
			if not edge_to_faces[canon].has(f_idx):
				edge_to_faces[canon].append(f_idx)
			for endpoint: int in [canon.x, canon.y]:
				if not vert_to_edges.has(endpoint):
					vert_to_edges[endpoint] = []
				if not vert_to_edges[endpoint].has(canon):
					vert_to_edges[endpoint].append(canon)
		face_edges.append(f_edge_list)

	return {
		"vert_count": v_count,
		"face_count": f_count,
		"face_loops": face_loops,
		"face_edges": face_edges,
		"face_normals": face_normals,
		"face_centers": face_centers,
		"edge_to_faces": edge_to_faces,
		"vert_to_faces": vert_to_faces,
		"vert_to_edges": vert_to_edges,
		"unique_edges": unique_edges,
	}


## Computes the topological edge loop passing through [param seed_edge] on [param brush].
static func get_edge_loop(brush: MolotokBrush, seed_edge: Vector2i) -> Array[Vector2i]:
	if not is_instance_valid(brush):
		return []
	return compute_edge_loop(brush.vertices, brush.faces, seed_edge)


## Computes the topological edge loop passing through [param seed_edge] from raw B-Rep arrays.
static func compute_edge_loop(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	seed_edge: Vector2i,
) -> Array[Vector2i]:
	var canon: Vector2i = MolotokSelectionState.canonical_edge(seed_edge)
	if canon.x < 0 or vertices.is_empty() or faces.is_empty():
		return []
	var adj: Dictionary = build_adjacency(vertices, faces)
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]
	if not edge_to_faces.has(canon):
		return []

	var result: Array[Vector2i] = [canon]
	var visited: Dictionary[Vector2i, bool] = {canon: true}
	_walk_edge_loop_dir(adj, canon, canon.y, result, visited)
	_walk_edge_loop_dir(adj, canon, canon.x, result, visited)
	return result


## Computes the quad-strip edge ring(s) starting from [param seed_edges] on [param brush].
static func get_edge_ring(
	brush: MolotokBrush,
	seed_edges: Array[Vector2i],
) -> Array[Vector2i]:
	if not is_instance_valid(brush):
		return []
	return compute_edge_ring(brush.vertices, brush.faces, seed_edges)


## Computes the quad-strip edge ring(s) from raw B-Rep arrays.
static func compute_edge_ring(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	seed_edges: Array[Vector2i],
) -> Array[Vector2i]:
	if seed_edges.is_empty() or vertices.is_empty() or faces.is_empty():
		return []
	var adj: Dictionary = build_adjacency(vertices, faces)
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]
	var face_loops: Array[PackedInt32Array] = adj["face_loops"]

	var result: Array[Vector2i] = []
	var visited_edges: Dictionary[Vector2i, bool] = {}
	var queue: Array[Vector2i] = []

	for raw_e: Vector2i in seed_edges:
		var canon: Vector2i = MolotokSelectionState.canonical_edge(raw_e)
		if canon.x >= 0 and edge_to_faces.has(canon) and not visited_edges.has(canon):
			visited_edges[canon] = true
			result.append(canon)
			queue.append(canon)

	var head: int = 0
	while head < queue.size():
		var curr: Vector2i = queue[head]
		head += 1
		var inc_faces: Array = edge_to_faces.get(curr, [])
		for raw_f: Variant in inc_faces:
			if not (raw_f is int):
				continue
			var f_idx: int = raw_f as int
			var loop: PackedInt32Array = face_loops[f_idx]
			if loop.size() != 4:
				continue
			var opp: Vector2i = _quad_opposite_edge(loop, curr)
			if opp.x >= 0 and edge_to_faces.has(opp) and not visited_edges.has(opp):
				visited_edges[opp] = true
				result.append(opp)
				queue.append(opp)

	return result


## Returns all faces edge-connected to [param seed_face] on [param brush].
static func get_connected_faces(brush: MolotokBrush, seed_face: int) -> Array[int]:
	if not is_instance_valid(brush):
		return []
	return compute_connected_faces(brush.vertices, brush.faces, seed_face)


## Returns all faces edge-connected to [param seed_face] from raw B-Rep arrays.
static func compute_connected_faces(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	seed_face: int,
) -> Array[int]:
	if seed_face < 0 or seed_face >= faces.size():
		return []
	var adj: Dictionary = build_adjacency(vertices, faces)
	var face_edges: Array[Array] = adj["face_edges"]
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]

	var visited: Dictionary[int, bool] = {seed_face: true}
	var queue: Array[int] = [seed_face]
	var head: int = 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		for raw_e: Variant in face_edges[cur]:
			if not (raw_e is Vector2i):
				continue
			var inc: Array = edge_to_faces.get(raw_e as Vector2i, [])
			for raw_n: Variant in inc:
				if raw_n is int:
					var nf: int = raw_n as int
					if not visited.has(nf):
						visited[nf] = true
						queue.append(nf)

	queue.sort()
	return queue


## Flood-fills edge-adjacent faces coplanar with [param seed_face] on [param brush].
static func get_coplanar_faces(
	brush: MolotokBrush,
	seed_face: int,
	dot_threshold: float = MolotokBrush.COPLANAR_DOT,
	plane_eps: float = COPLANAR_PLANE_EPS,
) -> Array[int]:
	if not is_instance_valid(brush):
		return []
	return compute_coplanar_faces(brush.vertices, brush.faces, seed_face, dot_threshold, plane_eps)


## Flood-fills edge-adjacent coplanar faces from raw B-Rep arrays.
static func compute_coplanar_faces(
	vertices: PackedVector3Array,
	faces: Array[Dictionary],
	seed_face: int,
	dot_threshold: float = MolotokBrush.COPLANAR_DOT,
	plane_eps: float = COPLANAR_PLANE_EPS,
) -> Array[int]:
	if seed_face < 0 or seed_face >= faces.size():
		return []
	var adj: Dictionary = build_adjacency(vertices, faces)
	var face_edges: Array[Array] = adj["face_edges"]
	var face_normals: Array[Vector3] = adj["face_normals"]
	var face_centers: Array[Vector3] = adj["face_centers"]
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]

	var seed_norm: Vector3 = face_normals[seed_face]
	if seed_norm.length_squared() < 1e-10:
		return [seed_face]
	var seed_center: Vector3 = face_centers[seed_face]

	var visited: Dictionary[int, bool] = {seed_face: true}
	var queue: Array[int] = [seed_face]
	var head: int = 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		for raw_e: Variant in face_edges[cur]:
			if not (raw_e is Vector2i):
				continue
			var inc: Array = edge_to_faces.get(raw_e as Vector2i, [])
			for raw_n: Variant in inc:
				if not (raw_n is int):
					continue
				var nf: int = raw_n as int
				if visited.has(nf):
					continue
				var n_norm: Vector3 = face_normals[nf]
				if n_norm.length_squared() < 1e-10:
					continue
				if n_norm.dot(seed_norm) < dot_threshold:
					continue
				var plane_dist: float = absf((face_centers[nf] - seed_center).dot(seed_norm))
				if plane_dist > plane_eps:
					continue
				visited[nf] = true
				queue.append(nf)

	queue.sort()
	return queue


## Expands [param selected_verts] by one topological edge step on [param brush].
static func grow_vertices(brush: MolotokBrush, selected_verts: Array[int]) -> Array[int]:
	if not is_instance_valid(brush) or selected_verts.is_empty():
		return []
	var adj: Dictionary = build_adjacency(brush.vertices, brush.faces)
	var vert_to_edges: Dictionary[int, Array] = adj["vert_to_edges"]
	var out_set: Dictionary[int, bool] = {}
	for vi: int in selected_verts:
		if vi < 0 or vi >= brush.vertices.size():
			continue
		out_set[vi] = true
		var inc_edges: Array = vert_to_edges.get(vi, [])
		for raw_e: Variant in inc_edges:
			if raw_e is Vector2i:
				var e: Vector2i = raw_e as Vector2i
				out_set[e.x] = true
				out_set[e.y] = true
	return _sorted_int_keys(out_set)


## Shrinks [param selected_verts] by removing boundary vertices with unselected neighbors.
static func shrink_vertices(brush: MolotokBrush, selected_verts: Array[int]) -> Array[int]:
	if not is_instance_valid(brush) or selected_verts.is_empty():
		return []
	var adj: Dictionary = build_adjacency(brush.vertices, brush.faces)
	var vert_to_edges: Dictionary[int, Array] = adj["vert_to_edges"]
	var sel_set: Dictionary[int, bool] = {}
	for vi: int in selected_verts:
		if vi >= 0 and vi < brush.vertices.size():
			sel_set[vi] = true

	var out: Array[int] = []
	for vi: int in sel_set.keys():
		var inc_edges: Array = vert_to_edges.get(vi, [])
		if inc_edges.is_empty():
			continue
		var all_neighbors_selected: bool = true
		for raw_e: Variant in inc_edges:
			if raw_e is Vector2i:
				var e: Vector2i = raw_e as Vector2i
				var other: int = e.y if e.x == vi else e.x
				if not sel_set.has(other):
					all_neighbors_selected = false
					break
		if all_neighbors_selected:
			out.append(vi)
	out.sort()
	return out


## Expands [param selected_edges] to include all vertex-adjacent edges on [param brush].
static func grow_edges(brush: MolotokBrush, selected_edges: Array[Vector2i]) -> Array[Vector2i]:
	if not is_instance_valid(brush) or selected_edges.is_empty():
		return []
	var adj: Dictionary = build_adjacency(brush.vertices, brush.faces)
	var vert_to_edges: Dictionary[int, Array] = adj["vert_to_edges"]
	var out_set: Dictionary[Vector2i, bool] = {}
	var out: Array[Vector2i] = []
	for raw_e: Vector2i in selected_edges:
		var canon: Vector2i = MolotokSelectionState.canonical_edge(raw_e)
		if canon.x < 0:
			continue
		if not out_set.has(canon):
			out_set[canon] = true
			out.append(canon)
		for ep: int in [canon.x, canon.y]:
			var inc: Array = vert_to_edges.get(ep, [])
			for raw_n: Variant in inc:
				if raw_n is Vector2i:
					var ne: Vector2i = raw_n as Vector2i
					if not out_set.has(ne):
						out_set[ne] = true
						out.append(ne)
	return out


## Shrinks [param selected_edges] by removing edges with any unselected vertex-adjacent edge.
static func shrink_edges(brush: MolotokBrush, selected_edges: Array[Vector2i]) -> Array[Vector2i]:
	if not is_instance_valid(brush) or selected_edges.is_empty():
		return []
	var adj: Dictionary = build_adjacency(brush.vertices, brush.faces)
	var vert_to_edges: Dictionary[int, Array] = adj["vert_to_edges"]
	var sel_set: Dictionary[Vector2i, bool] = {}
	for raw_e: Vector2i in selected_edges:
		var canon: Vector2i = MolotokSelectionState.canonical_edge(raw_e)
		if canon.x >= 0:
			sel_set[canon] = true

	var out: Array[Vector2i] = []
	for e: Vector2i in sel_set.keys():
		var all_adj_selected: bool = true
		for ep: int in [e.x, e.y]:
			var inc: Array = vert_to_edges.get(ep, [])
			for raw_n: Variant in inc:
				if raw_n is Vector2i and not sel_set.has(raw_n as Vector2i):
					all_adj_selected = false
					break
			if not all_adj_selected:
				break
		if all_adj_selected:
			out.append(e)
	return out


## Expands [param selected_faces] to include all edge-adjacent faces on [param brush].
static func grow_faces(brush: MolotokBrush, selected_faces: Array[int]) -> Array[int]:
	if not is_instance_valid(brush) or selected_faces.is_empty():
		return []
	var adj: Dictionary = build_adjacency(brush.vertices, brush.faces)
	var face_edges: Array[Array] = adj["face_edges"]
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]
	var out_set: Dictionary[int, bool] = {}
	for fi: int in selected_faces:
		if fi < 0 or fi >= brush.faces.size():
			continue
		out_set[fi] = true
		for raw_e: Variant in face_edges[fi]:
			if raw_e is Vector2i:
				var inc: Array = edge_to_faces.get(raw_e as Vector2i, [])
				for raw_n: Variant in inc:
					if raw_n is int:
						out_set[raw_n as int] = true
	return _sorted_int_keys(out_set)


## Shrinks [param selected_faces] by removing faces with any unselected edge-adjacent neighbor.
static func shrink_faces(brush: MolotokBrush, selected_faces: Array[int]) -> Array[int]:
	if not is_instance_valid(brush) or selected_faces.is_empty():
		return []
	var adj: Dictionary = build_adjacency(brush.vertices, brush.faces)
	var face_edges: Array[Array] = adj["face_edges"]
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]
	var sel_set: Dictionary[int, bool] = {}
	for fi: int in selected_faces:
		if fi >= 0 and fi < brush.faces.size():
			sel_set[fi] = true

	var out: Array[int] = []
	for fi: int in sel_set.keys():
		var all_nbrs_selected: bool = true
		for raw_e: Variant in face_edges[fi]:
			if raw_e is Vector2i:
				var inc: Array = edge_to_faces.get(raw_e as Vector2i, [])
				for raw_n: Variant in inc:
					if raw_n is int and not sel_set.has(raw_n as int):
						all_nbrs_selected = false
						break
			if not all_nbrs_selected:
				break
		if all_nbrs_selected:
			out.append(fi)
	out.sort()
	return out


## Returns the complement of [param selected_verts] across all vertices of [param brush].
static func invert_vertices(brush: MolotokBrush, selected_verts: Array[int]) -> Array[int]:
	if not is_instance_valid(brush):
		return []
	var sel_set: Dictionary[int, bool] = {}
	for vi: int in selected_verts:
		sel_set[vi] = true
	var out: Array[int] = []
	for vi: int in range(brush.vertices.size()):
		if not sel_set.has(vi):
			out.append(vi)
	return out


## Returns the complement of [param selected_edges] across all unique edges of [param brush].
static func invert_edges(brush: MolotokBrush, selected_edges: Array[Vector2i]) -> Array[Vector2i]:
	if not is_instance_valid(brush):
		return []
	var sel_set: Dictionary[Vector2i, bool] = {}
	for raw_e: Vector2i in selected_edges:
		var canon: Vector2i = MolotokSelectionState.canonical_edge(raw_e)
		if canon.x >= 0:
			sel_set[canon] = true
	var out: Array[Vector2i] = []
	for edge: Vector2i in brush.get_unique_edges():
		if not sel_set.has(edge):
			out.append(edge)
	return out


## Returns the complement of [param selected_faces] across all faces of [param brush].
static func invert_faces(brush: MolotokBrush, selected_faces: Array[int]) -> Array[int]:
	if not is_instance_valid(brush):
		return []
	var sel_set: Dictionary[int, bool] = {}
	for fi: int in selected_faces:
		sel_set[fi] = true
	var out: Array[int] = []
	for fi: int in range(brush.faces.size()):
		if not sel_set.has(fi):
			out.append(fi)
	return out


## Returns every face index [0 .. faces.size() - 1] on [param brush].
static func get_all_faces(brush: MolotokBrush) -> Array[int]:
	var out: Array[int] = []
	if not is_instance_valid(brush):
		return out
	for fi: int in range(brush.faces.size()):
		out.append(fi)
	return out


## Converts [param selected_edges] on [param brush] to faces (prefers faces with >=2 edges).
static func convert_edges_to_faces(
	brush: MolotokBrush,
	selected_edges: Array[Vector2i],
) -> Array[int]:
	if not is_instance_valid(brush) or selected_edges.is_empty():
		return []
	var adj: Dictionary = build_adjacency(brush.vertices, brush.faces)
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]
	var face_hit_counts: Dictionary[int, int] = {}
	var seen_edges: Dictionary[Vector2i, bool] = {}

	for raw_e: Vector2i in selected_edges:
		var canon: Vector2i = MolotokSelectionState.canonical_edge(raw_e)
		if canon.x < 0 or seen_edges.has(canon):
			continue
		seen_edges[canon] = true
		var inc: Array = edge_to_faces.get(canon, [])
		for raw_f: Variant in inc:
			if raw_f is int:
				var fi: int = raw_f as int
				face_hit_counts[fi] = int(face_hit_counts.get(fi, 0)) + 1

	var multi_edge_faces: Array[int] = []
	var any_edge_faces: Array[int] = []
	for fi: int in face_hit_counts.keys():
		any_edge_faces.append(fi)
		if face_hit_counts[fi] >= 2:
			multi_edge_faces.append(fi)

	if seen_edges.size() >= 2 and not multi_edge_faces.is_empty():
		multi_edge_faces.sort()
		return multi_edge_faces
	any_edge_faces.sort()
	return any_edge_faces


## Converts [param selected_verts] on [param brush] to faces (prefers fully-selected faces).
static func convert_vertices_to_faces(
	brush: MolotokBrush,
	selected_verts: Array[int],
) -> Array[int]:
	if not is_instance_valid(brush) or selected_verts.is_empty():
		return []
	var sel_set: Dictionary[int, bool] = {}
	for vi: int in selected_verts:
		sel_set[vi] = true

	var full_faces: Array[int] = []
	var touched_faces: Array[int] = []
	for fi: int in range(brush.faces.size()):
		var loop: PackedInt32Array = _get_face_indices(brush.faces[fi])
		if loop.is_empty():
			continue
		var hit_count: int = 0
		for vi: int in loop:
			if sel_set.has(vi):
				hit_count += 1
		if hit_count > 0:
			touched_faces.append(fi)
			if hit_count == loop.size():
				full_faces.append(fi)

	return full_faces if not full_faces.is_empty() else touched_faces


## Walks one direction of an edge loop starting from [param start_edge] toward [param curr_vert].
static func _walk_edge_loop_dir(
	adj: Dictionary,
	start_edge: Vector2i,
	start_vert: int,
	result: Array[Vector2i],
	visited: Dictionary[Vector2i, bool],
) -> void:
	var curr_edge: Vector2i = start_edge
	var curr_vert: int = start_vert
	var max_steps: int = (adj["unique_edges"] as Array).size() + 1

	for _step: int in range(max_steps):
		var next_edge: Vector2i = _next_loop_edge_at_vertex(adj, curr_edge, curr_vert)
		if next_edge.x < 0 or visited.has(next_edge):
			break
		visited[next_edge] = true
		result.append(next_edge)
		curr_vert = next_edge.y if next_edge.x == curr_vert else next_edge.x
		curr_edge = next_edge


## Resolves the continuing edge-loop edge at [param vertex_idx] coming from [param curr_edge].
static func _next_loop_edge_at_vertex(
	adj: Dictionary,
	curr_edge: Vector2i,
	vertex_idx: int,
) -> Vector2i:
	var edge_to_faces: Dictionary[Vector2i, Array] = adj["edge_to_faces"]
	var vert_to_edges: Dictionary[int, Array] = adj["vert_to_edges"]
	var face_loops: Array[PackedInt32Array] = adj["face_loops"]
	var face_edges: Array[Array] = adj["face_edges"]

	var inc_edges: Array = vert_to_edges.get(vertex_idx, [])
	var curr_faces: Array = edge_to_faces.get(curr_edge, [])

	# Boundary edge loop continuation: follow the unique other boundary edge at this vertex.
	if curr_faces.size() == 1:
		var bnd_candidates: Array[Vector2i] = []
		for raw_e: Variant in inc_edges:
			if raw_e is Vector2i:
				var cand: Vector2i = raw_e as Vector2i
				if cand != curr_edge and (edge_to_faces.get(cand, []) as Array).size() == 1:
					bnd_candidates.append(cand)
		return bnd_candidates[0] if bnd_candidates.size() == 1 else Vector2i(-1, -1)

	# Standard valence-4 quad grid intersection: pick the unique edge sharing no face with curr.
	if inc_edges.size() == 4 and curr_faces.size() == 2:
		var opposite_candidates: Array[Vector2i] = []
		for raw_e: Variant in inc_edges:
			if raw_e is Vector2i:
				var cand: Vector2i = raw_e as Vector2i
				if cand == curr_edge:
					continue
				if not _shares_any_face(curr_faces, edge_to_faces.get(cand, [])):
					opposite_candidates.append(cand)
		if opposite_candidates.size() == 1:
			return opposite_candidates[0]

	# N-gon cap rim continuation (e.g. cylinder or arch perimeter): follow the N-gon's other edge.
	if inc_edges.size() == 3 and curr_faces.size() == 2:
		var ngon_face: int = -1
		var ngon_count: int = 0
		for raw_f: Variant in curr_faces:
			if raw_f is int:
				var fi: int = raw_f as int
				if face_loops[fi].size() > 4:
					ngon_face = fi
					ngon_count += 1
		if ngon_count == 1 and ngon_face >= 0:
			var ngon_edges: Array = face_edges[ngon_face]
			for raw_e: Variant in inc_edges:
				if raw_e is Vector2i:
					var cand: Vector2i = raw_e as Vector2i
					if cand != curr_edge and ngon_edges.has(cand):
						return cand

	return Vector2i(-1, -1)


## Returns the edge opposite [param edge] in a 4-vertex quad [param loop], or Vector2i(-1, -1).
static func _quad_opposite_edge(loop: PackedInt32Array, edge: Vector2i) -> Vector2i:
	if loop.size() != 4:
		return Vector2i(-1, -1)
	for i: int in range(4):
		var a: int = loop[i]
		var b: int = loop[(i + 1) % 4]
		if (a == edge.x and b == edge.y) or (a == edge.y and b == edge.x):
			var oa: int = loop[(i + 2) % 4]
			var ob: int = loop[(i + 3) % 4]
			return MolotokSelectionState.canonical_edge(Vector2i(oa, ob))
	return Vector2i(-1, -1)


## Returns true if two face-index arrays share at least one face index.
static func _shares_any_face(faces_a: Array, faces_b: Array) -> bool:
	for fa: Variant in faces_a:
		if faces_b.has(fa):
			return true
	return false


## Extracts typed PackedInt32Array indices from a face dictionary.
static func _get_face_indices(face_dict: Dictionary) -> PackedInt32Array:
	var raw: Variant = face_dict.get("indices", PackedInt32Array())
	if raw is PackedInt32Array:
		return raw as PackedInt32Array
	return PackedInt32Array()


## Computes Newell unit normal for a face index loop.
static func _compute_face_normal(
	vertices: PackedVector3Array,
	loop: PackedInt32Array,
) -> Vector3:
	var count: int = loop.size()
	var v_count: int = vertices.size()
	if count < 3:
		return Vector3.ZERO
	var n: Vector3 = Vector3.ZERO
	for i: int in range(count):
		var ia: int = loop[i]
		var ib: int = loop[(i + 1) % count]
		if ia < 0 or ia >= v_count or ib < 0 or ib >= v_count:
			return Vector3.ZERO
		var a: Vector3 = vertices[ia]
		var b: Vector3 = vertices[ib]
		n.x += (a.y - b.y) * (a.z + b.z)
		n.y += (a.z - b.z) * (a.x + b.x)
		n.z += (a.x - b.x) * (a.y + b.y)
	if n.length_squared() < 1e-10:
		return Vector3.ZERO
	return n.normalized()


## Computes the vertex centroid for a face index loop.
static func _compute_face_center(
	vertices: PackedVector3Array,
	loop: PackedInt32Array,
) -> Vector3:
	var count: int = loop.size()
	var v_count: int = vertices.size()
	if count == 0:
		return Vector3.ZERO
	var sum: Vector3 = Vector3.ZERO
	var valid: int = 0
	for vi: int in loop:
		if vi >= 0 and vi < v_count:
			sum += vertices[vi]
			valid += 1
	return sum / float(valid) if valid > 0 else Vector3.ZERO


## Returns sorted integer keys from a Dictionary[int, bool] set.
static func _sorted_int_keys(set_dict: Dictionary[int, bool]) -> Array[int]:
	var out: Array[int] = []
	for k: int in set_dict.keys():
		out.append(k)
	out.sort()
	return out
