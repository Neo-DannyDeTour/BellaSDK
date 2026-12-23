@tool
class_name MolotokSelectionState
extends RefCounted
## Multi-brush and per-brush sub-object selection container for MolotokBrushTool.

## Currently selected [MolotokBrush] nodes in selection order.
var selected_brushes: Array[MolotokBrush] = []

var _primary_brush: MolotokBrush = null
var _verts_by_id: Dictionary[int, Array] = {}
var _edges_by_id: Dictionary[int, Array] = {}
var _faces_by_id: Dictionary[int, Array] = {}


## Returns a canonical undirected edge [Vector2i] with x < y, or Vector2i(-1, -1) if invalid.
static func canonical_edge(edge: Vector2i) -> Vector2i:
	if edge.x < 0 or edge.y < 0 or edge.x == edge.y:
		return Vector2i(-1, -1)
	return Vector2i(mini(edge.x, edge.y), maxi(edge.x, edge.y))


## Synchronizes [member selected_brushes] and prunes sub-object entries only for deselected brushes.
func sync_brushes(brushes: Array[MolotokBrush]) -> void:
	var next_brushes: Array[MolotokBrush] = []
	var keep_ids: Dictionary[int, bool] = {}
	for brush: MolotokBrush in brushes:
		if not is_instance_valid(brush):
			continue
		var bid: int = brush.get_instance_id()
		if not keep_ids.has(bid):
			keep_ids[bid] = true
			next_brushes.append(brush)

	selected_brushes = next_brushes
	_prune_unlisted_ids(_verts_by_id, keep_ids)
	_prune_unlisted_ids(_edges_by_id, keep_ids)
	_prune_unlisted_ids(_faces_by_id, keep_ids)

	if is_instance_valid(_primary_brush) and keep_ids.has(_primary_brush.get_instance_id()):
		return
	_primary_brush = selected_brushes[0] if not selected_brushes.is_empty() else null


## Returns all currently valid [MolotokBrush] nodes in [member selected_brushes].
func get_brushes() -> Array[MolotokBrush]:
	var valid: Array[MolotokBrush] = []
	for brush: MolotokBrush in selected_brushes:
		if is_instance_valid(brush):
			valid.append(brush)
	return valid


## Returns the active primary [MolotokBrush], or null if no valid brush is selected.
func get_primary_brush() -> MolotokBrush:
	if is_instance_valid(_primary_brush) and has_brush(_primary_brush):
		return _primary_brush
	for brush: MolotokBrush in selected_brushes:
		if is_instance_valid(brush):
			_primary_brush = brush
			return brush
	_primary_brush = null
	return null


## Marks [param brush] as the primary brush and ensures it is present in [member selected_brushes].
func set_primary_brush(brush: MolotokBrush) -> void:
	if not is_instance_valid(brush):
		_primary_brush = null
		return
	add_brush(brush)
	_primary_brush = brush


## Returns true if [param brush] is present in [member selected_brushes].
func has_brush(brush: MolotokBrush) -> bool:
	if not is_instance_valid(brush):
		return false
	return selected_brushes.has(brush)


## Ensures [param brush] is tracked in [member selected_brushes] without clearing other brushes.
func add_brush(brush: MolotokBrush) -> void:
	if not is_instance_valid(brush):
		return
	if not selected_brushes.has(brush):
		selected_brushes.append(brush)
	if not is_instance_valid(_primary_brush):
		_primary_brush = brush


## Returns selected vertex indices for [param brush].
func get_vertices(brush: MolotokBrush) -> Array[int]:
	var out: Array[int] = []
	if not is_instance_valid(brush):
		return out
	var bid: int = brush.get_instance_id()
	if not _verts_by_id.has(bid):
		return out
	for raw_v: Variant in _verts_by_id[bid]:
		if raw_v is int:
			out.append(raw_v as int)
	return out


## Returns true if [param vert_idx] is selected on [param brush].
func has_vertex(brush: MolotokBrush, vert_idx: int) -> bool:
	if not is_instance_valid(brush) or vert_idx < 0:
		return false
	var bid: int = brush.get_instance_id()
	if not _verts_by_id.has(bid):
		return false
	return _verts_by_id[bid].has(vert_idx)


## Replaces selected vertices on [param brush]; clears other brushes when [param clear_others].
func set_vertices(
	brush: MolotokBrush,
	verts: Array[int],
	clear_others: bool = false,
) -> void:
	if clear_others:
		_verts_by_id.clear()
	if not is_instance_valid(brush):
		return
	add_brush(brush)
	var bid: int = brush.get_instance_id()
	var cleaned: Array = []
	var seen: Dictionary[int, bool] = {}
	for vi: int in verts:
		if vi >= 0 and not seen.has(vi):
			seen[vi] = true
			cleaned.append(vi)
	if cleaned.is_empty():
		_verts_by_id.erase(bid)
	else:
		_verts_by_id[bid] = cleaned


## Adds [param vert_idx] to [param brush]'s vertex selection.
func add_vertex(brush: MolotokBrush, vert_idx: int) -> void:
	if not is_instance_valid(brush) or vert_idx < 0:
		return
	add_brush(brush)
	var bid: int = brush.get_instance_id()
	if not _verts_by_id.has(bid):
		_verts_by_id[bid] = []
	var arr: Array = _verts_by_id[bid]
	if not arr.has(vert_idx):
		arr.append(vert_idx)


## Removes [param vert_idx] from [param brush]'s vertex selection.
func remove_vertex(brush: MolotokBrush, vert_idx: int) -> void:
	if not is_instance_valid(brush) or vert_idx < 0:
		return
	var bid: int = brush.get_instance_id()
	if not _verts_by_id.has(bid):
		return
	var arr: Array = _verts_by_id[bid]
	var pos: int = arr.find(vert_idx)
	if pos >= 0:
		arr.remove_at(pos)
	if arr.is_empty():
		_verts_by_id.erase(bid)


## Toggles [param vert_idx] in [param brush]'s vertex selection.
func toggle_vertex(brush: MolotokBrush, vert_idx: int) -> void:
	if has_vertex(brush, vert_idx):
		remove_vertex(brush, vert_idx)
	else:
		add_vertex(brush, vert_idx)


## Returns the most recently selected vertex index on [param brush], or -1.
func get_last_vertex(brush: MolotokBrush) -> int:
	var verts: Array[int] = get_vertices(brush)
	return verts[verts.size() - 1] if not verts.is_empty() else -1


## Returns all valid brushes that have at least one selected vertex.
func get_brushes_with_vertices() -> Array[MolotokBrush]:
	var out: Array[MolotokBrush] = []
	for brush: MolotokBrush in selected_brushes:
		if is_instance_valid(brush):
			var bid: int = brush.get_instance_id()
			if _verts_by_id.has(bid) and not _verts_by_id[bid].is_empty():
				out.append(brush)
	return out


## Returns true if any brush has at least one selected vertex.
func has_any_vertices() -> bool:
	return not get_brushes_with_vertices().is_empty()


## Returns total number of selected vertices across all brushes.
func total_vertex_count() -> int:
	var total: int = 0
	for brush: MolotokBrush in get_brushes_with_vertices():
		total += _verts_by_id[brush.get_instance_id()].size()
	return total


## Returns selected canonical edges for [param brush].
func get_edges(brush: MolotokBrush) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not is_instance_valid(brush):
		return out
	var bid: int = brush.get_instance_id()
	if not _edges_by_id.has(bid):
		return out
	for raw_e: Variant in _edges_by_id[bid]:
		if raw_e is Vector2i:
			out.append(raw_e as Vector2i)
	return out


## Returns true if [param edge] (in either orientation) is selected on [param brush].
func has_edge(brush: MolotokBrush, edge: Vector2i) -> bool:
	if not is_instance_valid(brush):
		return false
	var canon: Vector2i = canonical_edge(edge)
	if canon.x < 0:
		return false
	var bid: int = brush.get_instance_id()
	if not _edges_by_id.has(bid):
		return false
	return _edges_by_id[bid].has(canon)


## Replaces selected edges on [param brush]; clears other brushes when [param clear_others].
func set_edges(
	brush: MolotokBrush,
	edges: Array[Vector2i],
	clear_others: bool = false,
) -> void:
	if clear_others:
		_edges_by_id.clear()
	if not is_instance_valid(brush):
		return
	add_brush(brush)
	var bid: int = brush.get_instance_id()
	var cleaned: Array = []
	var seen: Dictionary[Vector2i, bool] = {}
	for edge: Vector2i in edges:
		var canon: Vector2i = canonical_edge(edge)
		if canon.x >= 0 and not seen.has(canon):
			seen[canon] = true
			cleaned.append(canon)
	if cleaned.is_empty():
		_edges_by_id.erase(bid)
	else:
		_edges_by_id[bid] = cleaned


## Adds [param edge] (canonicalized) to [param brush]'s edge selection.
func add_edge(brush: MolotokBrush, edge: Vector2i) -> void:
	if not is_instance_valid(brush):
		return
	var canon: Vector2i = canonical_edge(edge)
	if canon.x < 0:
		return
	add_brush(brush)
	var bid: int = brush.get_instance_id()
	if not _edges_by_id.has(bid):
		_edges_by_id[bid] = []
	var arr: Array = _edges_by_id[bid]
	if not arr.has(canon):
		arr.append(canon)


## Removes [param edge] (canonicalized) from [param brush]'s edge selection.
func remove_edge(brush: MolotokBrush, edge: Vector2i) -> void:
	if not is_instance_valid(brush):
		return
	var canon: Vector2i = canonical_edge(edge)
	if canon.x < 0:
		return
	var bid: int = brush.get_instance_id()
	if not _edges_by_id.has(bid):
		return
	var arr: Array = _edges_by_id[bid]
	var pos: int = arr.find(canon)
	if pos >= 0:
		arr.remove_at(pos)
	if arr.is_empty():
		_edges_by_id.erase(bid)


## Toggles [param edge] in [param brush]'s edge selection.
func toggle_edge(brush: MolotokBrush, edge: Vector2i) -> void:
	if has_edge(brush, edge):
		remove_edge(brush, edge)
	else:
		add_edge(brush, edge)


## Returns the most recently selected canonical edge on [param brush], or Vector2i(-1, -1).
func get_last_edge(brush: MolotokBrush) -> Vector2i:
	var edges: Array[Vector2i] = get_edges(brush)
	return edges[edges.size() - 1] if not edges.is_empty() else Vector2i(-1, -1)


## Returns all valid brushes that have at least one selected edge.
func get_brushes_with_edges() -> Array[MolotokBrush]:
	var out: Array[MolotokBrush] = []
	for brush: MolotokBrush in selected_brushes:
		if is_instance_valid(brush):
			var bid: int = brush.get_instance_id()
			if _edges_by_id.has(bid) and not _edges_by_id[bid].is_empty():
				out.append(brush)
	return out


## Returns true if any brush has at least one selected edge.
func has_any_edges() -> bool:
	return not get_brushes_with_edges().is_empty()


## Returns total number of selected edges across all brushes.
func total_edge_count() -> int:
	var total: int = 0
	for brush: MolotokBrush in get_brushes_with_edges():
		total += _edges_by_id[brush.get_instance_id()].size()
	return total


## Returns selected face indices for [param brush].
func get_faces(brush: MolotokBrush) -> Array[int]:
	var out: Array[int] = []
	if not is_instance_valid(brush):
		return out
	var bid: int = brush.get_instance_id()
	if not _faces_by_id.has(bid):
		return out
	for raw_f: Variant in _faces_by_id[bid]:
		if raw_f is int:
			out.append(raw_f as int)
	return out


## Returns true if [param face_idx] is selected on [param brush].
func has_face(brush: MolotokBrush, face_idx: int) -> bool:
	if not is_instance_valid(brush) or face_idx < 0:
		return false
	var bid: int = brush.get_instance_id()
	if not _faces_by_id.has(bid):
		return false
	return _faces_by_id[bid].has(face_idx)


## Replaces selected faces on [param brush]; clears other brushes when [param clear_others].
func set_faces(
	brush: MolotokBrush,
	face_indices: Array[int],
	clear_others: bool = false,
) -> void:
	if clear_others:
		_faces_by_id.clear()
	if not is_instance_valid(brush):
		return
	add_brush(brush)
	var bid: int = brush.get_instance_id()
	var cleaned: Array = []
	var seen: Dictionary[int, bool] = {}
	for fi: int in face_indices:
		if fi >= 0 and not seen.has(fi):
			seen[fi] = true
			cleaned.append(fi)
	if cleaned.is_empty():
		_faces_by_id.erase(bid)
	else:
		_faces_by_id[bid] = cleaned


## Adds [param face_idx] to [param brush]'s face selection.
func add_face(brush: MolotokBrush, face_idx: int) -> void:
	if not is_instance_valid(brush) or face_idx < 0:
		return
	add_brush(brush)
	var bid: int = brush.get_instance_id()
	if not _faces_by_id.has(bid):
		_faces_by_id[bid] = []
	var arr: Array = _faces_by_id[bid]
	if not arr.has(face_idx):
		arr.append(face_idx)


## Removes [param face_idx] from [param brush]'s face selection.
func remove_face(brush: MolotokBrush, face_idx: int) -> void:
	if not is_instance_valid(brush) or face_idx < 0:
		return
	var bid: int = brush.get_instance_id()
	if not _faces_by_id.has(bid):
		return
	var arr: Array = _faces_by_id[bid]
	var pos: int = arr.find(face_idx)
	if pos >= 0:
		arr.remove_at(pos)
	if arr.is_empty():
		_faces_by_id.erase(bid)


## Toggles [param face_idx] in [param brush]'s face selection.
func toggle_face(brush: MolotokBrush, face_idx: int) -> void:
	if has_face(brush, face_idx):
		remove_face(brush, face_idx)
	else:
		add_face(brush, face_idx)


## Returns the most recently selected face index on [param brush], or -1.
func get_last_face(brush: MolotokBrush) -> int:
	var face_list: Array[int] = get_faces(brush)
	return face_list[face_list.size() - 1] if not face_list.is_empty() else -1


## Returns all valid brushes that have at least one selected face.
func get_brushes_with_faces() -> Array[MolotokBrush]:
	var out: Array[MolotokBrush] = []
	for brush: MolotokBrush in selected_brushes:
		if is_instance_valid(brush):
			var bid: int = brush.get_instance_id()
			if _faces_by_id.has(bid) and not _faces_by_id[bid].is_empty():
				out.append(brush)
	return out


## Returns true if any brush has at least one selected face.
func has_any_faces() -> bool:
	return not get_brushes_with_faces().is_empty()


## Returns total number of selected faces across all brushes.
func total_face_count() -> int:
	var total: int = 0
	for brush: MolotokBrush in get_brushes_with_faces():
		total += _faces_by_id[brush.get_instance_id()].size()
	return total


## Clears all selected vertices across all brushes.
func clear_vertices() -> void:
	_verts_by_id.clear()


## Clears all selected edges across all brushes.
func clear_edges() -> void:
	_edges_by_id.clear()


## Clears all selected faces across all brushes.
func clear_faces() -> void:
	_faces_by_id.clear()


## Clears all vertex, edge, and face selections while keeping [member selected_brushes].
func clear_subobjects() -> void:
	_verts_by_id.clear()
	_edges_by_id.clear()
	_faces_by_id.clear()


## Clears all sub-object entries for a specific [param brush].
func clear_brush_subobjects(brush: MolotokBrush) -> void:
	if not is_instance_valid(brush):
		return
	var bid: int = brush.get_instance_id()
	_verts_by_id.erase(bid)
	_edges_by_id.erase(bid)
	_faces_by_id.erase(bid)


## Clears all brushes and all sub-object selections.
func clear_all() -> void:
	selected_brushes.clear()
	_primary_brush = null
	clear_subobjects()


## Removes any dictionary entries whose key is not present in [param keep_ids].
func _prune_unlisted_ids(map: Dictionary[int, Array], keep_ids: Dictionary[int, bool]) -> void:
	var stale: Array[int] = []
	for bid: int in map.keys():
		if not keep_ids.has(bid):
			stale.append(bid)
	for bid: int in stale:
		map.erase(bid)
