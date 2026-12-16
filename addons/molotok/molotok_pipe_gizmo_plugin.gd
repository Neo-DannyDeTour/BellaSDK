@tool
class_name MolotokPipeGizmoPlugin
extends EditorNode3DGizmoPlugin
## 3D editor gizmo for [MolotokPipe] providing picking, centerline wire, and point handles.

## Gizmo material name for unselected pipe centerlines.
const MAT_CENTERLINE_IDLE: String = "pipe_centerline_idle"

## Gizmo material name for selected pipe centerlines.
const MAT_CENTERLINE_SELECTED: String = "pipe_centerline_selected"

## Gizmo material name for draggable pipe control-point handles.
const MAT_HANDLES: String = "pipe_handles"

var _grid_step: float = MolotokGridMath.DEFAULT_GRID_STEP
var _undo_redo: EditorUndoRedoManager = null
var _drag_pipe: MolotokPipe = null
var _drag_handle_id: int = -1
var _drag_anchor_world: Vector3 = Vector3.ZERO


## Registers centerline and handle materials for pipe gizmos.
func _init() -> void:
	create_material(MAT_CENTERLINE_IDLE, Color(0.25, 0.85, 1.0, 0.55))
	create_material(MAT_CENTERLINE_SELECTED, Color(1.0, 0.78, 0.18, 0.95))
	create_handle_material(MAT_HANDLES)


## Returns the human-readable gizmo name shown in Godot's viewport gizmo menu.
func _get_gizmo_name() -> String:
	return "MolotokPipe"


## Attaches this gizmo to [MolotokPipe] nodes.
func _has_gizmo(for_node_3d: Node3D) -> bool:
	return for_node_3d is MolotokPipe


## Populates viewport picking triangles, centerline wire, and per-point handles.
func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var node: Node3D = gizmo.get_node_3d()
	if not (node is MolotokPipe):
		return
	var pipe: MolotokPipe = node as MolotokPipe

	var tri_mesh: TriangleMesh = pipe.get_mesh_triangle_mesh()
	if is_instance_valid(tri_mesh):
		gizmo.add_collision_triangles(tri_mesh)

	var path_pts: PackedVector3Array = pipe.get_centerline()
	if path_pts.size() < 2:
		path_pts = pipe.points
	if path_pts.size() >= 2:
		var lines: PackedVector3Array = PackedVector3Array()
		for idx: int in range(path_pts.size() - 1):
			lines.append(path_pts[idx])
			lines.append(path_pts[idx + 1])
		var is_sel: bool = _is_node_selected(pipe)
		var mat_name: String = MAT_CENTERLINE_SELECTED if is_sel else MAT_CENTERLINE_IDLE
		var line_mat: Material = get_material(mat_name, gizmo)
		if is_instance_valid(line_mat):
			gizmo.add_lines(lines, line_mat, false)

	var ctrl_pts: PackedVector3Array = pipe.points
	if not ctrl_pts.is_empty():
		var handle_mat: Material = get_material(MAT_HANDLES, gizmo)
		if is_instance_valid(handle_mat):
			var ids: PackedInt32Array = PackedInt32Array()
			for idx: int in range(ctrl_pts.size()):
				ids.append(idx)
			gizmo.add_handles(ctrl_pts, handle_mat, ids)


## Returns the editor label for pipe control-point handle [param handle_id].
func _get_handle_name(
	_gizmo: EditorNode3DGizmo,
	handle_id: int,
	_secondary: bool,
) -> String:
	return "Point %d" % handle_id


## Returns the initial local-space position of handle [param handle_id] for undo restore.
func _get_handle_value(
	gizmo: EditorNode3DGizmo,
	handle_id: int,
	_secondary: bool,
) -> Variant:
	var pipe: MolotokPipe = _get_pipe(gizmo)
	if not is_instance_valid(pipe):
		return Vector3.ZERO
	if handle_id < 0 or handle_id >= pipe.points.size():
		return Vector3.ZERO
	return pipe.points[handle_id]


## Captures the initial world-space anchor when a handle drag begins.
func _begin_handle_action(
	gizmo: EditorNode3DGizmo,
	handle_id: int,
	_secondary: bool,
) -> void:
	var pipe: MolotokPipe = _get_pipe(gizmo)
	if not is_instance_valid(pipe):
		return
	if handle_id < 0 or handle_id >= pipe.points.size():
		return
	_drag_pipe = pipe
	_drag_handle_id = handle_id
	_drag_anchor_world = pipe.global_transform * pipe.points[handle_id]


## Moves handle [param handle_id] on the active drag plane with grid snapping.
func _set_handle(
	gizmo: EditorNode3DGizmo,
	handle_id: int,
	_secondary: bool,
	camera: Camera3D,
	screen_pos: Vector2,
) -> void:
	var pipe: MolotokPipe = _get_pipe(gizmo)
	if not is_instance_valid(pipe) or not is_instance_valid(camera):
		return
	if handle_id < 0 or handle_id >= pipe.points.size():
		return

	if _drag_pipe != pipe or _drag_handle_id != handle_id:
		_drag_pipe = pipe
		_drag_handle_id = handle_id
		_drag_anchor_world = pipe.global_transform * pipe.points[handle_id]

	var hit: Dictionary = _intersect_drag_plane(camera, screen_pos, _drag_anchor_world)
	var raw_ok: Variant = hit.get("hit", false)
	if not (raw_ok is bool and raw_ok):
		return
	var raw_pt: Variant = hit.get("point", _drag_anchor_world)
	var world_pt: Vector3 = raw_pt if raw_pt is Vector3 else _drag_anchor_world
	var raw_snap_y: Variant = hit.get("snap_y", false)
	var snap_y: bool = raw_snap_y if raw_snap_y is bool else false

	if not Input.is_key_pressed(KEY_ALT):
		world_pt = MolotokGridMath.snap_vector3(world_pt, _grid_step, snap_y)
		if not snap_y:
			world_pt.y = _drag_anchor_world.y

	var local_pt: Vector3 = pipe.global_transform.affine_inverse() * world_pt
	pipe.set_point(handle_id, local_pt)
	pipe.update_gizmos()


## Commits or cancels a control-point drag with [EditorUndoRedoManager] support.
func _commit_handle(
	gizmo: EditorNode3DGizmo,
	handle_id: int,
	_secondary: bool,
	restore: Variant,
	cancel: bool,
) -> void:
	_drag_pipe = null
	_drag_handle_id = -1
	var pipe: MolotokPipe = _get_pipe(gizmo)
	if not is_instance_valid(pipe):
		return
	if handle_id < 0 or handle_id >= pipe.points.size():
		return

	var old_pos: Vector3 = restore if restore is Vector3 else pipe.points[handle_id]
	if cancel:
		pipe.set_point(handle_id, old_pos)
		pipe.update_gizmos()
		return

	var new_pts: PackedVector3Array = pipe.points.duplicate()
	if new_pts[handle_id].is_equal_approx(old_pos):
		return
	var old_pts: PackedVector3Array = new_pts.duplicate()
	old_pts[handle_id] = old_pos

	if is_instance_valid(_undo_redo):
		_undo_redo.create_action("Molotok Move Pipe Point")
		_undo_redo.add_do_property(pipe, &"points", new_pts)
		_undo_redo.add_do_method(pipe, &"update_gizmos")
		_undo_redo.add_undo_property(pipe, &"points", old_pts)
		_undo_redo.add_undo_method(pipe, &"update_gizmos")
		_undo_redo.commit_action()
	else:
		pipe.points = new_pts
		pipe.update_gizmos()


## Updates the active grid snap step in meters used when dragging point handles.
func set_grid_step(step: float) -> void:
	if step > 0.0:
		_grid_step = step


## Assigns the editor [EditorUndoRedoManager] used when committing handle drags.
func set_undo_redo(undo_redo: EditorUndoRedoManager) -> void:
	_undo_redo = undo_redo


## Extracts the [MolotokPipe] attached to [param gizmo], or null.
func _get_pipe(gizmo: EditorNode3DGizmo) -> MolotokPipe:
	if not is_instance_valid(gizmo):
		return null
	var node: Node3D = gizmo.get_node_3d()
	if node is MolotokPipe:
		return node as MolotokPipe
	return null


## Intersects cursor ray with the handle drag plane suited to ortho or perspective views.
func _intersect_drag_plane(
	camera: Camera3D,
	screen_pos: Vector2,
	anchor_world: Vector3,
) -> Dictionary:
	var ray_origin: Vector3 = camera.project_ray_origin(screen_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(screen_pos)
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var cam_n: Vector3 = -camera.global_transform.basis.z.normalized()
		var ortho_hit: Dictionary = MolotokGridMath.intersect_plane(
			ray_origin, ray_dir, cam_n, cam_n.dot(anchor_world)
		)
		ortho_hit["snap_y"] = true
		return ortho_hit
	if absf(Vector3.UP.dot(ray_dir)) >= 0.05:
		var horiz_hit: Dictionary = MolotokGridMath.intersect_plane(
			ray_origin, ray_dir, Vector3.UP, anchor_world.y
		)
		horiz_hit["snap_y"] = false
		return horiz_hit
	var fallback_n: Vector3 = -camera.global_transform.basis.z.normalized()
	var fallback_hit: Dictionary = MolotokGridMath.intersect_plane(
		ray_origin, ray_dir, fallback_n, fallback_n.dot(anchor_world)
	)
	fallback_hit["snap_y"] = true
	return fallback_hit


## Returns true when [param node] is currently in Godot's EditorSelection.
func _is_node_selected(node: Node3D) -> bool:
	if not Engine.is_editor_hint():
		return false
	var sel: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(sel):
		return false
	return sel.get_selected_nodes().has(node)
