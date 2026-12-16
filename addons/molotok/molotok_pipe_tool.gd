@tool
class_name MolotokPipeTool
extends RefCounted
## Interactive 3D path-drawing and endpoint-extrusion tool for [MolotokPipe] nodes.

## Emitted when the pipe tool cancels itself back to inactive state.
signal deactivated

## Screen-space pixel radius for picking selected pipe endpoints on Shift+LMB extrude.
const END_PICK_PX: float = 18.0

## Half-size in meters of 3D cross markers drawn at placed and hovered pipe points.
const POINT_MARKER_RADIUS: float = 0.08

## Line color for committed segments of the pipe path currently being drawn.
const COLOR_POLYLINE: Color = Color(0.2, 0.95, 1.0, 1.0)

## Line color for the rubber-band segment from the last placed point to the cursor.
const COLOR_PREVIEW_SEG: Color = Color(1.0, 0.85, 0.2, 0.95)

## Marker color shown when the cursor snaps to another pipe centerline for a T-junction.
const COLOR_SNAP_JUNCTION: Color = Color(0.25, 1.0, 0.45, 1.0)

## Line color shown during Shift+LMB endpoint extrusion.
const COLOR_EXTRUDE: Color = Color(1.0, 0.55, 0.2, 1.0)

var _active: bool = false
var _grid_step: float = MolotokGridMath.DEFAULT_GRID_STEP
var _elevation_y: float = 0.0

var _drawing: bool = false
var _draw_points: PackedVector3Array = PackedVector3Array()
var _hover_point: Vector3 = Vector3.ZERO
var _has_hover: bool = false
var _hover_snapped_pipe: bool = false

var _preview_pipe: MolotokPipe = null
var _overlay_mesh_inst: MeshInstance3D = null
var _overlay_mat: StandardMaterial3D = null

var _extrude_dragging: bool = false
var _extrude_pipe: MolotokPipe = null
var _extrude_at_start: bool = false
var _extrude_live_idx: int = -1
var _extrude_old_points: PackedVector3Array = PackedVector3Array()
var _extrude_anchor_world: Vector3 = Vector3.ZERO
var _extrude_target_world: Vector3 = Vector3.ZERO


## Updates the active grid snap step in meters.
func set_grid_step(step: float) -> void:
	if step > 0.0:
		_grid_step = step


## Enables or disables PIPE drawing mode, clearing any active preview when deactivated.
func set_active(active: bool) -> void:
	if _active == active:
		return
	if not active:
		_cancel_extrude_drag(true)
		_reset_draw_state()
		_clear_overlay()
		_has_hover = false
		_hover_snapped_pipe = false
	_active = active


## Returns true while PIPE drawing mode is active.
func is_active() -> bool:
	return _active


## Returns true while a polyline draw or endpoint extrude drag is currently in progress.
func is_drag_active() -> bool:
	return _drawing or _extrude_dragging


## Cancels any active drag or drawing session and deactivates PIPE mode.
func cancel() -> void:
	var had_drag: bool = _extrude_dragging or _drawing
	_cancel_extrude_drag(true)
	_reset_draw_state()
	_clear_overlay()
	_has_hover = false
	_hover_snapped_pipe = false
	if not had_drag and _active:
		_active = false
		deactivated.emit()


## Releases all temporary preview and overlay nodes when unloading or changing scenes.
func cleanup() -> void:
	_cancel_extrude_drag(true)
	_reset_draw_state()
	_free_preview_pipe()
	_clear_overlay()
	_active = false
	_has_hover = false
	_hover_snapped_pipe = false


## Processes 3D viewport mouse and key events for pipe path drawing and endpoint extrusion.
func handle_3d_input(
	cam: Camera3D,
	event: InputEvent,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> int:
	if not is_instance_valid(cam) or not is_instance_valid(edited_root):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if _extrude_dragging:
		return _handle_extrude_input(cam, event, edited_root, undo_redo)

	if not _active:
		if event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if _is_extrude_trigger(mb):
				return _try_begin_extrude(cam, mb.position, edited_root, selection)
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventKey:
		return _handle_key_input(event as InputEventKey, edited_root, selection, undo_redo)

	if event is InputEventMouseMotion:
		return _handle_mouse_motion(cam, event as InputEventMouseMotion, edited_root)

	if event is InputEventMouseButton:
		return _handle_mouse_button(
			cam, event as InputEventMouseButton, edited_root, selection, undo_redo
		)

	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Returns true if [param mb] is a Shift+LMB press eligible to start endpoint extrusion.
func _is_extrude_trigger(mb: InputEventMouseButton) -> bool:
	return (
		mb.button_index == MOUSE_BUTTON_LEFT
		and mb.pressed
		and mb.shift_pressed
		and not mb.ctrl_pressed
		and not mb.meta_pressed
		and not mb.alt_pressed
	)


## Handles keyboard shortcuts while PIPE mode is active (Enter, Backspace, Escape).
func _handle_key_input(
	key_ev: InputEventKey,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> int:
	if not key_ev.pressed or key_ev.echo:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if key_ev.keycode == KEY_ENTER or key_ev.keycode == KEY_KP_ENTER:
		if _drawing:
			_commit_draw(edited_root, selection, undo_redo)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if key_ev.keycode == KEY_BACKSPACE:
		if _drawing:
			_pop_last_draw_point(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if key_ev.keycode == KEY_ESCAPE:
		if _drawing:
			_reset_draw_state()
			_redraw_overlay(edited_root)
		else:
			cancel()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Updates cursor hover position, T-junction snap indicator, and live ghost pipe preview.
func _handle_mouse_motion(
	cam: Camera3D,
	motion: InputEventMouseMotion,
	edited_root: Node,
) -> int:
	var ref_pt: Vector3 = _get_active_ref_point()
	var resolved: Dictionary = _resolve_cursor_point(
		cam, motion.position, edited_root, null, ref_pt, not motion.alt_pressed
	)
	var raw_ok: Variant = resolved.get("hit", false)
	if raw_ok is bool and raw_ok:
		var raw_pt: Variant = resolved.get("point", _hover_point)
		_hover_point = raw_pt if raw_pt is Vector3 else _hover_point
		var raw_snapped: Variant = resolved.get("snapped_pipe", false)
		_hover_snapped_pipe = raw_snapped if raw_snapped is bool else false
		_has_hover = true
	else:
		_has_hover = false
		_hover_snapped_pipe = false

	if _drawing:
		_sync_preview_pipe(edited_root)
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Handles mouse button clicks in PIPE mode (LMB add/finish, Shift+LMB extrude, RMB cancel).
func _handle_mouse_button(
	cam: Camera3D,
	mb: InputEventMouseButton,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> int:
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		if _drawing:
			_reset_draw_state()
			_redraw_overlay(edited_root)
		else:
			cancel()
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if mb.button_index != MOUSE_BUTTON_LEFT:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if mb.ctrl_pressed or mb.meta_pressed:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if not mb.pressed:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if not _drawing and _is_extrude_trigger(mb):
		var ext_res: int = _try_begin_extrude(cam, mb.position, edited_root, selection)
		if ext_res != EditorPlugin.AFTER_GUI_INPUT_PASS:
			return ext_res

	var ref_pt: Vector3 = _get_active_ref_point()
	var resolved: Dictionary = _resolve_cursor_point(
		cam, mb.position, edited_root, null, ref_pt, not mb.alt_pressed
	)
	var raw_ok: Variant = resolved.get("hit", false)
	if not (raw_ok is bool and raw_ok):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var raw_pt: Variant = resolved.get("point", Vector3.ZERO)
	var click_pt: Vector3 = raw_pt if raw_pt is Vector3 else Vector3.ZERO
	var raw_snapped: Variant = resolved.get("snapped_pipe", false)
	_hover_snapped_pipe = raw_snapped if raw_snapped is bool else false
	_hover_point = click_pt
	_has_hover = true

	if mb.double_click and _drawing:
		if _draw_points.size() == 1:
			if _draw_points[0].distance_to(click_pt) >= MolotokPipe.MIN_POINT_DIST:
				_draw_points.append(click_pt)
		_commit_draw(edited_root, selection, undo_redo)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if not _drawing:
		_drawing = true
		_draw_points = PackedVector3Array([click_pt])
		_elevation_y = click_pt.y
	else:
		var last_pt: Vector3 = _draw_points[_draw_points.size() - 1]
		if last_pt.distance_to(click_pt) >= MolotokPipe.MIN_POINT_DIST:
			_draw_points.append(click_pt)
			_elevation_y = click_pt.y

	_sync_preview_pipe(edited_root)
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Removes the most recently placed polyline point or cancels drawing when one point remains.
func _pop_last_draw_point(edited_root: Node) -> void:
	if _draw_points.size() <= 1:
		_reset_draw_state()
	else:
		_draw_points.resize(_draw_points.size() - 1)
		_elevation_y = _draw_points[_draw_points.size() - 1].y
		_sync_preview_pipe(edited_root)
	_redraw_overlay(edited_root)


## Commits the drawn polyline as a new [MolotokPipe] node via [EditorUndoRedoManager].
func _commit_draw(
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> void:
	var committed_world: PackedVector3Array = _draw_points.duplicate()
	_reset_draw_state()
	_redraw_overlay(edited_root)

	if committed_world.size() < 2:
		return

	var pipe: MolotokPipe = MolotokPipe.new()
	pipe.name = &"MolotokPipe"
	var origin_local: Vector3 = committed_world[0]
	var local_pts: PackedVector3Array = PackedVector3Array()
	if edited_root is Node3D:
		var root_inv: Transform3D = (edited_root as Node3D).global_transform.affine_inverse()
		origin_local = root_inv * committed_world[0]
		for wp: Vector3 in committed_world:
			local_pts.append((root_inv * wp) - origin_local)
	else:
		for wp: Vector3 in committed_world:
			local_pts.append(wp - origin_local)

	pipe.position = origin_local
	pipe.points = local_pts

	if is_instance_valid(undo_redo):
		undo_redo.create_action("Molotok Create Pipe")
		undo_redo.add_do_method(edited_root, &"add_child", pipe, true)
		undo_redo.add_do_property(pipe, &"owner", edited_root)
		undo_redo.add_do_reference(pipe)
		undo_redo.add_undo_method(edited_root, &"remove_child", pipe)
		undo_redo.commit_action()
	else:
		edited_root.add_child(pipe, true)
		pipe.owner = edited_root

	pipe.rebuild_mesh()
	pipe.update_gizmos()
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(pipe)


## Attempts to start Shift+LMB endpoint extrusion on a selected [MolotokPipe].
func _try_begin_extrude(
	cam: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	selection: EditorSelection,
) -> int:
	if not is_instance_valid(selection):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var best_px_sq: float = END_PICK_PX * END_PICK_PX
	var best_pipe: MolotokPipe = null
	var best_idx: int = -1

	for node: Node in selection.get_selected_nodes():
		if not (node is MolotokPipe):
			continue
		var pipe: MolotokPipe = node as MolotokPipe
		if not is_instance_valid(pipe) or pipe == _preview_pipe:
			continue
		var pts: PackedVector3Array = pipe.points
		if pts.is_empty():
			continue
		var end_indices: Array[int] = [0]
		if pts.size() > 1:
			end_indices.append(pts.size() - 1)
		for idx: int in end_indices:
			var world_pt: Vector3 = pipe.global_transform * pts[idx]
			if cam.is_position_behind(world_pt):
				continue
			var screen_pt: Vector2 = cam.unproject_position(world_pt)
			var dist_sq: float = screen_pt.distance_squared_to(cursor_pos)
			if dist_sq < best_px_sq:
				best_px_sq = dist_sq
				best_pipe = pipe
				best_idx = idx

	if not is_instance_valid(best_pipe):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	_extrude_dragging = true
	_extrude_pipe = best_pipe
	_extrude_old_points = best_pipe.points.duplicate()
	_extrude_at_start = best_idx == 0 and best_pipe.points.size() > 1
	_extrude_anchor_world = best_pipe.global_transform * best_pipe.points[best_idx]
	_extrude_target_world = _extrude_anchor_world
	_hover_snapped_pipe = false

	if _extrude_at_start:
		best_pipe.insert_point(0, best_pipe.points[0])
		_extrude_live_idx = 0
	else:
		var tail_pos: Vector3 = best_pipe.points[best_pipe.points.size() - 1]
		_extrude_live_idx = best_pipe.add_point(tail_pos)

	best_pipe.update_gizmos()
	_redraw_overlay(edited_root)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Routes viewport events while an endpoint extrusion drag is active.
func _handle_extrude_input(
	cam: Camera3D,
	event: InputEvent,
	edited_root: Node,
	undo_redo: EditorUndoRedoManager,
) -> int:
	if event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_ESCAPE:
			_cancel_extrude_drag(true)
			_redraw_overlay(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventMouseMotion:
		_update_extrude_drag(cam, event as InputEventMouseMotion, edited_root)
		_redraw_overlay(edited_root)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_cancel_extrude_drag(true)
			_redraw_overlay(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_finish_extrude_drag(undo_redo)
			_redraw_overlay(edited_root)
			return EditorPlugin.AFTER_GUI_INPUT_STOP

	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Updates the live extruded endpoint position during Shift+LMB drag.
func _update_extrude_drag(
	cam: Camera3D,
	motion: InputEventMouseMotion,
	edited_root: Node,
) -> void:
	if not is_instance_valid(_extrude_pipe):
		_cancel_extrude_drag(false)
		return
	var resolved: Dictionary = _resolve_cursor_point(
		cam,
		motion.position,
		edited_root,
		_extrude_pipe,
		_extrude_anchor_world,
		not motion.alt_pressed,
	)
	var raw_ok: Variant = resolved.get("hit", false)
	if not (raw_ok is bool and raw_ok):
		return
	var raw_pt: Variant = resolved.get("point", _extrude_target_world)
	var world_pt: Vector3 = raw_pt if raw_pt is Vector3 else _extrude_target_world
	var raw_snapped: Variant = resolved.get("snapped_pipe", false)
	_hover_snapped_pipe = raw_snapped if raw_snapped is bool else false
	_extrude_target_world = world_pt

	var local_pt: Vector3 = _extrude_pipe.global_transform.affine_inverse() * world_pt
	_extrude_pipe.set_point(_extrude_live_idx, local_pt)
	_extrude_pipe.update_gizmos()


## Commits an endpoint extrusion drag via [EditorUndoRedoManager] or reverts zero-length drags.
func _finish_extrude_drag(undo_redo: EditorUndoRedoManager) -> void:
	var pipe: MolotokPipe = _extrude_pipe
	var old_pts: PackedVector3Array = _extrude_old_points
	var anchor: Vector3 = _extrude_anchor_world
	var target: Vector3 = _extrude_target_world
	_extrude_dragging = false
	_extrude_pipe = null
	_extrude_live_idx = -1
	_extrude_old_points = PackedVector3Array()
	_hover_snapped_pipe = false

	if not is_instance_valid(pipe):
		return

	if anchor.distance_to(target) < MolotokPipe.MIN_POINT_DIST:
		pipe.points = old_pts
		pipe.update_gizmos()
		return

	var new_pts: PackedVector3Array = pipe.points.duplicate()
	if is_instance_valid(undo_redo):
		undo_redo.create_action("Molotok Extrude Pipe")
		undo_redo.add_do_property(pipe, &"points", new_pts)
		undo_redo.add_do_method(pipe, &"update_gizmos")
		undo_redo.add_undo_property(pipe, &"points", old_pts)
		undo_redo.add_undo_method(pipe, &"update_gizmos")
		undo_redo.commit_action()
	else:
		pipe.points = new_pts
		pipe.update_gizmos()


## Cancels any active endpoint extrusion drag and optionally restores pre-drag pipe points.
func _cancel_extrude_drag(revert: bool) -> void:
	if _extrude_dragging and revert and is_instance_valid(_extrude_pipe):
		_extrude_pipe.points = _extrude_old_points
		_extrude_pipe.update_gizmos()
	_extrude_dragging = false
	_extrude_pipe = null
	_extrude_at_start = false
	_extrude_live_idx = -1
	_extrude_old_points = PackedVector3Array()
	_hover_snapped_pipe = false


## Clears active polyline drawing points and removes the temporary ghost preview pipe.
func _reset_draw_state() -> void:
	_drawing = false
	_draw_points = PackedVector3Array()
	_free_preview_pipe()


## Returns the world-space reference point used to anchor the active drawing plane.
func _get_active_ref_point() -> Vector3:
	if _drawing and not _draw_points.is_empty():
		return _draw_points[_draw_points.size() - 1]
	return Vector3(0.0, _elevation_y, 0.0)


## Resolves the cursor ray to either a snapped [MolotokPipe] centerline point or grid plane point.
func _resolve_cursor_point(
	cam: Camera3D,
	cursor_pos: Vector2,
	edited_root: Node,
	exclude_pipe: MolotokPipe,
	ref_pt: Vector3,
	snap_grid: bool,
) -> Dictionary:
	var ray_origin: Vector3 = cam.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = cam.project_ray_normal(cursor_pos)

	var pipe_snap: Dictionary = _snap_to_pipe_centerline(
		ray_origin, ray_dir, edited_root, exclude_pipe
	)
	var raw_pipe_hit: Variant = pipe_snap.get("hit", false)
	if raw_pipe_hit is bool and raw_pipe_hit:
		return pipe_snap

	var plane_hit: Dictionary = _intersect_work_plane(cam, ray_origin, ray_dir, ref_pt)
	var raw_ok: Variant = plane_hit.get("hit", false)
	if not (raw_ok is bool and raw_ok):
		return {"hit": false, "point": Vector3.ZERO, "snapped_pipe": false}
	var raw_pt: Variant = plane_hit.get("point", Vector3.ZERO)
	var pt: Vector3 = raw_pt if raw_pt is Vector3 else Vector3.ZERO
	var raw_snap_y: Variant = plane_hit.get("snap_y", false)
	var snap_y: bool = raw_snap_y if raw_snap_y is bool else false

	if snap_grid:
		pt = MolotokGridMath.snap_vector3(pt, _grid_step, snap_y)
		if not snap_y:
			pt.y = ref_pt.y
	return {"hit": true, "point": pt, "snapped_pipe": false}


## Intersects cursor ray with the horizontal or ortho work plane anchored at [param ref_pt].
func _intersect_work_plane(
	cam: Camera3D,
	ray_origin: Vector3,
	ray_dir: Vector3,
	ref_pt: Vector3,
) -> Dictionary:
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var cam_n: Vector3 = -cam.global_transform.basis.z.normalized()
		var ortho_hit: Dictionary = MolotokGridMath.intersect_plane(
			ray_origin, ray_dir, cam_n, cam_n.dot(ref_pt)
		)
		ortho_hit["snap_y"] = true
		return ortho_hit
	if absf(Vector3.UP.dot(ray_dir)) >= 0.02:
		var horiz_hit: Dictionary = MolotokGridMath.intersect_plane(
			ray_origin, ray_dir, Vector3.UP, ref_pt.y
		)
		horiz_hit["snap_y"] = false
		return horiz_hit
	var fallback_n: Vector3 = -cam.global_transform.basis.z.normalized()
	var fallback_hit: Dictionary = MolotokGridMath.intersect_plane(
		ray_origin, ray_dir, fallback_n, fallback_n.dot(ref_pt)
	)
	fallback_hit["snap_y"] = true
	return fallback_hit


## Raycasts scene [MolotokPipe] meshes and returns the closest centerline snap point.
func _snap_to_pipe_centerline(
	ray_origin: Vector3,
	ray_dir: Vector3,
	edited_root: Node,
	exclude_pipe: MolotokPipe,
) -> Dictionary:
	var pipes: Array[MolotokPipe] = []
	_collect_pipes(edited_root, pipes)

	var best_dist_sq: float = INF
	var best_pipe: MolotokPipe = null
	var best_hit_local: Vector3 = Vector3.ZERO

	for pipe: MolotokPipe in pipes:
		if not is_instance_valid(pipe) or pipe == _preview_pipe or pipe == exclude_pipe:
			continue
		var tri_mesh: TriangleMesh = pipe.get_mesh_triangle_mesh()
		if not is_instance_valid(tri_mesh):
			continue
		var inv_xf: Transform3D = pipe.global_transform.affine_inverse()
		var local_origin: Vector3 = inv_xf * ray_origin
		var local_dir: Vector3 = (inv_xf.basis * ray_dir).normalized()
		var hit: Dictionary = tri_mesh.intersect_ray(local_origin, local_dir)
		if hit.is_empty():
			continue
		var raw_pos: Variant = hit.get("position", Vector3.ZERO)
		if not (raw_pos is Vector3):
			continue
		var local_pt: Vector3 = raw_pos if raw_pos is Vector3 else Vector3.ZERO
		var world_pt: Vector3 = pipe.global_transform * local_pt
		var dist_sq: float = ray_origin.distance_squared_to(world_pt)
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best_pipe = pipe
			best_hit_local = local_pt

	if not is_instance_valid(best_pipe):
		return {"hit": false, "point": Vector3.ZERO, "snapped_pipe": false}

	var cl: PackedVector3Array = best_pipe.get_centerline()
	if cl.size() < 2:
		cl = best_pipe.points
	if cl.is_empty():
		return {"hit": false, "point": Vector3.ZERO, "snapped_pipe": false}

	var closest_local: Vector3 = _closest_point_on_polyline(best_hit_local, cl)
	var closest_world: Vector3 = best_pipe.global_transform * closest_local
	return {"hit": true, "point": closest_world, "snapped_pipe": true}


## Finds the nearest point on polyline [param polyline] to [param query].
func _closest_point_on_polyline(query: Vector3, polyline: PackedVector3Array) -> Vector3:
	if polyline.size() == 1:
		return polyline[0]
	var best_pt: Vector3 = polyline[0]
	var best_dist_sq: float = INF
	for idx: int in range(polyline.size() - 1):
		var cand: Vector3 = Geometry3D.get_closest_point_to_segment(
			query, polyline[idx], polyline[idx + 1]
		)
		var dist_sq: float = query.distance_squared_to(cand)
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best_pt = cand
	return best_pt


## Recursively collects all [MolotokPipe] nodes beneath [param node].
func _collect_pipes(node: Node, out_pipes: Array[MolotokPipe]) -> void:
	if not is_instance_valid(node):
		return
	if node is MolotokPipe:
		out_pipes.append(node as MolotokPipe)
	for child: Node in node.get_children():
		_collect_pipes(child, out_pipes)


## Spawns or updates the non-owned ghost [MolotokPipe] preview matching the drawn path.
func _sync_preview_pipe(edited_root: Node) -> void:
	if not _drawing or _draw_points.is_empty():
		_free_preview_pipe()
		return

	var preview_world: PackedVector3Array = _draw_points.duplicate()
	if _has_hover:
		var last_pt: Vector3 = preview_world[preview_world.size() - 1]
		if last_pt.distance_to(_hover_point) >= MolotokPipe.MIN_POINT_DIST:
			preview_world.append(_hover_point)

	if preview_world.size() < 2:
		_free_preview_pipe()
		return

	if not is_instance_valid(_preview_pipe) or _preview_pipe.get_parent() != edited_root:
		_free_preview_pipe()
		var ghost: MolotokPipe = MolotokPipe.new()
		ghost.name = &"MolotokPipePreview"
		ghost.collision_enabled = false
		ghost.collision_layer = 0
		ghost.collision_mask = 0
		edited_root.add_child(ghost)
		_preview_pipe = ghost

	var local_pts: PackedVector3Array = PackedVector3Array()
	var origin_local: Vector3 = preview_world[0]
	if edited_root is Node3D:
		var root_inv: Transform3D = (edited_root as Node3D).global_transform.affine_inverse()
		origin_local = root_inv * preview_world[0]
		for wp: Vector3 in preview_world:
			local_pts.append((root_inv * wp) - origin_local)
	else:
		for wp: Vector3 in preview_world:
			local_pts.append(wp - origin_local)

	_preview_pipe.position = origin_local
	_preview_pipe.points = local_pts
	_preview_pipe.rebuild_mesh()


## Frees the temporary ghost [MolotokPipe] preview node.
func _free_preview_pipe() -> void:
	if is_instance_valid(_preview_pipe):
		var parent_node: Node = _preview_pipe.get_parent()
		if is_instance_valid(parent_node):
			parent_node.remove_child(_preview_pipe)
		_preview_pipe.queue_free()
	_preview_pipe = null


## Rebuilds the 3D [ImmediateMesh] polyline and point-marker overlay.
func _redraw_overlay(edited_root: Node) -> void:
	if (not _active and not _extrude_dragging) or not is_instance_valid(edited_root):
		_clear_overlay()
		return

	var has_content: bool = _extrude_dragging or _drawing or _has_hover
	if not has_content:
		_clear_overlay()
		return

	var mesh_inst: MeshInstance3D = _ensure_overlay_node(edited_root)
	var imm: ImmediateMesh = mesh_inst.mesh as ImmediateMesh
	if not is_instance_valid(imm):
		imm = ImmediateMesh.new()
		mesh_inst.mesh = imm
	imm.clear_surfaces()

	var inv_xf: Transform3D = Transform3D.IDENTITY
	if edited_root is Node3D:
		inv_xf = (edited_root as Node3D).global_transform.affine_inverse()

	var has_lines: bool = false
	imm.surface_begin(Mesh.PRIMITIVE_LINES, _get_overlay_material())

	if _extrude_dragging:
		var a_local: Vector3 = inv_xf * _extrude_anchor_world
		var b_local: Vector3 = inv_xf * _extrude_target_world
		_emit_line(imm, a_local, b_local, COLOR_EXTRUDE)
		var end_col: Color = COLOR_SNAP_JUNCTION if _hover_snapped_pipe else COLOR_EXTRUDE
		_emit_cross(imm, b_local, POINT_MARKER_RADIUS, end_col)
		has_lines = true
	else:
		var count: int = _draw_points.size()
		for idx: int in range(count):
			var pt_local: Vector3 = inv_xf * _draw_points[idx]
			_emit_cross(imm, pt_local, POINT_MARKER_RADIUS, COLOR_POLYLINE)
			has_lines = true
			if idx + 1 < count:
				var next_local: Vector3 = inv_xf * _draw_points[idx + 1]
				_emit_line(imm, pt_local, next_local, COLOR_POLYLINE)
		if _has_hover:
			var hover_local: Vector3 = inv_xf * _hover_point
			var hover_col: Color = COLOR_SNAP_JUNCTION if _hover_snapped_pipe else COLOR_PREVIEW_SEG
			_emit_cross(imm, hover_local, POINT_MARKER_RADIUS, hover_col)
			has_lines = true
			if _drawing and count > 0:
				var tail_local: Vector3 = inv_xf * _draw_points[count - 1]
				_emit_line(imm, tail_local, hover_local, COLOR_PREVIEW_SEG)

	if has_lines:
		imm.surface_end()
	else:
		imm.clear_surfaces()


## Emits one colored line segment into [param imm].
func _emit_line(imm: ImmediateMesh, a: Vector3, b: Vector3, color: Color) -> void:
	imm.surface_set_color(color)
	imm.surface_add_vertex(a)
	imm.surface_set_color(color)
	imm.surface_add_vertex(b)


## Emits a 3-axis cross marker of radius [param radius] centered at [param center].
func _emit_cross(imm: ImmediateMesh, center: Vector3, radius: float, color: Color) -> void:
	_emit_line(imm, center - Vector3(radius, 0.0, 0.0), center + Vector3(radius, 0.0, 0.0), color)
	_emit_line(imm, center - Vector3(0.0, radius, 0.0), center + Vector3(0.0, radius, 0.0), color)
	_emit_line(imm, center - Vector3(0.0, 0.0, radius), center + Vector3(0.0, 0.0, radius), color)


## Ensures the temporary 3D overlay [MeshInstance3D] exists under [param edited_root].
func _ensure_overlay_node(edited_root: Node) -> MeshInstance3D:
	if is_instance_valid(_overlay_mesh_inst):
		if _overlay_mesh_inst.get_parent() == edited_root:
			return _overlay_mesh_inst
		_clear_overlay()
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.name = &"MolotokPipeOverlay"
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inst.mesh = ImmediateMesh.new()
	edited_root.add_child(inst)
	_overlay_mesh_inst = inst
	return inst


## Frees the temporary 3D overlay [MeshInstance3D].
func _clear_overlay() -> void:
	if is_instance_valid(_overlay_mesh_inst):
		var parent_node: Node = _overlay_mesh_inst.get_parent()
		if is_instance_valid(parent_node):
			parent_node.remove_child(_overlay_mesh_inst)
		_overlay_mesh_inst.queue_free()
	_overlay_mesh_inst = null


## Returns or creates the unshaded vertex-colored overlay line material.
func _get_overlay_material() -> StandardMaterial3D:
	if is_instance_valid(_overlay_mat):
		return _overlay_mat
	_overlay_mat = StandardMaterial3D.new()
	_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay_mat.vertex_color_use_as_albedo = true
	_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return _overlay_mat
