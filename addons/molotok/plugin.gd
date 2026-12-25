@tool
extends EditorPlugin
## Main EditorPlugin entry point for Molotok prefab browser, brush tools, rail, and 4-viewports.

## Title displayed on the Godot bottom panel tab.
const PANEL_TITLE: String = "Molotok"

## Directory where custom exported Molotok brush prefabs are saved.
const CUSTOM_PREFAB_DIR: String = "res://prefabs/custom"

var _dock: MolotokDock = null
var _dock_container: EditorDock = null
var _tool_rail: MolotokToolRail = null
var _gizmo_plugin: MolotokBrushGizmoPlugin = null
var _pipe_gizmo_plugin: MolotokPipeGizmoPlugin = null
var _placer: MolotokPlacer = null
var _brush_tool: MolotokBrushTool = null
var _pipe_tool: MolotokPipeTool = null
var _shortcuts: MolotokShortcuts = null
var _viewport_ctrl: MolotokViewportController = null
var _shortcuts_dialog: AcceptDialog = null
var _pending_export_nodes: Array[Node3D] = []
var _pending_replace_selection: bool = false
var _grid_step: float = MolotokGridMath.DEFAULT_GRID_STEP
var _work_plane: Transform3D = Transform3D.IDENTITY
var _sync_snap_enabled: bool = true
var _thicken_delete_backfaces: bool = false
var _show_tool_faces: bool = true


## Initializes dock, left icon rail, gizmo plugin, shortcuts, brush tool, and 3D input.
func _enter_tree() -> void:
	MolotokCatalog.ensure_project_settings()
	_shortcuts = MolotokShortcuts.new()
	_shortcuts.load_from_config()

	_gizmo_plugin = MolotokBrushGizmoPlugin.new()
	add_node_3d_gizmo_plugin(_gizmo_plugin)

	_pipe_gizmo_plugin = MolotokPipeGizmoPlugin.new()
	_pipe_gizmo_plugin.set_undo_redo(get_undo_redo())
	add_node_3d_gizmo_plugin(_pipe_gizmo_plugin)

	_dock = MolotokDock.new()
	_dock_container = EditorDock.new()
	_dock_container.title = PANEL_TITLE
	_dock_container.default_slot = EditorDock.DOCK_SLOT_BOTTOM
	_dock_container.available_layouts = (
		EditorDock.DOCK_LAYOUT_HORIZONTAL | EditorDock.DOCK_LAYOUT_FLOATING
	)
	_dock_container.add_child(_dock)
	add_dock(_dock_container)

	_tool_rail = MolotokToolRail.new()
	add_control_to_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_SIDE_LEFT, _tool_rail)

	_placer = MolotokPlacer.new()
	_placer.single_shot = true
	_brush_tool = MolotokBrushTool.new()
	_pipe_tool = MolotokPipeTool.new()
	_viewport_ctrl = MolotokViewportController.new()

	_dock.prefab_drag_started.connect(_on_prefab_drag_started)
	_dock.grid_step_changed.connect(_on_grid_step_changed)
	_dock.sync_snap_toggled.connect(_on_sync_snap_toggled)
	_dock.align_normal_toggled.connect(_on_align_normal_toggled)
	_dock.drop_to_floor_requested.connect(_on_drop_to_floor_requested)
	_dock.hammer_four_view_toggled.connect(_on_hammer_four_view_toggled)
	_dock.reset_ortho_requested.connect(_on_reset_ortho_requested)
	_dock.ortho_shading_changed.connect(_on_ortho_shading_changed)
	_dock.clip_keep_mode_changed.connect(_on_clip_keep_mode_changed)
	_dock.halve_vertical_requested.connect(_on_halve_vertical_requested)
	_dock.halve_horizontal_requested.connect(_on_halve_horizontal_requested)
	_dock.apply_arch_requested.connect(_on_apply_arch_requested)
	_dock.subdivide_edge_requested.connect(_on_subdivide_edge_requested)
	_dock.dissolve_edge_requested.connect(_on_dissolve_edge_requested)
	_dock.connect_or_loop_cut_requested.connect(_on_connect_or_loop_cut_requested)
	_dock.bridge_edges_requested.connect(_on_bridge_edges_requested)
	_dock.delete_face_requested.connect(_on_delete_face_requested)
	_dock.detach_faces_requested.connect(_on_detach_faces_requested)
	_dock.merge_brushes_requested.connect(_on_merge_brushes_requested)
	_dock.flip_normals_requested.connect(_on_flip_normals_requested)
	_dock.quick_thicken_requested.connect(_on_quick_thicken_requested)
	_dock.thicken_delete_backfaces_toggled.connect(_on_thicken_delete_backfaces_toggled)
	_dock.active_material_changed.connect(_on_active_material_changed)
	_dock.texture_lock_toggled.connect(_on_texture_lock_toggled)
	_dock.show_tool_faces_toggled.connect(_on_show_tool_faces_toggled)
	_dock.apply_material_requested.connect(_on_apply_material_requested)
	_dock.tool_material_preset_requested.connect(_on_tool_material_preset_requested)
	_dock.align_uv_requested.connect(_on_align_uv_requested)
	_dock.save_prefab_requested.connect(_on_save_prefab_requested)
	_dock.save_prefab_confirmed.connect(_on_save_prefab_confirmed)
	_dock.save_prefab_overwrite_confirmed.connect(_on_save_prefab_overwrite_confirmed)
	_dock.save_prefab_overwrite_canceled.connect(_on_save_prefab_overwrite_canceled)
	_dock.shortcuts_dialog_requested.connect(_on_shortcuts_dialog_requested)
	_dock.replace_selected_requested.connect(_on_replace_selected_requested)

	_tool_rail.tool_selected.connect(_on_tool_rail_selected)
	_tool_rail.convert_to_brush_requested.connect(_on_convert_to_brush_requested)

	_brush_tool.mode_changed.connect(_on_brush_tool_mode_changed)
	_brush_tool.active_material_changed.connect(_on_brush_tool_active_material_changed)
	_brush_tool.work_plane_picked.connect(_on_work_plane_picked)
	_brush_tool.work_plane_pick_cancelled.connect(_on_work_plane_pick_cancelled)
	_pipe_tool.deactivated.connect(_on_pipe_tool_deactivated)

	_dock.set_active_material_ui(_brush_tool.get_active_material())
	_dock.set_texture_lock_ui(_brush_tool.is_texture_lock_enabled())
	MolotokBrush.set_editor_tool_faces_visible(_show_tool_faces)
	_dock.set_show_tool_faces_ui(_show_tool_faces)
	_dock.update_shortcut_tooltips(_shortcuts)
	_tool_rail.update_shortcut_tooltips(_shortcuts)

	var editor_sel: EditorSelection = EditorInterface.get_selection()
	if is_instance_valid(editor_sel):
		if not editor_sel.selection_changed.is_connected(_on_editor_selection_changed):
			editor_sel.selection_changed.connect(_on_editor_selection_changed)
		_on_editor_selection_changed()

	if not scene_changed.is_connected(_on_scene_changed):
		scene_changed.connect(_on_scene_changed)

	set_input_event_forwarding_always_enabled()
	_apply_grid_step(_grid_step)
	_apply_work_plane(_work_plane, false)


## Cleans up gizmo plugin, tool rail, placer, brush overlays, 4-viewports, and dock.
func _exit_tree() -> void:
	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)

	var editor_sel: EditorSelection = EditorInterface.get_selection()
	if is_instance_valid(editor_sel):
		if editor_sel.selection_changed.is_connected(_on_editor_selection_changed):
			editor_sel.selection_changed.disconnect(_on_editor_selection_changed)

	if is_instance_valid(_shortcuts_dialog):
		_shortcuts_dialog.queue_free()
		_shortcuts_dialog = null

	if is_instance_valid(_pipe_tool):
		_pipe_tool.cleanup()
		_pipe_tool = null

	if is_instance_valid(_brush_tool):
		_brush_tool.cleanup()
		_brush_tool = null

	if is_instance_valid(_placer):
		_placer.cancel()
		_placer = null

	if is_instance_valid(_viewport_ctrl):
		_viewport_ctrl.cleanup()
		_viewport_ctrl = null

	if is_instance_valid(_tool_rail):
		remove_control_from_container(EditorPlugin.CONTAINER_SPATIAL_EDITOR_SIDE_LEFT, _tool_rail)
		_tool_rail.queue_free()
		_tool_rail = null

	if is_instance_valid(_dock_container):
		remove_dock(_dock_container)
		_dock_container.queue_free()
		_dock_container = null
	elif is_instance_valid(_dock):
		_dock.queue_free()
	_dock = null

	if is_instance_valid(_pipe_gizmo_plugin):
		remove_node_3d_gizmo_plugin(_pipe_gizmo_plugin)
		_pipe_gizmo_plugin = null

	if is_instance_valid(_gizmo_plugin):
		remove_node_3d_gizmo_plugin(_gizmo_plugin)
		_gizmo_plugin = null

	_pending_export_nodes.clear()
	_pending_replace_selection = false
	_shortcuts = null


## Leaves inspector object handling untouched; 3D input comes from always-on forwarding.
func _handles(_object: Object) -> bool:
	return false


## Routes 3D viewport input through ViewportController, shortcuts, Placer, and BrushTool.
func _forward_3d_gui_input(viewport_camera: Camera3D, event: InputEvent) -> int:
	if is_instance_valid(_viewport_ctrl):
		var has_active_drag: bool = (
			(is_instance_valid(_brush_tool) and _brush_tool.is_any_drag_active())
			or (is_instance_valid(_pipe_tool) and _pipe_tool.is_drag_active())
		)
		var vp_res: int = _viewport_ctrl.handle_3d_gui_input(
			viewport_camera, event, has_active_drag
		)
		if vp_res != EditorPlugin.AFTER_GUI_INPUT_PASS:
			return vp_res
		if _viewport_ctrl.consume_short_rmb_click():
			if is_instance_valid(_placer) and _placer.is_armed():
				_on_placement_cancelled()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			if (
				is_instance_valid(_pipe_tool)
				and (_pipe_tool.is_active() or _pipe_tool.is_drag_active())
			):
				_pipe_tool.cancel()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			if is_instance_valid(_brush_tool) and _brush_tool.is_active():
				_brush_tool.cancel()
				return EditorPlugin.AFTER_GUI_INPUT_STOP

	if event is InputEventKey and is_instance_valid(_shortcuts):
		var key_event: InputEventKey = event as InputEventKey
		var shortcut_result: int = _handle_shortcut_key(key_event)
		if shortcut_result != EditorPlugin.AFTER_GUI_INPUT_PASS:
			return shortcut_result

	var edited_root: Node = EditorInterface.get_edited_scene_root()
	var selection: EditorSelection = EditorInterface.get_selection()
	var undo_redo: EditorUndoRedoManager = get_undo_redo()

	if is_instance_valid(_placer) and _placer.is_armed():
		var placer_res: int = _placer.handle_3d_input(
			viewport_camera, event, edited_root, selection, undo_redo
		)
		return placer_res

	if is_instance_valid(_pipe_tool) and (_pipe_tool.is_active() or _pipe_tool.is_drag_active()):
		return _pipe_tool.handle_3d_input(viewport_camera, event, edited_root, selection, undo_redo)

	if is_instance_valid(_brush_tool) and _brush_tool.is_active():
		return _brush_tool.handle_3d_input(
			viewport_camera, event, edited_root, selection, undo_redo
		)

	if is_instance_valid(_pipe_tool):
		var pipe_ext_res: int = _pipe_tool.handle_3d_input(
			viewport_camera, event, edited_root, selection, undo_redo
		)
		if pipe_ext_res != EditorPlugin.AFTER_GUI_INPUT_PASS:
			return pipe_ext_res

	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Evaluates configurable Molotok keyboard shortcuts and executes matching actions.
func _handle_shortcut_key(key_event: InputEventKey) -> int:
	if key_event.pressed and not key_event.echo and key_event.keycode == KEY_ESCAPE:
		if (
			is_instance_valid(_brush_tool)
			and _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE)
		):
			_brush_tool.cancel_pick_work_plane()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if is_instance_valid(_pipe_tool) and _pipe_tool.is_drag_active():
			_pipe_tool.cancel()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		var had_active: bool = (
			(is_instance_valid(_placer) and _placer.is_armed())
			or (is_instance_valid(_pipe_tool) and _pipe_tool.is_active())
			or (is_instance_valid(_brush_tool) and _brush_tool.is_active())
		)
		if had_active:
			_on_placement_cancelled()
			_set_brush_mode(int(MolotokBrushTool.ToolMode.NONE))
			return EditorPlugin.AFTER_GUI_INPUT_STOP

	if _shortcuts.matches_event(&"grid_smaller", key_event):
		_apply_grid_step(MolotokGridMath.step_grid_preset(_grid_step, -1))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"grid_larger", key_event):
		_apply_grid_step(MolotokGridMath.step_grid_preset(_grid_step, 1))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_select", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.SELECT))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_vertex", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.VERTEX))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_edge", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.EDGE))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_face", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_cut", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.CUT))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_clip", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.CLIP))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_arc", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.ARC))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_wall", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.WALL))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"tool_pipe", key_event):
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.PIPE))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"delete_element", key_event):
		if is_instance_valid(_brush_tool) and _brush_tool.is_active():
			if _brush_tool.delete_selected_face_or_cut(get_undo_redo()):
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"dissolve_edge", key_event):
		if is_instance_valid(_brush_tool) and _brush_tool.is_active():
			if (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.EDGE)
				or not _brush_tool.get_selected_edges().is_empty()
			):
				_on_dissolve_edge_requested()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"detach_faces", key_event):
		if (
			is_instance_valid(_brush_tool)
			and (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL)
				or not _brush_tool.get_selected_faces().is_empty()
			)
		):
			_on_detach_faces_requested()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"merge_brushes", key_event):
		if (
			is_instance_valid(_brush_tool)
			and (
				_brush_tool.get_selected_poly_brushes().size() >= 2
				or _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.SELECT)
				or _brush_tool.is_active()
			)
		):
			_on_merge_brushes_requested()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"connect_or_loop_cut", key_event):
		if (
			is_instance_valid(_brush_tool)
			and (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.VERTEX)
				or _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.EDGE)
			)
		):
			_on_connect_or_loop_cut_requested()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"bridge_edges", key_event):
		if (
			is_instance_valid(_brush_tool)
			and (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.EDGE)
				or _brush_tool.get_selected_edges().size() >= 2
			)
		):
			_on_bridge_edges_requested()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"flip_normals", key_event):
		if _execute_flip_normals(false):
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if _shortcuts.matches_event(&"quick_thicken", key_event):
		if _execute_quick_thicken(false):
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if _shortcuts.matches_event(&"apply_material", key_event):
		if _execute_apply_material(false):
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if _shortcuts.matches_event(&"toggle_texture_lock", key_event):
		_toggle_texture_lock()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"save_prefab", key_event):
		_on_save_prefab_requested()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"drop_to_floor", key_event):
		_on_drop_to_floor_requested()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"pick_work_plane", key_event):
		_begin_work_plane_pick()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"reset_work_plane", key_event):
		_reset_work_plane()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Toggles or switches to [param mode] when invoked from a keyboard shortcut.
func _toggle_brush_mode_shortcut(mode: int) -> void:
	if is_instance_valid(_brush_tool) and _brush_tool.get_mode() == mode:
		_set_brush_mode(int(MolotokBrushTool.ToolMode.NONE))
	else:
		_set_brush_mode(mode)


## Switches active brush tool mode while keeping placer mutually exclusive.
func _set_brush_mode(mode: int) -> void:
	if mode != int(MolotokBrushTool.ToolMode.NONE):
		if is_instance_valid(_placer) and _placer.is_armed():
			_placer.cancel()
		if is_instance_valid(_viewport_ctrl):
			_viewport_ctrl.refresh_overlays()
	if is_instance_valid(_brush_tool):
		_brush_tool.set_mode(mode)
	if is_instance_valid(_pipe_tool):
		_pipe_tool.set_active(mode == int(MolotokBrushTool.ToolMode.PIPE))
	if is_instance_valid(_dock):
		_dock.set_brush_mode_ui(mode)
	if is_instance_valid(_tool_rail):
		_tool_rail.set_active_mode(mode)


## Synchronizes grid step across dock UI, placer, brush tool, viewport overlay, and Godot snap.
func _apply_grid_step(step: float) -> void:
	_grid_step = step
	if is_instance_valid(_dock):
		_dock.set_grid_step_ui(step)
	if is_instance_valid(_placer):
		_placer.set_grid_step(step)
	if is_instance_valid(_brush_tool):
		_brush_tool.set_grid_step(step)
	if is_instance_valid(_pipe_tool):
		_pipe_tool.set_grid_step(step)
	if is_instance_valid(_pipe_gizmo_plugin):
		_pipe_gizmo_plugin.set_grid_step(step)
	if is_instance_valid(_viewport_ctrl):
		_viewport_ctrl.set_grid_step(step)
		if _sync_snap_enabled:
			_viewport_ctrl.sync_godot_translate_snap(step)


## Synchronizes active work plane across brush tool, placer, pipe tool, 3D gizmo, and dock status.
func _apply_work_plane(work_plane: Transform3D, announce: bool = true) -> void:
	_work_plane = work_plane
	if is_instance_valid(_brush_tool):
		_brush_tool.set_work_plane(work_plane)
		var edited_root: Node = EditorInterface.get_edited_scene_root()
		if is_instance_valid(edited_root):
			_brush_tool.refresh_work_plane_overlay(edited_root)
	if is_instance_valid(_placer):
		_placer.set_work_plane(work_plane)
	if is_instance_valid(_pipe_tool):
		_pipe_tool.set_work_plane(work_plane)
	if announce and is_instance_valid(_dock):
		if MolotokGridMath.is_identity_work_plane(work_plane):
			_dock.set_status_message("Work Plane: World Grid")
		else:
			var n: Vector3 = work_plane.basis.y.normalized()
			_dock.set_status_message(
				"Work Plane aligned (normal %.2f, %.2f, %.2f)" % [n.x, n.y, n.z]
			)


## Starts or toggles interactive face picking for the shifted work plane.
func _begin_work_plane_pick() -> void:
	if not is_instance_valid(_brush_tool):
		return
	if _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE):
		_brush_tool.cancel_pick_work_plane()
		return
	if is_instance_valid(_placer) and _placer.is_armed():
		_placer.cancel()
	_brush_tool.begin_pick_work_plane()
	if is_instance_valid(_dock):
		_dock.set_status_message("Pick Work Plane: Click a face or press Enter (Esc/RMB to cancel)")


## Resets the active work plane back to world axes ([constant Transform3D.IDENTITY]).
func _reset_work_plane() -> void:
	if (
		is_instance_valid(_brush_tool)
		and _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE)
	):
		_brush_tool.cancel_pick_work_plane()
	_apply_work_plane(Transform3D.IDENTITY, true)


func _on_work_plane_picked(work_plane: Transform3D) -> void:
	_apply_work_plane(work_plane, true)


func _on_work_plane_pick_cancelled() -> void:
	if is_instance_valid(_dock):
		_dock.set_status_message("Work Plane pick cancelled")


## Resolves unique top-level [Node3D] targets from EditorSelection or active BrushTool.
func _resolve_selected_export_nodes() -> Array[Node3D]:
	var result: Array[Node3D] = []
	var ghost_root: Node3D = _placer.get_ghost_root() if is_instance_valid(_placer) else null
	var selection: EditorSelection = EditorInterface.get_selection()
	if is_instance_valid(selection):
		var top_level: Array[Node3D] = MolotokPlacer.filter_top_level_nodes(
			selection.get_selected_nodes()
		)
		for node_3d: Node3D in top_level:
			if not is_instance_valid(node_3d):
				continue
			if (
				is_instance_valid(ghost_root)
				and (node_3d == ghost_root or ghost_root.is_ancestor_of(node_3d))
			):
				continue
			result.append(node_3d)
	if result.is_empty() and is_instance_valid(_brush_tool):
		var active_brush: Node = _brush_tool.get_selected_poly_brush()
		if is_instance_valid(active_brush) and active_brush is Node3D:
			result.append(active_brush as Node3D)
	return result


func _on_replace_selected_requested(scene_path: String) -> void:
	if not is_instance_valid(_placer):
		return
	if not MolotokDock.is_replaceable_scene_asset(scene_path):
		if is_instance_valid(_dock):
			_dock.set_status_message(
				"Replace Selected is only available for scene assets (not materials)"
			)
		return
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(edited_root) or not is_instance_valid(selection):
		if is_instance_valid(_dock):
			_dock.set_status_message("No active scene or selection")
		return
	var selected: Array[Node] = selection.get_selected_nodes()
	var res: Dictionary = _placer.replace_nodes_with_scene(
		selected, scene_path, edited_root, selection, get_undo_redo()
	)
	var raw_ok: Variant = res.get("ok", false)
	if is_instance_valid(_dock):
		if raw_ok is bool and raw_ok:
			var count: int = int(res.get("count", 0))
			_dock.set_status_message(
				(
					"Replaced %d node%s with %s"
					% [count, "" if count == 1 else "s", scene_path.get_file()]
				)
			)
		else:
			var raw_err: Variant = res.get("error", "Select one or more 3D nodes to replace")
			var err_msg: String = (
				raw_err if raw_err is String else "Select one or more 3D nodes to replace"
			)
			_dock.set_status_message(err_msg)


func _on_prefab_drag_started(_scene_path: String) -> void:
	_on_placement_cancelled()


func _on_placement_cancelled() -> void:
	if is_instance_valid(_placer):
		_placer.cancel()


func _on_grid_step_changed(step: float) -> void:
	_apply_grid_step(step)


func _on_sync_snap_toggled(enabled: bool) -> void:
	_sync_snap_enabled = enabled
	if enabled and is_instance_valid(_viewport_ctrl):
		_viewport_ctrl.sync_godot_translate_snap(_grid_step)


func _on_align_normal_toggled(enabled: bool) -> void:
	if is_instance_valid(_placer):
		_placer.set_align_to_surface_normal(enabled)
	if is_instance_valid(_dock):
		_dock.set_status_message(
			"Surface-normal alignment: ON" if enabled else "Surface-normal alignment: OFF"
		)


func _on_drop_to_floor_requested() -> void:
	if not is_instance_valid(_placer):
		return
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return
	var selected: Array[Node] = selection.get_selected_nodes()
	var has_node3d: bool = false
	var world: World3D = null
	for node: Node in selected:
		if is_instance_valid(node) and node is Node3D:
			has_node3d = true
			if not is_instance_valid(world):
				var node_3d: Node3D = node as Node3D
				world = node_3d.get_world_3d()
	if not has_node3d:
		if is_instance_valid(_dock):
			_dock.set_status_message("Select one or more 3D nodes to drop to floor")
		return
	if not is_instance_valid(world):
		var edited_root: Node = EditorInterface.get_edited_scene_root()
		if edited_root is Node3D:
			world = (edited_root as Node3D).get_world_3d()
	var dropped: int = _placer.drop_nodes_to_floor(selected, world, get_undo_redo())
	if is_instance_valid(_dock):
		if dropped > 0:
			_dock.set_status_message(
				"Dropped %d node%s to floor" % [dropped, "" if dropped == 1 else "s"]
			)
		else:
			_dock.set_status_message("No floor surface found below selection")


func _on_hammer_four_view_toggled(enabled: bool) -> void:
	if not is_instance_valid(_viewport_ctrl):
		return
	var ok: bool = _viewport_ctrl.set_hammer_four_view(enabled)
	if not ok and is_instance_valid(_dock):
		_dock.set_four_view_checked(_viewport_ctrl.is_four_view_active())


func _on_reset_ortho_requested() -> void:
	if is_instance_valid(_viewport_ctrl):
		_viewport_ctrl.reset_ortho_views()


func _on_ortho_shading_changed(mode: int) -> void:
	if is_instance_valid(_viewport_ctrl):
		_viewport_ctrl.set_ortho_shading_mode(mode)
		_viewport_ctrl.refresh_overlays()


func _on_tool_rail_selected(mode: int) -> void:
	_set_brush_mode(mode)


func _on_brush_tool_mode_changed(mode: int) -> void:
	if is_instance_valid(_pipe_tool):
		_pipe_tool.set_active(mode == int(MolotokBrushTool.ToolMode.PIPE))
	if is_instance_valid(_dock):
		_dock.set_brush_mode_ui(mode)
	if is_instance_valid(_tool_rail):
		_tool_rail.set_active_mode(mode)


func _on_pipe_tool_deactivated() -> void:
	if (
		is_instance_valid(_brush_tool)
		and _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.PIPE)
	):
		_set_brush_mode(int(MolotokBrushTool.ToolMode.NONE))


func _on_editor_selection_changed() -> void:
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return
	var selected: Array[Node] = selection.get_selected_nodes()
	if is_instance_valid(_brush_tool):
		_brush_tool.sync_selection(selected)
	if is_instance_valid(_tool_rail):
		_tool_rail.sync_selection(selected)


func _on_convert_to_brush_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var converted: MolotokBrush = _brush_tool.convert_selected_to_brush(get_undo_redo())
	if is_instance_valid(_dock):
		if is_instance_valid(converted):
			_dock.set_status_message("Converted to MolotokBrush")
		else:
			_dock.set_status_message("Select a Mesh to convert to MolotokBrush")


func _on_clip_keep_mode_changed(keep_mode: int) -> void:
	if is_instance_valid(_brush_tool):
		_brush_tool.set_clip_keep_mode(keep_mode)


func _on_halve_vertical_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.halve_selected_vertical(get_undo_redo())
	if not ok and is_instance_valid(_dock):
		_dock.set_status_message("Select a brush to halve vertically")


func _on_halve_horizontal_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.halve_selected_horizontal(get_undo_redo())
	if not ok and is_instance_valid(_dock):
		_dock.set_status_message("Select a brush to halve horizontally")


func _on_subdivide_edge_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.subdivide_selected_edge(get_undo_redo())
	if not ok and is_instance_valid(_dock):
		_dock.set_status_message("Select an edge on a MolotokBrush")


func _on_delete_face_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.delete_selected_face_or_cut(get_undo_redo())
	if not ok and is_instance_valid(_dock):
		_dock.set_status_message("Select a face or cut to delete")


func _on_dissolve_edge_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var res: Dictionary = _brush_tool.dissolve_selected_edges(get_undo_redo())
	_report_topology_result(res)


func _on_detach_faces_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var res: Dictionary = _brush_tool.detach_selected_faces(
		get_undo_redo(), EditorInterface.get_selection()
	)
	_report_topology_result(res)


func _on_merge_brushes_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var res: Dictionary = _brush_tool.merge_selected_brushes(
		get_undo_redo(), EditorInterface.get_selection()
	)
	_report_topology_result(res)


func _on_connect_or_loop_cut_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var res: Dictionary = _brush_tool.connect_or_loop_cut_selected(get_undo_redo())
	_report_topology_result(res)


func _on_bridge_edges_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var res: Dictionary = _brush_tool.bridge_selected_edges(get_undo_redo())
	_report_topology_result(res)


func _report_topology_result(res: Dictionary) -> void:
	var msg: String = str(res.get("message", ""))
	if not msg.is_empty() and is_instance_valid(_dock):
		_dock.set_status_message(msg)
	if is_instance_valid(_brush_tool):
		var edited_root: Node = EditorInterface.get_edited_scene_root()
		if is_instance_valid(edited_root):
			_brush_tool.sync_selection(EditorInterface.get_selection().get_selected_nodes())


func _on_flip_normals_requested() -> void:
	_execute_flip_normals(true)


func _on_quick_thicken_requested(delete_backfaces: bool) -> void:
	_thicken_delete_backfaces = delete_backfaces
	_execute_quick_thicken(true)


func _on_thicken_delete_backfaces_toggled(enabled: bool) -> void:
	_thicken_delete_backfaces = enabled


func _on_active_material_changed(mat: Material) -> void:
	if is_instance_valid(_brush_tool):
		_brush_tool.set_active_material(mat)


func _on_brush_tool_active_material_changed(mat: Material) -> void:
	if is_instance_valid(_dock):
		_dock.set_active_material_ui(mat)
		var mat_name: String = mat.resource_name if is_instance_valid(mat) else "None"
		if mat_name.is_empty() and is_instance_valid(mat):
			mat_name = mat.resource_path.get_file()
		if mat_name.is_empty():
			mat_name = "Material"
		_dock.set_status_message("Picked material: %s" % mat_name)


func _on_texture_lock_toggled(enabled: bool) -> void:
	if is_instance_valid(_brush_tool):
		_brush_tool.set_texture_lock(enabled)
	if is_instance_valid(_dock):
		_dock.set_status_message("Texture Lock: %s" % ("ON" if enabled else "OFF"))


func _on_show_tool_faces_toggled(enabled: bool) -> void:
	_show_tool_faces = enabled
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	MolotokBrush.apply_tool_faces_visibility_to_tree(edited_root, enabled)
	if is_instance_valid(_dock):
		_dock.set_status_message("Show Tool Faces: %s" % ("ON" if enabled else "OFF"))


func _on_apply_material_requested() -> void:
	_execute_apply_material(true)


func _on_tool_material_preset_requested(mat: Material) -> void:
	if not is_instance_valid(_brush_tool) or not is_instance_valid(mat):
		return
	_brush_tool.set_active_material(mat)
	var applied: bool = _execute_apply_material(false)
	if not applied and is_instance_valid(_dock):
		var mat_name: String = mat.resource_name if not mat.resource_name.is_empty() else "Tool"
		_dock.set_status_message(
			"Active material set to %s (select faces and press Shift+T)" % mat_name
		)


func _on_align_uv_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.align_selected_faces_uv(get_undo_redo())
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message("Aligned selected face UVs to grid")
		else:
			_dock.set_status_message("Select a MolotokBrush face to align UVs")


## Applies the active material to selected faces and updates dock status feedback.
func _execute_apply_material(show_missing_status: bool) -> bool:
	if not is_instance_valid(_brush_tool):
		return false
	var ok: bool = _brush_tool.apply_active_material_to_selected_faces(get_undo_redo())
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message("Applied material to selected face(s)")
		elif show_missing_status:
			_dock.set_status_message("Select a MolotokBrush face to apply material")
	return ok


## Toggles Texture Lock across [_brush_tool] and [_dock].
func _toggle_texture_lock() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var next_state: bool = not _brush_tool.is_texture_lock_enabled()
	_brush_tool.set_texture_lock(next_state)
	if is_instance_valid(_dock):
		_dock.set_texture_lock_ui(next_state)
		_dock.set_status_message("Texture Lock: %s" % ("ON" if next_state else "OFF"))


## Flips normals on the selected brush or face and updates the dock status message.
func _execute_flip_normals(show_missing_status: bool) -> bool:
	if not is_instance_valid(_brush_tool):
		return false
	var ok: bool = _brush_tool.flip_selected_faces(get_undo_redo())
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message("Flipped face normals")
		elif show_missing_status:
			_dock.set_status_message("Select a MolotokBrush or face to flip")
	return ok


## Thickens the selected brush or face by [_grid_step] and updates the dock status message.
func _execute_quick_thicken(show_missing_status: bool) -> bool:
	if not is_instance_valid(_brush_tool):
		return false
	var delete_backfaces: bool = (
		_dock.is_thicken_delete_backfaces_enabled()
		if is_instance_valid(_dock)
		else _thicken_delete_backfaces
	)
	var ok: bool = _brush_tool.thicken_selected_faces(_grid_step, delete_backfaces, get_undo_redo())
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message("Thickened by %sm" % String.num(_grid_step, 2))
		elif show_missing_status:
			_dock.set_status_message("Select a MolotokBrush or face to thicken")
	return ok


func _on_apply_arch_requested(arch_height: float, arch_steps: int) -> void:
	if not is_instance_valid(_brush_tool):
		return
	var applied: bool = _brush_tool.apply_arch_to_selected(arch_height, arch_steps, get_undo_redo())
	if not applied and is_instance_valid(_dock):
		_dock.set_status_message("Select a cut or edge to apply arch")


func _on_save_prefab_requested() -> void:
	var targets: Array[Node3D] = _resolve_selected_export_nodes()
	if targets.is_empty():
		if is_instance_valid(_dock):
			_dock.set_status_message("Select one or more 3D nodes first")
		return
	_pending_export_nodes = targets
	_pending_replace_selection = false
	var default_name: String = "custom_prefab"
	if targets.size() == 1 and not targets[0].name.is_empty():
		default_name = String(targets[0].name).to_snake_case()
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	var can_replace: bool = is_instance_valid(_placer) and is_instance_valid(edited_root)
	if can_replace:
		for node_3d: Node3D in targets:
			if not _placer.is_node_replaceable(node_3d, edited_root):
				can_replace = false
				break
	if is_instance_valid(_dock):
		_dock.open_save_prefab_dialog(default_name, can_replace)


func _on_save_prefab_confirmed(prefab_name: String) -> void:
	var targets: Array[Node3D] = _filter_valid_export_nodes(_pending_export_nodes)
	if targets.is_empty():
		targets = _resolve_selected_export_nodes()
	var replace_selection: bool = (
		_dock.is_save_replace_selection_enabled() if is_instance_valid(_dock) else false
	)
	if targets.is_empty():
		_pending_export_nodes.clear()
		_pending_replace_selection = false
		if is_instance_valid(_dock):
			_dock.set_status_message("No 3D nodes selected")
		return
	var target_path: String = MolotokPrefabExporter.resolve_prefab_path(
		prefab_name, CUSTOM_PREFAB_DIR
	)
	if not target_path.is_empty() and FileAccess.file_exists(target_path):
		if is_instance_valid(_dock):
			_pending_export_nodes = targets
			_pending_replace_selection = replace_selection
			_dock.open_overwrite_prefab_dialog(prefab_name, target_path)
		else:
			_pending_export_nodes.clear()
			_pending_replace_selection = false
		return
	_pending_export_nodes.clear()
	_pending_replace_selection = false
	_save_prefab_nodes(targets, prefab_name, false, replace_selection)


func _on_save_prefab_overwrite_confirmed(prefab_name: String) -> void:
	var targets: Array[Node3D] = _filter_valid_export_nodes(_pending_export_nodes)
	var replace_selection: bool = _pending_replace_selection
	_pending_export_nodes.clear()
	_pending_replace_selection = false
	if targets.is_empty():
		if is_instance_valid(_dock):
			_dock.set_status_message("Selected nodes are no longer valid; overwrite cancelled")
		return
	_save_prefab_nodes(targets, prefab_name, true, replace_selection)


func _on_save_prefab_overwrite_canceled() -> void:
	_pending_export_nodes.clear()
	_pending_replace_selection = false
	if is_instance_valid(_dock):
		_dock.set_status_message("Prefab save cancelled")


func _filter_valid_export_nodes(nodes: Array[Node3D]) -> Array[Node3D]:
	var valid: Array[Node3D] = []
	for node_3d: Node3D in nodes:
		if is_instance_valid(node_3d):
			valid.append(node_3d)
	return valid


func _save_prefab_nodes(
	targets: Array[Node3D],
	prefab_name: String,
	allow_overwrite: bool,
	replace_selection: bool,
) -> void:
	var raw_nodes: Array[Node] = []
	for node_3d: Node3D in targets:
		if is_instance_valid(node_3d):
			raw_nodes.append(node_3d)
	var res: Dictionary = MolotokPrefabExporter.save_nodes_as_prefab(
		raw_nodes, prefab_name, CUSTOM_PREFAB_DIR, allow_overwrite
	)
	var raw_ok: Variant = res.get("ok", false)
	if raw_ok is bool and raw_ok:
		var raw_path: Variant = res.get("path", "")
		var saved_path: String = raw_path if raw_path is String else ""
		var raw_anchor: Variant = res.get("anchor_transform", Transform3D.IDENTITY)
		var anchor_xform: Transform3D = (
			raw_anchor if raw_anchor is Transform3D else Transform3D.IDENTITY
		)
		var fs: EditorFileSystem = EditorInterface.get_resource_filesystem()
		if is_instance_valid(fs):
			fs.scan()
		var status_msg: String = "Saved: %s" % saved_path.get_file()
		if replace_selection and is_instance_valid(_placer):
			var edited_root: Node = EditorInterface.get_edited_scene_root()
			var selection: EditorSelection = EditorInterface.get_selection()
			var rep_res: Dictionary = _placer.replace_selection_with_linked_prefab(
				raw_nodes, saved_path, anchor_xform, edited_root, selection, get_undo_redo()
			)
			var raw_rep_ok: Variant = rep_res.get("ok", false)
			if raw_rep_ok is bool and raw_rep_ok:
				status_msg = "Saved & linked: %s" % saved_path.get_file()
			else:
				var raw_rep_err: Variant = rep_res.get("error", "")
				var rep_err: String = raw_rep_err if raw_rep_err is String else ""
				if not rep_err.is_empty():
					status_msg = "Saved %s (%s)" % [saved_path.get_file(), rep_err]
		if is_instance_valid(_dock):
			_dock.refresh_catalog(false)
			_dock.set_status_message(status_msg)
	else:
		var raw_err: Variant = res.get("error", "Save failed")
		var err_msg: String = raw_err if raw_err is String else "Save failed"
		if is_instance_valid(_dock):
			_dock.set_status_message(err_msg)


func _on_shortcuts_dialog_requested() -> void:
	if not is_instance_valid(_shortcuts):
		return
	if is_instance_valid(_shortcuts_dialog):
		_shortcuts_dialog.queue_free()
		_shortcuts_dialog = null
	_shortcuts_dialog = _shortcuts.build_shortcuts_dialog(_on_shortcuts_changed)
	var base_ctrl: Control = EditorInterface.get_base_control()
	if is_instance_valid(base_ctrl):
		base_ctrl.add_child(_shortcuts_dialog)
	elif is_instance_valid(_dock):
		_dock.add_child(_shortcuts_dialog)
	_shortcuts_dialog.popup_centered()


func _on_shortcuts_changed() -> void:
	if not is_instance_valid(_shortcuts):
		return
	_shortcuts.save_to_config()
	if is_instance_valid(_dock):
		_dock.update_shortcut_tooltips(_shortcuts)
	if is_instance_valid(_tool_rail):
		_tool_rail.update_shortcut_tooltips(_shortcuts)


func _on_scene_changed(scene_root: Node) -> void:
	_pending_export_nodes.clear()
	_pending_replace_selection = false
	_on_placement_cancelled()
	if is_instance_valid(_pipe_tool):
		_pipe_tool.cleanup()
	if is_instance_valid(_brush_tool):
		_brush_tool.cleanup()
	_apply_work_plane(Transform3D.IDENTITY, false)
	if is_instance_valid(_dock):
		_dock.set_brush_mode_ui(int(MolotokBrushTool.ToolMode.NONE))
	if is_instance_valid(_tool_rail):
		_tool_rail.set_active_mode(int(MolotokBrushTool.ToolMode.NONE))
	if is_instance_valid(_viewport_ctrl):
		_viewport_ctrl.refresh_overlays()
	MolotokBrush.apply_tool_faces_visibility_to_tree(scene_root, _show_tool_faces)
