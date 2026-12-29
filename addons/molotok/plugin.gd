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
var _export_plugin: MolotokExportPlugin = null
var _placer: MolotokPlacer = null
var _brush_tool: MolotokBrushTool = null
var _pipe_tool: MolotokPipeTool = null
var _shortcuts: MolotokShortcuts = null
var _viewport_ctrl: MolotokViewportController = null
var _shortcuts_dialog: AcceptDialog = null
var _last_perspective_camera: Camera3D = null
var _pending_export_nodes: Array[Node3D] = []
var _pending_replace_selection: bool = false
var _grid_step: float = MolotokGridMath.DEFAULT_GRID_STEP
var _work_plane: Transform3D = Transform3D.IDENTITY
var _sync_snap_enabled: bool = true
var _thicken_delete_backfaces: bool = false
var _isolation_stack: IsolationStack = IsolationStack.new()
var _show_tool_faces: bool = true
var _had_live_dimension_readout: bool = false
var _last_live_dimension_summary: String = ""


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

	_export_plugin = MolotokExportPlugin.new()
	add_export_plugin(_export_plugin)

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
	_dock.reset_work_plane_requested.connect(_on_reset_work_plane_requested)
	_dock.cancel_work_plane_pick_requested.connect(_on_cancel_work_plane_pick_requested)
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
	_dock.face_uv_changed.connect(_on_face_uv_changed)
	_dock.uv_shift_requested.connect(_on_uv_shift_requested)
	_dock.uv_rotate_step_requested.connect(_on_uv_rotate_step_requested)
	_dock.fit_uv_requested.connect(_on_fit_uv_requested)
	_dock.peel_uv_requested.connect(_on_peel_uv_requested)
	_dock.save_prefab_requested.connect(_on_save_prefab_requested)
	_dock.save_prefab_confirmed.connect(_on_save_prefab_confirmed)
	_dock.save_prefab_overwrite_confirmed.connect(_on_save_prefab_overwrite_confirmed)
	_dock.save_prefab_overwrite_canceled.connect(_on_save_prefab_overwrite_canceled)
	_dock.shortcuts_dialog_requested.connect(_on_shortcuts_dialog_requested)
	_dock.play_from_camera_requested.connect(_on_play_from_camera_requested)
	_dock.replace_selected_requested.connect(_on_replace_selected_requested)
	_dock.select_similar_requested.connect(_execute_select_similar)
	_dock.selection_set_create_requested.connect(_on_selection_set_create_requested)
	_dock.selection_set_rename_requested.connect(_on_selection_set_rename_requested)
	_dock.selection_set_delete_requested.connect(_on_selection_set_delete_requested)
	_dock.selection_set_select_members_requested.connect(_on_selection_set_select_members_requested)
	_dock.selection_set_add_selected_requested.connect(_on_selection_set_add_selected_requested)
	_dock.selection_set_remove_selected_requested.connect(
		_on_selection_set_remove_selected_requested
	)
	_dock.selection_set_flag_toggled.connect(_on_selection_set_flag_toggled)

	_tool_rail.tool_selected.connect(_on_tool_rail_selected)
	_tool_rail.pick_work_plane_requested.connect(_on_pick_work_plane_requested)
	_tool_rail.convert_to_brush_requested.connect(_on_convert_to_brush_requested)

	_brush_tool.mode_changed.connect(_on_brush_tool_mode_changed)
	_brush_tool.active_material_changed.connect(_on_brush_tool_active_material_changed)
	_brush_tool.active_face_uv_changed.connect(_on_brush_tool_active_face_uv_changed)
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

	var undo_redo: EditorUndoRedoManager = get_undo_redo()
	if (
		is_instance_valid(undo_redo)
		and not undo_redo.history_changed.is_connected(_on_undo_redo_history_changed)
	):
		undo_redo.history_changed.connect(_on_undo_redo_history_changed)

	set_input_event_forwarding_always_enabled()
	set_force_draw_over_forwarding_enabled()
	_apply_grid_step(_grid_step)
	_apply_work_plane(_work_plane, false)
	_refresh_selection_sets_ui(EditorInterface.get_edited_scene_root())


## Cleans up gizmo plugin, tool rail, placer, brush overlays, 4-viewports, and dock.
func _exit_tree() -> void:
	unhide_all_isolated()
	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)

	var undo_redo: EditorUndoRedoManager = get_undo_redo()
	if (
		is_instance_valid(undo_redo)
		and undo_redo.history_changed.is_connected(_on_undo_redo_history_changed)
	):
		undo_redo.history_changed.disconnect(_on_undo_redo_history_changed)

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

	if is_instance_valid(_export_plugin):
		remove_export_plugin(_export_plugin)
		_export_plugin = null

	if is_instance_valid(_gizmo_plugin):
		remove_node_3d_gizmo_plugin(_gizmo_plugin)
		_gizmo_plugin = null

	_last_perspective_camera = null
	_pending_export_nodes.clear()
	_pending_replace_selection = false
	_shortcuts = null


## Leaves inspector object handling untouched; 3D input comes from always-on forwarding.
func _handles(_object: Object) -> bool:
	return false


## Routes 3D viewport input through ViewportController, shortcuts, Placer, and BrushTool.
func _forward_3d_gui_input(viewport_camera: Camera3D, event: InputEvent) -> int:
	if (
		is_instance_valid(viewport_camera)
		and viewport_camera.projection == Camera3D.PROJECTION_PERSPECTIVE
	):
		_last_perspective_camera = viewport_camera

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
				_sync_live_dimension_ui()
				return EditorPlugin.AFTER_GUI_INPUT_STOP

	if event is InputEventKey and is_instance_valid(_shortcuts):
		var key_event: InputEventKey = event as InputEventKey
		var shortcut_result: int = _handle_shortcut_key(key_event, viewport_camera)
		if shortcut_result != EditorPlugin.AFTER_GUI_INPUT_PASS:
			_sync_live_dimension_ui()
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
		var brush_res: int = _brush_tool.handle_3d_input(
			viewport_camera, event, edited_root, selection, undo_redo
		)
		_sync_live_dimension_ui()
		return brush_res

	if is_instance_valid(_pipe_tool):
		var pipe_ext_res: int = _pipe_tool.handle_3d_input(
			viewport_camera, event, edited_root, selection, undo_redo
		)
		if pipe_ext_res != EditorPlugin.AFTER_GUI_INPUT_PASS:
			return pipe_ext_res

	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Draws live metric dimension badges over each 3D viewport during active brush drags.
func _forward_3d_force_draw_over_viewport(viewport_control: Control) -> void:
	if not is_instance_valid(viewport_control) or not is_instance_valid(_brush_tool):
		return
	if not _brush_tool.is_any_drag_active():
		return
	if viewport_control.size.x <= 1.0 or viewport_control.size.y <= 1.0:
		return

	var readout: Dictionary = _brush_tool.get_live_dimension_readout()
	var raw_active: Variant = readout.get("active", false)
	if not (raw_active is bool and raw_active):
		return
	var raw_labels: Variant = readout.get("labels", [])
	if not (raw_labels is Array):
		return
	var labels_arr: Array = raw_labels as Array
	if labels_arr.is_empty():
		return

	var camera: Camera3D = _resolve_camera_for_viewport_control(viewport_control)
	if not is_instance_valid(camera):
		return

	var font: Font = viewport_control.get_theme_default_font()
	if not is_instance_valid(font):
		return
	var font_size: int = maxi(viewport_control.get_theme_default_font_size() - 2, 11)
	var vp_scale: Vector2 = _get_camera_unproject_scale(camera, viewport_control.size)
	var pad_x: float = 8.0
	var pad_y: float = 4.0

	for item: Variant in labels_arr:
		if not (item is Dictionary):
			continue
		var entry: Dictionary = item as Dictionary
		var label_text: String = str(entry.get("text", ""))
		var raw_world: Variant = entry.get("world_pos", null)
		if label_text.is_empty() or not (raw_world is Vector3):
			continue
		var world_pos: Vector3 = raw_world as Vector3
		if camera.is_position_behind(world_pos):
			continue

		var screen_pos: Vector2 = camera.unproject_position(world_pos) * vp_scale
		var text_size: Vector2 = font.get_string_size(
			label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size
		)
		var pill_rect: Rect2 = compute_clamped_pill_rect(
			screen_pos, text_size, viewport_control.size, pad_x, pad_y, 4.0
		)
		viewport_control.draw_rect(pill_rect, MolotokOrthoGridOverlay.COLOR_HUD_BG, true)
		viewport_control.draw_rect(pill_rect, MolotokOrthoGridOverlay.COLOR_HUD_BORDER, false, 1.0)
		var baseline_y: float = pill_rect.position.y + pad_y + font.get_ascent(font_size)
		var text_pos: Vector2 = Vector2(pill_rect.position.x + pad_x, baseline_y)
		(
			viewport_control
			. draw_string(
				font,
				text_pos,
				label_text,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1.0,
				font_size,
				MolotokOrthoGridOverlay.COLOR_HUD_TEXT,
			)
		)


## Computes a pill Rect2 centered on [param anchor] and clamped inside [param viewport_size].
static func compute_clamped_pill_rect(
	anchor: Vector2,
	text_size: Vector2,
	viewport_size: Vector2,
	pad_x: float = 8.0,
	pad_y: float = 4.0,
	margin: float = 4.0,
) -> Rect2:
	var pill_w: float = text_size.x + pad_x * 2.0
	var pill_h: float = text_size.y + pad_y * 2.0
	var max_x: float = maxf(margin, viewport_size.x - pill_w - margin)
	var max_y: float = maxf(margin, viewport_size.y - pill_h - margin)
	var pill_x: float = clampf(anchor.x - pill_w * 0.5, margin, max_x)
	var pill_y: float = clampf(anchor.y - pill_h * 0.5, margin, max_y)
	return Rect2(pill_x, pill_y, pill_w, pill_h)


## Resolves the [Camera3D] corresponding to [param viewport_control] across editor viewports 0..3.
func _resolve_camera_for_viewport_control(viewport_control: Control) -> Camera3D:
	var target_editor_vp: Node = _find_node_3d_editor_viewport_ancestor(viewport_control)
	for vp_idx: int in range(4):
		var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
		if not is_instance_valid(vp):
			continue
		if is_instance_valid(target_editor_vp):
			if _find_node_3d_editor_viewport_ancestor(vp) == target_editor_vp:
				return vp.get_camera_3d()
		elif vp.get_parent() == viewport_control or viewport_control.is_ancestor_of(vp):
			return vp.get_camera_3d()
	return null


## Walks ancestors of [param node] to find its owning Node3DEditorViewport.
func _find_node_3d_editor_viewport_ancestor(node: Node) -> Node:
	var curr: Node = node
	while is_instance_valid(curr):
		if curr.get_class() == "Node3DEditorViewport":
			return curr
		if curr.get_class() == "Node3DEditor":
			return null
		curr = curr.get_parent()
	return null


## Returns ratio converting [param camera]'s SubViewport coordinates to [param control_size].
func _get_camera_unproject_scale(camera: Camera3D, control_size: Vector2) -> Vector2:
	var vp: Viewport = camera.get_viewport()
	if not is_instance_valid(vp):
		return Vector2.ONE
	var vp_size: Vector2 = vp.get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return Vector2.ONE
	return Vector2(control_size.x / vp_size.x, control_size.y / vp_size.y)


## Syncs dock status text, ortho HUD overlays, and 2D viewport badges with active drag state.
func _sync_live_dimension_ui() -> void:
	var active: bool = false
	var summary: String = ""
	if is_instance_valid(_brush_tool) and _brush_tool.is_any_drag_active():
		var readout: Dictionary = _brush_tool.get_live_dimension_readout()
		var raw_active: Variant = readout.get("active", false)
		if raw_active is bool and raw_active:
			summary = str(readout.get("summary", ""))
			active = not summary.is_empty()

	if active:
		_had_live_dimension_readout = true
		if summary != _last_live_dimension_summary:
			_last_live_dimension_summary = summary
			if is_instance_valid(_dock):
				_dock.set_status_message(summary)
			_sync_ortho_overlay_dimensions(summary)
		update_overlays()
		return

	if _had_live_dimension_readout:
		_had_live_dimension_readout = false
		_last_live_dimension_summary = ""
		if is_instance_valid(_dock):
			_dock.set_status_message("")
		_sync_ortho_overlay_dimensions("")
		update_overlays()


## Pushes active drag summary and brush tool reference to all mounted ortho grid overlays.
func _sync_ortho_overlay_dimensions(summary: String) -> void:
	if not is_instance_valid(_viewport_ctrl):
		return
	for overlay: MolotokOrthoGridOverlay in _viewport_ctrl._overlays:
		if is_instance_valid(overlay):
			overlay.set_brush_tool(_brush_tool)
			overlay.set_live_dimension_summary(summary)


## Returns true when any Molotok tool, pipe tool, placer, or brush selection is active.
static func is_context_active(
	brush_tool: MolotokBrushTool,
	pipe_tool: MolotokPipeTool,
	placer: MolotokPlacer,
	selected_brush: Node,
) -> bool:
	if is_instance_valid(brush_tool):
		if brush_tool.is_active() or brush_tool.get_mode() != int(MolotokBrushTool.ToolMode.NONE):
			return true
	if is_instance_valid(pipe_tool) and (pipe_tool.is_active() or pipe_tool.is_drag_active()):
		return true
	if is_instance_valid(placer) and placer.is_armed():
		return true
	return is_instance_valid(selected_brush)


## Resolves which Molotok shortcut action applies to [param key_event] under active-context gating.
## Returns &"cancel", &"toggle_molotok_mode", a matched action, or &"" for AFTER_GUI_INPUT_PASS.
static func resolve_shortcut_action(
	shortcuts: MolotokShortcuts,
	key_event: InputEventKey,
	brush_tool: MolotokBrushTool,
	pipe_tool: MolotokPipeTool,
	placer: MolotokPlacer,
	selected_brush: Node,
) -> StringName:
	if not is_instance_valid(shortcuts) or not is_instance_valid(key_event):
		return &""
	if key_event.pressed and not key_event.echo and key_event.keycode == KEY_ESCAPE:
		var has_active_tool: bool = (
			(is_instance_valid(placer) and placer.is_armed())
			or (
				is_instance_valid(pipe_tool)
				and (pipe_tool.is_active() or pipe_tool.is_drag_active())
			)
			or (
				is_instance_valid(brush_tool)
				and (
					brush_tool.is_active()
					or brush_tool.get_mode() != int(MolotokBrushTool.ToolMode.NONE)
				)
			)
		)
		return &"cancel" if has_active_tool else &""
	if shortcuts.matches_event(&"toggle_molotok_mode", key_event):
		return &"toggle_molotok_mode"
	if shortcuts.matches_event(&"select_similar", key_event):
		return &"select_similar"
	if not is_context_active(brush_tool, pipe_tool, placer, selected_brush):
		return &""
	for action: StringName in MolotokShortcuts.ACTION_ORDER:
		if action == &"toggle_molotok_mode" or action == &"select_similar":
			continue
		if shortcuts.matches_event(action, key_event):
			return action
	return &""


## Evaluates configurable Molotok keyboard shortcuts and executes matching actions.
func _handle_shortcut_key(key_event: InputEventKey, viewport_camera: Camera3D = null) -> int:
	var action: StringName = resolve_shortcut_action(
		_shortcuts,
		key_event,
		_brush_tool,
		_pipe_tool,
		_placer,
		_resolve_selected_brush_node(),
	)
	if action == &"":
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if action == &"cancel":
		if (
			is_instance_valid(_brush_tool)
			and _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE)
		):
			_brush_tool.cancel_pick_work_plane()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if is_instance_valid(_pipe_tool) and _pipe_tool.is_drag_active():
			_pipe_tool.cancel()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		_on_placement_cancelled()
		_set_brush_mode(int(MolotokBrushTool.ToolMode.NONE))
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if action == &"toggle_molotok_mode":
		var is_mode_active: bool = (
			(is_instance_valid(_placer) and _placer.is_armed())
			or (is_instance_valid(_pipe_tool) and _pipe_tool.is_active())
			or (
				is_instance_valid(_brush_tool)
				and (
					_brush_tool.is_active()
					or _brush_tool.get_mode() != int(MolotokBrushTool.ToolMode.NONE)
				)
			)
		)
		if is_mode_active:
			_on_placement_cancelled()
			_set_brush_mode(int(MolotokBrushTool.ToolMode.NONE))
		else:
			_set_brush_mode(int(MolotokBrushTool.ToolMode.SELECT))
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if action == &"grid_smaller":
		_apply_grid_step(MolotokGridMath.step_grid_preset(_grid_step, -1))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"grid_larger":
		_apply_grid_step(MolotokGridMath.step_grid_preset(_grid_step, 1))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_select":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.SELECT))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_vertex":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.VERTEX))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_edge":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.EDGE))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_face":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_cut":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.CUT))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_clip":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.CLIP))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_arc":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.ARC))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_wall":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.WALL))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"tool_pipe":
		_toggle_brush_mode_shortcut(int(MolotokBrushTool.ToolMode.PIPE))
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"delete_element":
		if is_instance_valid(_brush_tool) and _brush_tool.is_active():
			if _brush_tool.delete_selected_face_or_cut(get_undo_redo()):
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"dissolve_edge":
		if is_instance_valid(_brush_tool) and _brush_tool.is_active():
			if (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.EDGE)
				or not _brush_tool.get_selected_edges().is_empty()
			):
				_on_dissolve_edge_requested()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"detach_faces":
		if (
			is_instance_valid(_brush_tool)
			and (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL)
				or not _brush_tool.get_selected_faces().is_empty()
			)
		):
			_on_detach_faces_requested()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"merge_brushes":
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
	if action == &"connect_or_loop_cut":
		if (
			is_instance_valid(_brush_tool)
			and (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.VERTEX)
				or _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.EDGE)
			)
		):
			_on_connect_or_loop_cut_requested()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"bridge_edges":
		if (
			is_instance_valid(_brush_tool)
			and (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.EDGE)
				or _brush_tool.get_selected_edges().size() >= 2
			)
		):
			_on_bridge_edges_requested()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"select_edge_ring":
		if (
			is_instance_valid(_brush_tool)
			and (
				_brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.EDGE)
				or _brush_tool.get_mode() == int(MolotokBrushTool.ToolMode.ARC)
			)
			and _brush_tool.select_edge_ring()
		):
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"invert_selection":
		if is_instance_valid(_brush_tool) and _brush_tool.is_active():
			if _brush_tool.invert_selection():
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"object_to_faces":
		if is_instance_valid(_brush_tool) and _brush_tool.select_object_to_faces():
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"grow_selection":
		if is_instance_valid(_brush_tool) and _brush_tool.is_active():
			if _brush_tool.grow_selection():
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"shrink_selection":
		if is_instance_valid(_brush_tool) and _brush_tool.is_active():
			if _brush_tool.shrink_selection():
				return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"select_similar":
		_execute_select_similar()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"flip_normals":
		if _execute_flip_normals(false):
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if action == &"quick_thicken":
		if _execute_quick_thicken(false):
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if action == &"repeat_last_action":
		_execute_repeat_last_action()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"apply_material":
		if _execute_apply_material(false):
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if action == &"toggle_texture_lock":
		_toggle_texture_lock()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"save_prefab":
		_on_save_prefab_requested()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"isolate_selected":
		_execute_isolate_selected()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"hide_selected":
		_execute_hide_selected()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"unhide_all":
		_execute_unhide_all()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if (
		action == &"nudge_left"
		or action == &"nudge_right"
		or action == &"nudge_up"
		or action == &"nudge_down"
	):
		var nudge_dir: Vector2 = (
			Vector2(-1.0, 0.0)
			if action == &"nudge_left"
			else (
				Vector2(1.0, 0.0)
				if action == &"nudge_right"
				else (Vector2(0.0, 1.0) if action == &"nudge_up" else Vector2(0.0, -1.0))
			)
		)
		return _execute_grid_nudge(nudge_dir, viewport_camera)
	if action == &"viewport_maximize":
		_execute_viewport_maximize()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if (
		action == &"view_top"
		or action == &"view_front"
		or action == &"view_right"
		or action == &"view_perspective"
	):
		var view_label: String = (
			"Top"
			if action == &"view_top"
			else (
				"Front"
				if action == &"view_front"
				else ("Right" if action == &"view_right" else "Perspective")
			)
		)
		_execute_cardinal_view(view_label, viewport_camera)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"toggle_game_view":
		_execute_toggle_game_view()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"toggle_wireframe_overlay":
		_execute_toggle_wireframe_overlay(viewport_camera)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"drop_to_floor":
		_on_drop_to_floor_requested()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"pick_work_plane":
		_begin_work_plane_pick()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if action == &"reset_work_plane":
		_reset_work_plane()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if _shortcuts.matches_event(&"play_from_camera", key_event):
		_on_play_from_camera_requested()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Hides all Node3D nodes under [param scene_root] except [param selected_nodes], ancestors, and
## descendants, recording original visibility flags for non-destructive restoration.
func isolate_nodes(scene_root: Node, selected_nodes: Array[Node]) -> int:
	return _isolation_stack.isolate_nodes(scene_root, selected_nodes)


## Hides each valid Node3D in [param selected_nodes], recording its original visibility flag.
func hide_nodes(selected_nodes: Array[Node]) -> int:
	return _isolation_stack.hide_nodes(selected_nodes)


## Restores original visibility for all valid nodes tracked in the isolation stack, then clears it.
## Respects effective Selection Set visibility when [param scene_root] is valid.
func unhide_all_isolated(scene_root: Node = null) -> int:
	var effective_root: Node = (
		scene_root if is_instance_valid(scene_root) else EditorInterface.get_edited_scene_root()
	)
	return _isolation_stack.unhide_all(effective_root)


## Returns the number of Node3D instance IDs currently tracked by the isolation stack.
func get_isolated_hidden_count() -> int:
	return _isolation_stack.get_hidden_count()


## Isolates the current EditorSelection within the edited scene and updates dock status.
func _execute_isolate_selected() -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return
	var selected: Array[Node] = selection.get_selected_nodes()
	if selected.is_empty():
		if is_instance_valid(_dock):
			_dock.set_status_message("Select at least one node to isolate")
		return
	var hidden_count: int = isolate_nodes(edited_root, selected)
	if is_instance_valid(_dock):
		_dock.set_status_message("Isolated selection (%d hidden)" % hidden_count)


## Hides the currently selected Node3D nodes in the editor and updates dock status.
func _execute_hide_selected() -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return
	var selected: Array[Node] = selection.get_selected_nodes()
	var hidden_count: int = hide_nodes(selected)
	if is_instance_valid(_dock):
		if hidden_count > 0:
			_dock.set_status_message("Hid %d node(s)" % hidden_count)
		else:
			_dock.set_status_message("Select a visible Node3D to hide")


## Restores all nodes hidden by Isolate/Hide hotkeys and updates dock status.
func _execute_unhide_all() -> void:
	var restored_count: int = unhide_all_isolated()
	if is_instance_valid(_dock):
		if restored_count > 0:
			_dock.set_status_message("Unhid %d node(s)" % restored_count)
		else:
			_dock.set_status_message("No isolated hidden nodes to restore")


## Selects all visible, unlocked Node3D nodes similar to the current selection.
func _execute_select_similar() -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return
	var selected: Array[Node] = selection.get_selected_nodes()
	if selected.is_empty():
		if is_instance_valid(_dock):
			_dock.set_status_message("Select at least one Node3D to run Select Similar")
		return
	var matches: Array[Node3D] = MolotokSelectionSets.find_similar_nodes(edited_root, selected)
	if matches.is_empty():
		if is_instance_valid(_dock):
			_dock.set_status_message("No similar visible, unlocked nodes found")
		return
	selection.clear()
	for node_3d: Node3D in matches:
		selection.add_node(node_3d)
	if is_instance_valid(_dock):
		_dock.set_status_message("Selected %d similar node(s)" % matches.size())


## Refreshes the dock's Selection Sets tab from [param scene_root] metadata.
func _refresh_selection_sets_ui(scene_root: Node = null) -> void:
	if not is_instance_valid(_dock):
		return
	var target_root: Node = (
		scene_root if is_instance_valid(scene_root) else EditorInterface.get_edited_scene_root()
	)
	if not is_instance_valid(target_root):
		_dock.set_selection_sets_ui([], {})
		return
	var sets_data: Array[Dictionary] = MolotokSelectionSets.get_sets(target_root)
	var counts: Dictionary = MolotokSelectionSets.get_set_member_counts(target_root)
	_dock.set_selection_sets_ui(sets_data, counts)


func _on_undo_redo_history_changed() -> void:
	_refresh_selection_sets_ui(EditorInterface.get_edited_scene_root())


func _on_selection_set_create_requested(set_name: String) -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	var selection: EditorSelection = EditorInterface.get_selection()
	var selected: Array[Node] = (
		selection.get_selected_nodes() if is_instance_valid(selection) else []
	)
	var new_id: String = MolotokSelectionSets.create_set(
		edited_root, set_name, selected, get_undo_redo()
	)
	if not new_id.is_empty():
		_refresh_selection_sets_ui(edited_root)
		if is_instance_valid(_dock):
			_dock.set_active_selection_set_id(new_id)
			var created: Dictionary = MolotokSelectionSets.get_set_by_id(edited_root, new_id)
			var count: int = MolotokSelectionSets.get_set_members(edited_root, new_id).size()
			_dock.set_status_message(
				"Created Selection Set '%s' (%d node(s))" % [str(created.get("name", "")), count]
			)


func _on_selection_set_rename_requested(set_id: String, new_name: String) -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	if MolotokSelectionSets.rename_set(edited_root, set_id, new_name, get_undo_redo()):
		_refresh_selection_sets_ui(edited_root)
		if is_instance_valid(_dock):
			_dock.set_status_message("Renamed Selection Set to '%s'" % new_name.strip_edges())


func _on_selection_set_delete_requested(set_id: String) -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	var existing: Dictionary = MolotokSelectionSets.get_set_by_id(edited_root, set_id)
	if MolotokSelectionSets.delete_set(edited_root, set_id, get_undo_redo()):
		_refresh_selection_sets_ui(edited_root)
		if is_instance_valid(_dock):
			_dock.set_status_message(
				"Deleted Selection Set '%s'" % str(existing.get("name", set_id))
			)


func _on_selection_set_select_members_requested(set_id: String) -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return
	var members: Array[Node3D] = MolotokSelectionSets.get_set_members(edited_root, set_id)
	selection.clear()
	for member: Node3D in members:
		selection.add_node(member)
	if is_instance_valid(_dock):
		var set_dict: Dictionary = MolotokSelectionSets.get_set_by_id(edited_root, set_id)
		_dock.set_status_message(
			"Selected %d member(s) of '%s'" % [members.size(), str(set_dict.get("name", set_id))]
		)


func _on_selection_set_add_selected_requested(set_id: String) -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return
	var added: int = MolotokSelectionSets.add_nodes_to_set(
		edited_root, set_id, selection.get_selected_nodes(), get_undo_redo()
	)
	_refresh_selection_sets_ui(edited_root)
	if is_instance_valid(_dock):
		if added > 0:
			_dock.set_status_message("Added %d node(s) to Selection Set" % added)
		else:
			_dock.set_status_message("Select one or more Node3D nodes not already in the set")


func _on_selection_set_remove_selected_requested(set_id: String) -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return
	var removed: int = MolotokSelectionSets.remove_nodes_from_set(
		edited_root, set_id, selection.get_selected_nodes(), get_undo_redo()
	)
	_refresh_selection_sets_ui(edited_root)
	if is_instance_valid(_dock):
		if removed > 0:
			_dock.set_status_message("Removed %d node(s) from Selection Set" % removed)
		else:
			_dock.set_status_message("No selected nodes belong to this Selection Set")


func _on_selection_set_flag_toggled(set_id: String, flag_name: String, enabled: bool) -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root):
		return
	if MolotokSelectionSets.set_flag(edited_root, set_id, flag_name, enabled, get_undo_redo()):
		_refresh_selection_sets_ui(edited_root)


## Nudges selected top-level Node3D nodes by one grid step along camera-snapped world axes.
func _execute_grid_nudge(screen_dir: Vector2, viewport_camera: Camera3D) -> int:
	var has_active_drag: bool = (
		(is_instance_valid(_brush_tool) and _brush_tool.is_any_drag_active())
		or (is_instance_valid(_pipe_tool) and _pipe_tool.is_drag_active())
	)
	if has_active_drag or not is_instance_valid(viewport_camera):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var selection: EditorSelection = EditorInterface.get_selection()
	if not is_instance_valid(selection):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	var selected: Array[Node] = selection.get_selected_nodes()
	var selected_3d_ids: Dictionary[int, bool] = {}
	for node: Node in selected:
		if is_instance_valid(node) and node is Node3D:
			selected_3d_ids[node.get_instance_id()] = true
	if selected_3d_ids.is_empty():
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var nudge_targets: Array[Node3D] = []
	for node: Node in selected:
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var has_selected_ancestor: bool = false
		var anc: Node = node.get_parent()
		while is_instance_valid(anc):
			if selected_3d_ids.has(anc.get_instance_id()):
				has_selected_ancestor = true
				break
			anc = anc.get_parent()
		if not has_selected_ancestor:
			nudge_targets.append(node as Node3D)
	if nudge_targets.is_empty():
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var delta: Vector3 = MolotokGridMath.compute_camera_nudge_vector(
		screen_dir, viewport_camera.global_transform.basis, _grid_step
	)
	if delta.length_squared() < 1e-8:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var undo_redo: EditorUndoRedoManager = get_undo_redo()
	if is_instance_valid(undo_redo):
		undo_redo.create_action("Molotok Grid Nudge")
		for target: Node3D in nudge_targets:
			var old_pos: Vector3 = target.global_position
			var new_pos: Vector3 = old_pos + delta
			undo_redo.add_do_property(target, &"global_position", new_pos)
			undo_redo.add_undo_property(target, &"global_position", old_pos)
		undo_redo.commit_action()
	else:
		for target: Node3D in nudge_targets:
			target.global_position += delta

	if is_instance_valid(_dock):
		_dock.set_status_message(
			"Nudged %d node(s) by %sm" % [nudge_targets.size(), String.num(_grid_step, 2)]
		)
	return EditorPlugin.AFTER_GUI_INPUT_STOP


## Toggles between 4-view and single maximized viewport and syncs dock UI.
func _execute_viewport_maximize() -> void:
	if not is_instance_valid(_viewport_ctrl):
		return
	var ok: bool = _viewport_ctrl.toggle_maximize_active_viewport()
	var four_view_now: bool = _viewport_ctrl.is_four_view_active()
	if is_instance_valid(_dock):
		_dock.set_four_view_checked(four_view_now)
		if ok:
			_dock.set_status_message(
				"4-Viewport Layout" if four_view_now else "Maximized Single Viewport"
			)


## Switches the active 3D viewport to a cardinal or perspective view and updates dock status.
func _execute_cardinal_view(view_label: String, viewport_camera: Camera3D) -> void:
	if not is_instance_valid(_viewport_ctrl):
		return
	var ok: bool = _viewport_ctrl.set_viewport_cardinal_view(view_label, viewport_camera)
	if ok and is_instance_valid(_dock):
		_dock.set_status_message("Viewport: %s" % view_label)


## Toggles clean Game View mode and updates dock status.
func _execute_toggle_game_view() -> void:
	if not is_instance_valid(_viewport_ctrl):
		return
	var enabled: bool = _viewport_ctrl.toggle_game_view()
	if is_instance_valid(_dock):
		_dock.set_status_message("Game View: ON" if enabled else "Game View: OFF")


## Toggles wireframe overlay on the active 3D viewport and updates dock status.
func _execute_toggle_wireframe_overlay(viewport_camera: Camera3D) -> void:
	if not is_instance_valid(_viewport_ctrl):
		return
	var enabled: bool = _viewport_ctrl.toggle_wireframe_overlay(viewport_camera)
	if is_instance_valid(_dock):
		_dock.set_status_message("Wireframe Overlay: ON" if enabled else "Wireframe Overlay: OFF")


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
	_sync_live_dimension_ui()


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
	if is_instance_valid(_dock):
		_dock.set_work_plane_ui(work_plane)
		if announce:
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


## Resolves the target [MolotokBrush] from EditorSelection or BrushTool.
func _resolve_selected_brush_node() -> Node:
	if Engine.is_editor_hint():
		var selection: EditorSelection = EditorInterface.get_selection()
		if is_instance_valid(selection):
			var selected: Array[Node] = selection.get_selected_nodes()
			for node: Node in selected:
				if node is MolotokBrush:
					return node
	if is_instance_valid(_brush_tool):
		return _brush_tool.get_selected_poly_brush()
	return null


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
			(
				"Drop-to-floor normal alignment: ON"
				if enabled
				else "Drop-to-floor normal alignment: OFF"
			)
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
	if mode == int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE):
		_begin_work_plane_pick()
		return
	_set_brush_mode(mode)


func _on_pick_work_plane_requested() -> void:
	_begin_work_plane_pick()


func _on_reset_work_plane_requested() -> void:
	_reset_work_plane()


func _on_cancel_work_plane_pick_requested() -> void:
	if is_instance_valid(_brush_tool):
		_brush_tool.cancel_pick_work_plane()


func _on_brush_tool_mode_changed(mode: int) -> void:
	if is_instance_valid(_pipe_tool):
		_pipe_tool.set_active(mode == int(MolotokBrushTool.ToolMode.PIPE))
	if is_instance_valid(_dock):
		_dock.set_brush_mode_ui(mode)
		if is_instance_valid(_brush_tool) and mode == int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL):
			var uv_data: Dictionary = _brush_tool.get_active_face_uv()
			(
				_dock
				. set_face_uv_ui(
					uv_data.get("uv_scale", Vector2.ONE) as Vector2,
					uv_data.get("uv_offset", Vector2.ZERO) as Vector2,
					rad_to_deg(float(uv_data.get("uv_rotation", 0.0))),
				)
			)
	if is_instance_valid(_tool_rail):
		_tool_rail.set_active_mode(mode)
	_sync_live_dimension_ui()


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
	var ok: bool = _brush_tool.halve_selected_vertical(
		get_undo_redo(), EditorInterface.get_selection()
	)
	if not ok and is_instance_valid(_dock):
		_dock.set_status_message("Select a brush to halve vertically")


func _on_halve_horizontal_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.halve_selected_horizontal(
		get_undo_redo(), EditorInterface.get_selection()
	)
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


func _on_face_uv_changed(uv_scale: Vector2, uv_offset: Vector2, uv_rotation_deg: float) -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.set_selected_faces_uv(
		uv_scale, uv_offset, uv_rotation_deg, get_undo_redo()
	)
	if not ok and is_instance_valid(_dock):
		_dock.set_status_message("Select a MolotokBrush face to edit UVs")


func _on_uv_shift_requested(direction: Vector2) -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.shift_selected_faces_uv(direction, get_undo_redo())
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message("Shifted face UVs by %sm" % String.num(_grid_step, 2))
		else:
			_dock.set_status_message("Select a MolotokBrush face to shift UVs")


func _on_uv_rotate_step_requested(delta_deg: float) -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.rotate_selected_faces_uv(delta_deg, get_undo_redo())
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message("Rotated face UVs by %s°" % String.num(delta_deg, 0))
		else:
			_dock.set_status_message("Select a MolotokBrush face to rotate UVs")


func _on_fit_uv_requested() -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.fit_selected_faces_uv(get_undo_redo())
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message("Fitted UVs to selected face(s)")
		else:
			_dock.set_status_message("Select a MolotokBrush face to fit UVs")


func _on_peel_uv_requested(along_u: bool) -> void:
	if not is_instance_valid(_brush_tool):
		return
	var ok: bool = _brush_tool.peel_selected_faces_uv(along_u, get_undo_redo())
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message(
				"Peeled connected face UVs along %s" % ("U" if along_u else "V")
			)
		else:
			_dock.set_status_message("Select 2+ connected faces to UV Peel")


func _on_brush_tool_active_face_uv_changed(
	uv_scale: Vector2, uv_offset: Vector2, uv_rotation_deg: float, _has_selection: bool
) -> void:
	if is_instance_valid(_dock):
		_dock.set_face_uv_ui(uv_scale, uv_offset, uv_rotation_deg)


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


## Replays the last recorded brush action unless a drag is active, reporting status to the dock.
func _execute_repeat_last_action() -> bool:
	if not is_instance_valid(_brush_tool) or _brush_tool.is_any_drag_active():
		return false
	if not _brush_tool.has_last_action():
		if is_instance_valid(_dock):
			_dock.set_status_message("No previous Molotok action to repeat")
		return false
	var action_label: String = _brush_tool.get_last_action_label()
	var ok: bool = (
		_brush_tool
		. repeat_last_action(
			EditorInterface.get_edited_scene_root(),
			EditorInterface.get_selection(),
			get_undo_redo(),
		)
	)
	if is_instance_valid(_dock):
		if ok:
			_dock.set_status_message("Repeated: %s" % action_label)
		else:
			_dock.set_status_message("Cannot repeat %s on current selection" % action_label)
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


## Resolves the active perspective 3D editor camera, ignoring orthogonal 4-view cameras.
func _resolve_playtest_camera() -> Camera3D:
	if (
		is_instance_valid(_last_perspective_camera)
		and _last_perspective_camera.projection == Camera3D.PROJECTION_PERSPECTIVE
	):
		return _last_perspective_camera
	for vp_idx: int in range(4):
		var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
		if is_instance_valid(vp):
			var cam: Camera3D = vp.get_camera_3d()
			if is_instance_valid(cam) and cam.projection == Camera3D.PROJECTION_PERSPECTIVE:
				return cam
	return null


## Writes a transient spawn request for the 3D perspective camera and plays the current scene.
func _on_play_from_camera_requested() -> void:
	var edited_root: Node = EditorInterface.get_edited_scene_root()
	if not is_instance_valid(edited_root) or edited_root.scene_file_path.strip_edges().is_empty():
		if is_instance_valid(_dock):
			_dock.set_status_message("Save the scene before using Play from Camera")
		return
	var cam: Camera3D = _resolve_playtest_camera()
	if not is_instance_valid(cam):
		if is_instance_valid(_dock):
			_dock.set_status_message("No perspective 3D camera available")
		return
	var spawn_pos: Vector3 = cam.global_position
	var euler: Vector3 = cam.global_transform.basis.orthonormalized().get_euler(EULER_ORDER_YXZ)
	var spawn_yaw: float = euler.y
	var spawn_pitch: float = clampf(euler.x, deg_to_rad(-89.0), deg_to_rad(89.0))
	var wrote: bool = MolotokPlaytestRequest.write(
		edited_root.scene_file_path, spawn_pos, spawn_yaw, spawn_pitch
	)
	if not wrote:
		if is_instance_valid(_dock):
			_dock.set_status_message("Failed to write playtest spawn request")
		return
	if is_instance_valid(_dock):
		_dock.set_status_message("Playing from camera...")
	EditorInterface.play_current_scene()


func _on_shortcuts_changed() -> void:
	if not is_instance_valid(_shortcuts):
		return
	_shortcuts.save_to_config()
	if is_instance_valid(_dock):
		_dock.update_shortcut_tooltips(_shortcuts)
	if is_instance_valid(_tool_rail):
		_tool_rail.update_shortcut_tooltips(_shortcuts)


func _on_scene_changed(scene_root: Node) -> void:
	unhide_all_isolated()
	MolotokBrush.apply_tool_faces_visibility_to_tree(scene_root, _show_tool_faces)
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
	_sync_live_dimension_ui()
	MolotokBrush.apply_tool_faces_visibility_to_tree(scene_root, _show_tool_faces)
	MolotokSelectionSets.sync_scene_set_states(scene_root)
	_refresh_selection_sets_ui(scene_root)


class IsolationStack:
	extends RefCounted
	## Non-destructive editor-only visibility stack for Isolate (Ctrl+H), Hide (H), and Unhide (U).

	var _hidden_visibility_by_id: Dictionary[int, bool] = {}
	var _scene_root: Node = null

	## Hides all Node3D nodes under [param scene_root] except [param selected_nodes], ancestors,
	## and descendants, recording original visibility flags for restoration.
	func isolate_nodes(scene_root: Node, selected_nodes: Array[Node]) -> int:
		if not is_instance_valid(scene_root) or selected_nodes.is_empty():
			return 0
		_scene_root = scene_root
		var keep_visible_ids: Dictionary[int, bool] = {}
		var has_valid_selected: bool = false
		for sel: Node in selected_nodes:
			if not is_instance_valid(sel):
				continue
			if sel != scene_root and not scene_root.is_ancestor_of(sel):
				continue
			has_valid_selected = true
			var curr: Node = sel
			while is_instance_valid(curr):
				keep_visible_ids[curr.get_instance_id()] = true
				if curr == scene_root:
					break
				curr = curr.get_parent()
			_mark_descendants_keep_visible(sel, keep_visible_ids)
		if not has_valid_selected:
			return 0

		var hidden_count: int = 0
		var queue: Array[Node] = []
		for child: Node in scene_root.get_children():
			queue.append(child)
		while not queue.is_empty():
			var node: Node = queue.pop_front()
			if not is_instance_valid(node):
				continue
			var node_id: int = node.get_instance_id()
			if keep_visible_ids.has(node_id):
				for child: Node in node.get_children():
					queue.append(child)
				continue
			if node is Node3D:
				var node_3d: Node3D = node as Node3D
				if not _hidden_visibility_by_id.has(node_id):
					_hidden_visibility_by_id[node_id] = node_3d.visible
				if node_3d.visible:
					node_3d.visible = false
					hidden_count += 1
				continue
			for child: Node in node.get_children():
				queue.append(child)
		return hidden_count

	## Hides each valid Node3D in [param selected_nodes], recording its original visibility flag.
	func hide_nodes(selected_nodes: Array[Node]) -> int:
		var hidden_count: int = 0
		for node: Node in selected_nodes:
			if not is_instance_valid(node) or not (node is Node3D):
				continue
			var node_3d: Node3D = node as Node3D
			var node_id: int = node_3d.get_instance_id()
			if not _hidden_visibility_by_id.has(node_id):
				_hidden_visibility_by_id[node_id] = node_3d.visible
			if node_3d.visible:
				node_3d.visible = false
				hidden_count += 1
		return hidden_count

	## Restores original visibility for all valid tracked nodes, then clears the stack.
	## Nodes belonging to Selection Sets in [param scene_root] are restored to their effective
	## Selection Set visibility so hidden sets remain hidden.
	func unhide_all(scene_root: Node = null) -> int:
		var effective_root: Node = scene_root if is_instance_valid(scene_root) else _scene_root
		var restored_count: int = 0
		for node_id: int in _hidden_visibility_by_id.keys():
			var obj: Object = instance_from_id(node_id)
			if is_instance_valid(obj) and obj is Node3D:
				var node_3d: Node3D = obj as Node3D
				if (
					is_instance_valid(effective_root)
					and MolotokSelectionSets.has_any_set_membership(effective_root, node_3d)
				):
					node_3d.visible = MolotokSelectionSets.compute_effective_visibility(
						effective_root, node_3d
					)
				else:
					node_3d.visible = _hidden_visibility_by_id[node_id]
				restored_count += 1
		_hidden_visibility_by_id.clear()
		_scene_root = null
		return restored_count

	## Returns the number of Node3D instance IDs currently tracked by the isolation stack.
	func get_hidden_count() -> int:
		return _hidden_visibility_by_id.size()

	## Marks [param root] and all of its descendants in [param keep_visible_ids].
	func _mark_descendants_keep_visible(
		root: Node, keep_visible_ids: Dictionary[int, bool]
	) -> void:
		var stack: Array[Node] = [root]
		while not stack.is_empty():
			var curr: Node = stack.pop_back()
			if not is_instance_valid(curr):
				continue
			keep_visible_ids[curr.get_instance_id()] = true
			for child: Node in curr.get_children():
				stack.append(child)
