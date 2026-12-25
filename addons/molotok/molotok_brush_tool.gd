@tool
class_name MolotokBrushTool
extends RefCounted
## Interactive 3D brush modeling controller for B-Rep primitives, sub-object, and CSG tools.

## Emitted when the active brush tool mode changes.
signal mode_changed(mode: int)

## Emitted when a legacy wall cut or B-Rep arch is selected/updated.
signal cut_selected(brush: MolotokWallBrush, cut_idx: int, arch_height: float, arch_steps: int)

## Emitted when the active brush face material changes via picker or Shift+RMB eyedropper.
signal active_material_changed(material: Material)

## Active brush modeling tool modes.
enum ToolMode {
	NONE,
	SELECT,
	WALL,
	FLOOR,
	BOX,
	WEDGE,
	CYLINDER,
	ARCH_PRIMITIVE,
	SPHERE,
	STAIRS,
	VERTEX,
	EDGE,
	FACE_PUSH_PULL,
	CUT,
	CLIP,
	ARC,
	PIPE,
}

## Default wall height in meters when drawing a new wall or arch brush.
const DEFAULT_WALL_HEIGHT: float = 3.0

## Default wall depth in meters when drawing a new wall brush.
const DEFAULT_WALL_DEPTH: float = 0.25

## Snap step in meters used for Push/Pull and Arc interactive dragging.
const FINE_DRAG_STEP: float = 0.05

## Screen-space pixel radius for picking vertices and edges.
const SUBOBJECT_PICK_PX: float = 16.0

## Highlight color for inactive outlines and vertices.
const COLOR_CUT_IDLE: Color = Color(0.25, 0.85, 1.0, 0.95)

## Highlight color for the selected or hovered face/edge/vertex.
const COLOR_CUT_ACTIVE: Color = Color(1.0, 0.85, 0.15, 1.0)

## Highlight color for the top edge / arch zone in Arc mode.
const COLOR_TOP_EDGE: Color = Color(0.2, 1.0, 0.45, 1.0)

## Highlight color for live creation, cut, and clip previews.
const COLOR_PREVIEW: Color = Color(0.2, 0.95, 1.0, 1.0)

## Highlight color for clip plane lines.
const COLOR_CLIP_LINE: Color = Color(1.0, 0.35, 0.25, 1.0)

## Small normal offset in meters so 3D highlight lines do not Z-fight with faces.
const OVERLAY_Z_OFFSET: float = 0.006

var _mode: ToolMode = ToolMode.NONE
var _grid_step: float = MolotokGridMath.DEFAULT_GRID_STEP
var _elevation_y: float = 0.0
var _clip_keep_mode: int = MolotokBrush.KEEP_BOTH
var _active_material: Material = MolotokBrush.DEFAULT_BRUSH_MATERIAL
var _texture_lock: bool = false

var _selection_state: MolotokSelectionState = MolotokSelectionState.new()
var _selected_brush: MolotokWallBrush = null
var _selected_cut_idx: int = -1

var _selected_face_idx: int:
	get:
		var pb: MolotokBrush = get_selected_poly_brush()
		return _selection_state.get_last_face(pb) if is_instance_valid(pb) else -1
	set(value):
		var pb: MolotokBrush = get_selected_poly_brush()
		if not is_instance_valid(pb):
			return
		if value < 0:
			_selection_state.clear_faces()
		else:
			_selection_state.set_faces(pb, [value], true)

var _hovered_poly_brush: MolotokBrush = null
var _hovered_brush: MolotokWallBrush = null
var _hovered_cut_idx: int = -1
var _hovered_near_top: bool = false
var _hovered_vert_idx: int = -1
var _hovered_edge: Vector2i = Vector2i(-1, -1)
var _hovered_face_idx: int = -1

var _overlay: MolotokOverlayHelper = MolotokOverlayHelper.new(&"MolotokBrushOverlay")

var _create_dragging: bool = false
var _create_start_pt: Vector3 = Vector3.ZERO
var _create_end_pt: Vector3 = Vector3.ZERO
var _create_height: float = DEFAULT_WALL_HEIGHT
var _create_angle_step: float = 90.0
var _create_last_mouse_y: float = 0.0
var _create_preview: MolotokBrush = null

var _vert_dragging: bool = false
var _vert_drag_snapshots: Array[Dictionary] = []
var _vert_start_hit: Vector3 = Vector3.ZERO
var _vert_drag_plane: Plane = Plane(Vector3.UP, 0.0)

var _edge_dragging: bool = false
var _edge_drag_snapshots: Array[Dictionary] = []
var _edge_start_hit: Vector3 = Vector3.ZERO
var _edge_drag_plane: Plane = Plane(Vector3.UP, 0.0)

var _cut_dragging: bool = false
var _cut_is_poly: bool = false
var _cut_poly_brush: MolotokBrush = null
var _cut_face_idx: int = -1
var _cut_face_center: Vector3 = Vector3.ZERO
var _cut_face_normal: Vector3 = Vector3.BACK
var _cut_face_u: Vector3 = Vector3.RIGHT
var _cut_face_v: Vector3 = Vector3.UP
var _cut_brush: MolotokWallBrush = null
var _cut_start_uv: Vector2 = Vector2.ZERO
var _cut_end_uv: Vector2 = Vector2.ZERO

var _pp_dragging: bool = false
var _pp_is_poly: bool = false
var _pp_drag_snapshots: Array[Dictionary] = []
var _pp_face_normal_world: Vector3 = Vector3.BACK
var _pp_brush: MolotokWallBrush = null
var _pp_cut_idx: int = -1
var _pp_old_cuts: Array[Dictionary] = []
var _pp_start_extrude: float = 0.0
var _pp_start_mouse: Vector2 = Vector2.ZERO
var _pp_hit_world: Vector3 = Vector3.ZERO

var _clip_dragging: bool = false
var _clip_start_pt: Vector3 = Vector3.ZERO
var _clip_end_pt: Vector3 = Vector3.ZERO
var _clip_plane_normal: Vector3 = Vector3.RIGHT
var _clip_view_axis: Vector3 = Vector3.UP

var _arc_dragging: bool = false
var _arc_is_poly: bool = false
var _arc_poly_brush: MolotokBrush = null
var _arc_edge: Vector2i = Vector2i(-1, -1)
var _arc_old_verts: PackedVector3Array = PackedVector3Array()
var _arc_old_faces: Array[Dictionary] = []
var _arc_brush: MolotokWallBrush = null
var _arc_cut_idx: int = -1
var _arc_old_cuts: Array[Dictionary] = []
var _arc_start_hit_y: float = 0.0
var _arc_start_mouse_y: float = 0.0
var _arc_start_height: float = 0.0
var _arc_steps: int = 8


## Switches active tool mode, cancelling any in-progress drag and clearing stale overlays.
func set_mode(mode: int) -> void:
	var target: ToolMode = ToolMode.NONE
	if mode >= int(ToolMode.NONE) and mode <= int(ToolMode.PIPE):
		target = mode as ToolMode
	if _mode == target:
		return
	_cancel_active_drag(true)
	_mode = target
	if _mode == ToolMode.NONE or _mode == ToolMode.SELECT or _mode == ToolMode.PIPE:
		_overlay.clear()
	mode_changed.emit(int(_mode))


## Returns the active [enum ToolMode] integer value.
func get_mode() -> int:
	return int(_mode)


## Returns true when an interactive brush modeling mode (not NONE, SELECT, or PIPE) is active.
func is_active() -> bool:
	return _mode != ToolMode.NONE and _mode != ToolMode.SELECT and _mode != ToolMode.PIPE


## Returns true if any interactive brush drag is currently in progress.
func is_any_drag_active() -> bool:
	return (
		_create_dragging
		or _vert_dragging
		or _edge_dragging
		or _cut_dragging
		or _pp_dragging
		or _clip_dragging
		or _arc_dragging
	)


## Alias for [method is_any_drag_active] used by viewport controllers.
func is_dragging() -> bool:
	return is_any_drag_active()


## Updates the active grid snapping step in meters.
func set_grid_step(step: float) -> void:
	if step > 0.0:
		_grid_step = step


## Sets the Clip tool keep mode (0=KEEP_BOTH, 1=KEEP_FRONT, 2=KEEP_BACK).
func set_clip_keep_mode(mode: int) -> void:
	_clip_keep_mode = clampi(mode, MolotokBrush.KEEP_BOTH, MolotokBrush.KEEP_BACK)


## Returns the active Clip tool keep mode.
func get_clip_keep_mode() -> int:
	return _clip_keep_mode


## Updates the active material for per-face assignment and emits [signal active_material_changed].
func set_active_material(mat: Material) -> void:
	if _active_material != mat:
		_active_material = mat
		active_material_changed.emit(_active_material)


## Returns the active material used by Apply Material (Shift+T).
func get_active_material() -> Material:
	return _active_material


## Enables or disables Texture Lock UV compensation during vertex, edge, and face drags.
func set_texture_lock(enabled: bool) -> void:
	_texture_lock = enabled


## Returns true when Texture Lock UV compensation is enabled.
func is_texture_lock_enabled() -> bool:
	return _texture_lock


## Applies [_active_material] to selected faces on [_selected_poly_brush] via UndoRedo.
func apply_active_material_to_selected_faces(undo_redo: EditorUndoRedoManager = null) -> bool:
	var fn: Callable = func(b: MolotokBrush, i: int) -> bool:
		return b.set_face_material(i, _active_material)
	return _apply_selected_faces_edit("Molotok Apply Material", fn, undo_redo)


## Resets selected faces on [_selected_poly_brush] to grid-aligned planar UVs via UndoRedo.
func align_selected_faces_uv(undo_redo: EditorUndoRedoManager = null) -> bool:
	var fn: Callable = func(b: MolotokBrush, i: int) -> bool: return b.align_face_uv_to_grid(i)
	return _apply_selected_faces_edit("Molotok Align Face UV", fn, undo_redo)


## Samples face [param face_idx]'s material into [_active_material] and emits change signal.
func sample_face_material(brush: MolotokBrush, face_idx: int) -> Material:
	if not is_instance_valid(brush) or face_idx < 0 or face_idx >= brush.faces.size():
		return null
	var mat: Material = brush.get_face_material(face_idx)
	set_active_material(mat)
	return mat


## Copies material and UVs from the selected source face to [param dst_brush] [param dst_face_idx].
func copy_uv_from_selected_to_face(
	dst_brush: MolotokBrush,
	dst_face_idx: int,
	exact_match: bool,
	undo_redo: EditorUndoRedoManager = null,
) -> bool:
	var src: MolotokBrush = get_selected_poly_brush()
	if not is_instance_valid(src) or _selected_face_idx < 0 or not is_instance_valid(dst_brush):
		return false
	if dst_face_idx < 0 or (dst_brush == src and dst_face_idx == _selected_face_idx):
		return false
	var old_v: PackedVector3Array = dst_brush.vertices.duplicate()
	var old_f: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(dst_brush.faces)
	if not dst_brush.copy_face_uv(src, _selected_face_idx, dst_face_idx, exact_match):
		return false
	var title: String = "Molotok Copy Exact UV" if exact_match else "Molotok Copy Seamless UV"
	var new_v: PackedVector3Array = dst_brush.vertices.duplicate()
	var new_f: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(dst_brush.faces)
	_commit_poly_undo_redo(dst_brush, old_v, old_f, new_v, new_f, title, undo_redo)
	_refresh_overlay_if_active()
	return true


## Applies a per-face callable to explicitly selected faces across selected brushes with UndoRedo.
func _apply_selected_faces_edit(
	action_name: String, edit_fn: Callable, undo_redo: EditorUndoRedoManager
) -> bool:
	var face_brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_faces()
	if face_brushes.is_empty():
		return false
	var snapshots: Array[Dictionary] = []
	for b: MolotokBrush in face_brushes:
		if not is_instance_valid(b) or b.faces.is_empty():
			continue
		var target_faces: Array[int] = []
		for f_idx: int in _selection_state.get_faces(b):
			if f_idx >= 0 and f_idx < b.faces.size() and not target_faces.has(f_idx):
				target_faces.append(f_idx)
		if target_faces.is_empty():
			continue
		var old_v: PackedVector3Array = b.vertices.duplicate()
		var old_f: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(b.faces)
		var changed: bool = false
		for f_idx: int in target_faces:
			if edit_fn.call(b, f_idx):
				changed = true
		if changed:
			(
				snapshots
				. append(
					{
						"brush": b,
						"old_verts": old_v,
						"old_faces": old_f,
						"new_verts": b.vertices.duplicate(),
						"new_faces": MolotokGeometryUtils.clone_dict_array(b.faces),
					}
				)
			)
	if snapshots.is_empty():
		return false
	_commit_multi_poly_undo_redo(snapshots, action_name, undo_redo)
	_refresh_overlay_if_active()
	return true


## Returns the currently selected legacy [MolotokWallBrush], if valid.
func get_selected_brush() -> MolotokWallBrush:
	if is_instance_valid(_selected_brush):
		return _selected_brush
	return null


## Returns the underlying multi-brush [MolotokSelectionState] container.
func get_selection_state() -> MolotokSelectionState:
	return _selection_state


## Returns the currently selected primary B-Rep [MolotokBrush], if valid.
func get_selected_poly_brush() -> MolotokBrush:
	return _selection_state.get_primary_brush()


## Returns the currently selected cut index on [method get_selected_brush], or -1.
func get_selected_cut_index() -> int:
	return _selected_cut_idx


## Returns all currently selected B-Rep [MolotokBrush] nodes.
func get_selected_poly_brushes() -> Array[MolotokBrush]:
	return _selection_state.get_brushes()


## Returns currently selected vertex indices on [param brush] (or primary brush if null).
func get_selected_verts(brush: MolotokBrush = null) -> Array[int]:
	var target: MolotokBrush = brush if is_instance_valid(brush) else get_selected_poly_brush()
	return _selection_state.get_vertices(target)


## Returns currently selected edges on [param brush] (or primary brush if null).
func get_selected_edges(brush: MolotokBrush = null) -> Array[Vector2i]:
	var target: MolotokBrush = brush if is_instance_valid(brush) else get_selected_poly_brush()
	return _selection_state.get_edges(target)


## Returns currently selected face indices on [param brush] (or primary brush if null).
func get_selected_faces(brush: MolotokBrush = null) -> Array[int]:
	var target: MolotokBrush = brush if is_instance_valid(brush) else get_selected_poly_brush()
	return _selection_state.get_faces(target)


## Sets or toggles [param vert_idx] in the vertex selection for [param brush] (or primary brush).
func select_vertex(
	vert_idx: int,
	additive: bool = false,
	brush: MolotokBrush = null,
) -> void:
	var target: MolotokBrush = brush if is_instance_valid(brush) else get_selected_poly_brush()
	if not is_instance_valid(target) or vert_idx < 0:
		return
	if additive:
		_selection_state.toggle_vertex(target, vert_idx)
	else:
		_selection_state.set_vertices(target, [vert_idx], true)
	_selection_state.set_primary_brush(target)


## Sets or toggles [param edge] in the edge selection for [param brush] (or primary brush).
func select_edge(
	edge: Vector2i,
	additive: bool = false,
	brush: MolotokBrush = null,
) -> void:
	var target: MolotokBrush = brush if is_instance_valid(brush) else get_selected_poly_brush()
	var canon: Vector2i = MolotokSelectionState.canonical_edge(edge)
	if not is_instance_valid(target) or canon.x < 0:
		return
	if additive:
		_selection_state.toggle_edge(target, canon)
	else:
		_selection_state.set_edges(target, [canon], true)
	_selection_state.set_primary_brush(target)


## Sets or toggles [param face_idx] in the face selection for [param brush] (or primary brush).
func select_face(
	face_idx: int,
	additive: bool = false,
	brush: MolotokBrush = null,
) -> void:
	var target: MolotokBrush = brush if is_instance_valid(brush) else get_selected_poly_brush()
	if not is_instance_valid(target) or face_idx < 0:
		return
	if additive:
		_selection_state.toggle_face(target, face_idx)
	else:
		_selection_state.set_faces(target, [face_idx], true)
	_selection_state.set_primary_brush(target)


## Clears all vertex, edge, and face sub-object selections.
func clear_subobject_selection() -> void:
	_selection_state.clear_subobjects()


## Expands selected edges on all affected brushes to their topological quad-strip edge rings.
func select_edge_ring() -> bool:
	var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_edges()
	if brushes.is_empty():
		return false
	var changed: bool = false
	for brush: MolotokBrush in brushes:
		var seed_edges: Array[Vector2i] = _selection_state.get_edges(brush)
		var ring: Array[Vector2i] = MolotokTopologyQuery.get_edge_ring(brush, seed_edges)
		if not ring.is_empty():
			_selection_state.set_edges(brush, ring, false)
			changed = true
	if changed:
		_refresh_overlay_if_active()
	return changed


## Inverts active sub-object selection across all selected [MolotokBrush] nodes.
func invert_selection() -> bool:
	var brushes: Array[MolotokBrush] = _selection_state.get_brushes()
	if brushes.is_empty():
		return false
	if _mode == ToolMode.VERTEX:
		for brush: MolotokBrush in brushes:
			var inv_v: Array[int] = MolotokTopologyQuery.invert_vertices(
				brush, _selection_state.get_vertices(brush)
			)
			_selection_state.set_vertices(brush, inv_v, false)
		_refresh_overlay_if_active()
		return true
	if _mode == ToolMode.EDGE or _mode == ToolMode.ARC:
		for brush: MolotokBrush in brushes:
			var inv_e: Array[Vector2i] = MolotokTopologyQuery.invert_edges(
				brush, _selection_state.get_edges(brush)
			)
			_selection_state.set_edges(brush, inv_e, false)
		_refresh_overlay_if_active()
		return true
	if _mode == ToolMode.FACE_PUSH_PULL or _mode == ToolMode.CUT:
		for brush: MolotokBrush in brushes:
			var inv_f: Array[int] = MolotokTopologyQuery.invert_faces(
				brush, _selection_state.get_faces(brush)
			)
			_selection_state.set_faces(brush, inv_f, false)
		_refresh_overlay_if_active()
		return true
	return false


## Converts current object, edge, or vertex selection into face selection in Face mode.
func select_object_to_faces() -> bool:
	var brushes: Array[MolotokBrush] = _selection_state.get_brushes()
	if brushes.is_empty():
		return false
	var from_edges: bool = (
		(_mode == ToolMode.EDGE or _mode == ToolMode.ARC) and _selection_state.has_any_edges()
	)
	var from_verts: bool = _mode == ToolMode.VERTEX and _selection_state.has_any_vertices()
	_selection_state.clear_faces()
	var selected_any: bool = false
	for brush: MolotokBrush in brushes:
		var target_faces: Array[int] = []
		if from_edges:
			var edges: Array[Vector2i] = _selection_state.get_edges(brush)
			if not edges.is_empty():
				target_faces = MolotokTopologyQuery.convert_edges_to_faces(brush, edges)
		elif from_verts:
			var verts: Array[int] = _selection_state.get_vertices(brush)
			if not verts.is_empty():
				target_faces = MolotokTopologyQuery.convert_vertices_to_faces(brush, verts)
		else:
			target_faces = MolotokTopologyQuery.get_all_faces(brush)
		if not target_faces.is_empty():
			_selection_state.set_faces(brush, target_faces, false)
			selected_any = true
	if not selected_any:
		return false
	set_mode(int(ToolMode.FACE_PUSH_PULL))
	_refresh_overlay_if_active()
	return true


## Expands active sub-object selection by one topological step across all affected brushes.
func grow_selection() -> bool:
	if _mode == ToolMode.VERTEX:
		var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_vertices()
		if brushes.is_empty():
			return false
		for brush: MolotokBrush in brushes:
			var grown: Array[int] = MolotokTopologyQuery.grow_vertices(
				brush, _selection_state.get_vertices(brush)
			)
			_selection_state.set_vertices(brush, grown, false)
		_refresh_overlay_if_active()
		return true
	if _mode == ToolMode.EDGE or _mode == ToolMode.ARC:
		var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_edges()
		if brushes.is_empty():
			return false
		for brush: MolotokBrush in brushes:
			var grown: Array[Vector2i] = MolotokTopologyQuery.grow_edges(
				brush, _selection_state.get_edges(brush)
			)
			_selection_state.set_edges(brush, grown, false)
		_refresh_overlay_if_active()
		return true
	if _mode == ToolMode.FACE_PUSH_PULL or _mode == ToolMode.CUT:
		var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_faces()
		if brushes.is_empty():
			return false
		for brush: MolotokBrush in brushes:
			var grown: Array[int] = MolotokTopologyQuery.grow_faces(
				brush, _selection_state.get_faces(brush)
			)
			_selection_state.set_faces(brush, grown, false)
		_refresh_overlay_if_active()
		return true
	return false


## Shrinks active sub-object selection by removing boundary elements across affected brushes.
func shrink_selection() -> bool:
	if _mode == ToolMode.VERTEX:
		var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_vertices()
		if brushes.is_empty():
			return false
		for brush: MolotokBrush in brushes:
			var shrunk: Array[int] = MolotokTopologyQuery.shrink_vertices(
				brush, _selection_state.get_vertices(brush)
			)
			_selection_state.set_vertices(brush, shrunk, false)
		_refresh_overlay_if_active()
		return true
	if _mode == ToolMode.EDGE or _mode == ToolMode.ARC:
		var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_edges()
		if brushes.is_empty():
			return false
		for brush: MolotokBrush in brushes:
			var shrunk: Array[Vector2i] = MolotokTopologyQuery.shrink_edges(
				brush, _selection_state.get_edges(brush)
			)
			_selection_state.set_edges(brush, shrunk, false)
		_refresh_overlay_if_active()
		return true
	if _mode == ToolMode.FACE_PUSH_PULL or _mode == ToolMode.CUT:
		var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_faces()
		if brushes.is_empty():
			return false
		for brush: MolotokBrush in brushes:
			var shrunk: Array[int] = MolotokTopologyQuery.shrink_faces(
				brush, _selection_state.get_faces(brush)
			)
			_selection_state.set_faces(brush, shrunk, false)
		_refresh_overlay_if_active()
		return true
	return false


## Synchronizes active brush targets with Godot's [EditorSelection], preserving still-selected data.
func sync_selection(selected_nodes: Array[Node]) -> void:
	var next_polys: Array[MolotokBrush] = []
	var next_wall: MolotokWallBrush = null
	for node: Node in selected_nodes:
		if not is_instance_valid(node):
			continue
		if node is MolotokBrush:
			var pb: MolotokBrush = node as MolotokBrush
			if not next_polys.has(pb):
				next_polys.append(pb)
		elif node is MolotokWallBrush and not is_instance_valid(next_wall):
			next_wall = node as MolotokWallBrush

	_selection_state.sync_brushes(next_polys)

	if next_wall != _selected_brush:
		_selected_brush = next_wall
		_selected_cut_idx = -1

	if is_active() and Engine.is_editor_hint():
		var edited_root: Node = EditorInterface.get_edited_scene_root()
		if is_instance_valid(edited_root):
			_redraw_overlay(edited_root)


## Converts the selected [MolotokWallBrush] or mesh node into an editable [MolotokBrush].
func convert_selected_to_brush(undo_redo: EditorUndoRedoManager = null) -> MolotokBrush:
	var primary_poly: MolotokBrush = get_selected_poly_brush()
	if is_instance_valid(primary_poly):
		return primary_poly

	var src_node: Node3D = null
	if is_instance_valid(_selected_brush):
		src_node = _selected_brush
	elif Engine.is_editor_hint():
		var sel: EditorSelection = EditorInterface.get_selection()
		if is_instance_valid(sel):
			for node: Node in sel.get_selected_nodes():
				if node is MolotokBrush:
					_selection_state.set_primary_brush(node as MolotokBrush)
					return node as MolotokBrush
				if node is MolotokWallBrush or node is MeshInstance3D or node is StaticBody3D:
					src_node = node as Node3D
					break

	if not is_instance_valid(src_node):
		return null

	var converted: MolotokBrush = null
	if src_node is MolotokWallBrush:
		converted = MolotokBrush.from_wall_brush(src_node as MolotokWallBrush)
	elif src_node is MeshInstance3D:
		var mi: MeshInstance3D = src_node as MeshInstance3D
		if is_instance_valid(mi.mesh):
			converted = MolotokBrush.from_mesh(mi.mesh, mi.get_active_material(0))
			if is_instance_valid(converted):
				converted.name = mi.name
				converted.transform = mi.transform
	else:
		var child_mi: MeshInstance3D = src_node.get_node_or_null("Mesh") as MeshInstance3D
		if not is_instance_valid(child_mi):
			child_mi = src_node.get_node_or_null("BrushMesh") as MeshInstance3D
		if is_instance_valid(child_mi) and is_instance_valid(child_mi.mesh):
			converted = MolotokBrush.from_mesh(child_mi.mesh, child_mi.get_active_material(0))
			if is_instance_valid(converted):
				converted.name = src_node.name
				converted.transform = src_node.transform

	if not is_instance_valid(converted):
		return null

	var parent_node: Node = src_node.get_parent()
	if not is_instance_valid(parent_node):
		_selection_state.sync_brushes([converted])
		return converted

	var node_owner: Node = src_node.owner
	var child_idx: int = src_node.get_index()
	if is_instance_valid(undo_redo):
		undo_redo.create_action("Molotok Convert to Brush")
		undo_redo.add_do_method(parent_node, &"remove_child", src_node)
		undo_redo.add_do_method(parent_node, &"add_child", converted, true)
		undo_redo.add_do_method(parent_node, &"move_child", converted, child_idx)
		undo_redo.add_do_property(converted, &"owner", node_owner)
		undo_redo.add_do_reference(converted)
		undo_redo.add_undo_method(parent_node, &"remove_child", converted)
		undo_redo.add_undo_method(parent_node, &"add_child", src_node, true)
		undo_redo.add_undo_method(parent_node, &"move_child", src_node, child_idx)
		undo_redo.add_undo_property(src_node, &"owner", node_owner)
		undo_redo.add_undo_reference(src_node)
		undo_redo.commit_action()
	else:
		parent_node.remove_child(src_node)
		parent_node.add_child(converted, true)
		parent_node.move_child(converted, child_idx)
		converted.owner = node_owner
		src_node.queue_free()

	converted.rebuild_mesh()
	_selected_brush = null
	_selected_cut_idx = -1
	_selection_state.sync_brushes([converted])
	if Engine.is_editor_hint():
		var sel: EditorSelection = EditorInterface.get_selection()
		if is_instance_valid(sel):
			sel.clear()
			sel.add_node(converted)
	return converted


## Subdivides the currently selected edge on the primary [MolotokBrush] at its midpoint.
func subdivide_selected_edge(undo_redo: EditorUndoRedoManager = null) -> bool:
	var brush: MolotokBrush = get_selected_poly_brush()
	if not is_instance_valid(brush):
		return false
	var sel_edge: Vector2i = _selection_state.get_last_edge(brush)
	if sel_edge.x < 0 or sel_edge.y < 0:
		return false
	var old_verts: PackedVector3Array = brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var new_vi: int = brush.subdivide_edge(sel_edge.x, sel_edge.y, 0.5)
	if new_vi < 0:
		return false
	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, "Molotok Subdivide Edge", undo_redo
	)
	_selection_state.clear_edges()
	select_vertex(new_vi, false, brush)
	return true


## Dissolves currently selected interior coplanar edges via UndoRedo.
func dissolve_selected_edges(undo_redo: EditorUndoRedoManager = null) -> Dictionary:
	var brush: MolotokBrush = get_selected_poly_brush()
	if not is_instance_valid(brush):
		return {"ok": false, "message": "Select a MolotokBrush edge to dissolve."}
	var edges: Array[Vector2i] = _selection_state.get_edges(brush)
	if edges.is_empty():
		return {"ok": false, "message": "Select at least one interior edge to dissolve."}
	var old_verts: PackedVector3Array = brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var res: Dictionary = brush.dissolve_edges(edges)
	if not res.get("ok", false):
		return {"ok": false, "message": str(res.get("error", "Cannot dissolve selected edge."))}
	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, "Molotok Dissolve Edge", undo_redo
	)
	clear_subobject_selection()
	var count: int = MolotokGeometryUtils.get_int(res, "dissolved_count", 1)
	return {"ok": true, "message": "Dissolved %d edge(s)" % count}


## Detaches currently selected faces into a sibling [MolotokBrush] via UndoRedo.
func detach_selected_faces(
	undo_redo: EditorUndoRedoManager = null,
	selection: EditorSelection = null,
) -> Dictionary:
	var brush: MolotokBrush = get_selected_poly_brush()
	if not is_instance_valid(brush):
		return {"ok": false, "message": "Select faces on a MolotokBrush to detach."}
	var face_list: Array[int] = _selection_state.get_faces(brush)
	if face_list.is_empty():
		return {"ok": false, "message": "Select at least one face to detach."}

	var old_verts: PackedVector3Array = brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var res: Dictionary = brush.detach_faces(face_list)
	if not res.get("ok", false):
		return {"ok": false, "message": str(res.get("error", "Cannot detach selected faces."))}

	var detached: MolotokBrush = res.get("detached_brush", null) as MolotokBrush
	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var parent_node: Node = brush.get_parent()
	var owner_node: Node = brush.owner

	if is_instance_valid(detached) and is_instance_valid(parent_node):
		if is_instance_valid(undo_redo):
			undo_redo.create_action("Molotok Detach Faces")
			undo_redo.add_do_property(brush, &"vertices", new_verts)
			undo_redo.add_do_property(brush, &"faces", new_faces)
			undo_redo.add_do_method(brush, &"rebuild_mesh")
			undo_redo.add_do_method(parent_node, &"add_child", detached, true)
			undo_redo.add_do_property(detached, &"owner", owner_node)
			undo_redo.add_do_reference(detached)
			undo_redo.add_undo_method(parent_node, &"remove_child", detached)
			undo_redo.add_undo_property(brush, &"vertices", old_verts)
			undo_redo.add_undo_property(brush, &"faces", old_faces)
			undo_redo.add_undo_method(brush, &"rebuild_mesh")
			undo_redo.commit_action()
		else:
			parent_node.add_child(detached, true)
			detached.owner = owner_node
			detached.rebuild_mesh()
	else:
		_commit_poly_undo_redo(
			brush, old_verts, old_faces, new_verts, new_faces, "Molotok Detach Faces", undo_redo
		)

	clear_subobject_selection()
	if is_instance_valid(detached):
		_selection_state.sync_brushes([detached])
		if is_instance_valid(selection):
			selection.clear()
			selection.add_node(detached)
	return {
		"ok": true,
		"message": "Detached %d face(s)" % face_list.size(),
		"detached_brush": detached,
	}


## Merges two or more selected [MolotokBrush] nodes into the primary brush via UndoRedo.
func merge_selected_brushes(
	undo_redo: EditorUndoRedoManager = null,
	selection: EditorSelection = null,
) -> Dictionary:
	var targets: Array[MolotokBrush] = get_selected_poly_brushes()
	if targets.size() < 2 and is_instance_valid(selection):
		for node: Node in selection.get_selected_nodes():
			if node is MolotokBrush:
				var pb: MolotokBrush = node as MolotokBrush
				if not targets.has(pb):
					targets.append(pb)
	if targets.size() < 2:
		return {"ok": false, "message": "Select at least two MolotokBrush nodes to merge."}

	var primary: MolotokBrush = targets[0]
	var others: Array[MolotokBrush] = []
	var other_meta: Array[Dictionary] = []
	for i: int in range(1, targets.size()):
		var ob: MolotokBrush = targets[i]
		others.append(ob)
		(
			other_meta
			. append(
				{
					"node": ob,
					"parent": ob.get_parent(),
					"owner": ob.owner,
					"index": ob.get_index() if is_instance_valid(ob.get_parent()) else -1,
				}
			)
		)

	var old_verts: PackedVector3Array = primary.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(primary.faces)
	var res: Dictionary = primary.merge_brushes(others)
	if not res.get("ok", false):
		return {"ok": false, "message": str(res.get("error", "Cannot merge selected brushes."))}

	var new_verts: PackedVector3Array = primary.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(primary.faces)
	if is_instance_valid(undo_redo):
		undo_redo.create_action("Molotok Merge Brushes")
		undo_redo.add_do_property(primary, &"vertices", new_verts)
		undo_redo.add_do_property(primary, &"faces", new_faces)
		undo_redo.add_do_method(primary, &"rebuild_mesh")
		for meta: Dictionary in other_meta:
			var ob: MolotokBrush = meta["node"] as MolotokBrush
			var p: Node = meta["parent"] as Node
			if is_instance_valid(p):
				undo_redo.add_do_method(p, &"remove_child", ob)
				undo_redo.add_undo_method(p, &"add_child", ob, true)
				undo_redo.add_undo_method(p, &"move_child", ob, int(meta["index"]))
				undo_redo.add_undo_property(ob, &"owner", meta["owner"])
				undo_redo.add_undo_reference(ob)
		undo_redo.add_undo_property(primary, &"vertices", old_verts)
		undo_redo.add_undo_property(primary, &"faces", old_faces)
		undo_redo.add_undo_method(primary, &"rebuild_mesh")
		undo_redo.commit_action()
	else:
		for meta: Dictionary in other_meta:
			var ob: MolotokBrush = meta["node"] as MolotokBrush
			var p: Node = meta["parent"] as Node
			if is_instance_valid(p):
				p.remove_child(ob)
			ob.free()

	_selection_state.sync_brushes([primary])
	clear_subobject_selection()
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(primary)
	var welded: int = MolotokGeometryUtils.get_int(res, "welded_count", 0)
	var seam_rm: int = MolotokGeometryUtils.get_int(res, "removed_seam_faces", 0)
	return {
		"ok": true,
		"message":
		"Merged %d brushes (%d welded, %d seam faces removed)" % [targets.size(), welded, seam_rm],
	}


## Connects selected vertices across a face or inserts a quad-ring loop cut on a selected edge.
func connect_or_loop_cut_selected(undo_redo: EditorUndoRedoManager = null) -> Dictionary:
	var brush: MolotokBrush = get_selected_poly_brush()
	if not is_instance_valid(brush):
		return {"ok": false, "message": "Select vertices or an edge on a MolotokBrush."}
	var verts_arg: Array[int] = []
	var edges_arg: Array[Vector2i] = []
	if _mode == ToolMode.VERTEX:
		verts_arg = _selection_state.get_vertices(brush)
	elif _mode == ToolMode.EDGE:
		edges_arg = _selection_state.get_edges(brush)
	else:
		verts_arg = _selection_state.get_vertices(brush)
		edges_arg = _selection_state.get_edges(brush)

	var old_verts: PackedVector3Array = brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var res: Dictionary = brush.connect_vertices_or_loop_cut(verts_arg, edges_arg)
	if not res.get("ok", false):
		return {"ok": false, "message": str(res.get("error", "Cannot connect or loop cut."))}

	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var op_mode: String = str(res.get("mode", "connect"))
	var action_title: String = (
		"Molotok Loop Cut" if op_mode == "loop_cut" else "Molotok Connect Vertices"
	)
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, action_title, undo_redo
	)
	clear_subobject_selection()
	var raw_new_edges: Variant = res.get("new_edges", [])
	if raw_new_edges is Array:
		for raw_e: Variant in raw_new_edges as Array:
			if raw_e is Vector2i:
				select_edge(raw_e as Vector2i, true, brush)
	var new_edge_count: int = _selection_state.get_edges(brush).size()
	var msg: String = (
		"Inserted loop cut (%d edges)" % new_edge_count
		if op_mode == "loop_cut"
		else "Connected vertices (%d edge(s))" % new_edge_count
	)
	return {"ok": true, "message": msg}


## Bridges selected open border edges or matched open edge chains via UndoRedo.
func bridge_selected_edges(undo_redo: EditorUndoRedoManager = null) -> Dictionary:
	var brush: MolotokBrush = get_selected_poly_brush()
	if not is_instance_valid(brush):
		return {"ok": false, "message": "Select two open border edges on a MolotokBrush."}
	var edges: Array[Vector2i] = _selection_state.get_edges(brush)
	if edges.size() < 2:
		return {"ok": false, "message": "Select at least two open border edges to bridge."}

	var old_verts: PackedVector3Array = brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var res: Dictionary = brush.bridge_edges(edges)
	if not res.get("ok", false):
		return {"ok": false, "message": str(res.get("error", "Cannot bridge selected edges."))}

	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, "Molotok Bridge Edges", undo_redo
	)
	clear_subobject_selection()
	var created: int = MolotokGeometryUtils.get_int(res, "created_faces", 1)
	return {"ok": true, "message": "Bridged %d quad face(s)" % created}


## Deletes all selected B-Rep faces across affected brushes (or legacy wall cut) in one undo step.
func delete_selected_face_or_cut(undo_redo: EditorUndoRedoManager = null) -> bool:
	var face_brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_faces()
	if not face_brushes.is_empty():
		var snapshots: Array[Dictionary] = []
		for brush: MolotokBrush in face_brushes:
			var face_list: Array[int] = _selection_state.get_faces(brush)
			face_list.sort()
			face_list.reverse()
			var old_verts: PackedVector3Array = brush.vertices.duplicate()
			var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
			var deleted_any: bool = false
			for fi: int in face_list:
				if fi >= 0 and fi < brush.faces.size():
					if brush.delete_face(fi):
						deleted_any = true
			if deleted_any:
				(
					snapshots
					. append(
						{
							"brush": brush,
							"old_verts": old_verts,
							"old_faces": old_faces,
							"new_verts": brush.vertices.duplicate(),
							"new_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
						}
					)
				)
		if not snapshots.is_empty():
			_commit_multi_poly_undo_redo(snapshots, "Molotok Delete Faces", undo_redo)
			_selection_state.clear_faces()
			return true

	if is_instance_valid(_selected_brush) and _selected_cut_idx >= 0:
		if _selected_cut_idx < _selected_brush.cuts.size():
			var old_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
				_selected_brush.cuts
			)
			var removed: bool = _selected_brush.remove_cut(_selected_cut_idx)
			if not removed:
				return false
			var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
				_selected_brush.cuts
			)
			_commit_cuts_undo_redo(
				_selected_brush, old_cuts, new_cuts, "Molotok Remove Cut", undo_redo
			)
			_selected_cut_idx = -1
			return true

	return false


## Flips winding normals on selected face(s) (in Face mode) or all faces of the primary brush.
func flip_selected_faces(undo_redo: EditorUndoRedoManager = null) -> bool:
	var brush: MolotokBrush = get_selected_poly_brush()
	if not is_instance_valid(brush) or brush.faces.is_empty():
		return false

	var target_faces: PackedInt32Array = _resolve_selected_face_targets(brush)
	var old_verts: PackedVector3Array = brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var ok: bool = brush.flip_faces(target_faces)
	if not ok:
		return false

	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, "Molotok Flip Normals", undo_redo
	)
	_refresh_overlay_if_active()
	return true


## Thickens selected face(s) (in Face mode) or all brush faces by [param thickness].
func thicken_selected_faces(
	thickness: float,
	delete_backfaces: bool,
	undo_redo: EditorUndoRedoManager = null,
) -> bool:
	var brush: MolotokBrush = get_selected_poly_brush()
	if not is_instance_valid(brush) or brush.faces.is_empty():
		return false
	if absf(thickness) < MolotokBrush.GEOM_EPS:
		return false

	var target_faces: PackedInt32Array = _resolve_selected_face_targets(brush)
	var old_verts: PackedVector3Array = brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var ok: bool = brush.thicken_faces(target_faces, thickness, delete_backfaces)
	if not ok:
		return false

	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, "Molotok Quick Thicken", undo_redo
	)
	if delete_backfaces:
		_selection_state.clear_faces()
	_refresh_overlay_if_active()
	return true


## Returns selected face indices in Face mode when valid, or an empty array to target all faces.
func _resolve_selected_face_targets(brush: MolotokBrush) -> PackedInt32Array:
	var target_faces: PackedInt32Array = PackedInt32Array()
	if _mode == ToolMode.FACE_PUSH_PULL and is_instance_valid(brush):
		for fi: int in _selection_state.get_faces(brush):
			if fi >= 0 and fi < brush.faces.size():
				target_faces.append(fi)
	return target_faces


## Redraws the 3D selection overlay when a modeling tool is active inside the editor.
func _refresh_overlay_if_active() -> void:
	if is_active() and Engine.is_editor_hint():
		var edited_root: Node = EditorInterface.get_edited_scene_root()
		if is_instance_valid(edited_root):
			_redraw_overlay(edited_root)


## Bisects all selected brushes vertically at each brush's local X midpoint in one undo action.
func halve_selected_vertical(
	undo_redo: EditorUndoRedoManager = null,
	selection: EditorSelection = null,
) -> bool:
	var targets: Array[MolotokBrush] = _resolve_or_convert_poly_brushes(undo_redo)
	if targets.is_empty():
		return false
	var planes: Array[Plane] = []
	for target: MolotokBrush in targets:
		if target.vertices.is_empty():
			planes.append(Plane(Vector3.RIGHT, 0.0))
			continue
		var min_x: float = INF
		var max_x: float = -INF
		for v: Vector3 in target.vertices:
			min_x = minf(min_x, v.x)
			max_x = maxf(max_x, v.x)
		planes.append(Plane(Vector3.RIGHT, (min_x + max_x) * 0.5))
	return _apply_clip_to_brushes(targets, planes, "Molotok Halve Vertical", undo_redo, selection)


## Bisects all selected brushes horizontally at each brush's local Y midpoint in one undo action.
func halve_selected_horizontal(
	undo_redo: EditorUndoRedoManager = null,
	selection: EditorSelection = null,
) -> bool:
	var targets: Array[MolotokBrush] = _resolve_or_convert_poly_brushes(undo_redo)
	if targets.is_empty():
		return false
	var planes: Array[Plane] = []
	for target: MolotokBrush in targets:
		if target.vertices.is_empty():
			planes.append(Plane(Vector3.UP, 0.0))
			continue
		var min_y: float = INF
		var max_y: float = -INF
		for v: Vector3 in target.vertices:
			min_y = minf(min_y, v.y)
			max_y = maxf(max_y, v.y)
		planes.append(Plane(Vector3.UP, (min_y + max_y) * 0.5))
	return _apply_clip_to_brushes(targets, planes, "Molotok Halve Horizontal", undo_redo, selection)


## Applies [param arch_height] and [param arch_steps] to the selected edge or legacy cut.
func apply_arch_to_selected(
	arch_height: float,
	arch_steps: int,
	undo_redo: EditorUndoRedoManager = null,
) -> bool:
	var poly_brush: MolotokBrush = get_selected_poly_brush()
	var sel_edge: Vector2i = _selection_state.get_last_edge(poly_brush)
	if is_instance_valid(poly_brush) and sel_edge.x >= 0:
		var old_verts: PackedVector3Array = poly_brush.vertices.duplicate()
		var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(poly_brush.faces)
		var ok: bool = poly_brush.arch_edge(
			sel_edge.x, sel_edge.y, arch_height, clampi(arch_steps, 2, 64)
		)
		if ok:
			var new_verts: PackedVector3Array = poly_brush.vertices.duplicate()
			var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
				poly_brush.faces
			)
			_commit_poly_undo_redo(
				poly_brush,
				old_verts,
				old_faces,
				new_verts,
				new_faces,
				"Molotok Arch Edge",
				undo_redo
			)
			return true

	if not is_instance_valid(_selected_brush):
		return false
	var target_idx: int = _selected_cut_idx
	if target_idx < 0 or target_idx >= _selected_brush.cuts.size():
		if _selected_brush.cuts.is_empty():
			return false
		target_idx = _selected_brush.cuts.size() - 1
		_selected_cut_idx = target_idx

	var old_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(_selected_brush.cuts)
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(_selected_brush.cuts)
	var cut_entry: Dictionary = new_cuts[target_idx]
	var v1_val: float = MolotokGeometryUtils.get_float(cut_entry, "v1", _selected_brush.wall_height)
	var max_arch: float = maxf(0.0, _selected_brush.wall_height - v1_val)
	var clamped_h: float = clampf(arch_height, 0.0, max_arch)
	var clamped_steps: int = clampi(arch_steps, 2, 64)
	cut_entry["arch_height"] = clamped_h
	cut_entry["arch_steps"] = clamped_steps
	new_cuts[target_idx] = cut_entry

	_commit_cuts_undo_redo(_selected_brush, old_cuts, new_cuts, "Molotok Apply Arch", undo_redo)
	cut_selected.emit(_selected_brush, target_idx, clamped_h, clamped_steps)
	return true


## Cancels any active drag, clears 3D overlays, and resets mode to SELECT/NONE.
func cancel() -> void:
	_cancel_active_drag(true)
	_clear_hover()
	_overlay.clear()
	if _mode != ToolMode.NONE:
		_mode = ToolMode.NONE
		mode_changed.emit(int(_mode))


## Releases all temporary preview nodes and overlay meshes when unloading or changing scenes.
func cleanup() -> void:
	cancel()
	_selection_state.clear_all()
	_selected_brush = null
	_selected_cut_idx = -1


## Processes 3D viewport mouse/key events while an interactive brush mode is active.
func handle_3d_input(
	viewport_camera: Camera3D,
	event: InputEvent,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> int:
	if not is_active() or not is_instance_valid(viewport_camera):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if not is_instance_valid(edited_root):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			if key_ev.keycode == KEY_ESCAPE:
				cancel()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			if key_ev.keycode == KEY_DELETE:
				if delete_selected_face_or_cut(undo_redo):
					_redraw_overlay(edited_root)
					return EditorPlugin.AFTER_GUI_INPUT_STOP
			if key_ev.keycode == KEY_BACKSPACE:
				var diss_res: Dictionary = dissolve_selected_edges(undo_redo)
				if diss_res.get("ok", false):
					_redraw_overlay(edited_root)
					return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		return _handle_mouse_motion(viewport_camera, motion, edited_root, selection)

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		return _handle_mouse_button(viewport_camera, mb, edited_root, selection, undo_redo)

	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Routes mouse motion updates for active drags or hover highlights.
func _handle_mouse_motion(
	camera: Camera3D,
	motion: InputEventMouseMotion,
	edited_root: Node,
	selection: EditorSelection,
) -> int:
	if _create_dragging:
		_update_create_drag(camera, motion)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _vert_dragging:
		_update_vertex_drag(camera, motion.position)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _edge_dragging:
		_update_edge_drag(camera, motion.position)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _cut_dragging:
		_update_cut_drag(camera, motion.position)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _pp_dragging:
		_update_push_pull_drag(camera, motion)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _clip_dragging:
		_update_clip_drag(camera, motion)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _arc_dragging:
		_update_arc_drag(camera, motion.position)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	_update_hover(camera, motion.position, edited_root, selection)
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Routes mouse button press/release events for the active tool mode.
func _handle_mouse_button(
	camera: Camera3D,
	mb: InputEventMouseButton,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> int:
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		if not is_any_drag_active() and not mb.ctrl_pressed and not mb.meta_pressed:
			if mb.shift_pressed or mb.alt_pressed:
				return _handle_face_texturing_rmb(camera, mb, edited_root, undo_redo)
		if is_any_drag_active():
			_cancel_active_drag(true)
			_redraw_overlay(edited_root)
		else:
			cancel()
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if mb.button_index != MOUSE_BUTTON_LEFT:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if mb.meta_pressed:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if mb.pressed:
		if _is_creation_mode(_mode):
			if mb.ctrl_pressed:
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			return _begin_create_drag(camera, mb, edited_root)
		if _mode == ToolMode.VERTEX:
			if mb.alt_pressed:
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			return _begin_vertex_drag(camera, mb, edited_root, selection)
		if _mode == ToolMode.EDGE:
			if mb.alt_pressed:
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			return _begin_edge_drag(camera, mb, edited_root, selection)
		if _mode == ToolMode.FACE_PUSH_PULL:
			if mb.alt_pressed and not mb.double_click:
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			return _begin_push_pull_drag(camera, mb, edited_root, selection)
		if mb.ctrl_pressed or mb.alt_pressed:
			return EditorPlugin.AFTER_GUI_INPUT_PASS
		if _mode == ToolMode.CUT:
			return _begin_cut_drag(camera, mb.position, edited_root, selection)
		if _mode == ToolMode.CLIP:
			return _begin_clip_drag(camera, mb.position, edited_root)
		if _mode == ToolMode.ARC:
			return _begin_arc_drag(camera, mb.position, edited_root, selection)
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if _create_dragging:
		_finish_create_drag(edited_root, selection, undo_redo)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _vert_dragging:
		_finish_vertex_drag(undo_redo)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _edge_dragging:
		_finish_edge_drag(undo_redo)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _cut_dragging:
		_finish_cut_drag(selection, undo_redo)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _pp_dragging:
		_finish_push_pull_drag(undo_redo)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _clip_dragging:
		_finish_clip_drag(edited_root, selection, undo_redo)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _arc_dragging:
		_finish_arc_drag(undo_redo)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Handles Shift+RMB eyedropper, Alt+RMB seamless UV copy, and Shift+Alt+RMB exact UV copy.
func _handle_face_texturing_rmb(
	camera: Camera3D, mb: InputEventMouseButton, edited_root: Node, undo_redo: EditorUndoRedoManager
) -> int:
	var poly_brushes: Array[MolotokBrush] = []
	var wall_brushes: Array[MolotokWallBrush] = []
	_collect_brushes(edited_root, poly_brushes, wall_brushes)
	var empty_walls: Array[MolotokWallBrush] = []
	var ray_o: Vector3 = camera.project_ray_origin(mb.position)
	var ray_d: Vector3 = camera.project_ray_normal(mb.position)
	var hit: Dictionary = _raycast_brush_lists(ray_o, ray_d, poly_brushes, empty_walls)
	var raw_ok: Variant = hit.get("hit", false)
	if raw_ok is bool and raw_ok:
		var brush: MolotokBrush = hit.get("brush", null) as MolotokBrush
		var f_idx: int = MolotokGeometryUtils.get_int(hit, "face_idx", -1)
		if is_instance_valid(brush) and f_idx >= 0:
			if mb.alt_pressed:
				copy_uv_from_selected_to_face(brush, f_idx, mb.shift_pressed, undo_redo)
			elif mb.shift_pressed:
				sample_face_material(brush, f_idx)
			_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Returns true if [param mode] is one of the 8 primitive creation modes.
func _is_creation_mode(mode: ToolMode) -> bool:
	return (
		mode == ToolMode.WALL
		or mode == ToolMode.FLOOR
		or mode == ToolMode.BOX
		or mode == ToolMode.WEDGE
		or mode == ToolMode.CYLINDER
		or mode == ToolMode.ARCH_PRIMITIVE
		or mode == ToolMode.SPHERE
		or mode == ToolMode.STAIRS
	)


## Returns true when [param mode] uses linear wall-drag orientation (90/45/free).
func _is_linear_wall_mode(mode: ToolMode) -> bool:
	return mode == ToolMode.WALL or mode == ToolMode.ARCH_PRIMITIVE


## Maps creation [enum ToolMode] to [enum MolotokPrimitives.ShapeType].
func _shape_for_mode(mode: ToolMode) -> MolotokPrimitives.ShapeType:
	if mode == ToolMode.FLOOR:
		return MolotokPrimitives.ShapeType.FLOOR_CEILING
	if mode == ToolMode.BOX:
		return MolotokPrimitives.ShapeType.BOX
	if mode == ToolMode.WEDGE:
		return MolotokPrimitives.ShapeType.WEDGE_RAMP
	if mode == ToolMode.CYLINDER:
		return MolotokPrimitives.ShapeType.CYLINDER
	if mode == ToolMode.ARCH_PRIMITIVE:
		return MolotokPrimitives.ShapeType.ARCH
	if mode == ToolMode.SPHERE:
		return MolotokPrimitives.ShapeType.SPHERE_DOME
	if mode == ToolMode.STAIRS:
		return MolotokPrimitives.ShapeType.STAIRS
	return MolotokPrimitives.ShapeType.WALL


## Begins dragging a new [MolotokBrush] primitive on the active grid plane.
func _begin_create_drag(
	camera: Camera3D,
	mb: InputEventMouseButton,
	edited_root: Node,
) -> int:
	var hit_pt: Dictionary = _intersect_ground_plane(camera, mb.position, _elevation_y)
	var raw_ok: Variant = hit_pt.get("hit", false)
	if not (raw_ok is bool and raw_ok):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var raw_pos: Variant = hit_pt.get("point", Vector3.ZERO)
	var pt: Vector3 = raw_pos if raw_pos is Vector3 else Vector3.ZERO
	var snapped: Vector3 = MolotokGridMath.snap_vector3(pt, _grid_step, false)
	snapped.y = _elevation_y

	_create_dragging = true
	_create_start_pt = snapped
	_create_end_pt = snapped + Vector3(_grid_step, 0.0, _grid_step)
	if _is_linear_wall_mode(_mode):
		_create_end_pt = snapped + Vector3(_grid_step, 0.0, 0.0)
	_create_height = _default_height_for_mode(_mode)
	_create_angle_step = _angle_step_for_modifiers(mb.shift_pressed, mb.alt_pressed)
	_create_last_mouse_y = mb.position.y
	_spawn_create_preview(edited_root)
	_sync_create_preview()
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Updates creation drag endpoint, angle snap mode, and live preview mesh.
func _update_create_drag(camera: Camera3D, motion: InputEventMouseMotion) -> void:
	_create_angle_step = _angle_step_for_modifiers(motion.shift_pressed, motion.alt_pressed)
	_create_last_mouse_y = motion.position.y
	var hit_pt: Dictionary = _intersect_ground_plane(camera, motion.position, _create_start_pt.y)
	var raw_ok: Variant = hit_pt.get("hit", false)
	if raw_ok is bool and raw_ok:
		var raw_pos: Variant = hit_pt.get("point", _create_end_pt)
		var pt: Vector3 = raw_pos if raw_pos is Vector3 else _create_end_pt
		var snapped: Vector3 = (
			pt if motion.alt_pressed else MolotokGridMath.snap_vector3(pt, _grid_step, false)
		)
		snapped.y = _create_start_pt.y
		_create_end_pt = snapped
		_sync_create_preview()


## Commits the dragged primitive as a real [MolotokBrush] via UndoRedo.
func _finish_create_drag(
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> void:
	_create_dragging = false
	var spec: Dictionary = _compute_create_spec()
	_free_create_preview()

	var raw_valid: Variant = spec.get("valid", false)
	if not (raw_valid is bool and raw_valid):
		return

	var shape: MolotokPrimitives.ShapeType = _shape_for_mode(_mode)
	var raw_params: Variant = spec.get("params", {})
	var params: Dictionary = raw_params if raw_params is Dictionary else {}
	var brush: MolotokBrush = MolotokPrimitives.create_brush(shape, params)
	brush.name = StringName(_node_name_for_mode(_mode))
	brush.position = _get_vec3(spec, "center", Vector3.ZERO)
	brush.rotation = Vector3(0.0, MolotokGeometryUtils.get_float(spec, "yaw", 0.0), 0.0)

	if is_instance_valid(undo_redo):
		undo_redo.create_action("Molotok Create Brush")
		undo_redo.add_do_method(edited_root, &"add_child", brush, true)
		undo_redo.add_do_property(brush, &"owner", edited_root)
		undo_redo.add_do_reference(brush)
		undo_redo.add_undo_method(edited_root, &"remove_child", brush)
		undo_redo.commit_action()
	else:
		edited_root.add_child(brush, true)
		brush.owner = edited_root

	brush.rebuild_mesh()
	_selection_state.sync_brushes([brush])
	_selection_state.clear_subobjects()
	_selected_brush = null
	_selected_cut_idx = -1
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(brush)


## Begins dragging or Shift/Ctrl-modifying vertex selection across one or more [MolotokBrush] nodes.
func _begin_vertex_drag(
	camera: Camera3D,
	mb: InputEventMouseButton,
	edited_root: Node,
	selection: EditorSelection,
) -> int:
	var pick: Dictionary = _pick_vertex(camera, mb.position, edited_root, selection)
	var raw_brush: Variant = pick.get("brush", null)
	var raw_v_idx: Variant = pick.get("vert_idx", -1)
	if not (raw_brush is MolotokBrush) or not (raw_v_idx is int) or (raw_v_idx as int) < 0:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var brush: MolotokBrush = raw_brush as MolotokBrush
	var v_idx: int = raw_v_idx as int
	if mb.ctrl_pressed:
		_selection_state.remove_vertex(brush, v_idx)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if mb.shift_pressed:
		_selection_state.add_vertex(brush, v_idx)
		_selection_state.set_primary_brush(brush)
		_ensure_node_in_selection(selection, brush)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if not _selection_state.has_vertex(brush, v_idx):
		_selection_state.set_vertices(brush, [v_idx], true)
	_selection_state.set_primary_brush(brush)
	_ensure_node_in_selection(selection, brush)

	_vert_drag_snapshots.clear()
	for target_b: MolotokBrush in _selection_state.get_brushes_with_vertices():
		var v_list: Array[int] = _selection_state.get_vertices(target_b)
		if v_list.is_empty():
			continue
		(
			_vert_drag_snapshots
			. append(
				{
					"brush": target_b,
					"verts": v_list,
					"old_verts": target_b.vertices.duplicate(),
					"old_faces": MolotokGeometryUtils.clone_dict_array(target_b.faces),
				}
			)
		)
	if _vert_drag_snapshots.is_empty():
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var world_pt: Vector3 = brush.global_transform * brush.vertices[v_idx]
	_vert_drag_plane = _compute_drag_plane(camera, world_pt)
	var ray_origin: Vector3 = camera.project_ray_origin(mb.position)
	var ray_dir: Vector3 = camera.project_ray_normal(mb.position)
	var hit: Variant = _vert_drag_plane.intersects_ray(ray_origin, ray_dir)
	_vert_start_hit = hit as Vector3 if hit is Vector3 else world_pt
	_vert_dragging = true
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Moves all selected vertices across affected brushes by the same grid-snapped world delta.
func _update_vertex_drag(camera: Camera3D, cursor_pos: Vector2) -> void:
	if _vert_drag_snapshots.is_empty():
		return
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var hit: Variant = _vert_drag_plane.intersects_ray(ray_origin, ray_dir)
	if not (hit is Vector3):
		return
	var delta_world: Vector3 = MolotokGridMath.snap_vector3(
		(hit as Vector3) - _vert_start_hit, _grid_step, true
	)
	_apply_vertex_snapshots_delta(_vert_drag_snapshots, delta_world)


## Commits the multi-brush vertex drag edit in one UndoRedo action.
func _finish_vertex_drag(undo_redo: EditorUndoRedoManager) -> void:
	var raw_snaps: Array[Dictionary] = _vert_drag_snapshots.duplicate()
	_vert_dragging = false
	_vert_drag_snapshots.clear()
	var commit_snaps: Array[Dictionary] = []
	for snap: Dictionary in raw_snaps:
		var brush: MolotokBrush = snap.get("brush", null) as MolotokBrush
		if not is_instance_valid(brush):
			continue
		var same_faces: Array[Dictionary] = snap["old_faces"]
		(
			commit_snaps
			. append(
				{
					"brush": brush,
					"old_verts": snap["old_verts"],
					"old_faces": same_faces,
					"new_verts": brush.vertices.duplicate(),
					"new_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
				}
			)
		)
	if not commit_snaps.is_empty():
		_commit_multi_poly_undo_redo(commit_snaps, "Molotok Move Vertices", undo_redo)


## Translates all selected vertices across affected brushes by [param delta_world] in one undo step.
func move_selected_vertices_world(
	delta_world: Vector3,
	undo_redo: EditorUndoRedoManager = null,
) -> bool:
	var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_vertices()
	if brushes.is_empty():
		return false
	var snapped_delta: Vector3 = MolotokGridMath.snap_vector3(delta_world, _grid_step, true)
	var snaps: Array[Dictionary] = []
	for brush: MolotokBrush in brushes:
		var v_list: Array[int] = _selection_state.get_vertices(brush)
		if v_list.is_empty():
			continue
		(
			snaps
			. append(
				{
					"brush": brush,
					"verts": v_list,
					"old_verts": brush.vertices.duplicate(),
					"old_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
				}
			)
		)
	if snaps.is_empty():
		return false
	_apply_vertex_snapshots_delta(snaps, snapped_delta)
	var commit_snaps: Array[Dictionary] = []
	for snap: Dictionary in snaps:
		var brush: MolotokBrush = snap["brush"] as MolotokBrush
		(
			commit_snaps
			. append(
				{
					"brush": brush,
					"old_verts": snap["old_verts"],
					"old_faces": snap["old_faces"],
					"new_verts": brush.vertices.duplicate(),
					"new_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
				}
			)
		)
	_commit_multi_poly_undo_redo(commit_snaps, "Molotok Move Vertices", undo_redo)
	return true


## Begins dragging or Shift/Ctrl/DblClick-modifying edge selection across [MolotokBrush] nodes.
func _begin_edge_drag(
	camera: Camera3D,
	mb: InputEventMouseButton,
	edited_root: Node,
	selection: EditorSelection,
) -> int:
	var pick: Dictionary = _pick_edge(camera, mb.position, edited_root, selection)
	var raw_brush: Variant = pick.get("brush", null)
	var raw_edge: Variant = pick.get("edge", Vector2i(-1, -1))
	if not (raw_brush is MolotokBrush) or not (raw_edge is Vector2i):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var edge: Vector2i = MolotokSelectionState.canonical_edge(raw_edge as Vector2i)
	if edge.x < 0 or edge.y < 0:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var brush: MolotokBrush = raw_brush as MolotokBrush
	if mb.double_click:
		var loop_edges: Array[Vector2i] = MolotokTopologyQuery.get_edge_loop(brush, edge)
		if mb.ctrl_pressed:
			for le: Vector2i in loop_edges:
				_selection_state.remove_edge(brush, le)
		elif mb.shift_pressed:
			for le: Vector2i in loop_edges:
				_selection_state.add_edge(brush, le)
			_selection_state.set_primary_brush(brush)
			_ensure_node_in_selection(selection, brush)
		else:
			_selection_state.set_edges(brush, loop_edges, true)
			_selection_state.set_primary_brush(brush)
			_ensure_node_in_selection(selection, brush)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if mb.ctrl_pressed:
		_selection_state.remove_edge(brush, edge)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if mb.shift_pressed:
		_selection_state.add_edge(brush, edge)
		_selection_state.set_primary_brush(brush)
		_ensure_node_in_selection(selection, brush)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if not _selection_state.has_edge(brush, edge):
		_selection_state.set_edges(brush, [edge], true)
	_selection_state.set_primary_brush(brush)
	_ensure_node_in_selection(selection, brush)

	_edge_drag_snapshots.clear()
	for target_b: MolotokBrush in _selection_state.get_brushes_with_edges():
		var e_list: Array[Vector2i] = _selection_state.get_edges(target_b)
		var unique_verts: Array[int] = _collect_edge_endpoints(e_list)
		if unique_verts.is_empty():
			continue
		(
			_edge_drag_snapshots
			. append(
				{
					"brush": target_b,
					"verts": unique_verts,
					"old_verts": target_b.vertices.duplicate(),
					"old_faces": MolotokGeometryUtils.clone_dict_array(target_b.faces),
				}
			)
		)
	if _edge_drag_snapshots.is_empty():
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var mid_world: Vector3 = (
		brush.global_transform * ((brush.vertices[edge.x] + brush.vertices[edge.y]) * 0.5)
	)
	_edge_drag_plane = _compute_drag_plane(camera, mid_world)
	var ray_origin: Vector3 = camera.project_ray_origin(mb.position)
	var ray_dir: Vector3 = camera.project_ray_normal(mb.position)
	var hit: Variant = _edge_drag_plane.intersects_ray(ray_origin, ray_dir)
	_edge_start_hit = hit as Vector3 if hit is Vector3 else mid_world
	_edge_dragging = true
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Moves all selected edges across affected brushes by the same grid-snapped world delta.
func _update_edge_drag(camera: Camera3D, cursor_pos: Vector2) -> void:
	if _edge_drag_snapshots.is_empty():
		return
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var hit: Variant = _edge_drag_plane.intersects_ray(ray_origin, ray_dir)
	if not (hit is Vector3):
		return
	var delta_world: Vector3 = MolotokGridMath.snap_vector3(
		(hit as Vector3) - _edge_start_hit, _grid_step, true
	)
	_apply_vertex_snapshots_delta(_edge_drag_snapshots, delta_world)


## Commits the multi-brush edge drag translation in one UndoRedo action.
func _finish_edge_drag(undo_redo: EditorUndoRedoManager) -> void:
	var raw_snaps: Array[Dictionary] = _edge_drag_snapshots.duplicate()
	_edge_dragging = false
	_edge_drag_snapshots.clear()
	var commit_snaps: Array[Dictionary] = []
	for snap: Dictionary in raw_snaps:
		var brush: MolotokBrush = snap.get("brush", null) as MolotokBrush
		if not is_instance_valid(brush):
			continue
		var same_faces: Array[Dictionary] = snap["old_faces"]
		(
			commit_snaps
			. append(
				{
					"brush": brush,
					"old_verts": snap["old_verts"],
					"old_faces": same_faces,
					"new_verts": brush.vertices.duplicate(),
					"new_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
				}
			)
		)
	if not commit_snaps.is_empty():
		_commit_multi_poly_undo_redo(commit_snaps, "Molotok Move Edges", undo_redo)


## Translates all selected edges across affected brushes by [param delta_world] in one undo step.
func move_selected_edges_world(
	delta_world: Vector3,
	undo_redo: EditorUndoRedoManager = null,
) -> bool:
	var brushes: Array[MolotokBrush] = _selection_state.get_brushes_with_edges()
	if brushes.is_empty():
		return false
	var snapped_delta: Vector3 = MolotokGridMath.snap_vector3(delta_world, _grid_step, true)
	var snaps: Array[Dictionary] = []
	for brush: MolotokBrush in brushes:
		var unique_verts: Array[int] = _collect_edge_endpoints(_selection_state.get_edges(brush))
		if unique_verts.is_empty():
			continue
		(
			snaps
			. append(
				{
					"brush": brush,
					"verts": unique_verts,
					"old_verts": brush.vertices.duplicate(),
					"old_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
				}
			)
		)
	if snaps.is_empty():
		return false
	_apply_vertex_snapshots_delta(snaps, snapped_delta)
	var commit_snaps: Array[Dictionary] = []
	for snap: Dictionary in snaps:
		var brush: MolotokBrush = snap["brush"] as MolotokBrush
		(
			commit_snaps
			. append(
				{
					"brush": brush,
					"old_verts": snap["old_verts"],
					"old_faces": snap["old_faces"],
					"new_verts": brush.vertices.duplicate(),
					"new_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
				}
			)
		)
	_commit_multi_poly_undo_redo(commit_snaps, "Molotok Move Edges", undo_redo)
	return true


## Begins dragging a new rectangular inset cut on a [MolotokBrush] or [MolotokWallBrush].
func _begin_cut_drag(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
) -> int:
	var hit_info: Dictionary = _pick_target_brush(camera, cursor_pos, edited_root, selection)
	var raw_ok: Variant = hit_info.get("hit", false)
	if not (raw_ok is bool and raw_ok):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var raw_kind: Variant = hit_info.get("kind", "")
	var kind: String = raw_kind if raw_kind is String else ""

	if kind == "poly":
		var brush: MolotokBrush = hit_info.get("brush", null) as MolotokBrush
		var raw_f: Variant = hit_info.get("face_idx", -1)
		var f_idx: int = raw_f if raw_f is int else -1
		if not is_instance_valid(brush) or f_idx < 0:
			return EditorPlugin.AFTER_GUI_INPUT_PASS
		var f_norm: Vector3 = brush.get_face_normal(f_idx)
		var f_center: Vector3 = brush.get_face_center(f_idx)
		var axes: Array[Vector3] = MolotokGeometryUtils.compute_face_axes(f_norm)
		var pt_local: Vector3 = _get_vec3(hit_info, "point_local", f_center)
		var rel: Vector3 = pt_local - f_center
		var start_uv: Vector2 = Vector2(
			MolotokGridMath.snap_scalar(rel.dot(axes[0]), _grid_step),
			MolotokGridMath.snap_scalar(rel.dot(axes[1]), _grid_step),
		)
		_cut_dragging = true
		_cut_is_poly = true
		_cut_poly_brush = brush
		_cut_face_idx = f_idx
		_cut_face_center = f_center
		_cut_face_normal = f_norm
		_cut_face_u = axes[0]
		_cut_face_v = axes[1]
		_cut_start_uv = start_uv
		_cut_end_uv = start_uv
		_selection_state.set_primary_brush(brush)
		_selection_state.set_faces(brush, [f_idx], true)
		_selected_brush = null
		_ensure_node_in_selection(selection, brush)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	var wall: MolotokWallBrush = hit_info.get("brush", null) as MolotokWallBrush
	if not is_instance_valid(wall):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var raw_uv: Variant = hit_info.get("local_uv", Vector2.ZERO)
	var uv: Vector2 = raw_uv if raw_uv is Vector2 else Vector2.ZERO
	var snapped_uv: Vector2 = _snap_uv_on_brush(wall, uv)

	_cut_dragging = true
	_cut_is_poly = false
	_cut_brush = wall
	_cut_start_uv = snapped_uv
	_cut_end_uv = snapped_uv
	_selected_brush = wall
	_selection_state.clear_all()
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(wall)
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Updates the live cut rectangle outline during CUT drag.
func _update_cut_drag(camera: Camera3D, cursor_pos: Vector2) -> void:
	if _cut_is_poly:
		if not is_instance_valid(_cut_poly_brush):
			return
		var uv: Vector2 = _project_cursor_to_poly_face_uv(
			_cut_poly_brush,
			_cut_face_center,
			_cut_face_normal,
			_cut_face_u,
			_cut_face_v,
			camera,
			cursor_pos
		)
		_cut_end_uv = Vector2(
			MolotokGridMath.snap_scalar(uv.x, _grid_step),
			MolotokGridMath.snap_scalar(uv.y, _grid_step),
		)
		return

	if not is_instance_valid(_cut_brush):
		return
	var wall_uv: Vector2 = _project_cursor_to_brush_front_uv(_cut_brush, camera, cursor_pos)
	_cut_end_uv = _snap_uv_on_brush(_cut_brush, wall_uv)


## Commits the dragged rectangle inset on [MolotokBrush] or [MolotokWallBrush] via UndoRedo.
func _finish_cut_drag(selection: EditorSelection, undo_redo: EditorUndoRedoManager) -> void:
	var u0: float = minf(_cut_start_uv.x, _cut_end_uv.x)
	var u1: float = maxf(_cut_start_uv.x, _cut_end_uv.x)
	var v0: float = minf(_cut_start_uv.y, _cut_end_uv.y)
	var v1: float = maxf(_cut_start_uv.y, _cut_end_uv.y)
	var was_poly: bool = _cut_is_poly
	var poly_brush: MolotokBrush = _cut_poly_brush
	var face_idx: int = _cut_face_idx
	var wall_brush: MolotokWallBrush = _cut_brush

	_cut_dragging = false
	_cut_is_poly = false
	_cut_poly_brush = null
	_cut_face_idx = -1
	_cut_brush = null

	if (u1 - u0) < 0.05 or (v1 - v0) < 0.05:
		return

	if was_poly:
		if not is_instance_valid(poly_brush) or face_idx < 0:
			return
		var old_verts: PackedVector3Array = poly_brush.vertices.duplicate()
		var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(poly_brush.faces)
		var inner_idx: int = poly_brush.inset_face(face_idx, Vector2(u0, v0), Vector2(u1, v1))
		if inner_idx < 0:
			return
		var new_verts: PackedVector3Array = poly_brush.vertices.duplicate()
		var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(poly_brush.faces)
		_commit_poly_undo_redo(
			poly_brush, old_verts, old_faces, new_verts, new_faces, "Molotok Cut Face", undo_redo
		)
		_selection_state.set_primary_brush(poly_brush)
		_selection_state.set_faces(poly_brush, [inner_idx], true)
		_ensure_node_in_selection(selection, poly_brush)
		return

	if not is_instance_valid(wall_brush):
		return
	var old_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(wall_brush.cuts)
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(wall_brush.cuts)
	(
		new_cuts
		. append(
			{
				"u0": u0,
				"u1": u1,
				"v0": v0,
				"v1": v1,
				"extrude": 0.0,
				"arch_height": 0.0,
				"arch_steps": 8,
			}
		)
	)
	_commit_cuts_undo_redo(wall_brush, old_cuts, new_cuts, "Molotok Add Cut", undo_redo)
	var new_idx: int = wall_brush.cuts.size() - 1
	_selected_brush = wall_brush
	_selected_cut_idx = new_idx
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(wall_brush)
	cut_selected.emit(wall_brush, new_idx, 0.0, 8)


## Begins interactive multi-face push/pull extrusion or Shift/Ctrl/DblClick/Alt+DblClick selection.
func _begin_push_pull_drag(
	camera: Camera3D,
	mb: InputEventMouseButton,
	edited_root: Node,
	selection: EditorSelection,
) -> int:
	var cursor_pos: Vector2 = mb.position
	var hit_info: Dictionary = _pick_target_brush(camera, cursor_pos, edited_root, selection)
	var raw_ok: Variant = hit_info.get("hit", false)
	if not (raw_ok is bool and raw_ok):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var raw_kind: Variant = hit_info.get("kind", "")
	var kind: String = raw_kind if raw_kind is String else ""

	if kind == "poly":
		var brush: MolotokBrush = hit_info.get("brush", null) as MolotokBrush
		var raw_f: Variant = hit_info.get("face_idx", -1)
		var f_idx: int = raw_f if raw_f is int else -1
		if not is_instance_valid(brush) or f_idx < 0:
			return EditorPlugin.AFTER_GUI_INPUT_PASS

		if mb.double_click:
			var queried_faces: Array[int] = (
				MolotokTopologyQuery.get_coplanar_faces(brush, f_idx)
				if mb.alt_pressed
				else MolotokTopologyQuery.get_connected_faces(brush, f_idx)
			)
			if mb.ctrl_pressed:
				for qf: int in queried_faces:
					_selection_state.remove_face(brush, qf)
			elif mb.shift_pressed:
				for qf: int in queried_faces:
					_selection_state.add_face(brush, qf)
				_selection_state.set_primary_brush(brush)
				_ensure_node_in_selection(selection, brush)
			else:
				_selection_state.set_faces(brush, queried_faces, true)
				_selection_state.set_primary_brush(brush)
				_ensure_node_in_selection(selection, brush)
			_selected_brush = null
			_redraw_overlay(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP

		if mb.ctrl_pressed:
			_selection_state.remove_face(brush, f_idx)
			_redraw_overlay(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP

		if mb.shift_pressed:
			_selection_state.add_face(brush, f_idx)
			_selection_state.set_primary_brush(brush)
			_selected_brush = null
			_ensure_node_in_selection(selection, brush)
			_redraw_overlay(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP

		if not _selection_state.has_face(brush, f_idx):
			_selection_state.set_faces(brush, [f_idx], true)
		_selection_state.set_primary_brush(brush)
		_selected_brush = null
		_ensure_node_in_selection(selection, brush)

		_pp_drag_snapshots.clear()
		for target_b: MolotokBrush in _selection_state.get_brushes_with_faces():
			var f_list: Array[int] = _selection_state.get_faces(target_b)
			if f_list.is_empty():
				continue
			f_list.sort()
			f_list.reverse()
			(
				_pp_drag_snapshots
				. append(
					{
						"brush": target_b,
						"faces": f_list,
						"old_verts": target_b.vertices.duplicate(),
						"old_faces": MolotokGeometryUtils.clone_dict_array(target_b.faces),
					}
				)
			)
		if _pp_drag_snapshots.is_empty():
			return EditorPlugin.AFTER_GUI_INPUT_PASS

		_pp_dragging = true
		_pp_is_poly = true
		_pp_start_mouse = cursor_pos
		_pp_hit_world = _get_vec3(hit_info, "world_point", brush.global_position)
		var norm_local: Vector3 = brush.get_face_normal(f_idx)
		_pp_face_normal_world = (brush.global_transform.basis * norm_local).normalized()
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if mb.alt_pressed or mb.ctrl_pressed:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var wall: MolotokWallBrush = hit_info.get("brush", null) as MolotokWallBrush
	if not is_instance_valid(wall):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var raw_cut_idx: Variant = hit_info.get("cut_index", -1)
	var cut_idx: int = raw_cut_idx if raw_cut_idx is int else -1
	if cut_idx < 0 or cut_idx >= wall.cuts.size():
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var cut_dict: Dictionary = wall.cuts[cut_idx]
	_pp_dragging = true
	_pp_is_poly = false
	_pp_brush = wall
	_pp_cut_idx = cut_idx
	_pp_old_cuts = MolotokGeometryUtils.clone_dict_array(wall.cuts)
	_pp_start_extrude = MolotokGeometryUtils.get_float(cut_dict, "extrude", 0.0)
	_pp_start_mouse = cursor_pos
	_pp_hit_world = _get_vec3(hit_info, "world_point", wall.global_position)
	_selected_brush = wall
	_selected_cut_idx = cut_idx
	_selection_state.clear_all()
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(wall)
	(
		cut_selected
		. emit(
			wall,
			cut_idx,
			MolotokGeometryUtils.get_float(cut_dict, "arch_height", 0.0),
			MolotokGeometryUtils.get_int(cut_dict, "arch_steps", 8),
		)
	)
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Projects mouse delta onto the target face normal and updates extrusion live across all brushes.
func _update_push_pull_drag(camera: Camera3D, motion: InputEventMouseMotion) -> void:
	var cursor_pos: Vector2 = motion.position
	if _pp_is_poly:
		if _pp_drag_snapshots.is_empty():
			return
		var delta_m: float = _compute_normal_drag_meters(
			camera, _pp_hit_world, _pp_face_normal_world, _pp_start_mouse, cursor_pos
		)
		var step: float = _grid_step if motion.shift_pressed else minf(_grid_step, FINE_DRAG_STEP)
		var snapped_d: float = MolotokGridMath.snap_scalar(delta_m, step)
		for snap: Dictionary in _pp_drag_snapshots:
			var brush: MolotokBrush = snap.get("brush", null) as MolotokBrush
			if not is_instance_valid(brush):
				continue
			brush.vertices = (snap["old_verts"] as PackedVector3Array).duplicate()
			brush.faces = MolotokGeometryUtils.clone_dict_array(
				snap["old_faces"] as Array[Dictionary]
			)
			if absf(snapped_d) >= 0.001:
				var f_list: Array[int] = snap["faces"]
				for fi: int in f_list:
					if fi >= 0 and fi < brush.faces.size():
						brush.extrude_face(fi, snapped_d, _texture_lock)
			else:
				brush.rebuild_mesh()
		return

	if not is_instance_valid(_pp_brush) or _pp_cut_idx < 0:
		return
	var wall_z_world: Vector3 = _pp_brush.global_transform.basis.z.normalized()
	var delta_wall: float = _compute_normal_drag_meters(
		camera, _pp_hit_world, wall_z_world, _pp_start_mouse, cursor_pos
	)
	var snap_step: float = minf(_grid_step, FINE_DRAG_STEP)
	var next_extrude: float = MolotokGridMath.snap_scalar(_pp_start_extrude + delta_wall, snap_step)
	if next_extrude <= -_pp_brush.wall_depth * 0.6:
		next_extrude = -_pp_brush.wall_depth
	_pp_brush.set_cut_extrude(_pp_cut_idx, next_extrude)


## Commits the live Push/Pull face(s) or cut change in one UndoRedo action.
func _finish_push_pull_drag(undo_redo: EditorUndoRedoManager) -> void:
	if _pp_is_poly:
		var raw_snaps: Array[Dictionary] = _pp_drag_snapshots.duplicate()
		_pp_dragging = false
		_pp_is_poly = false
		_pp_drag_snapshots.clear()
		var commit_snaps: Array[Dictionary] = []
		for snap: Dictionary in raw_snaps:
			var brush: MolotokBrush = snap.get("brush", null) as MolotokBrush
			if not is_instance_valid(brush):
				continue
			(
				commit_snaps
				. append(
					{
						"brush": brush,
						"old_verts": snap["old_verts"],
						"old_faces": snap["old_faces"],
						"new_verts": brush.vertices.duplicate(),
						"new_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
					}
				)
			)
		if not commit_snaps.is_empty():
			_commit_multi_poly_undo_redo(commit_snaps, "Molotok Extrude Faces", undo_redo)
		return

	var brush: MolotokWallBrush = _pp_brush
	var old_cuts: Array[Dictionary] = _pp_old_cuts
	_pp_dragging = false
	_pp_brush = null
	_pp_cut_idx = -1
	_pp_old_cuts = []
	if not is_instance_valid(brush):
		return
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.cuts)
	_commit_cuts_undo_redo(brush, old_cuts, new_cuts, "Molotok Push/Pull Cut", undo_redo)


## Begins 2-point plane bisect drag in CLIP mode.
func _begin_clip_drag(camera: Camera3D, cursor_pos: Vector2, edited_root: Node) -> int:
	var slice_plane: Plane = _compute_clip_work_plane(camera)
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var hit: Variant = slice_plane.intersects_ray(ray_origin, ray_dir)
	if not (hit is Vector3):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var snapped: Vector3 = MolotokGridMath.snap_vector3(hit as Vector3, _grid_step, true)
	_clip_dragging = true
	_clip_start_pt = snapped
	_clip_end_pt = snapped
	_clip_view_axis = slice_plane.normal
	_clip_plane_normal = Vector3.RIGHT
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Updates the second point and slice plane normal during CLIP drag.
func _update_clip_drag(camera: Camera3D, motion: InputEventMouseMotion) -> void:
	var slice_plane: Plane = Plane(_clip_view_axis, _clip_view_axis.dot(_clip_start_pt))
	var ray_origin: Vector3 = camera.project_ray_origin(motion.position)
	var ray_dir: Vector3 = camera.project_ray_normal(motion.position)
	var hit: Variant = slice_plane.intersects_ray(ray_origin, ray_dir)
	if not (hit is Vector3):
		return
	var pt: Vector3 = (
		hit as Vector3
		if motion.alt_pressed
		else MolotokGridMath.snap_vector3(hit as Vector3, _grid_step, true)
	)
	_clip_end_pt = pt
	var seg: Vector3 = _clip_end_pt - _clip_start_pt
	if seg.length_squared() > 1e-6:
		var norm: Vector3 = seg.cross(_clip_view_axis).normalized()
		if norm.length_squared() > 1e-6:
			_clip_plane_normal = norm


## Executes the 2-point plane bisect across all selected brushes in one UndoRedo action.
func _finish_clip_drag(
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> void:
	var p0: Vector3 = _clip_start_pt
	var p1: Vector3 = _clip_end_pt
	var world_n: Vector3 = _clip_plane_normal
	_clip_dragging = false

	if p0.distance_to(p1) < 0.05 or world_n.length_squared() < 1e-6:
		return

	var unit_n: Vector3 = world_n.normalized()
	var world_plane: Plane = Plane(unit_n, unit_n.dot(p0))
	clip_selected_by_world_plane(world_plane, undo_redo, selection)
	_redraw_overlay(edited_root)


## Clips all selected [MolotokBrush] nodes by [param world_plane] in one atomic undo action.
func clip_selected_by_world_plane(
	world_plane: Plane,
	undo_redo: EditorUndoRedoManager = null,
	selection: EditorSelection = null,
) -> bool:
	var world_n: Vector3 = world_plane.normal.normalized()
	if world_n.length_squared() < 1e-6:
		return false
	var targets: Array[MolotokBrush] = _resolve_or_convert_poly_brushes(undo_redo)
	if targets.is_empty():
		return false

	var world_pt: Vector3 = world_n * world_plane.d
	var local_planes: Array[Plane] = []
	for target: MolotokBrush in targets:
		var inv_xf: Transform3D = target.global_transform.affine_inverse()
		var local_pt: Vector3 = inv_xf * world_pt
		var local_n: Vector3 = (target.global_transform.basis.transposed() * world_n).normalized()
		if local_n.length_squared() < 1e-6:
			local_planes.append(Plane(Vector3.RIGHT, 0.0))
		else:
			local_planes.append(Plane(local_n, local_n.dot(local_pt)))

	return _apply_clip_to_brushes(
		targets, local_planes, "Molotok Clip Brushes", undo_redo, selection
	)


## Selects an edge or legacy cut and begins vertical drag in ARC mode.
func _begin_arc_drag(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
) -> int:
	var hit_info: Dictionary = _pick_target_brush(camera, cursor_pos, edited_root, selection)
	var raw_kind: Variant = hit_info.get("kind", "")
	var kind: String = raw_kind if raw_kind is String else ""

	if kind == "poly" or is_instance_valid(get_selected_poly_brush()):
		var edge_pick: Dictionary = _pick_edge(camera, cursor_pos, edited_root, selection)
		var raw_eb: Variant = edge_pick.get("brush", null)
		var raw_e: Variant = edge_pick.get("edge", Vector2i(-1, -1))
		if raw_eb is MolotokBrush and raw_e is Vector2i and (raw_e as Vector2i).x >= 0:
			var brush: MolotokBrush = raw_eb as MolotokBrush
			var edge: Vector2i = MolotokSelectionState.canonical_edge(raw_e as Vector2i)
			_arc_dragging = true
			_arc_is_poly = true
			_arc_poly_brush = brush
			_arc_edge = edge
			_arc_old_verts = brush.vertices.duplicate()
			_arc_old_faces = MolotokGeometryUtils.clone_dict_array(brush.faces)
			_arc_start_mouse_y = cursor_pos.y
			_arc_start_height = 0.0
			_arc_steps = 8
			_selection_state.set_primary_brush(brush)
			_selection_state.set_edges(brush, [edge], true)
			_ensure_node_in_selection(selection, brush)
			_redraw_overlay(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP

	var wall: MolotokWallBrush = hit_info.get("brush", null) as MolotokWallBrush
	if not is_instance_valid(wall):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var raw_cut_idx: Variant = hit_info.get("cut_index", -1)
	var cut_idx: int = raw_cut_idx if raw_cut_idx is int else -1
	if cut_idx < 0 or cut_idx >= wall.cuts.size():
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var cut_dict: Dictionary = wall.cuts[cut_idx]
	var cur_arch_h: float = MolotokGeometryUtils.get_float(cut_dict, "arch_height", 0.0)
	var cur_steps: int = MolotokGeometryUtils.get_int(cut_dict, "arch_steps", 8)
	var raw_uv: Variant = hit_info.get("local_uv", Vector2.ZERO)
	var uv: Vector2 = raw_uv if raw_uv is Vector2 else Vector2.ZERO

	_arc_dragging = true
	_arc_is_poly = false
	_arc_brush = wall
	_arc_cut_idx = cut_idx
	_arc_old_cuts = MolotokGeometryUtils.clone_dict_array(wall.cuts)
	_arc_start_hit_y = uv.y
	_arc_start_mouse_y = cursor_pos.y
	_arc_start_height = cur_arch_h
	_arc_steps = cur_steps
	_selected_brush = wall
	_selected_cut_idx = cut_idx
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(wall)
	cut_selected.emit(wall, cut_idx, cur_arch_h, cur_steps)
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Updates arch height live during vertical ARC drag.
func _update_arc_drag(camera: Camera3D, cursor_pos: Vector2) -> void:
	if _arc_is_poly:
		if not is_instance_valid(_arc_poly_brush) or _arc_edge.x < 0:
			return
		var dy: float = (_arc_start_mouse_y - cursor_pos.y) * 0.015
		var snap_step: float = minf(_grid_step, FINE_DRAG_STEP)
		var arch_h: float = maxf(0.05, MolotokGridMath.snap_scalar(dy, snap_step))
		_arc_poly_brush.vertices = _arc_old_verts.duplicate()
		_arc_poly_brush.faces = MolotokGeometryUtils.clone_dict_array(_arc_old_faces)
		_arc_poly_brush.arch_edge(_arc_edge.x, _arc_edge.y, arch_h, _arc_steps)
		return

	if not is_instance_valid(_arc_brush) or _arc_cut_idx < 0:
		return
	if _arc_cut_idx >= _arc_brush.cuts.size():
		return
	var uv: Vector2 = _project_cursor_to_brush_front_uv(_arc_brush, camera, cursor_pos)
	var dy_world: float = uv.y - _arc_start_hit_y
	if absf(dy_world) < 0.0001:
		dy_world = (_arc_start_mouse_y - cursor_pos.y) * 0.015
	var cut_dict: Dictionary = _arc_brush.cuts[_arc_cut_idx]
	var v1_val: float = MolotokGeometryUtils.get_float(cut_dict, "v1", _arc_brush.wall_height)
	var max_arch: float = maxf(0.0, _arc_brush.wall_height - v1_val)
	var raw_h: float = clampf(_arc_start_height + dy_world, 0.0, max_arch)
	var snap_step: float = minf(_grid_step, FINE_DRAG_STEP)
	var next_h: float = clampf(MolotokGridMath.snap_scalar(raw_h, snap_step), 0.0, max_arch)
	_arc_brush.set_cut_arch(_arc_cut_idx, next_h, _arc_steps)
	cut_selected.emit(_arc_brush, _arc_cut_idx, next_h, _arc_steps)


## Commits the live Arc change via UndoRedo.
func _finish_arc_drag(undo_redo: EditorUndoRedoManager) -> void:
	if _arc_is_poly:
		var poly_brush: MolotokBrush = _arc_poly_brush
		var old_verts: PackedVector3Array = _arc_old_verts
		var old_faces: Array[Dictionary] = _arc_old_faces
		_arc_dragging = false
		_arc_is_poly = false
		_arc_poly_brush = null
		_arc_edge = Vector2i(-1, -1)
		_arc_old_verts = PackedVector3Array()
		_arc_old_faces = []
		if not is_instance_valid(poly_brush):
			return
		var new_verts: PackedVector3Array = poly_brush.vertices.duplicate()
		var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(poly_brush.faces)
		_commit_poly_undo_redo(
			poly_brush, old_verts, old_faces, new_verts, new_faces, "Molotok Arch Edge", undo_redo
		)
		return

	var brush: MolotokWallBrush = _arc_brush
	var old_cuts: Array[Dictionary] = _arc_old_cuts
	_arc_dragging = false
	_arc_brush = null
	_arc_cut_idx = -1
	_arc_old_cuts = []
	if not is_instance_valid(brush):
		return
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.cuts)
	_commit_cuts_undo_redo(brush, old_cuts, new_cuts, "Molotok Arc Cut", undo_redo)


## Updates hover tracking across vertex, edge, face, and cut modes.
func _update_hover(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
) -> void:
	_clear_hover()
	if _is_creation_mode(_mode) or _mode == ToolMode.CLIP:
		return
	if _mode == ToolMode.VERTEX:
		var v_pick: Dictionary = _pick_vertex(camera, cursor_pos, edited_root, selection)
		_hovered_poly_brush = v_pick.get("brush", null) as MolotokBrush
		var raw_v: Variant = v_pick.get("vert_idx", -1)
		_hovered_vert_idx = raw_v if raw_v is int else -1
		return
	if _mode == ToolMode.EDGE:
		var e_pick: Dictionary = _pick_edge(camera, cursor_pos, edited_root, selection)
		_hovered_poly_brush = e_pick.get("brush", null) as MolotokBrush
		var raw_e: Variant = e_pick.get("edge", Vector2i(-1, -1))
		_hovered_edge = raw_e if raw_e is Vector2i else Vector2i(-1, -1)
		return

	var hit_info: Dictionary = _pick_target_brush(camera, cursor_pos, edited_root, selection)
	var raw_ok: Variant = hit_info.get("hit", false)
	if not (raw_ok is bool and raw_ok):
		return
	var raw_kind: Variant = hit_info.get("kind", "")
	var kind: String = raw_kind if raw_kind is String else ""
	if kind == "poly":
		_hovered_poly_brush = hit_info.get("brush", null) as MolotokBrush
		var raw_f: Variant = hit_info.get("face_idx", -1)
		_hovered_face_idx = raw_f if raw_f is int else -1
		if _mode == ToolMode.ARC:
			var e_pick: Dictionary = _pick_edge(camera, cursor_pos, edited_root, selection)
			var raw_e: Variant = e_pick.get("edge", Vector2i(-1, -1))
			_hovered_edge = raw_e if raw_e is Vector2i else Vector2i(-1, -1)
		return

	_hovered_brush = hit_info.get("brush", null) as MolotokWallBrush
	var raw_cut: Variant = hit_info.get("cut_index", -1)
	_hovered_cut_idx = raw_cut if raw_cut is int else -1
	var raw_top: Variant = hit_info.get("near_top_edge", false)
	_hovered_near_top = raw_top if raw_top is bool else false


## Clears all hover state variables.
func _clear_hover() -> void:
	_hovered_poly_brush = null
	_hovered_brush = null
	_hovered_cut_idx = -1
	_hovered_near_top = false
	_hovered_vert_idx = -1
	_hovered_edge = Vector2i(-1, -1)
	_hovered_face_idx = -1


## Cancels any active drag and restores pre-drag snapshots when [param revert] is true.
func _cancel_active_drag(revert: bool) -> void:
	if _create_dragging:
		_create_dragging = false
		_free_create_preview()
	if _vert_dragging:
		if revert:
			for snap: Dictionary in _vert_drag_snapshots:
				var b: MolotokBrush = snap.get("brush", null) as MolotokBrush
				if is_instance_valid(b):
					b.vertices = (snap["old_verts"] as PackedVector3Array).duplicate()
					b.faces = MolotokGeometryUtils.clone_dict_array(
						snap["old_faces"] as Array[Dictionary]
					)
					b.rebuild_mesh()
		_vert_dragging = false
		_vert_drag_snapshots.clear()
	if _edge_dragging:
		if revert:
			for snap: Dictionary in _edge_drag_snapshots:
				var b: MolotokBrush = snap.get("brush", null) as MolotokBrush
				if is_instance_valid(b):
					b.vertices = (snap["old_verts"] as PackedVector3Array).duplicate()
					b.faces = MolotokGeometryUtils.clone_dict_array(
						snap["old_faces"] as Array[Dictionary]
					)
					b.rebuild_mesh()
		_edge_dragging = false
		_edge_drag_snapshots.clear()
	if _cut_dragging:
		_cut_dragging = false
		_cut_is_poly = false
		_cut_poly_brush = null
		_cut_face_idx = -1
		_cut_brush = null
	if _pp_dragging:
		if revert:
			if _pp_is_poly:
				for snap: Dictionary in _pp_drag_snapshots:
					var b: MolotokBrush = snap.get("brush", null) as MolotokBrush
					if is_instance_valid(b):
						b.vertices = (snap["old_verts"] as PackedVector3Array).duplicate()
						b.faces = MolotokGeometryUtils.clone_dict_array(
							snap["old_faces"] as Array[Dictionary]
						)
						b.rebuild_mesh()
			elif not _pp_is_poly and is_instance_valid(_pp_brush):
				_pp_brush.cuts = MolotokGeometryUtils.clone_dict_array(_pp_old_cuts)
				_pp_brush.rebuild_mesh()
		_pp_dragging = false
		_pp_is_poly = false
		_pp_drag_snapshots.clear()
		_pp_brush = null
		_pp_cut_idx = -1
		_pp_old_cuts = []
	if _clip_dragging:
		_clip_dragging = false
	if _arc_dragging:
		if revert:
			if _arc_is_poly and is_instance_valid(_arc_poly_brush):
				_arc_poly_brush.vertices = _arc_old_verts.duplicate()
				_arc_poly_brush.faces = MolotokGeometryUtils.clone_dict_array(_arc_old_faces)
				_arc_poly_brush.rebuild_mesh()
			elif not _arc_is_poly and is_instance_valid(_arc_brush):
				_arc_brush.cuts = MolotokGeometryUtils.clone_dict_array(_arc_old_cuts)
				_arc_brush.rebuild_mesh()
		_arc_dragging = false
		_arc_is_poly = false
		_arc_poly_brush = null
		_arc_edge = Vector2i(-1, -1)
		_arc_old_verts = PackedVector3Array()
		_arc_old_faces = []
		_arc_brush = null
		_arc_cut_idx = -1
		_arc_old_cuts = []


## Spawns the live primitive preview [MolotokBrush] with collision disabled.
func _spawn_create_preview(edited_root: Node) -> void:
	_free_create_preview()
	var preview: MolotokBrush = MolotokBrush.new()
	preview.name = &"MolotokCreatePreview"
	preview.collision_layer = 0
	preview.collision_mask = 0
	edited_root.add_child(preview)
	_create_preview = preview


## Updates the live creation preview geometry and transform.
func _sync_create_preview() -> void:
	if not is_instance_valid(_create_preview):
		return
	var spec: Dictionary = _compute_create_spec()
	var shape: MolotokPrimitives.ShapeType = _shape_for_mode(_mode)
	var raw_params: Variant = spec.get("params", {})
	var params: Dictionary = raw_params if raw_params is Dictionary else {}
	var data: Dictionary = MolotokPrimitives.generate(shape, params)
	var raw_v: Variant = data.get("vertices", PackedVector3Array())
	var raw_f: Variant = data.get("faces", [])
	_create_preview.vertices = raw_v if raw_v is PackedVector3Array else PackedVector3Array()
	var typed_f: Array[Dictionary] = []
	if raw_f is Array:
		for item: Variant in raw_f as Array:
			if item is Dictionary:
				typed_f.append(item as Dictionary)
	_create_preview.faces = typed_f
	_create_preview.position = _get_vec3(spec, "center", _create_start_pt)
	_create_preview.rotation = Vector3(0.0, MolotokGeometryUtils.get_float(spec, "yaw", 0.0), 0.0)
	_create_preview.rebuild_mesh()
	for child: Node in _create_preview.get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).disabled = true


## Frees the temporary creation preview node.
func _free_create_preview() -> void:
	if is_instance_valid(_create_preview):
		var parent_node: Node = _create_preview.get_parent()
		if is_instance_valid(parent_node):
			parent_node.remove_child(_create_preview)
		_create_preview.queue_free()
	_create_preview = null


## Computes primitive dimensions, center, and yaw from start/end drag points.
func _compute_create_spec() -> Dictionary:
	if _is_linear_wall_mode(_mode):
		var depth_val: float = 0.5 if _mode == ToolMode.ARCH_PRIMITIVE else DEFAULT_WALL_DEPTH
		var pose: Dictionary = MolotokGridMath.compute_edge_aligned_wall_pose(
			_create_start_pt, _create_end_pt, depth_val, _grid_step, _create_angle_step
		)
		var width_val: float = maxf(MolotokGeometryUtils.get_float(pose, "width", 0.0), _grid_step)
		return {
			"valid": MolotokGeometryUtils.get_float(pose, "width", 0.0) >= 0.25,
			"center": _get_vec3(pose, "center", _create_start_pt),
			"yaw": MolotokGeometryUtils.get_float(pose, "yaw", 0.0),
			"params": {"width": width_val, "height": _create_height, "depth": depth_val},
		}

	var dx: float = _create_end_pt.x - _create_start_pt.x
	var dz: float = _create_end_pt.z - _create_start_pt.z
	var w: float = maxf(absf(dx), _grid_step)
	var d: float = maxf(absf(dz), _grid_step)
	var sx: float = 1.0 if dx >= 0.0 else -1.0
	var sz: float = 1.0 if dz >= 0.0 else -1.0
	var center: Vector3 = Vector3(
		_create_start_pt.x + sx * w * 0.5,
		_create_start_pt.y,
		_create_start_pt.z + sz * d * 0.5,
	)
	var valid_span: bool = absf(dx) >= 0.1 or absf(dz) >= 0.1
	var params: Dictionary = {}
	if _mode == ToolMode.FLOOR:
		params = {"width": w, "depth": d, "thickness": _grid_step}
	elif _mode == ToolMode.BOX:
		params = {"width": w, "height": clampf(maxf(w, d), 0.25, 4.0), "depth": d}
	elif _mode == ToolMode.WEDGE:
		params = {"width": w, "height": maxf(0.5, minf(w, d) * 0.5), "depth": d}
	elif _mode == ToolMode.CYLINDER:
		params = {"radius": maxf(0.25, minf(w, d) * 0.5), "height": 2.0, "sides": 16}
	elif _mode == ToolMode.SPHERE:
		params = {"radius": maxf(0.25, minf(w, d) * 0.5), "rings": 6, "segments": 12}
	else:
		var steps_cnt: int = clampi(roundi(d / 0.25), 2, 16)
		params = {"width": w, "height": maxf(1.0, d * 0.5), "depth": d, "steps": steps_cnt}
	return {"valid": valid_span, "center": center, "yaw": 0.0, "params": params}


## Returns angle snap degrees for Wall/Arch drag (90 default, 45 Shift, 0 Alt free).
func _angle_step_for_modifiers(shift_held: bool, alt_held: bool) -> float:
	if alt_held:
		return 0.0
	if shift_held:
		return 45.0
	return 90.0


## Returns default height in meters for creation [param mode].
func _default_height_for_mode(mode: ToolMode) -> float:
	if mode == ToolMode.FLOOR:
		return _grid_step
	if mode == ToolMode.WALL or mode == ToolMode.ARCH_PRIMITIVE:
		return DEFAULT_WALL_HEIGHT
	return 1.0


## Returns clean node name prefix for created [MolotokBrush] of [param mode].
func _node_name_for_mode(mode: ToolMode) -> String:
	if mode == ToolMode.FLOOR:
		return "MolotokFloorBrush"
	if mode == ToolMode.BOX:
		return "MolotokBoxBrush"
	if mode == ToolMode.WEDGE:
		return "MolotokWedgeBrush"
	if mode == ToolMode.CYLINDER:
		return "MolotokCylinderBrush"
	if mode == ToolMode.ARCH_PRIMITIVE:
		return "MolotokArchBrush"
	if mode == ToolMode.SPHERE:
		return "MolotokSphereBrush"
	if mode == ToolMode.STAIRS:
		return "MolotokStairsBrush"
	return "MolotokWallBrush"


## Resolves all selected [MolotokBrush] nodes or converts selected [MolotokWallBrush] for Clip.
func _resolve_or_convert_poly_brushes(undo_redo: EditorUndoRedoManager) -> Array[MolotokBrush]:
	var targets: Array[MolotokBrush] = get_selected_poly_brushes()
	if not targets.is_empty():
		return targets
	if is_instance_valid(_selected_brush):
		var converted: MolotokBrush = convert_selected_to_brush(undo_redo)
		if is_instance_valid(converted):
			return [converted]
	return []


## Returns true when [param brush] has vertices strictly on both sides of [param local_plane].
func _brush_intersects_plane(brush: MolotokBrush, local_plane: Plane) -> bool:
	if not is_instance_valid(brush) or brush.vertices.is_empty():
		return false
	var has_front: bool = false
	var has_back: bool = false
	for v: Vector3 in brush.vertices:
		var d: float = local_plane.distance_to(v)
		if d > MolotokBrush.GEOM_EPS:
			has_front = true
		elif d < -MolotokBrush.GEOM_EPS:
			has_back = true
		if has_front and has_back:
			return true
	return false


## Clips every intersected brush in [param targets] in one atomic UndoRedo action.
func _apply_clip_to_brushes(
	targets: Array[MolotokBrush],
	local_planes: Array[Plane],
	action_name: String,
	undo_redo: EditorUndoRedoManager,
	selection: EditorSelection = null,
) -> bool:
	var clipped_entries: Array[Dictionary] = []
	for i: int in range(mini(targets.size(), local_planes.size())):
		var brush: MolotokBrush = targets[i]
		var local_plane: Plane = local_planes[i]
		if not _brush_intersects_plane(brush, local_plane):
			continue
		var old_verts: PackedVector3Array = brush.vertices.duplicate()
		var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
		var clip_res: Dictionary = brush.clip_by_plane(local_plane, _clip_keep_mode)
		var raw_ok: Variant = clip_res.get("ok", false)
		if not (raw_ok is bool and raw_ok):
			continue
		var back_brush: MolotokBrush = clip_res.get("back", null) as MolotokBrush
		var parent_node: Node = brush.get_parent()
		var add_back: bool = (
			_clip_keep_mode == MolotokBrush.KEEP_BOTH
			and is_instance_valid(back_brush)
			and back_brush != brush
			and is_instance_valid(parent_node)
		)
		if not add_back and is_instance_valid(back_brush) and back_brush != brush:
			back_brush.free()
			back_brush = null
		(
			clipped_entries
			. append(
				{
					"brush": brush,
					"old_verts": old_verts,
					"old_faces": old_faces,
					"new_verts": brush.vertices.duplicate(),
					"new_faces": MolotokGeometryUtils.clone_dict_array(brush.faces),
					"back_brush": back_brush if add_back else null,
					"parent": parent_node,
					"owner": brush.owner,
				}
			)
		)

	if clipped_entries.is_empty():
		return false

	if is_instance_valid(undo_redo):
		undo_redo.create_action(action_name)
		for entry: Dictionary in clipped_entries:
			var brush: MolotokBrush = entry["brush"] as MolotokBrush
			var back_b: MolotokBrush = entry["back_brush"] as MolotokBrush
			var parent_node: Node = entry["parent"] as Node
			undo_redo.add_do_property(brush, &"vertices", entry["new_verts"])
			undo_redo.add_do_property(brush, &"faces", entry["new_faces"])
			undo_redo.add_do_method(brush, &"rebuild_mesh")
			if is_instance_valid(back_b) and is_instance_valid(parent_node):
				undo_redo.add_do_method(parent_node, &"add_child", back_b, true)
				undo_redo.add_do_property(back_b, &"owner", entry["owner"])
				undo_redo.add_do_reference(back_b)
				undo_redo.add_undo_method(parent_node, &"remove_child", back_b)
			undo_redo.add_undo_property(brush, &"vertices", entry["old_verts"])
			undo_redo.add_undo_property(brush, &"faces", entry["old_faces"])
			undo_redo.add_undo_method(brush, &"rebuild_mesh")
		undo_redo.commit_action()
	else:
		for entry: Dictionary in clipped_entries:
			var back_b: MolotokBrush = entry["back_brush"] as MolotokBrush
			var parent_node: Node = entry["parent"] as Node
			if is_instance_valid(back_b) and is_instance_valid(parent_node):
				parent_node.add_child(back_b, true)
				back_b.owner = entry["owner"]
				back_b.rebuild_mesh()

	for entry: Dictionary in clipped_entries:
		var brush: MolotokBrush = entry["brush"] as MolotokBrush
		_selection_state.clear_brush_subobjects(brush)
		var back_b: MolotokBrush = entry["back_brush"] as MolotokBrush
		if is_instance_valid(back_b):
			_selection_state.add_brush(back_b)
			_ensure_node_in_selection(selection, back_b)
	return true


## Picks target brush prioritizing currently selected brush(es), testing all front-facing faces.
func _pick_target_brush(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection = null,
) -> Dictionary:
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var poly_brushes: Array[MolotokBrush] = []
	var wall_brushes: Array[MolotokWallBrush] = []
	_collect_brushes(edited_root, poly_brushes, wall_brushes)

	var prioritized: Array[Node] = _get_prioritized_selected_nodes(selection)
	var pri_poly: Array[MolotokBrush] = []
	var pri_wall: Array[MolotokWallBrush] = []
	var rem_poly: Array[MolotokBrush] = []
	var rem_wall: Array[MolotokWallBrush] = []

	for pb: MolotokBrush in poly_brushes:
		if prioritized.has(pb):
			pri_poly.append(pb)
		else:
			rem_poly.append(pb)
	for wb: MolotokWallBrush in wall_brushes:
		if prioritized.has(wb):
			pri_wall.append(wb)
		else:
			rem_wall.append(wb)

	if not pri_poly.is_empty() or not pri_wall.is_empty():
		var pri_hit: Dictionary = _raycast_brush_lists(ray_origin, ray_dir, pri_poly, pri_wall)
		var raw_pri_ok: Variant = pri_hit.get("hit", false)
		if raw_pri_ok is bool and raw_pri_ok:
			return pri_hit

	return _raycast_brush_lists(ray_origin, ray_dir, rem_poly, rem_wall)


## Raycasts lists of [MolotokBrush] and [MolotokWallBrush] nodes and returns closest real 3D hit.
func _raycast_brush_lists(
	ray_origin: Vector3,
	ray_dir: Vector3,
	poly_list: Array[MolotokBrush],
	wall_list: Array[MolotokWallBrush],
) -> Dictionary:
	var best_dist_sq: float = INF
	var best_hit: Dictionary = {"hit": false}

	for pb: MolotokBrush in poly_list:
		if pb == _create_preview:
			continue
		var inv_xf: Transform3D = pb.global_transform.affine_inverse()
		var local_origin: Vector3 = inv_xf * ray_origin
		var local_dir: Vector3 = (inv_xf.basis * ray_dir).normalized()
		var hit: Dictionary = pb.raycast_face(local_origin, local_dir)
		var raw_ok: Variant = hit.get("hit", false)
		if not (raw_ok is bool and raw_ok):
			continue
		var local_pt: Vector3 = _get_vec3(hit, "point", Vector3.ZERO)
		var world_pt: Vector3 = pb.global_transform * local_pt
		var dist_sq: float = ray_origin.distance_squared_to(world_pt)
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best_hit = {
				"hit": true,
				"kind": "poly",
				"brush": pb,
				"face_idx": MolotokGeometryUtils.get_int(hit, "face_idx", -1),
				"point_local": local_pt,
				"normal_local": _get_vec3(hit, "normal", Vector3.UP),
				"world_point": world_pt,
			}

	for wb: MolotokWallBrush in wall_list:
		var hit: Dictionary = wb.hit_test_front_face(ray_origin, ray_dir)
		var raw_ok: Variant = hit.get("hit", false)
		if not (raw_ok is bool and raw_ok):
			continue
		var local_pt: Vector3 = _get_vec3(hit, "point", Vector3.ZERO)
		var world_pt: Vector3 = wb.global_transform * local_pt
		var dist_sq: float = ray_origin.distance_squared_to(world_pt)
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best_hit = hit.duplicate()
			best_hit["kind"] = "wall"
			best_hit["brush"] = wb
			best_hit["world_point"] = world_pt

	return best_hit


## Returns prioritized selected [MolotokBrush] and [MolotokWallBrush] nodes.
func _get_prioritized_selected_nodes(selection: EditorSelection) -> Array[Node]:
	var out: Array[Node] = []
	if is_instance_valid(selection):
		for node: Node in selection.get_selected_nodes():
			if node is MolotokBrush or node is MolotokWallBrush:
				out.append(node)
	for pb: MolotokBrush in _selection_state.get_brushes():
		if not out.has(pb):
			out.append(pb)
	if is_instance_valid(_selected_brush) and not out.has(_selected_brush):
		out.append(_selected_brush)
	return out


## Recursively collects [MolotokBrush] and [MolotokWallBrush] nodes under [param node].
func _collect_brushes(
	node: Node,
	out_poly: Array[MolotokBrush],
	out_wall: Array[MolotokWallBrush],
) -> void:
	if not is_instance_valid(node):
		return
	if node is MolotokBrush:
		out_poly.append(node as MolotokBrush)
	elif node is MolotokWallBrush:
		out_wall.append(node as MolotokWallBrush)
	for child: Node in node.get_children():
		_collect_brushes(child, out_poly, out_wall)


## Picks the closest vertex on prioritized or scene [MolotokBrush] nodes in screen space.
func _pick_vertex(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
) -> Dictionary:
	var pri: Array[MolotokBrush] = _get_candidate_poly_brushes(edited_root, selection)
	var hit: Dictionary = _pick_vertex_in_list(camera, cursor_pos, pri)
	if not hit.is_empty():
		return hit
	var all_poly: Array[MolotokBrush] = []
	var all_wall: Array[MolotokWallBrush] = []
	_collect_brushes(edited_root, all_poly, all_wall)
	var rem: Array[MolotokBrush] = []
	for pb: MolotokBrush in all_poly:
		if pb != _create_preview and not pri.has(pb):
			rem.append(pb)
	return _pick_vertex_in_list(camera, cursor_pos, rem)


## Picks the closest vertex among [param candidates] within [constant SUBOBJECT_PICK_PX].
func _pick_vertex_in_list(
	camera: Camera3D,
	cursor_pos: Vector2,
	candidates: Array[MolotokBrush],
) -> Dictionary:
	var best_px_sq: float = SUBOBJECT_PICK_PX * SUBOBJECT_PICK_PX
	var best_brush: MolotokBrush = null
	var best_vi: int = -1

	for brush: MolotokBrush in candidates:
		var xf: Transform3D = brush.global_transform
		for vi: int in range(brush.vertices.size()):
			var world_pt: Vector3 = xf * brush.vertices[vi]
			if camera.is_position_behind(world_pt):
				continue
			var sp: Vector2 = camera.unproject_position(world_pt)
			var d_sq: float = sp.distance_squared_to(cursor_pos)
			if d_sq < best_px_sq:
				best_px_sq = d_sq
				best_brush = brush
				best_vi = vi

	if not is_instance_valid(best_brush):
		return {}
	return {"brush": best_brush, "vert_idx": best_vi}


## Picks the closest perimeter edge on prioritized or scene [MolotokBrush] nodes.
func _pick_edge(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
) -> Dictionary:
	var pri: Array[MolotokBrush] = _get_candidate_poly_brushes(edited_root, selection)
	var hit: Dictionary = _pick_edge_in_list(camera, cursor_pos, pri)
	if not hit.is_empty():
		return hit
	var all_poly: Array[MolotokBrush] = []
	var all_wall: Array[MolotokWallBrush] = []
	_collect_brushes(edited_root, all_poly, all_wall)
	var rem: Array[MolotokBrush] = []
	for pb: MolotokBrush in all_poly:
		if pb != _create_preview and not pri.has(pb):
			rem.append(pb)
	return _pick_edge_in_list(camera, cursor_pos, rem)


## Picks the closest perimeter edge among [param candidates] within [constant SUBOBJECT_PICK_PX].
func _pick_edge_in_list(
	camera: Camera3D,
	cursor_pos: Vector2,
	candidates: Array[MolotokBrush],
) -> Dictionary:
	var best_px_sq: float = SUBOBJECT_PICK_PX * SUBOBJECT_PICK_PX
	var best_brush: MolotokBrush = null
	var best_edge: Vector2i = Vector2i(-1, -1)

	for brush: MolotokBrush in candidates:
		var xf: Transform3D = brush.global_transform
		for edge: Vector2i in brush.get_unique_edges():
			var wa: Vector3 = xf * brush.vertices[edge.x]
			var wb: Vector3 = xf * brush.vertices[edge.y]
			if camera.is_position_behind(wa) and camera.is_position_behind(wb):
				continue
			var sa: Vector2 = camera.unproject_position(wa)
			var sb: Vector2 = camera.unproject_position(wb)
			var closest: Vector2 = Geometry2D.get_closest_point_to_segment(cursor_pos, sa, sb)
			var d_sq: float = closest.distance_squared_to(cursor_pos)
			if d_sq < best_px_sq:
				best_px_sq = d_sq
				best_brush = brush
				best_edge = edge

	if not is_instance_valid(best_brush):
		return {}
	return {"brush": best_brush, "edge": best_edge}


## Returns prioritized selected [MolotokBrush] nodes, or all scene [MolotokBrush] nodes.
func _get_candidate_poly_brushes(
	edited_root: Node,
	selection: EditorSelection,
) -> Array[MolotokBrush]:
	var pri: Array[MolotokBrush] = []
	for node: Node in _get_prioritized_selected_nodes(selection):
		if node is MolotokBrush and node != _create_preview:
			pri.append(node as MolotokBrush)
	if not pri.is_empty():
		return pri
	var all_poly: Array[MolotokBrush] = []
	var all_wall: Array[MolotokWallBrush] = []
	_collect_brushes(edited_root, all_poly, all_wall)
	return all_poly


## Computes a drag plane through [param anchor_world] suited to perspective or ortho view.
func _compute_drag_plane(camera: Camera3D, anchor_world: Vector3) -> Plane:
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var cam_n: Vector3 = -camera.global_transform.basis.z.normalized()
		return Plane(cam_n, cam_n.dot(anchor_world))
	return Plane(Vector3.UP, anchor_world.y)


## Computes the work plane used for 2-point CLIP dragging in perspective or ortho views.
func _compute_clip_work_plane(camera: Camera3D) -> Plane:
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var cam_n: Vector3 = -camera.global_transform.basis.z.normalized()
		var brushes: Array[MolotokBrush] = get_selected_poly_brushes()
		var target_center: Vector3 = Vector3(0.0, _elevation_y, 0.0)
		if not brushes.is_empty():
			var sum: Vector3 = Vector3.ZERO
			for b: MolotokBrush in brushes:
				sum += b.global_position
			target_center = sum / float(brushes.size())
		return Plane(cam_n, cam_n.dot(target_center))
	return Plane(Vector3.UP, _elevation_y)


## Computes signed drag meters along [param axis_world] from screen mouse delta.
func _compute_normal_drag_meters(
	camera: Camera3D,
	anchor_world: Vector3,
	axis_world: Vector3,
	start_mouse: Vector2,
	cursor_pos: Vector2,
) -> float:
	var p0_2d: Vector2 = camera.unproject_position(anchor_world)
	var p1_2d: Vector2 = camera.unproject_position(anchor_world + axis_world)
	var axis_2d: Vector2 = p1_2d - p0_2d
	if axis_2d.length() >= 8.0:
		return (cursor_pos - start_mouse).dot(axis_2d.normalized()) / axis_2d.length()
	return (start_mouse.y - cursor_pos.y) * 0.02


## Intersects cursor ray with the horizontal plane at [param plane_y], with ortho fallback.
func _intersect_ground_plane(
	camera: Camera3D,
	cursor_pos: Vector2,
	plane_y: float,
) -> Dictionary:
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	if absf(Vector3.UP.dot(ray_dir)) >= 0.01:
		return MolotokGridMath.intersect_plane(ray_origin, ray_dir, Vector3.UP, plane_y)
	var cam_normal: Vector3 = -camera.global_transform.basis.z.normalized()
	var ref_pt: Vector3 = Vector3(0.0, plane_y, 0.0)
	return MolotokGridMath.intersect_plane(ray_origin, ray_dir, cam_normal, cam_normal.dot(ref_pt))


## Projects cursor ray onto a [MolotokBrush] face plane in face-local (u, v) coordinates.
func _project_cursor_to_poly_face_uv(
	brush: MolotokBrush,
	face_center: Vector3,
	face_normal: Vector3,
	u_axis: Vector3,
	v_axis: Vector3,
	camera: Camera3D,
	cursor_pos: Vector2,
) -> Vector2:
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var inv_xf: Transform3D = brush.global_transform.affine_inverse()
	var local_origin: Vector3 = inv_xf * ray_origin
	var local_dir: Vector3 = (inv_xf.basis * ray_dir).normalized()
	var denom: float = local_dir.dot(face_normal)
	if absf(denom) < 0.0001:
		return Vector2.ZERO
	var t_val: float = (face_center - local_origin).dot(face_normal) / denom
	var hit_pt: Vector3 = local_origin + local_dir * maxf(t_val, 0.0)
	var rel: Vector3 = hit_pt - face_center
	return Vector2(rel.dot(u_axis), rel.dot(v_axis))


## Projects cursor ray onto [param brush]'s local front face plane z = wall_depth * 0.5.
func _project_cursor_to_brush_front_uv(
	brush: MolotokWallBrush,
	camera: Camera3D,
	cursor_pos: Vector2,
) -> Vector2:
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var inv_xf: Transform3D = brush.global_transform.affine_inverse()
	var local_origin: Vector3 = inv_xf * ray_origin
	var local_dir: Vector3 = (inv_xf.basis * ray_dir).normalized()
	if absf(local_dir.z) < 0.0001:
		return Vector2.ZERO
	var t_val: float = ((brush.wall_depth * 0.5) - local_origin.z) / local_dir.z
	var pt: Vector3 = local_origin + local_dir * maxf(t_val, 0.0)
	var half_w: float = brush.wall_width * 0.5
	return Vector2(clampf(pt.x, -half_w, half_w), clampf(pt.y, 0.0, brush.wall_height))


## Snaps local (u, v) coordinates to [_grid_step] clamped inside [param brush] face bounds.
func _snap_uv_on_brush(brush: MolotokWallBrush, uv: Vector2) -> Vector2:
	var half_w: float = brush.wall_width * 0.5
	var su: float = clampf(MolotokGridMath.snap_scalar(uv.x, _grid_step), -half_w, half_w)
	var sv: float = clampf(MolotokGridMath.snap_scalar(uv.y, _grid_step), 0.0, brush.wall_height)
	return Vector2(su, sv)


## Rebuilds the 3D [ImmediateMesh] highlight lines for previews, sub-objects, and cuts.
func _redraw_overlay(edited_root: Node) -> void:
	if not is_active() or not is_instance_valid(edited_root):
		_overlay.clear()
		return
	var mesh_inst: MeshInstance3D = _overlay.ensure_node(edited_root)
	var imm: ImmediateMesh = mesh_inst.mesh as ImmediateMesh
	if not is_instance_valid(imm):
		imm = ImmediateMesh.new()
		mesh_inst.mesh = imm
	imm.clear_surfaces()

	var has_lines: bool = false
	imm.surface_begin(Mesh.PRIMITIVE_LINES, _overlay.get_material())

	if _create_dragging and is_instance_valid(_create_preview):
		_draw_poly_brush_edges(imm, _create_preview, COLOR_PREVIEW)
		has_lines = true

	var overlay_brushes: Array[MolotokBrush] = _collect_overlay_poly_brushes()
	for target_poly: MolotokBrush in overlay_brushes:
		if is_instance_valid(target_poly) and target_poly.is_inside_tree():
			if _mode == ToolMode.CLIP:
				_draw_poly_brush_edges(imm, target_poly, COLOR_CUT_IDLE)
				has_lines = true
			elif _draw_poly_subobjects(imm, target_poly):
				has_lines = true

	if _cut_dragging and _cut_is_poly and is_instance_valid(_cut_poly_brush):
		_draw_poly_cut_preview(imm)
		has_lines = true

	if _clip_dragging:
		MolotokOverlayHelper.emit_line(imm, _clip_start_pt, _clip_end_pt, COLOR_CLIP_LINE)
		var mid_clip: Vector3 = (_clip_start_pt + _clip_end_pt) * 0.5
		MolotokOverlayHelper.emit_line(
			imm, mid_clip, mid_clip + _clip_plane_normal * 0.5, COLOR_CUT_ACTIVE
		)
		has_lines = true

	var target_wall: MolotokWallBrush = null
	if is_instance_valid(_cut_brush):
		target_wall = _cut_brush
	elif is_instance_valid(_pp_brush):
		target_wall = _pp_brush
	elif is_instance_valid(_arc_brush):
		target_wall = _arc_brush
	elif is_instance_valid(_hovered_brush):
		target_wall = _hovered_brush
	elif is_instance_valid(_selected_brush):
		target_wall = _selected_brush

	if is_instance_valid(target_wall) and target_wall.is_inside_tree():
		for idx: int in range(target_wall.cuts.size()):
			var is_active_cut: bool = (
				(target_wall == _selected_brush and idx == _selected_cut_idx)
				or (target_wall == _hovered_brush and idx == _hovered_cut_idx)
			)
			var col: Color = COLOR_CUT_ACTIVE if is_active_cut else COLOR_CUT_IDLE
			var highlight_top: bool = (
				_mode == ToolMode.ARC
				and (is_active_cut or (target_wall == _hovered_brush and _hovered_near_top))
			)
			_draw_cut_outline(imm, target_wall, target_wall.cuts[idx], col, highlight_top)
			has_lines = true

	if _cut_dragging and not _cut_is_poly and is_instance_valid(_cut_brush):
		var drag_cut: Dictionary = {
			"u0": minf(_cut_start_uv.x, _cut_end_uv.x),
			"u1": maxf(_cut_start_uv.x, _cut_end_uv.x),
			"v0": minf(_cut_start_uv.y, _cut_end_uv.y),
			"v1": maxf(_cut_start_uv.y, _cut_end_uv.y),
			"extrude": 0.0,
			"arch_height": 0.0,
			"arch_steps": 8,
		}
		_draw_cut_outline(imm, _cut_brush, drag_cut, COLOR_PREVIEW, false)
		has_lines = true

	if has_lines:
		imm.surface_end()
	else:
		imm.clear_surfaces()


## Draws all n-gon perimeter edges of [param brush] into [param imm].
func _draw_poly_brush_edges(imm: ImmediateMesh, brush: MolotokBrush, color: Color) -> void:
	var xf: Transform3D = brush.global_transform
	for edge: Vector2i in brush.get_unique_edges():
		MolotokOverlayHelper.emit_line(
			imm, xf * brush.vertices[edge.x], xf * brush.vertices[edge.y], color
		)


## Collects all unique selected, dragged, and hovered [MolotokBrush] nodes for overlay drawing.
func _collect_overlay_poly_brushes() -> Array[MolotokBrush]:
	var out: Array[MolotokBrush] = []
	for brush: MolotokBrush in _selection_state.get_brushes():
		if not out.has(brush):
			out.append(brush)
	for snap: Dictionary in _vert_drag_snapshots:
		var b: MolotokBrush = snap.get("brush", null) as MolotokBrush
		if is_instance_valid(b) and not out.has(b):
			out.append(b)
	for snap: Dictionary in _edge_drag_snapshots:
		var b: MolotokBrush = snap.get("brush", null) as MolotokBrush
		if is_instance_valid(b) and not out.has(b):
			out.append(b)
	for snap: Dictionary in _pp_drag_snapshots:
		var b: MolotokBrush = snap.get("brush", null) as MolotokBrush
		if is_instance_valid(b) and not out.has(b):
			out.append(b)
	for extra: MolotokBrush in [_cut_poly_brush, _arc_poly_brush, _hovered_poly_brush]:
		if is_instance_valid(extra) and not out.has(extra):
			out.append(extra)
	return out


## Draws vertex, edge, or face highlights for [param brush] in sub-object modes.
func _draw_poly_subobjects(imm: ImmediateMesh, brush: MolotokBrush) -> bool:
	var xf: Transform3D = brush.global_transform
	var drew: bool = false

	if _mode == ToolMode.VERTEX:
		for vi: int in range(brush.vertices.size()):
			var active_v: bool = (
				_selection_state.has_vertex(brush, vi)
				or (brush == _hovered_poly_brush and vi == _hovered_vert_idx)
			)
			var col: Color = COLOR_CUT_ACTIVE if active_v else COLOR_CUT_IDLE
			MolotokOverlayHelper.emit_cross(
				imm, xf * brush.vertices[vi], 0.06 if active_v else 0.04, col
			)
			drew = true
		return drew

	if _mode == ToolMode.EDGE or _mode == ToolMode.ARC:
		for edge: Vector2i in brush.get_unique_edges():
			var active_e: bool = (
				_selection_state.has_edge(brush, edge)
				or (brush == _hovered_poly_brush and _same_edge(edge, _hovered_edge))
			)
			var col: Color = COLOR_TOP_EDGE if active_e else COLOR_CUT_IDLE
			MolotokOverlayHelper.emit_line(
				imm, xf * brush.vertices[edge.x], xf * brush.vertices[edge.y], col
			)
			drew = true
		return drew

	if _mode == ToolMode.FACE_PUSH_PULL or _mode == ToolMode.CUT:
		var hl_faces: Array[int] = _selection_state.get_faces(brush)
		if brush == _hovered_poly_brush and _hovered_face_idx >= 0:
			if not hl_faces.has(_hovered_face_idx):
				hl_faces.append(_hovered_face_idx)
		for hl_face: int in hl_faces:
			if hl_face >= 0 and hl_face < brush.faces.size():
				var poly: PackedVector3Array = brush.get_face_polygon(hl_face)
				var norm_off: Vector3 = brush.get_face_normal(hl_face) * OVERLAY_Z_OFFSET
				for i: int in range(poly.size()):
					var a: Vector3 = xf * (poly[i] + norm_off)
					var b: Vector3 = xf * (poly[(i + 1) % poly.size()] + norm_off)
					MolotokOverlayHelper.emit_line(imm, a, b, COLOR_CUT_ACTIVE)
					drew = true
	return drew


## Draws the live rectangular cut preview on [_cut_poly_brush]'s face plane.
func _draw_poly_cut_preview(imm: ImmediateMesh) -> void:
	var xf: Transform3D = _cut_poly_brush.global_transform
	var u0: float = minf(_cut_start_uv.x, _cut_end_uv.x)
	var u1: float = maxf(_cut_start_uv.x, _cut_end_uv.x)
	var v0: float = minf(_cut_start_uv.y, _cut_end_uv.y)
	var v1: float = maxf(_cut_start_uv.y, _cut_end_uv.y)
	var off: Vector3 = _cut_face_normal * OVERLAY_Z_OFFSET
	var p0: Vector3 = xf * (_cut_face_center + _cut_face_u * u0 + _cut_face_v * v0 + off)
	var p1: Vector3 = xf * (_cut_face_center + _cut_face_u * u0 + _cut_face_v * v1 + off)
	var p2: Vector3 = xf * (_cut_face_center + _cut_face_u * u1 + _cut_face_v * v1 + off)
	var p3: Vector3 = xf * (_cut_face_center + _cut_face_u * u1 + _cut_face_v * v0 + off)
	MolotokOverlayHelper.emit_line(imm, p0, p1, COLOR_PREVIEW)
	MolotokOverlayHelper.emit_line(imm, p1, p2, COLOR_PREVIEW)
	MolotokOverlayHelper.emit_line(imm, p2, p3, COLOR_PREVIEW)
	MolotokOverlayHelper.emit_line(imm, p3, p0, COLOR_PREVIEW)


## Draws a cut's perimeter and optional elliptical arch curve into [param imm].
func _draw_cut_outline(
	imm: ImmediateMesh,
	brush: MolotokWallBrush,
	cut_dict: Dictionary,
	color: Color,
	highlight_top: bool,
) -> void:
	var xf: Transform3D = brush.global_transform
	var u0: float = MolotokGeometryUtils.get_float(cut_dict, "u0", 0.0)
	var u1: float = MolotokGeometryUtils.get_float(cut_dict, "u1", 0.0)
	var v0: float = MolotokGeometryUtils.get_float(cut_dict, "v0", 0.0)
	var v1: float = MolotokGeometryUtils.get_float(cut_dict, "v1", 0.0)
	var extrude: float = MolotokGeometryUtils.get_float(cut_dict, "extrude", 0.0)
	var arch_h: float = MolotokGeometryUtils.get_float(cut_dict, "arch_height", 0.0)
	var arch_steps: int = clampi(MolotokGeometryUtils.get_int(cut_dict, "arch_steps", 8), 2, 64)
	var z_off: float = brush.wall_depth * 0.5 + maxf(0.0, extrude) + OVERLAY_Z_OFFSET

	var p_bl: Vector3 = xf * Vector3(u0, v0, z_off)
	var p_tl: Vector3 = xf * Vector3(u0, v1, z_off)
	var p_tr: Vector3 = xf * Vector3(u1, v1, z_off)
	var p_br: Vector3 = xf * Vector3(u1, v0, z_off)

	MolotokOverlayHelper.emit_line(imm, p_bl, p_br, color)
	MolotokOverlayHelper.emit_line(imm, p_bl, p_tl, color)
	MolotokOverlayHelper.emit_line(imm, p_br, p_tr, color)

	var top_color: Color = COLOR_TOP_EDGE if highlight_top else color
	if arch_h > 0.001:
		var cx: float = (u0 + u1) * 0.5
		var rx: float = (u1 - u0) * 0.5
		var prev_pt: Vector3 = p_tl
		for step_i: int in range(1, arch_steps + 1):
			var frac: float = float(step_i) / float(arch_steps)
			var theta: float = PI * (1.0 - frac)
			var next_local: Vector3 = Vector3(cx + rx * cos(theta), v1 + arch_h * sin(theta), z_off)
			var next_pt: Vector3 = xf * next_local
			MolotokOverlayHelper.emit_line(imm, prev_pt, next_pt, top_color)
			prev_pt = next_pt
	else:
		MolotokOverlayHelper.emit_line(imm, p_tl, p_tr, top_color)


## Returns true if two undirected vertex index pairs represent the same edge.
func _same_edge(a: Vector2i, b: Vector2i) -> bool:
	if a.x < 0 or b.x < 0:
		return false
	return (a.x == b.x and a.y == b.y) or (a.x == b.y and a.y == b.x)


## Commits a [MolotokBrush] vertices/faces edit with UndoRedo support.
func _commit_poly_undo_redo(
	brush: MolotokBrush,
	old_verts: PackedVector3Array,
	old_faces: Array[Dictionary],
	new_verts: PackedVector3Array,
	new_faces: Array[Dictionary],
	action_name: String,
	undo_redo: EditorUndoRedoManager,
) -> void:
	_commit_multi_poly_undo_redo(
		[
			{
				"brush": brush,
				"old_verts": old_verts,
				"old_faces": old_faces,
				"new_verts": new_verts,
				"new_faces": new_faces,
			}
		],
		action_name,
		undo_redo,
	)


## Commits multiple [MolotokBrush] vertices/faces snapshots in a single UndoRedo action.
func _commit_multi_poly_undo_redo(
	snapshots: Array[Dictionary],
	action_name: String,
	undo_redo: EditorUndoRedoManager,
) -> void:
	if snapshots.is_empty():
		return
	if is_instance_valid(undo_redo):
		undo_redo.create_action(action_name)
		for snap: Dictionary in snapshots:
			var brush: MolotokBrush = snap.get("brush", null) as MolotokBrush
			if not is_instance_valid(brush):
				continue
			undo_redo.add_do_property(brush, &"vertices", snap["new_verts"])
			undo_redo.add_do_property(brush, &"faces", snap["new_faces"])
			undo_redo.add_do_method(brush, &"rebuild_mesh")
			undo_redo.add_undo_property(brush, &"vertices", snap["old_verts"])
			undo_redo.add_undo_property(brush, &"faces", snap["old_faces"])
			undo_redo.add_undo_method(brush, &"rebuild_mesh")
		undo_redo.commit_action()
	else:
		for snap: Dictionary in snapshots:
			var brush: MolotokBrush = snap.get("brush", null) as MolotokBrush
			if not is_instance_valid(brush):
				continue
			brush.vertices = snap["new_verts"]
			brush.faces = snap["new_faces"]
			brush.rebuild_mesh()


## Applies [param delta_world] to every vertex listed in [param snapshots] relative to old_verts.
func _apply_vertex_snapshots_delta(
	snapshots: Array[Dictionary],
	delta_world: Vector3,
) -> void:
	for snap: Dictionary in snapshots:
		var brush: MolotokBrush = snap.get("brush", null) as MolotokBrush
		if not is_instance_valid(brush):
			continue
		var old_v: PackedVector3Array = snap["old_verts"]
		var next_v: PackedVector3Array = old_v.duplicate()
		var delta_local: Vector3 = brush.global_transform.basis.inverse() * delta_world
		var v_list: Array[int] = snap["verts"]
		brush.vertices = old_v.duplicate()
		if snap.has("old_faces"):
			brush.faces = MolotokGeometryUtils.clone_dict_array(
				snap["old_faces"] as Array[Dictionary]
			)
		if _texture_lock and delta_local.length_squared() > 1e-12:
			var moved_set: Dictionary[int, bool] = {}
			for vi: int in v_list:
				moved_set[vi] = true
			for f_idx: int in range(brush.faces.size()):
				var indices: PackedInt32Array = MolotokGeometryUtils.get_face_indices(
					brush.faces[f_idx]
				)
				for idx_v: int in indices:
					if moved_set.has(idx_v):
						brush._compensate_face_uv_offset(f_idx, delta_local)
						break
		for vi: int in v_list:
			if vi >= 0 and vi < next_v.size():
				next_v[vi] = next_v[vi] + delta_local
		brush.vertices = next_v
		brush.rebuild_mesh()


## Returns deduplicated vertex indices referenced by [param edges].
func _collect_edge_endpoints(edges: Array[Vector2i]) -> Array[int]:
	var seen: Dictionary[int, bool] = {}
	var out: Array[int] = []
	for e: Vector2i in edges:
		for vi: int in [e.x, e.y]:
			if vi >= 0 and not seen.has(vi):
				seen[vi] = true
				out.append(vi)
	return out


## Ensures [param node] is included in [param selection] without clearing existing selected nodes.
func _ensure_node_in_selection(selection: EditorSelection, node: Node) -> void:
	if not is_instance_valid(selection) or not is_instance_valid(node):
		return
	if not selection.get_selected_nodes().has(node):
		selection.add_node(node)


## Commits a cut array edit on [param brush] with UndoRedo support.
func _commit_cuts_undo_redo(
	brush: MolotokWallBrush,
	old_cuts: Array[Dictionary],
	new_cuts: Array[Dictionary],
	action_name: String,
	undo_redo: EditorUndoRedoManager,
) -> void:
	if is_instance_valid(undo_redo):
		undo_redo.create_action(action_name)
		undo_redo.add_do_property(brush, &"cuts", new_cuts)
		undo_redo.add_do_method(brush, &"rebuild_mesh")
		undo_redo.add_undo_property(brush, &"cuts", old_cuts)
		undo_redo.add_undo_method(brush, &"rebuild_mesh")
		undo_redo.commit_action()
	else:
		brush.cuts = new_cuts
		brush.rebuild_mesh()


## Safely reads a Vector3 field from a dictionary without Variant warnings.
func _get_vec3(dict: Dictionary, key: String, fallback: Vector3) -> Vector3:
	var raw: Variant = dict.get(key, fallback)
	if raw is Vector3:
		return raw
	return fallback
