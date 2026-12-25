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

var _selected_poly_brush: MolotokBrush = null
var _selected_poly_brushes: Array[MolotokBrush] = []
var _selected_brush: MolotokWallBrush = null
var _selected_cut_idx: int = -1
var _selected_vert_idx: int = -1
var _selected_verts: Array[int] = []
var _selected_edge: Vector2i = Vector2i(-1, -1)
var _selected_edges: Array[Vector2i] = []
var _selected_face_idx: int = -1
var _selected_faces: Array[int] = []

var _hovered_poly_brush: MolotokBrush = null
var _hovered_brush: MolotokWallBrush = null
var _hovered_cut_idx: int = -1
var _hovered_near_top: bool = false
var _hovered_vert_idx: int = -1
var _hovered_edge: Vector2i = Vector2i(-1, -1)
var _hovered_face_idx: int = -1

var _overlay: MolotokOverlayHelper = MolotokOverlayHelper.new(&"MolotokBrushOverlay")
var _action_recorder: MolotokActionRecorder = MolotokActionRecorder.new()

var _create_dragging: bool = false
var _create_start_pt: Vector3 = Vector3.ZERO
var _create_end_pt: Vector3 = Vector3.ZERO
var _create_height: float = DEFAULT_WALL_HEIGHT
var _create_angle_step: float = 90.0
var _create_last_mouse_y: float = 0.0
var _create_preview: MolotokBrush = null

var _vert_dragging: bool = false
var _vert_brush: MolotokBrush = null
var _vert_idx: int = -1
var _vert_old_verts: PackedVector3Array = PackedVector3Array()
var _vert_old_faces: Array[Dictionary] = []
var _vert_drag_plane: Plane = Plane(Vector3.UP, 0.0)

var _edge_dragging: bool = false
var _edge_brush: MolotokBrush = null
var _edge_pair: Vector2i = Vector2i(-1, -1)
var _edge_old_verts: PackedVector3Array = PackedVector3Array()
var _edge_old_faces: Array[Dictionary] = []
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
var _pp_poly_brush: MolotokBrush = null
var _pp_face_idx: int = -1
var _pp_old_verts: PackedVector3Array = PackedVector3Array()
var _pp_old_faces: Array[Dictionary] = []
var _pp_face_normal_world: Vector3 = Vector3.BACK
var _pp_brush: MolotokWallBrush = null
var _pp_cut_idx: int = -1
var _pp_old_cuts: Array[Dictionary] = []
var _pp_start_extrude: float = 0.0
var _pp_start_mouse: Vector2 = Vector2.ZERO
var _pp_hit_world: Vector3 = Vector3.ZERO
var _pp_last_distance: float = 0.0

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
var _arc_last_height: float = 0.0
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


## Returns the active [MolotokActionRecorder] storing the last committed brush action.
func get_action_recorder() -> MolotokActionRecorder:
	return _action_recorder


## Returns true if a replayable brush action is currently recorded.
func has_last_action() -> bool:
	return is_instance_valid(_action_recorder) and _action_recorder.has_last_action()


## Returns the human-readable label of the last recorded brush action, or empty string.
func get_last_action_label() -> String:
	if not is_instance_valid(_action_recorder):
		return ""
	return _action_recorder.get_last_action_label()


## Replays the last recorded brush action on the current selection via a single UndoRedo action.
func repeat_last_action(
	edited_root: Node,
	selection: EditorSelection = null,
	undo_redo: EditorUndoRedoManager = null,
) -> bool:
	if is_any_drag_active() or not has_last_action():
		return false
	var descriptor: Dictionary = _action_recorder.get_last_action()
	var raw_type: Variant = descriptor.get("type", MolotokActionRecorder.ActionType.NONE)
	var action_type: int = (
		int(raw_type) if raw_type is int else int(MolotokActionRecorder.ActionType.NONE)
	)
	var raw_params: Variant = descriptor.get("params", {})
	var params: Dictionary = raw_params if raw_params is Dictionary else {}
	var raw_label: Variant = descriptor.get("label", "")
	var label: String = raw_label if raw_label is String else ""

	var ok: bool = false
	match action_type:
		MolotokActionRecorder.ActionType.CREATE_BRUSH:
			ok = _repeat_create_brush(label, params, edited_root, selection, undo_redo)
		MolotokActionRecorder.ActionType.MOVE_VERTEX:
			ok = _repeat_move_vertex(params, undo_redo)
		MolotokActionRecorder.ActionType.MOVE_EDGE:
			ok = _repeat_move_edge(params, undo_redo)
		MolotokActionRecorder.ActionType.EXTRUDE_FACE:
			ok = _repeat_extrude_face(params, undo_redo)
		MolotokActionRecorder.ActionType.INSET_FACE:
			ok = _repeat_inset_face(params, undo_redo)
		MolotokActionRecorder.ActionType.SUBDIVIDE_EDGE:
			ok = _repeat_subdivide_edge(params, undo_redo)
		MolotokActionRecorder.ActionType.ARCH_EDGE:
			ok = _repeat_arch_edge(params, undo_redo)
		MolotokActionRecorder.ActionType.CLIP_BRUSH:
			ok = _repeat_clip_brush(params, undo_redo)
		MolotokActionRecorder.ActionType.WALL_ADD_CUT:
			ok = _repeat_wall_add_cut(params, undo_redo)
		MolotokActionRecorder.ActionType.WALL_EXTRUDE_CUT:
			ok = _repeat_wall_extrude_cut(params, undo_redo)
		MolotokActionRecorder.ActionType.WALL_ARCH_CUT:
			ok = _repeat_wall_arch_cut(params, undo_redo)

	if ok and is_active() and is_instance_valid(edited_root):
		_redraw_overlay(edited_root)
	return ok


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
	var src: MolotokBrush = _selected_poly_brush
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


## Applies a per-face callable to explicitly selected faces on [_selected_poly_brush] with UndoRedo.
func _apply_selected_faces_edit(
	action_name: String, edit_fn: Callable, undo_redo: EditorUndoRedoManager
) -> bool:
	var b: MolotokBrush = _selected_poly_brush
	if not is_instance_valid(b) or b.faces.is_empty():
		return false
	var target_faces: Array[int] = []
	for f_idx: int in _selected_faces:
		if f_idx >= 0 and f_idx < b.faces.size() and not target_faces.has(f_idx):
			target_faces.append(f_idx)
	if target_faces.is_empty() and _selected_face_idx >= 0 and _selected_face_idx < b.faces.size():
		target_faces.append(_selected_face_idx)
	if target_faces.is_empty():
		return false
	var old_v: PackedVector3Array = b.vertices.duplicate()
	var old_f: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(b.faces)
	var changed: bool = false
	for f_idx: int in target_faces:
		if edit_fn.call(b, f_idx):
			changed = true
	if not changed:
		return false
	_commit_poly_undo_redo(
		b,
		old_v,
		old_f,
		b.vertices.duplicate(),
		MolotokGeometryUtils.clone_dict_array(b.faces),
		action_name,
		undo_redo,
	)
	_refresh_overlay_if_active()
	return true


## Returns the currently selected legacy [MolotokWallBrush], if valid.
func get_selected_brush() -> MolotokWallBrush:
	if is_instance_valid(_selected_brush):
		return _selected_brush
	return null


## Returns the currently selected B-Rep [MolotokBrush], if valid.
func get_selected_poly_brush() -> MolotokBrush:
	if is_instance_valid(_selected_poly_brush):
		return _selected_poly_brush
	return null


## Returns the currently selected cut index on [method get_selected_brush], or -1.
func get_selected_cut_index() -> int:
	return _selected_cut_idx


## Returns all currently selected B-Rep [MolotokBrush] nodes.
func get_selected_poly_brushes() -> Array[MolotokBrush]:
	var valid: Array[MolotokBrush] = []
	for b: MolotokBrush in _selected_poly_brushes:
		if is_instance_valid(b):
			valid.append(b)
	return valid


## Returns currently selected vertex indices on [_selected_poly_brush].
func get_selected_verts() -> Array[int]:
	return _selected_verts.duplicate()


## Returns currently selected edges on [_selected_poly_brush].
func get_selected_edges() -> Array[Vector2i]:
	return _selected_edges.duplicate()


## Returns currently selected face indices on [_selected_poly_brush].
func get_selected_faces() -> Array[int]:
	return _selected_faces.duplicate()


## Sets or toggles [param vert_idx] in the vertex selection.
func select_vertex(vert_idx: int, additive: bool = false) -> void:
	if vert_idx < 0:
		return
	if additive:
		var pos: int = _selected_verts.find(vert_idx)
		if pos >= 0:
			_selected_verts.remove_at(pos)
		else:
			_selected_verts.append(vert_idx)
	else:
		_selected_verts = [vert_idx]
	_selected_vert_idx = (
		_selected_verts[_selected_verts.size() - 1] if not _selected_verts.is_empty() else -1
	)


## Sets or toggles [param edge] in the edge selection.
func select_edge(edge: Vector2i, additive: bool = false) -> void:
	if edge.x < 0 or edge.y < 0 or edge.x == edge.y:
		return
	var canon: Vector2i = Vector2i(mini(edge.x, edge.y), maxi(edge.x, edge.y))
	if additive:
		var pos: int = -1
		for i: int in range(_selected_edges.size()):
			if _same_edge(_selected_edges[i], canon):
				pos = i
				break
		if pos >= 0:
			_selected_edges.remove_at(pos)
		else:
			_selected_edges.append(canon)
	else:
		_selected_edges = [canon]
	_selected_edge = (
		_selected_edges[_selected_edges.size() - 1]
		if not _selected_edges.is_empty()
		else Vector2i(-1, -1)
	)


## Sets or toggles [param face_idx] in the face selection.
func select_face(face_idx: int, additive: bool = false) -> void:
	if face_idx < 0:
		return
	if additive:
		var pos: int = _selected_faces.find(face_idx)
		if pos >= 0:
			_selected_faces.remove_at(pos)
		else:
			_selected_faces.append(face_idx)
	else:
		_selected_faces = [face_idx]
	_selected_face_idx = (
		_selected_faces[_selected_faces.size() - 1] if not _selected_faces.is_empty() else -1
	)


## Clears all vertex, edge, and face sub-object selections.
func clear_subobject_selection() -> void:
	_selected_vert_idx = -1
	_selected_verts.clear()
	_selected_edge = Vector2i(-1, -1)
	_selected_edges.clear()
	_selected_face_idx = -1
	_selected_faces.clear()


## Synchronizes active brush target with Godot's [EditorSelection].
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

	_selected_poly_brushes = next_polys
	var next_poly: MolotokBrush = next_polys[0] if not next_polys.is_empty() else null

	if next_poly != _selected_poly_brush:
		_selected_poly_brush = next_poly
		clear_subobject_selection()

	if next_wall != _selected_brush:
		_selected_brush = next_wall
		_selected_cut_idx = -1

	if is_active() and Engine.is_editor_hint():
		var edited_root: Node = EditorInterface.get_edited_scene_root()
		if is_instance_valid(edited_root):
			_redraw_overlay(edited_root)


## Converts the selected [MolotokWallBrush] or mesh node into an editable [MolotokBrush].
func convert_selected_to_brush(undo_redo: EditorUndoRedoManager = null) -> MolotokBrush:
	if is_instance_valid(_selected_poly_brush):
		return _selected_poly_brush

	var src_node: Node3D = null
	if is_instance_valid(_selected_brush):
		src_node = _selected_brush
	elif Engine.is_editor_hint():
		var sel: EditorSelection = EditorInterface.get_selection()
		if is_instance_valid(sel):
			for node: Node in sel.get_selected_nodes():
				if node is MolotokBrush:
					_selected_poly_brush = node as MolotokBrush
					return _selected_poly_brush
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
		_selected_poly_brush = converted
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
	_selected_poly_brush = converted
	if Engine.is_editor_hint():
		var sel: EditorSelection = EditorInterface.get_selection()
		if is_instance_valid(sel):
			sel.clear()
			sel.add_node(converted)
	return converted


## Subdivides the currently selected edge on [_selected_poly_brush] at its midpoint.
func subdivide_selected_edge(undo_redo: EditorUndoRedoManager = null) -> bool:
	if not is_instance_valid(_selected_poly_brush):
		return false
	if _selected_edge.x < 0 or _selected_edge.y < 0:
		return false
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var new_vi: int = _selected_poly_brush.subdivide_edge(_selected_edge.x, _selected_edge.y, 0.5)
	if new_vi < 0:
		return false
	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Subdivide Edge",
		undo_redo,
	)
	(
		_action_recorder
		. record(
			MolotokActionRecorder.ActionType.SUBDIVIDE_EDGE,
			"Subdivide Edge",
			{"t": 0.5},
		)
	)
	_selected_edge = Vector2i(-1, -1)
	_selected_edges.clear()
	select_vertex(new_vi, false)
	return true


## Dissolves currently selected interior coplanar edges via UndoRedo.
func dissolve_selected_edges(undo_redo: EditorUndoRedoManager = null) -> Dictionary:
	if not is_instance_valid(_selected_poly_brush):
		return {"ok": false, "message": "Select a MolotokBrush edge to dissolve."}
	var edges: Array[Vector2i] = _selected_edges.duplicate()
	if edges.is_empty() and _selected_edge.x >= 0 and _selected_edge.y >= 0:
		edges.append(_selected_edge)
	if edges.is_empty():
		return {"ok": false, "message": "Select at least one interior edge to dissolve."}
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var res: Dictionary = _selected_poly_brush.dissolve_edges(edges)
	if not res.get("ok", false):
		return {"ok": false, "message": str(res.get("error", "Cannot dissolve selected edge."))}
	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Dissolve Edge",
		undo_redo,
	)
	clear_subobject_selection()
	var count: int = MolotokGeometryUtils.get_int(res, "dissolved_count", 1)
	return {"ok": true, "message": "Dissolved %d edge(s)" % count}


## Detaches currently selected faces into a sibling [MolotokBrush] via UndoRedo.
func detach_selected_faces(
	undo_redo: EditorUndoRedoManager = null,
	selection: EditorSelection = null,
) -> Dictionary:
	if not is_instance_valid(_selected_poly_brush):
		return {"ok": false, "message": "Select faces on a MolotokBrush to detach."}
	var face_list: Array[int] = _selected_faces.duplicate()
	if face_list.is_empty() and _selected_face_idx >= 0:
		face_list.append(_selected_face_idx)
	if face_list.is_empty():
		return {"ok": false, "message": "Select at least one face to detach."}

	var brush: MolotokBrush = _selected_poly_brush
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
		_selected_poly_brush = detached
		_selected_poly_brushes = [detached]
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

	_selected_poly_brush = primary
	_selected_poly_brushes = [primary]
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
	if not is_instance_valid(_selected_poly_brush):
		return {"ok": false, "message": "Select vertices or an edge on a MolotokBrush."}
	var verts_arg: Array[int] = []
	var edges_arg: Array[Vector2i] = []
	if _mode == ToolMode.VERTEX:
		verts_arg = _selected_verts.duplicate()
		if verts_arg.is_empty() and _selected_vert_idx >= 0:
			verts_arg.append(_selected_vert_idx)
	elif _mode == ToolMode.EDGE:
		edges_arg = _selected_edges.duplicate()
		if edges_arg.is_empty() and _selected_edge.x >= 0 and _selected_edge.y >= 0:
			edges_arg.append(_selected_edge)
	else:
		verts_arg = _selected_verts.duplicate()
		edges_arg = _selected_edges.duplicate()

	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var res: Dictionary = _selected_poly_brush.connect_vertices_or_loop_cut(verts_arg, edges_arg)
	if not res.get("ok", false):
		return {"ok": false, "message": str(res.get("error", "Cannot connect or loop cut."))}

	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var op_mode: String = str(res.get("mode", "connect"))
	var action_title: String = (
		"Molotok Loop Cut" if op_mode == "loop_cut" else "Molotok Connect Vertices"
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		action_title,
		undo_redo,
	)
	clear_subobject_selection()
	var raw_new_edges: Variant = res.get("new_edges", [])
	if raw_new_edges is Array:
		for raw_e: Variant in raw_new_edges as Array:
			if raw_e is Vector2i:
				select_edge(raw_e as Vector2i, true)
	var msg: String = (
		"Inserted loop cut (%d edges)" % _selected_edges.size()
		if op_mode == "loop_cut"
		else "Connected vertices (%d edge(s))" % _selected_edges.size()
	)
	return {"ok": true, "message": msg}


## Bridges selected open border edges or matched open edge chains via UndoRedo.
func bridge_selected_edges(undo_redo: EditorUndoRedoManager = null) -> Dictionary:
	if not is_instance_valid(_selected_poly_brush):
		return {"ok": false, "message": "Select two open border edges on a MolotokBrush."}
	var edges: Array[Vector2i] = _selected_edges.duplicate()
	if edges.is_empty() and _selected_edge.x >= 0 and _selected_edge.y >= 0:
		edges.append(_selected_edge)
	if edges.size() < 2:
		return {"ok": false, "message": "Select at least two open border edges to bridge."}

	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var res: Dictionary = _selected_poly_brush.bridge_edges(edges)
	if not res.get("ok", false):
		return {"ok": false, "message": str(res.get("error", "Cannot bridge selected edges."))}

	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Bridge Edges",
		undo_redo,
	)
	clear_subobject_selection()
	var created: int = MolotokGeometryUtils.get_int(res, "created_faces", 1)
	return {"ok": true, "message": "Bridged %d quad face(s)" % created}


## Deletes the currently selected B-Rep face or legacy wall cut via UndoRedo.
func delete_selected_face_or_cut(undo_redo: EditorUndoRedoManager = null) -> bool:
	if is_instance_valid(_selected_poly_brush) and _selected_face_idx >= 0:
		if _selected_face_idx < _selected_poly_brush.faces.size():
			var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
			var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
				_selected_poly_brush.faces
			)
			var ok: bool = _selected_poly_brush.delete_face(_selected_face_idx)
			if not ok:
				return false
			var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
			var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
				_selected_poly_brush.faces
			)
			_commit_poly_undo_redo(
				_selected_poly_brush,
				old_verts,
				old_faces,
				new_verts,
				new_faces,
				"Molotok Delete Face",
				undo_redo,
			)
			_selected_face_idx = -1
			_selected_faces.clear()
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


## Flips winding normals on the selected face (in Face mode) or all faces of [_selected_poly_brush].
func flip_selected_faces(undo_redo: EditorUndoRedoManager = null) -> bool:
	if not is_instance_valid(_selected_poly_brush) or _selected_poly_brush.faces.is_empty():
		return false

	var target_faces: PackedInt32Array = _resolve_selected_face_targets()
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var ok: bool = _selected_poly_brush.flip_faces(target_faces)
	if not ok:
		return false

	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Flip Normals",
		undo_redo,
	)
	_refresh_overlay_if_active()
	return true


## Thickens the selected face (in Face mode) or all brush faces by [param thickness].
func thicken_selected_faces(
	thickness: float,
	delete_backfaces: bool,
	undo_redo: EditorUndoRedoManager = null,
) -> bool:
	if not is_instance_valid(_selected_poly_brush) or _selected_poly_brush.faces.is_empty():
		return false
	if absf(thickness) < MolotokBrush.GEOM_EPS:
		return false

	var target_faces: PackedInt32Array = _resolve_selected_face_targets()
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var ok: bool = _selected_poly_brush.thicken_faces(target_faces, thickness, delete_backfaces)
	if not ok:
		return false

	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Quick Thicken",
		undo_redo,
	)
	if delete_backfaces or _selected_face_idx >= _selected_poly_brush.faces.size():
		_selected_face_idx = -1
	_refresh_overlay_if_active()
	return true


## Returns selected face index in Face mode when valid, or an empty array to target all faces.
func _resolve_selected_face_targets() -> PackedInt32Array:
	var target_faces: PackedInt32Array = PackedInt32Array()
	if (
		_mode == ToolMode.FACE_PUSH_PULL
		and _selected_face_idx >= 0
		and is_instance_valid(_selected_poly_brush)
		and _selected_face_idx < _selected_poly_brush.faces.size()
	):
		target_faces.append(_selected_face_idx)
	return target_faces


## Redraws the 3D selection overlay when a modeling tool is active inside the editor.
func _refresh_overlay_if_active() -> void:
	if is_active() and Engine.is_editor_hint():
		var edited_root: Node = EditorInterface.get_edited_scene_root()
		if is_instance_valid(edited_root):
			_redraw_overlay(edited_root)


## Bisects the selected brush vertically at its local X midpoint using [_clip_keep_mode].
func halve_selected_vertical(undo_redo: EditorUndoRedoManager = null) -> bool:
	var target: MolotokBrush = _resolve_or_convert_poly_brush(undo_redo)
	if not is_instance_valid(target) or target.vertices.is_empty():
		return false
	var min_x: float = INF
	var max_x: float = -INF
	for v: Vector3 in target.vertices:
		min_x = minf(min_x, v.x)
		max_x = maxf(max_x, v.x)
	var mid_x: float = (min_x + max_x) * 0.5
	return _apply_clip_to_brush(target, Plane(Vector3.RIGHT, mid_x), undo_redo)


## Bisects the selected brush horizontally at its local Y midpoint using [_clip_keep_mode].
func halve_selected_horizontal(undo_redo: EditorUndoRedoManager = null) -> bool:
	var target: MolotokBrush = _resolve_or_convert_poly_brush(undo_redo)
	if not is_instance_valid(target) or target.vertices.is_empty():
		return false
	var min_y: float = INF
	var max_y: float = -INF
	for v: Vector3 in target.vertices:
		min_y = minf(min_y, v.y)
		max_y = maxf(max_y, v.y)
	var mid_y: float = (min_y + max_y) * 0.5
	return _apply_clip_to_brush(target, Plane(Vector3.UP, mid_y), undo_redo)


## Applies [param arch_height] and [param arch_steps] to the selected edge or legacy cut.
func apply_arch_to_selected(
	arch_height: float,
	arch_steps: int,
	undo_redo: EditorUndoRedoManager = null,
) -> bool:
	if is_instance_valid(_selected_poly_brush) and _selected_edge.x >= 0:
		var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
		var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
			_selected_poly_brush.faces
		)
		var clamped_poly_steps: int = clampi(arch_steps, 2, 64)
		var ok: bool = _selected_poly_brush.arch_edge(
			_selected_edge.x, _selected_edge.y, arch_height, clamped_poly_steps
		)
		if ok:
			var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
			var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
				_selected_poly_brush.faces
			)
			_commit_poly_undo_redo(
				_selected_poly_brush,
				old_verts,
				old_faces,
				new_verts,
				new_faces,
				"Molotok Arch Edge",
				undo_redo,
			)
			(
				_action_recorder
				. record(
					MolotokActionRecorder.ActionType.ARCH_EDGE,
					"Arch Edge",
					{"height": arch_height, "steps": clamped_poly_steps},
				)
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
	(
		_action_recorder
		. record(
			MolotokActionRecorder.ActionType.WALL_ARCH_CUT,
			"Wall Arch Cut",
			{"height": clamped_h, "steps": clamped_steps},
		)
	)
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
	if is_instance_valid(_action_recorder):
		_action_recorder.clear()
	_selected_poly_brush = null
	_selected_poly_brushes.clear()
	_selected_brush = null
	_selected_cut_idx = -1
	clear_subobject_selection()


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
	if mb.ctrl_pressed or mb.meta_pressed:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if mb.pressed:
		if _is_creation_mode(_mode):
			return _begin_create_drag(camera, mb, edited_root)
		if mb.alt_pressed:
			return EditorPlugin.AFTER_GUI_INPUT_PASS
		if _mode == ToolMode.VERTEX:
			return _begin_vertex_drag(camera, mb.position, edited_root, selection, mb.shift_pressed)
		if _mode == ToolMode.EDGE:
			return _begin_edge_drag(camera, mb.position, edited_root, selection, mb.shift_pressed)
		if _mode == ToolMode.CUT:
			return _begin_cut_drag(camera, mb.position, edited_root, selection)
		if _mode == ToolMode.FACE_PUSH_PULL:
			return _begin_push_pull_drag(
				camera, mb.position, edited_root, selection, mb.shift_pressed
			)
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
	var node_name: String = _node_name_for_mode(_mode)
	var center: Vector3 = _get_vec3(spec, "center", Vector3.ZERO)
	var yaw: float = MolotokGeometryUtils.get_float(spec, "yaw", 0.0)
	var brush: MolotokBrush = MolotokPrimitives.create_brush(shape, params)
	brush.name = StringName(node_name)
	brush.position = center
	brush.rotation = Vector3(0.0, yaw, 0.0)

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
	(
		_action_recorder
		. record(
			MolotokActionRecorder.ActionType.CREATE_BRUSH,
			"Create Brush",
			{
				"shape": int(shape),
				"node_name": node_name,
				"params": params.duplicate(true),
				"center": center,
				"yaw": yaw,
				"step_offset": _compute_create_step_offset(params, yaw),
			},
		)
	)
	_selected_poly_brush = brush
	_selected_brush = null
	_selected_cut_idx = -1
	_selected_vert_idx = -1
	_selected_edge = Vector2i(-1, -1)
	_selected_face_idx = -1
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(brush)


## Begins dragging or Shift-toggling a vertex on the picked/selected [MolotokBrush].
func _begin_vertex_drag(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
	shift_pressed: bool = false,
) -> int:
	var pick: Dictionary = _pick_vertex(camera, cursor_pos, edited_root, selection)
	var raw_brush: Variant = pick.get("brush", null)
	var raw_v_idx: Variant = pick.get("vert_idx", -1)
	if not (raw_brush is MolotokBrush) or not (raw_v_idx is int) or (raw_v_idx as int) < 0:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var brush: MolotokBrush = raw_brush as MolotokBrush
	var v_idx: int = raw_v_idx as int
	if brush != _selected_poly_brush:
		_selected_poly_brush = brush
		_selected_poly_brushes = [brush]
		clear_subobject_selection()
		if is_instance_valid(selection):
			selection.clear()
			selection.add_node(brush)

	if shift_pressed:
		select_vertex(v_idx, true)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	select_vertex(v_idx, false)
	_vert_dragging = true
	_vert_brush = brush
	_vert_idx = v_idx
	_vert_old_verts = brush.vertices.duplicate()
	_vert_old_faces = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var world_pt: Vector3 = brush.global_transform * brush.vertices[v_idx]
	_vert_drag_plane = _compute_drag_plane(camera, world_pt)

	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(brush)
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Moves the dragged vertex onto the grid-snapped drag plane live.
func _update_vertex_drag(camera: Camera3D, cursor_pos: Vector2) -> void:
	if not is_instance_valid(_vert_brush) or _vert_idx < 0:
		return
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var hit: Variant = _vert_drag_plane.intersects_ray(ray_origin, ray_dir)
	if not (hit is Vector3):
		return
	var snapped_world: Vector3 = MolotokGridMath.snap_vector3(hit as Vector3, _grid_step, true)
	var local_pos: Vector3 = _vert_brush.global_transform.affine_inverse() * snapped_world
	_vert_brush.vertices = _vert_old_verts.duplicate()
	_vert_brush.faces = MolotokGeometryUtils.clone_dict_array(_vert_old_faces)
	_vert_brush.move_vertex(_vert_idx, local_pos, _texture_lock)


## Commits the vertex edit via UndoRedo.
func _finish_vertex_drag(undo_redo: EditorUndoRedoManager) -> void:
	var brush: MolotokBrush = _vert_brush
	var vert_idx: int = _vert_idx
	var old_verts: PackedVector3Array = _vert_old_verts
	var old_faces: Array[Dictionary] = _vert_old_faces
	_vert_dragging = false
	_vert_brush = null
	_vert_idx = -1
	_vert_old_verts = PackedVector3Array()
	_vert_old_faces = []
	if not is_instance_valid(brush):
		return
	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, "Molotok Move Vertex", undo_redo
	)
	if vert_idx >= 0 and vert_idx < old_verts.size() and vert_idx < new_verts.size():
		var delta: Vector3 = new_verts[vert_idx] - old_verts[vert_idx]
		if delta.length_squared() > 1e-8:
			(
				_action_recorder
				. record(
					MolotokActionRecorder.ActionType.MOVE_VERTEX,
					"Move Vertex",
					{"delta": delta},
				)
			)


## Begins dragging or Shift-toggling an edge on the picked/selected [MolotokBrush].
func _begin_edge_drag(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
	shift_pressed: bool = false,
) -> int:
	var pick: Dictionary = _pick_edge(camera, cursor_pos, edited_root, selection)
	var raw_brush: Variant = pick.get("brush", null)
	var raw_edge: Variant = pick.get("edge", Vector2i(-1, -1))
	if not (raw_brush is MolotokBrush) or not (raw_edge is Vector2i):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var edge: Vector2i = raw_edge as Vector2i
	if edge.x < 0 or edge.y < 0:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var brush: MolotokBrush = raw_brush as MolotokBrush
	if brush != _selected_poly_brush:
		_selected_poly_brush = brush
		_selected_poly_brushes = [brush]
		clear_subobject_selection()
		if is_instance_valid(selection):
			selection.clear()
			selection.add_node(brush)

	if shift_pressed:
		select_edge(edge, true)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	select_edge(edge, false)
	var mid_world: Vector3 = (
		brush.global_transform * ((brush.vertices[edge.x] + brush.vertices[edge.y]) * 0.5)
	)
	_edge_dragging = true
	_edge_brush = brush
	_edge_pair = edge
	_edge_old_verts = brush.vertices.duplicate()
	_edge_old_faces = MolotokGeometryUtils.clone_dict_array(brush.faces)
	_edge_drag_plane = _compute_drag_plane(camera, mid_world)
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var hit: Variant = _edge_drag_plane.intersects_ray(ray_origin, ray_dir)
	_edge_start_hit = hit as Vector3 if hit is Vector3 else mid_world

	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(brush)
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Moves both vertices of [_edge_pair] along the grid-snapped drag plane delta.
func _update_edge_drag(camera: Camera3D, cursor_pos: Vector2) -> void:
	if not is_instance_valid(_edge_brush) or _edge_pair.x < 0:
		return
	var ray_origin: Vector3 = camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(cursor_pos)
	var hit: Variant = _edge_drag_plane.intersects_ray(ray_origin, ray_dir)
	if not (hit is Vector3):
		return
	var delta_world: Vector3 = MolotokGridMath.snap_vector3(
		(hit as Vector3) - _edge_start_hit, _grid_step, true
	)
	var delta_local: Vector3 = _edge_brush.global_transform.basis.inverse() * delta_world
	_edge_brush.vertices = _edge_old_verts.duplicate()
	_edge_brush.faces = MolotokGeometryUtils.clone_dict_array(_edge_old_faces)
	_edge_brush.move_edge(_edge_pair.x, _edge_pair.y, delta_local, _texture_lock)


## Commits the edge translation via UndoRedo.
func _finish_edge_drag(undo_redo: EditorUndoRedoManager) -> void:
	var brush: MolotokBrush = _edge_brush
	var edge_pair: Vector2i = _edge_pair
	var old_verts: PackedVector3Array = _edge_old_verts
	var old_faces: Array[Dictionary] = _edge_old_faces
	_edge_dragging = false
	_edge_brush = null
	_edge_pair = Vector2i(-1, -1)
	_edge_old_verts = PackedVector3Array()
	_edge_old_faces = []
	if not is_instance_valid(brush):
		return
	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, "Molotok Move Edge", undo_redo
	)
	if edge_pair.x >= 0 and edge_pair.x < old_verts.size() and edge_pair.x < new_verts.size():
		var delta: Vector3 = new_verts[edge_pair.x] - old_verts[edge_pair.x]
		if delta.length_squared() > 1e-8:
			(
				_action_recorder
				. record(
					MolotokActionRecorder.ActionType.MOVE_EDGE,
					"Move Edge",
					{"delta": delta},
				)
			)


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
		_selected_poly_brush = brush
		_selected_face_idx = f_idx
		_selected_brush = null
		if is_instance_valid(selection):
			selection.clear()
			selection.add_node(brush)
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
	_selected_poly_brush = null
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
		(
			_action_recorder
			. record(
				MolotokActionRecorder.ActionType.INSET_FACE,
				"Inset Face",
				{"uv_min": Vector2(u0, v0), "uv_max": Vector2(u1, v1)},
			)
		)
		_selected_poly_brush = poly_brush
		_selected_face_idx = inner_idx
		if is_instance_valid(selection):
			selection.clear()
			selection.add_node(poly_brush)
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
	(
		_action_recorder
		. record(
			MolotokActionRecorder.ActionType.WALL_ADD_CUT,
			"Wall Add Cut",
			{"u0": u0, "u1": u1, "v0": v0, "v1": v1},
		)
	)
	var new_idx: int = wall_brush.cuts.size() - 1
	_selected_brush = wall_brush
	_selected_cut_idx = new_idx
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(wall_brush)
	cut_selected.emit(wall_brush, new_idx, 0.0, 8)


## Begins interactive face/cut extrusion drag or Shift-toggles face selection.
func _begin_push_pull_drag(
	camera: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
	shift_pressed: bool = false,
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
		if brush != _selected_poly_brush:
			_selected_poly_brush = brush
			_selected_poly_brushes = [brush]
			clear_subobject_selection()
			_selected_brush = null
			if is_instance_valid(selection):
				selection.clear()
				selection.add_node(brush)
		if shift_pressed:
			select_face(f_idx, true)
			_redraw_overlay(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		select_face(f_idx, false)
		_pp_dragging = true
		_pp_is_poly = true
		_pp_poly_brush = brush
		_pp_face_idx = f_idx
		_pp_old_verts = brush.vertices.duplicate()
		_pp_old_faces = MolotokGeometryUtils.clone_dict_array(brush.faces)
		_pp_start_mouse = cursor_pos
		_pp_hit_world = _get_vec3(hit_info, "world_point", brush.global_position)
		_pp_last_distance = 0.0
		var norm_local: Vector3 = brush.get_face_normal(f_idx)
		_pp_face_normal_world = (brush.global_transform.basis * norm_local).normalized()
		_selected_brush = null
		if is_instance_valid(selection):
			selection.clear()
			selection.add_node(brush)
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
	_selected_poly_brush = null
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


## Projects mouse delta onto the target face normal and updates extrusion live.
func _update_push_pull_drag(camera: Camera3D, motion: InputEventMouseMotion) -> void:
	var cursor_pos: Vector2 = motion.position
	if _pp_is_poly:
		if not is_instance_valid(_pp_poly_brush) or _pp_face_idx < 0:
			return
		var delta_m: float = _compute_normal_drag_meters(
			camera, _pp_hit_world, _pp_face_normal_world, _pp_start_mouse, cursor_pos
		)
		var step: float = _grid_step if motion.shift_pressed else minf(_grid_step, FINE_DRAG_STEP)
		var snapped_d: float = MolotokGridMath.snap_scalar(delta_m, step)
		_pp_last_distance = snapped_d
		_pp_poly_brush.vertices = _pp_old_verts.duplicate()
		_pp_poly_brush.faces = MolotokGeometryUtils.clone_dict_array(_pp_old_faces)
		if absf(snapped_d) >= 0.001:
			_pp_poly_brush.extrude_face(_pp_face_idx, snapped_d, _texture_lock)
		else:
			_pp_poly_brush.rebuild_mesh()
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


## Commits the live Push/Pull face or cut change via UndoRedo.
func _finish_push_pull_drag(undo_redo: EditorUndoRedoManager) -> void:
	if _pp_is_poly:
		var poly_brush: MolotokBrush = _pp_poly_brush
		var old_verts: PackedVector3Array = _pp_old_verts
		var old_faces: Array[Dictionary] = _pp_old_faces
		var extrude_dist: float = _pp_last_distance
		_pp_dragging = false
		_pp_is_poly = false
		_pp_poly_brush = null
		_pp_face_idx = -1
		_pp_old_verts = PackedVector3Array()
		_pp_old_faces = []
		_pp_last_distance = 0.0
		if not is_instance_valid(poly_brush):
			return
		var new_verts: PackedVector3Array = poly_brush.vertices.duplicate()
		var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(poly_brush.faces)
		_commit_poly_undo_redo(
			poly_brush,
			old_verts,
			old_faces,
			new_verts,
			new_faces,
			"Molotok Extrude Face",
			undo_redo
		)
		if absf(extrude_dist) >= 0.001:
			(
				_action_recorder
				. record(
					MolotokActionRecorder.ActionType.EXTRUDE_FACE,
					"Extrude Face",
					{"distance": extrude_dist},
				)
			)
		return

	var brush: MolotokWallBrush = _pp_brush
	var cut_idx: int = _pp_cut_idx
	var start_extrude: float = _pp_start_extrude
	var old_cuts: Array[Dictionary] = _pp_old_cuts
	_pp_dragging = false
	_pp_brush = null
	_pp_cut_idx = -1
	_pp_old_cuts = []
	_pp_last_distance = 0.0
	if not is_instance_valid(brush):
		return
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.cuts)
	_commit_cuts_undo_redo(brush, old_cuts, new_cuts, "Molotok Push/Pull Cut", undo_redo)
	if cut_idx >= 0 and cut_idx < new_cuts.size():
		var final_ext: float = MolotokGeometryUtils.get_float(
			new_cuts[cut_idx], "extrude", start_extrude
		)
		var delta_ext: float = final_ext - start_extrude
		if absf(delta_ext) >= 0.001:
			(
				_action_recorder
				. record(
					MolotokActionRecorder.ActionType.WALL_EXTRUDE_CUT,
					"Wall Extrude Cut",
					{"delta": delta_ext},
				)
			)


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


## Executes the 2-point plane bisect on the selected brush via UndoRedo.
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

	var target: MolotokBrush = _resolve_or_convert_poly_brush(undo_redo)
	if not is_instance_valid(target):
		return

	var inv_xf: Transform3D = target.global_transform.affine_inverse()
	var local_pt: Vector3 = inv_xf * p0
	var local_n: Vector3 = (inv_xf.basis * world_n).normalized()
	if local_n.length_squared() < 1e-6:
		return
	var local_plane: Plane = Plane(local_n, local_n.dot(local_pt))
	if _apply_clip_to_brush(target, local_plane, undo_redo):
		if is_instance_valid(selection):
			selection.clear()
			selection.add_node(target)
	_redraw_overlay(edited_root)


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

	if kind == "poly" or is_instance_valid(_selected_poly_brush):
		var edge_pick: Dictionary = _pick_edge(camera, cursor_pos, edited_root, selection)
		var raw_eb: Variant = edge_pick.get("brush", null)
		var raw_e: Variant = edge_pick.get("edge", Vector2i(-1, -1))
		if raw_eb is MolotokBrush and raw_e is Vector2i and (raw_e as Vector2i).x >= 0:
			var brush: MolotokBrush = raw_eb as MolotokBrush
			var edge: Vector2i = raw_e as Vector2i
			_arc_dragging = true
			_arc_is_poly = true
			_arc_poly_brush = brush
			_arc_edge = edge
			_arc_old_verts = brush.vertices.duplicate()
			_arc_old_faces = MolotokGeometryUtils.clone_dict_array(brush.faces)
			_arc_start_mouse_y = cursor_pos.y
			_arc_start_height = 0.0
			_arc_last_height = 0.0
			_arc_steps = 8
			_selected_poly_brush = brush
			_selected_edge = edge
			if is_instance_valid(selection):
				selection.clear()
				selection.add_node(brush)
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
		_arc_last_height = arch_h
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
		var arch_h: float = _arc_last_height
		var arch_steps: int = _arc_steps
		_arc_dragging = false
		_arc_is_poly = false
		_arc_poly_brush = null
		_arc_edge = Vector2i(-1, -1)
		_arc_old_verts = PackedVector3Array()
		_arc_old_faces = []
		_arc_last_height = 0.0
		if not is_instance_valid(poly_brush):
			return
		var new_verts: PackedVector3Array = poly_brush.vertices.duplicate()
		var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(poly_brush.faces)
		_commit_poly_undo_redo(
			poly_brush, old_verts, old_faces, new_verts, new_faces, "Molotok Arch Edge", undo_redo
		)
		if arch_h >= 0.001:
			(
				_action_recorder
				. record(
					MolotokActionRecorder.ActionType.ARCH_EDGE,
					"Arch Edge",
					{"height": arch_h, "steps": arch_steps},
				)
			)
		return

	var brush: MolotokWallBrush = _arc_brush
	var cut_idx: int = _arc_cut_idx
	var old_cuts: Array[Dictionary] = _arc_old_cuts
	_arc_dragging = false
	_arc_brush = null
	_arc_cut_idx = -1
	_arc_old_cuts = []
	_arc_last_height = 0.0
	if not is_instance_valid(brush):
		return
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.cuts)
	_commit_cuts_undo_redo(brush, old_cuts, new_cuts, "Molotok Arc Cut", undo_redo)
	if cut_idx >= 0 and cut_idx < new_cuts.size():
		var final_h: float = MolotokGeometryUtils.get_float(new_cuts[cut_idx], "arch_height", 0.0)
		var final_steps: int = MolotokGeometryUtils.get_int(new_cuts[cut_idx], "arch_steps", 8)
		(
			_action_recorder
			. record(
				MolotokActionRecorder.ActionType.WALL_ARCH_CUT,
				"Wall Arch Cut",
				{"height": final_h, "steps": final_steps},
			)
		)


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
		if revert and is_instance_valid(_vert_brush):
			_vert_brush.vertices = _vert_old_verts.duplicate()
			_vert_brush.faces = MolotokGeometryUtils.clone_dict_array(_vert_old_faces)
			_vert_brush.rebuild_mesh()
		_vert_dragging = false
		_vert_brush = null
		_vert_idx = -1
		_vert_old_verts = PackedVector3Array()
		_vert_old_faces = []
	if _edge_dragging:
		if revert and is_instance_valid(_edge_brush):
			_edge_brush.vertices = _edge_old_verts.duplicate()
			_edge_brush.faces = MolotokGeometryUtils.clone_dict_array(_edge_old_faces)
			_edge_brush.rebuild_mesh()
		_edge_dragging = false
		_edge_brush = null
		_edge_pair = Vector2i(-1, -1)
		_edge_old_verts = PackedVector3Array()
		_edge_old_faces = []
	if _cut_dragging:
		_cut_dragging = false
		_cut_is_poly = false
		_cut_poly_brush = null
		_cut_face_idx = -1
		_cut_brush = null
	if _pp_dragging:
		if revert:
			if _pp_is_poly and is_instance_valid(_pp_poly_brush):
				_pp_poly_brush.vertices = _pp_old_verts.duplicate()
				_pp_poly_brush.faces = MolotokGeometryUtils.clone_dict_array(_pp_old_faces)
				_pp_poly_brush.rebuild_mesh()
			elif not _pp_is_poly and is_instance_valid(_pp_brush):
				_pp_brush.cuts = MolotokGeometryUtils.clone_dict_array(_pp_old_cuts)
				_pp_brush.rebuild_mesh()
		_pp_dragging = false
		_pp_is_poly = false
		_pp_poly_brush = null
		_pp_face_idx = -1
		_pp_old_verts = PackedVector3Array()
		_pp_old_faces = []
		_pp_brush = null
		_pp_cut_idx = -1
		_pp_old_cuts = []
		_pp_last_distance = 0.0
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
		_arc_last_height = 0.0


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


## Resolves current [MolotokBrush] or converts selected [MolotokWallBrush] for Clip operations.
func _resolve_or_convert_poly_brush(undo_redo: EditorUndoRedoManager) -> MolotokBrush:
	if is_instance_valid(_selected_poly_brush):
		return _selected_poly_brush
	if is_instance_valid(_selected_brush):
		return convert_selected_to_brush(undo_redo)
	return null


## Applies [param local_plane] clip to [param brush] with [_clip_keep_mode] and UndoRedo.
func _apply_clip_to_brush(
	brush: MolotokBrush,
	local_plane: Plane,
	undo_redo: EditorUndoRedoManager,
	keep_mode: int = -1,
	record_action: bool = true,
) -> bool:
	var effective_keep: int = _clip_keep_mode if keep_mode < 0 else keep_mode
	var old_verts: PackedVector3Array = brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var clip_res: Dictionary = brush.clip_by_plane(local_plane, effective_keep)
	var raw_ok: Variant = clip_res.get("ok", false)
	if not (raw_ok is bool and raw_ok):
		return false

	var new_verts: PackedVector3Array = brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(brush.faces)
	var back_brush: MolotokBrush = clip_res.get("back", null) as MolotokBrush
	var parent_node: Node = brush.get_parent()

	if (
		effective_keep == MolotokBrush.KEEP_BOTH
		and is_instance_valid(back_brush)
		and back_brush != brush
		and is_instance_valid(parent_node)
	):
		var owner_node: Node = brush.owner
		if is_instance_valid(undo_redo):
			undo_redo.create_action("Molotok Clip Both")
			undo_redo.add_do_property(brush, &"vertices", new_verts)
			undo_redo.add_do_property(brush, &"faces", new_faces)
			undo_redo.add_do_method(brush, &"rebuild_mesh")
			undo_redo.add_do_method(parent_node, &"add_child", back_brush, true)
			undo_redo.add_do_property(back_brush, &"owner", owner_node)
			undo_redo.add_do_reference(back_brush)
			undo_redo.add_undo_method(parent_node, &"remove_child", back_brush)
			undo_redo.add_undo_property(brush, &"vertices", old_verts)
			undo_redo.add_undo_property(brush, &"faces", old_faces)
			undo_redo.add_undo_method(brush, &"rebuild_mesh")
			undo_redo.commit_action()
		else:
			parent_node.add_child(back_brush, true)
			back_brush.owner = owner_node
			back_brush.rebuild_mesh()
		if record_action:
			(
				_action_recorder
				. record(
					MolotokActionRecorder.ActionType.CLIP_BRUSH,
					"Clip Brush",
					{"plane": local_plane, "keep_mode": effective_keep},
				)
			)
		return true

	if is_instance_valid(back_brush) and back_brush != brush:
		back_brush.free()
	_commit_poly_undo_redo(
		brush, old_verts, old_faces, new_verts, new_faces, "Molotok Clip Brush", undo_redo
	)
	if record_action:
		(
			_action_recorder
			. record(
				MolotokActionRecorder.ActionType.CLIP_BRUSH,
				"Clip Brush",
				{"plane": local_plane, "keep_mode": effective_keep},
			)
		)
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
	if is_instance_valid(_selected_poly_brush) and not out.has(_selected_poly_brush):
		out.append(_selected_poly_brush)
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
	var candidates: Array[MolotokBrush] = _get_candidate_poly_brushes(edited_root, selection)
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
	var candidates: Array[MolotokBrush] = _get_candidate_poly_brushes(edited_root, selection)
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
		var target_center: Vector3 = (
			_selected_poly_brush.global_position
			if is_instance_valid(_selected_poly_brush)
			else Vector3(0.0, _elevation_y, 0.0)
		)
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

	var target_poly: MolotokBrush = null
	if is_instance_valid(_vert_brush):
		target_poly = _vert_brush
	elif is_instance_valid(_edge_brush):
		target_poly = _edge_brush
	elif is_instance_valid(_cut_poly_brush):
		target_poly = _cut_poly_brush
	elif is_instance_valid(_pp_poly_brush):
		target_poly = _pp_poly_brush
	elif is_instance_valid(_arc_poly_brush):
		target_poly = _arc_poly_brush
	elif is_instance_valid(_hovered_poly_brush):
		target_poly = _hovered_poly_brush
	elif is_instance_valid(_selected_poly_brush):
		target_poly = _selected_poly_brush

	if is_instance_valid(target_poly) and target_poly.is_inside_tree():
		if _draw_poly_subobjects(imm, target_poly):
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


## Draws vertex, edge, or face highlights for [param brush] in sub-object modes.
func _draw_poly_subobjects(imm: ImmediateMesh, brush: MolotokBrush) -> bool:
	var xf: Transform3D = brush.global_transform
	var drew: bool = false

	if _mode == ToolMode.VERTEX:
		for vi: int in range(brush.vertices.size()):
			var active_v: bool = (
				(
					brush == _selected_poly_brush
					and (vi == _selected_vert_idx or _selected_verts.has(vi))
				)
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
			var sel_e: bool = false
			if brush == _selected_poly_brush:
				sel_e = _same_edge(edge, _selected_edge) or _has_selected_edge(edge)
			var active_e: bool = (
				sel_e or (brush == _hovered_poly_brush and _same_edge(edge, _hovered_edge))
			)
			var col: Color = COLOR_TOP_EDGE if active_e else COLOR_CUT_IDLE
			MolotokOverlayHelper.emit_line(
				imm, xf * brush.vertices[edge.x], xf * brush.vertices[edge.y], col
			)
			drew = true
		return drew

	if _mode == ToolMode.FACE_PUSH_PULL or _mode == ToolMode.CUT:
		var hl_faces: Array[int] = []
		if brush == _selected_poly_brush:
			for sf: int in _selected_faces:
				if not hl_faces.has(sf):
					hl_faces.append(sf)
			if _selected_face_idx >= 0 and not hl_faces.has(_selected_face_idx):
				hl_faces.append(_selected_face_idx)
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


## Returns true if [param edge] is present in [_selected_edges].
func _has_selected_edge(edge: Vector2i) -> bool:
	for sel: Vector2i in _selected_edges:
		if _same_edge(sel, edge):
			return true
	return false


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
	if is_instance_valid(undo_redo):
		undo_redo.create_action(action_name)
		undo_redo.add_do_property(brush, &"vertices", new_verts)
		undo_redo.add_do_property(brush, &"faces", new_faces)
		undo_redo.add_do_method(brush, &"rebuild_mesh")
		undo_redo.add_undo_property(brush, &"vertices", old_verts)
		undo_redo.add_undo_property(brush, &"faces", old_faces)
		undo_redo.add_undo_method(brush, &"rebuild_mesh")
		undo_redo.commit_action()
	else:
		brush.vertices = new_verts
		brush.faces = new_faces
		brush.rebuild_mesh()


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


## Computes world-space step offset for repeated primitive creation based on width/radius and yaw.
func _compute_create_step_offset(params: Dictionary, yaw: float) -> Vector3:
	var step_x: float = _grid_step
	if params.has("width"):
		step_x = maxf(MolotokGeometryUtils.get_float(params, "width", _grid_step), _grid_step)
	elif params.has("radius"):
		var radius_val: float = MolotokGeometryUtils.get_float(params, "radius", _grid_step * 0.5)
		step_x = maxf(radius_val * 2.0, _grid_step)
	return Basis(Vector3.UP, yaw) * Vector3(step_x, 0.0, 0.0)


func _repeat_create_brush(
	label: String,
	params: Dictionary,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> bool:
	if not is_instance_valid(edited_root):
		return false
	var shape_int: int = MolotokGeometryUtils.get_int(
		params, "shape", int(MolotokPrimitives.ShapeType.BOX)
	)
	var shape: MolotokPrimitives.ShapeType = shape_int as MolotokPrimitives.ShapeType
	var raw_shape_params: Variant = params.get("params", {})
	var shape_params: Dictionary = raw_shape_params if raw_shape_params is Dictionary else {}
	var raw_name: Variant = params.get("node_name", "MolotokBrush")
	var node_name: String = raw_name if raw_name is String else "MolotokBrush"
	var prev_center: Vector3 = _get_vec3(params, "center", Vector3.ZERO)
	var yaw: float = MolotokGeometryUtils.get_float(params, "yaw", 0.0)
	var step_offset: Vector3 = _get_vec3(
		params, "step_offset", _compute_create_step_offset(shape_params, yaw)
	)
	var next_center: Vector3 = prev_center + step_offset

	var brush: MolotokBrush = MolotokPrimitives.create_brush(shape, shape_params)
	if not is_instance_valid(brush):
		return false
	brush.name = StringName(node_name)
	brush.position = next_center
	brush.rotation = Vector3(0.0, yaw, 0.0)

	if is_instance_valid(undo_redo):
		undo_redo.create_action("Molotok Repeat Create Brush")
		undo_redo.add_do_method(edited_root, &"add_child", brush, true)
		undo_redo.add_do_property(brush, &"owner", edited_root)
		undo_redo.add_do_reference(brush)
		undo_redo.add_undo_method(edited_root, &"remove_child", brush)
		undo_redo.commit_action()
	else:
		edited_root.add_child(brush, true)
		brush.owner = edited_root

	brush.rebuild_mesh()
	_selected_poly_brush = brush
	_selected_poly_brushes = [brush]
	_selected_brush = null
	_selected_cut_idx = -1
	clear_subobject_selection()
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(brush)

	var updated_params: Dictionary = params.duplicate(true)
	updated_params["center"] = next_center
	_action_recorder.record(MolotokActionRecorder.ActionType.CREATE_BRUSH, label, updated_params)
	return true


func _repeat_move_vertex(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_poly_brush):
		return false
	if _selected_vert_idx < 0 or _selected_vert_idx >= _selected_poly_brush.vertices.size():
		return false
	var delta: Vector3 = _get_vec3(params, "delta", Vector3.ZERO)
	if delta.length_squared() <= 1e-8:
		return false
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var same_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_selected_poly_brush.move_vertex(
		_selected_vert_idx, _selected_poly_brush.vertices[_selected_vert_idx] + delta
	)
	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		same_faces,
		new_verts,
		same_faces,
		"Molotok Repeat Move Vertex",
		undo_redo,
	)
	return true


func _repeat_move_edge(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_poly_brush):
		return false
	var v_count: int = _selected_poly_brush.vertices.size()
	if (
		_selected_edge.x < 0
		or _selected_edge.y < 0
		or _selected_edge.x >= v_count
		or _selected_edge.y >= v_count
		or _selected_edge.x == _selected_edge.y
	):
		return false
	var delta: Vector3 = _get_vec3(params, "delta", Vector3.ZERO)
	if delta.length_squared() <= 1e-8:
		return false
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var same_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_selected_poly_brush.move_edge(_selected_edge.x, _selected_edge.y, delta)
	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		same_faces,
		new_verts,
		same_faces,
		"Molotok Repeat Move Edge",
		undo_redo,
	)
	return true


func _repeat_extrude_face(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_poly_brush):
		return false
	if _selected_face_idx < 0 or _selected_face_idx >= _selected_poly_brush.faces.size():
		return false
	var distance: float = MolotokGeometryUtils.get_float(params, "distance", 0.0)
	if absf(distance) < 0.001:
		return false
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var next_face: int = _selected_poly_brush.extrude_face(_selected_face_idx, distance)
	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Repeat Extrude Face",
		undo_redo,
	)
	if next_face >= 0:
		select_face(next_face, false)
	else:
		_selected_face_idx = -1
		_selected_faces.clear()
	return true


func _repeat_inset_face(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_poly_brush):
		return false
	if _selected_face_idx < 0 or _selected_face_idx >= _selected_poly_brush.faces.size():
		return false
	var raw_min: Variant = params.get("uv_min", Vector2.ZERO)
	var raw_max: Variant = params.get("uv_max", Vector2.ZERO)
	if not (raw_min is Vector2) or not (raw_max is Vector2):
		return false
	var uv_min: Vector2 = raw_min as Vector2
	var uv_max: Vector2 = raw_max as Vector2
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var inner_idx: int = _selected_poly_brush.inset_face(_selected_face_idx, uv_min, uv_max)
	if inner_idx < 0:
		return false
	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Repeat Cut Face",
		undo_redo,
	)
	select_face(inner_idx, false)
	return true


func _repeat_subdivide_edge(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_poly_brush):
		return false
	var v_count: int = _selected_poly_brush.vertices.size()
	if (
		_selected_edge.x < 0
		or _selected_edge.y < 0
		or _selected_edge.x >= v_count
		or _selected_edge.y >= v_count
		or _selected_edge.x == _selected_edge.y
	):
		return false
	var t_val: float = clampf(MolotokGeometryUtils.get_float(params, "t", 0.5), 0.05, 0.95)
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var new_vi: int = _selected_poly_brush.subdivide_edge(_selected_edge.x, _selected_edge.y, t_val)
	if new_vi < 0:
		return false
	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Repeat Subdivide Edge",
		undo_redo,
	)
	_selected_edge = Vector2i(-1, -1)
	_selected_edges.clear()
	select_vertex(new_vi, false)
	return true


func _repeat_arch_edge(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_poly_brush):
		return false
	var v_count: int = _selected_poly_brush.vertices.size()
	if (
		_selected_edge.x < 0
		or _selected_edge.y < 0
		or _selected_edge.x >= v_count
		or _selected_edge.y >= v_count
		or _selected_edge.x == _selected_edge.y
	):
		return false
	var arch_h: float = MolotokGeometryUtils.get_float(params, "height", 0.0)
	var arch_steps: int = clampi(MolotokGeometryUtils.get_int(params, "steps", 8), 2, 64)
	if arch_h < 0.001:
		return false
	var old_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var old_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	var ok: bool = _selected_poly_brush.arch_edge(
		_selected_edge.x, _selected_edge.y, arch_h, arch_steps
	)
	if not ok:
		return false
	var new_verts: PackedVector3Array = _selected_poly_brush.vertices.duplicate()
	var new_faces: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(
		_selected_poly_brush.faces
	)
	_commit_poly_undo_redo(
		_selected_poly_brush,
		old_verts,
		old_faces,
		new_verts,
		new_faces,
		"Molotok Repeat Arch Edge",
		undo_redo,
	)
	return true


func _repeat_clip_brush(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_poly_brush):
		return false
	var raw_plane: Variant = params.get("plane", null)
	if not (raw_plane is Plane):
		return false
	var keep_mode: int = MolotokGeometryUtils.get_int(params, "keep_mode", _clip_keep_mode)
	return _apply_clip_to_brush(
		_selected_poly_brush, raw_plane as Plane, undo_redo, keep_mode, false
	)


func _repeat_wall_add_cut(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_brush):
		return false
	var u0: float = MolotokGeometryUtils.get_float(params, "u0", 0.0)
	var u1: float = MolotokGeometryUtils.get_float(params, "u1", 0.0)
	var v0: float = MolotokGeometryUtils.get_float(params, "v0", 0.0)
	var v1: float = MolotokGeometryUtils.get_float(params, "v1", 0.0)
	if (u1 - u0) < 0.05 or (v1 - v0) < 0.05:
		return false
	var old_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(_selected_brush.cuts)
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(_selected_brush.cuts)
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
	_commit_cuts_undo_redo(_selected_brush, old_cuts, new_cuts, "Molotok Repeat Add Cut", undo_redo)
	_selected_cut_idx = _selected_brush.cuts.size() - 1
	cut_selected.emit(_selected_brush, _selected_cut_idx, 0.0, 8)
	return true


func _repeat_wall_extrude_cut(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_brush):
		return false
	if _selected_cut_idx < 0 or _selected_cut_idx >= _selected_brush.cuts.size():
		return false
	var delta_ext: float = MolotokGeometryUtils.get_float(params, "delta", 0.0)
	if absf(delta_ext) < 0.001:
		return false
	var old_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(_selected_brush.cuts)
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(_selected_brush.cuts)
	var cut_entry: Dictionary = new_cuts[_selected_cut_idx]
	var cur_ext: float = MolotokGeometryUtils.get_float(cut_entry, "extrude", 0.0)
	var next_ext: float = cur_ext + delta_ext
	if delta_ext < 0.0 and next_ext <= -_selected_brush.wall_depth * 0.6:
		next_ext = -_selected_brush.wall_depth
	cut_entry["extrude"] = next_ext
	new_cuts[_selected_cut_idx] = cut_entry
	_commit_cuts_undo_redo(
		_selected_brush, old_cuts, new_cuts, "Molotok Repeat Push/Pull Cut", undo_redo
	)
	return true


func _repeat_wall_arch_cut(params: Dictionary, undo_redo: EditorUndoRedoManager) -> bool:
	if not is_instance_valid(_selected_brush):
		return false
	if _selected_cut_idx < 0 or _selected_cut_idx >= _selected_brush.cuts.size():
		return false
	var arch_h: float = MolotokGeometryUtils.get_float(params, "height", 0.0)
	var arch_steps: int = clampi(MolotokGeometryUtils.get_int(params, "steps", 8), 2, 64)
	var old_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(_selected_brush.cuts)
	var new_cuts: Array[Dictionary] = MolotokGeometryUtils.clone_dict_array(_selected_brush.cuts)
	var cut_entry: Dictionary = new_cuts[_selected_cut_idx]
	var v1_val: float = MolotokGeometryUtils.get_float(cut_entry, "v1", _selected_brush.wall_height)
	var max_arch: float = maxf(0.0, _selected_brush.wall_height - v1_val)
	var clamped_h: float = clampf(arch_h, 0.0, max_arch)
	cut_entry["arch_height"] = clamped_h
	cut_entry["arch_steps"] = arch_steps
	new_cuts[_selected_cut_idx] = cut_entry
	_commit_cuts_undo_redo(
		_selected_brush, old_cuts, new_cuts, "Molotok Repeat Apply Arch", undo_redo
	)
	cut_selected.emit(_selected_brush, _selected_cut_idx, clamped_h, arch_steps)
	return true
