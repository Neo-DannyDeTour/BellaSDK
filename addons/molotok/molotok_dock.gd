@tool
class_name MolotokDock
extends VBoxContainer
## UE5-style prefab browser dock with category/search filters, grid snap, and contextual tools.

## Emitted when the user starts dragging a prefab item from the asset browser.
signal prefab_drag_started(scene_path: String)

## Emitted when the user changes the grid step via preset dropdown or [ / ] buttons.
signal grid_step_changed(step: float)

## Emitted when the user toggles Godot translate snap synchronization.
signal sync_snap_toggled(enabled: bool)

## Emitted when the user clicks Reset Plane in the dock toolbar.
signal reset_work_plane_requested

## Emitted when the user clicks Cancel in the contextual Pick Work Plane bar.
signal cancel_work_plane_pick_requested

## Emitted when the user toggles surface-normal alignment for floor drops.
signal align_normal_toggled(enabled: bool)

## Emitted when the user clicks Drop to Floor in the dock toolbar.
signal drop_to_floor_requested

## Emitted when the user toggles the Hammer 4-viewport layout.
signal hammer_four_view_toggled(enabled: bool)

## Emitted when the user clicks Reset Ortho to re-snap and lock orthogonal views.
signal reset_ortho_requested

## Emitted when the user selects an orthographic viewport shading mode.
signal ortho_shading_changed(mode: int)

## Emitted when the user changes the Clip tool keep mode (0=Both, 1=Front, 2=Back).
signal clip_keep_mode_changed(keep_mode: int)

## Emitted when the user clicks Halve V in the contextual Clip options bar.
signal halve_vertical_requested

## Emitted when the user clicks Halve H in the contextual Clip options bar.
signal halve_horizontal_requested

## Emitted when the user presses Apply Arc with current arch height and step count.
signal apply_arch_requested(arch_height: float, arch_steps: int)

## Emitted when the user clicks Subdivide Edge in the contextual Edge options bar.
signal subdivide_edge_requested

## Emitted when the user clicks Dissolve Edge in the contextual Edge options bar.
signal dissolve_edge_requested

## Emitted when the user clicks Loop Cut or Connect in the contextual Vertex/Edge options bar.
signal connect_or_loop_cut_requested

## Emitted when the user clicks Bridge in the contextual Edge options bar.
signal bridge_edges_requested

## Emitted when the user clicks Delete Face in the contextual Face options bar.
signal delete_face_requested

## Emitted when the user clicks Detach Faces in the contextual Face options bar.
signal detach_faces_requested

## Emitted when the user clicks Merge Brushes in the contextual tool bar.
signal merge_brushes_requested

## Emitted when the user clicks Flip Normals in the contextual Face options bar.
signal flip_normals_requested

## Emitted when the user clicks Quick Thicken in the contextual Face options bar.
signal quick_thicken_requested(delete_backfaces: bool)

## Emitted when the user toggles the Delete Backfaces option for Quick Thicken.
signal thicken_delete_backfaces_toggled(enabled: bool)

## Emitted when the user selects a new active material in the toolbar picker.
signal active_material_changed(material: Material)

## Emitted when the user toggles Texture Lock in the toolbar.
signal texture_lock_toggled(enabled: bool)

## Emitted when the user toggles editor visibility of tool-material face preview meshes.
signal show_tool_faces_toggled(enabled: bool)

## Emitted when the user clicks Apply Material in the contextual Face options bar.
signal apply_material_requested

## Emitted when clicking a built-in tool material preset (Nodraw, Shadow Blocker, Player Clip).
signal tool_material_preset_requested(material: Material)

## Emitted when the user clicks Align UV in the contextual Face options bar.
signal align_uv_requested

## Emitted when the user edits UV Scale, UV Offset, or UV Rotation (degrees) in the Face bar.
signal face_uv_changed(uv_scale: Vector2, uv_offset: Vector2, uv_rotation_deg: float)

## Emitted when the user clicks a grid-stepped UV shift nudge button (-U, +U, -V, +V).
signal uv_shift_requested(direction: Vector2)

## Emitted when the user clicks a UV rotation step button (e.g., +90 degrees).
signal uv_rotate_step_requested(delta_deg: float)

## Emitted when the user clicks Fit UV in the contextual Face options bar.
signal fit_uv_requested

## Emitted when the user clicks Peel U or Peel V in the contextual Face options bar.
signal peel_uv_requested(along_u: bool)

## Emitted when the user clicks Save Prefab in the dock toolbar.
signal save_prefab_requested

## Emitted when the user confirms a prefab name in the Save Prefab dialog.
signal save_prefab_confirmed(prefab_name: String)

## Emitted when the user approves overwriting an existing prefab file.
signal save_prefab_overwrite_confirmed(prefab_name: String)

## Emitted when the user cancels the prefab overwrite confirmation dialog.
signal save_prefab_overwrite_canceled

## Emitted when the user clicks Shortcuts to open the rebind dialog.
signal shortcuts_dialog_requested

## Emitted when the user clicks Play from Camera in the dock toolbar.
signal play_from_camera_requested

## Emitted when the user chooses Replace Selected from a scene asset's context menu.
signal replace_selected_requested(scene_path: String)

## Emitted when the user clicks Select Similar in the dock toolbar.
signal select_similar_requested

## Emitted when the user creates a new Selection Set from the current selection.
signal selection_set_create_requested(set_name: String)

## Emitted when the user renames an existing Selection Set.
signal selection_set_rename_requested(set_id: String, new_name: String)

## Emitted when the user deletes a Selection Set.
signal selection_set_delete_requested(set_id: String)

## Emitted when the user requests selecting all members of a Selection Set.
signal selection_set_select_members_requested(set_id: String)

## Emitted when the user adds the current 3D selection to a Selection Set.
signal selection_set_add_selected_requested(set_id: String)

## Emitted when the user removes the current 3D selection from a Selection Set.
signal selection_set_remove_selected_requested(set_id: String)

## Emitted when the user toggles visible, locked, or exclude_from_export on a Selection Set.
signal selection_set_flag_toggled(set_id: String, flag_name: String, enabled: bool)

## Minimum thumbnail pixel size for the dock slider.
const THUMB_MIN_PX: int = 64

## Maximum thumbnail pixel size for the dock slider.
const THUMB_MAX_PX: int = 160

## Step size in pixels for the thumbnail size slider.
const THUMB_STEP_PX: int = 8

## Default thumbnail pixel size for the prefab browser.
const THUMB_DEFAULT_PX: int = 96

## Extra column width padding around each thumbnail icon.
const COLUMN_WIDTH_PAD: int = 20

## Number of extra rows above and below the visible scroll viewport to pre-queue.
const VISIBLE_OVERSCAN_ROWS: int = 2

## Estimated vertical chrome (text label + margins) added to icon height when estimating row height.
const CELL_LABEL_HEIGHT_PAD: int = 28

## Dimmed foreground text color applied to unavailable or stubbed items when shown.
const UNAVAILABLE_TEXT_COLOR: Color = Color(0.62, 0.62, 0.66, 0.72)

## Dimmed icon modulation applied to unavailable or stubbed items when shown.
const UNAVAILABLE_ICON_MODULATE: Color = Color(0.62, 0.62, 0.66, 0.62)

## File extensions supported by the asset-list Replace Selected context menu action.
const REPLACEABLE_SCENE_EXTENSIONS: PackedStringArray = [
	"tscn",
	"scn",
	"glb",
	"gltf",
	"fbx",
]

## Context menu item ID for replacing selected 3D nodes with the clicked catalog scene asset.
const _CONTEXT_MENU_REPLACE_SELECTED_ID: int = 0

## Subtle tint for the Work Plane badge when aligned to the default World Grid.
const WORK_PLANE_WORLD_MODULATE: Color = Color(0.72, 0.72, 0.72, 1.0)

## Highlight tint for the Work Plane badge when aligned to a shifted/angled face.
const WORK_PLANE_SHIFTED_MODULATE: Color = Color(0.45, 0.85, 1.0, 1.0)

var _toolbar: HFlowContainer = null
var _root_option: OptionButton = null
var _type_option: OptionButton = null
var _category_option: OptionButton = null
var _search_edit: LineEdit = null
var _show_unavailable_check: CheckBox = null
var _grid_dec_btn: Button = null
var _grid_option: OptionButton = null
var _grid_inc_btn: Button = null
var _sync_snap_check: CheckBox = null
var _work_plane_badge: Label = null
var _reset_work_plane_btn: Button = null
var _active_material_picker: EditorResourcePicker = null
var _texture_lock_check: CheckBox = null
var _show_tool_faces_check: CheckBox = null
var _align_normal_check: CheckBox = null
var _drop_to_floor_btn: Button = null
var _select_similar_btn: Button = null
var _thumb_slider: HSlider = null
var _four_view_check: CheckBox = null
var _reset_ortho_btn: Button = null
var _ortho_mode_option: OptionButton = null
var _save_prefab_btn: Button = null
var _play_from_camera_btn: Button = null
var _shortcuts_btn: Button = null
var _refresh_btn: Button = null
var _more_btn: Button = null
var _more_popup: PopupPanel = null
var _thumb_size_label: Label = null
var _status_label: Label = null

var _tool_options_bar: PanelContainer = null
var _clip_opts_box: HBoxContainer = null
var _clip_keep_option: OptionButton = null
var _halve_v_btn: Button = null
var _halve_h_btn: Button = null
var _arc_opts_box: HBoxContainer = null
var _arch_height_spin: SpinBox = null
var _arch_steps_spin: SpinBox = null
var _apply_arc_btn: Button = null
var _vertex_opts_box: HBoxContainer = null
var _connect_verts_btn: Button = null
var _edge_opts_box: HBoxContainer = null
var _subdivide_edge_btn: Button = null
var _dissolve_edge_btn: Button = null
var _loop_cut_btn: Button = null
var _bridge_edges_btn: Button = null
var _face_opts_box: HFlowContainer = null
var _delete_face_btn: Button = null
var _apply_material_btn: Button = null
var _nodraw_preset_btn: Button = null
var _shadow_blocker_preset_btn: Button = null
var _player_clip_preset_btn: Button = null
var _align_uv_btn: Button = null
var _uv_scale_x_spin: SpinBox = null
var _uv_scale_y_spin: SpinBox = null
var _uv_offset_x_spin: SpinBox = null
var _uv_offset_y_spin: SpinBox = null
var _uv_shift_left_btn: Button = null
var _uv_shift_right_btn: Button = null
var _uv_shift_down_btn: Button = null
var _uv_shift_up_btn: Button = null
var _uv_rot_spin: SpinBox = null
var _uv_rot_90_btn: Button = null
var _fit_uv_btn: Button = null
var _peel_uv_u_btn: Button = null
var _peel_uv_v_btn: Button = null
var _detach_faces_btn: Button = null
var _flip_normals_btn: Button = null
var _quick_thicken_btn: Button = null
var _delete_backfaces_check: CheckBox = null
var _merge_opts_box: HBoxContainer = null
var _merge_brushes_btn: Button = null
var _work_plane_opts_box: HBoxContainer = null
var _work_plane_hint_lbl: Label = null
var _cancel_work_plane_btn: Button = null

var _save_dialog: ConfirmationDialog = null
var _save_name_edit: LineEdit = null
var _save_replace_check: CheckBox = null
var _overwrite_dialog: ConfirmationDialog = null
var _pending_overwrite_name: String = ""
var _content_tabs: TabContainer = null
var _asset_list: MolotokAssetList = null
var _asset_context_menu: PopupMenu = null
var _context_menu_asset_path: String = ""
var _selection_sets_panel: VBoxContainer = null
var _set_name_edit: LineEdit = null
var _create_set_btn: Button = null
var _add_to_set_btn: Button = null
var _remove_from_set_btn: Button = null
var _select_set_btn: Button = null
var _rename_set_btn: Button = null
var _delete_set_btn: Button = null
var _selection_sets_list: VBoxContainer = null
var _selection_sets_empty_label: Label = null
var _rename_set_dialog: ConfirmationDialog = null
var _rename_set_edit: LineEdit = null
var _pending_rename_set_id: String = ""
var _active_selection_set_id: String = ""
var _selection_sets_data: Array[Dictionary] = []
var _selection_set_counts: Dictionary = {}
var _selection_set_row_controls: Dictionary = {}

var _current_entries: Array[Dictionary] = []
var _preview_cache: Dictionary[String, Texture2D] = {}
var _thumb_renderer: MolotokThumbnailRenderer = null
var _current_grid_step: float = MolotokGridMath.DEFAULT_GRID_STEP
var _active_work_plane: Transform3D = Transform3D.IDENTITY
var _four_view_checked: bool = false
var _active_brush_mode: int = 0
var _catalog_loaded: bool = false
var _catalog_scan_count: int = 0
var _last_queued_window: Vector2i = Vector2i(-1, -1)
var _queued_paths: Dictionary[String, bool] = {}
var _active_material: Material = MolotokBrush.DEFAULT_BRUSH_MATERIAL
var _texture_lock_checked: bool = false
var _show_tool_faces_checked: bool = true
var _show_unavailable_checked: bool = false
var _updating_material_ui: bool = false
var _updating_uv_ui: bool = false


## Builds toolbar controls, contextual tool bar, asset list, and defers catalog scan if hidden.
func _ready() -> void:
	custom_minimum_size = Vector2(0.0, 200.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_thumb_renderer = MolotokThumbnailRenderer.new()
	_thumb_renderer.thumbnail_ready.connect(_on_thumbnail_ready)
	add_child(_thumb_renderer)
	_build_toolbar()
	_build_contextual_tool_bar()
	_build_asset_list()
	set_grid_step_ui(_current_grid_step)
	set_work_plane_ui(_active_work_plane)
	set_four_view_checked(_four_view_checked)
	set_active_material_ui(_active_material)
	set_texture_lock_ui(_texture_lock_checked)
	set_show_tool_faces_ui(_show_tool_faces_checked)
	set_brush_mode_ui(_active_brush_mode)
	visibility_changed.connect(_on_visibility_changed)
	resized.connect(_on_asset_list_resized)
	if is_visible_in_tree():
		_refresh_catalog(false)
	else:
		_thumb_renderer.set_paused(true)


## Cleans up thumbnail renderer and dialog resources when exiting the scene tree.
func _exit_tree() -> void:
	if is_instance_valid(_thumb_renderer):
		_thumb_renderer.cleanup()
	if is_instance_valid(_save_dialog):
		_save_dialog.queue_free()
		_save_dialog = null
	if is_instance_valid(_overwrite_dialog):
		_overwrite_dialog.queue_free()
		_overwrite_dialog = null
	if is_instance_valid(_more_popup):
		_more_popup.queue_free()
		_more_popup = null
	if is_instance_valid(_rename_set_dialog):
		_rename_set_dialog.queue_free()
		_rename_set_dialog = null


## Syncs the grid step dropdown UI to [param step] without emitting change signals.
func set_grid_step_ui(step: float) -> void:
	_current_grid_step = step
	if not is_instance_valid(_grid_option):
		return
	var best_idx: int = 0
	var best_dist: float = INF
	var count: int = MolotokGridMath.GRID_PRESETS.size()
	for idx: int in range(count):
		var dist: float = absf(step - MolotokGridMath.GRID_PRESETS[idx])
		if dist < best_dist:
			best_dist = dist
			best_idx = idx
	_grid_option.select(best_idx)


## Syncs the persistent Work Plane badge and Reset Plane button to [param work_plane].
func set_work_plane_ui(work_plane: Transform3D) -> void:
	_active_work_plane = work_plane
	var is_world: bool = MolotokGridMath.is_identity_work_plane(work_plane)
	if is_instance_valid(_work_plane_badge):
		if is_world:
			_work_plane_badge.text = "Plane: World"
			_work_plane_badge.modulate = WORK_PLANE_WORLD_MODULATE
			_work_plane_badge.tooltip_text = "Active Work Plane: World Grid"
		else:
			var n: Vector3 = work_plane.basis.y.normalized()
			_work_plane_badge.text = "Plane: Shifted"
			_work_plane_badge.modulate = WORK_PLANE_SHIFTED_MODULATE
			_work_plane_badge.tooltip_text = (
				"Active Work Plane: Shifted (normal %.2f, %.2f, %.2f)" % [n.x, n.y, n.z]
			)
	if is_instance_valid(_reset_work_plane_btn):
		_reset_work_plane_btn.disabled = is_world


## Syncs the 4-viewport checkbox state to [param checked] without emitting toggled.
func set_four_view_checked(checked: bool) -> void:
	_four_view_checked = checked
	if is_instance_valid(_four_view_check):
		_four_view_check.set_pressed_no_signal(checked)


## Syncs the contextual tool options sub-bar visibility to [param mode].
func set_brush_mode_ui(mode: int) -> void:
	_active_brush_mode = mode
	var show_select: bool = mode == int(MolotokBrushTool.ToolMode.SELECT)
	var show_clip: bool = mode == int(MolotokBrushTool.ToolMode.CLIP)
	var show_arc: bool = mode == int(MolotokBrushTool.ToolMode.ARC)
	var show_vertex: bool = mode == int(MolotokBrushTool.ToolMode.VERTEX)
	var show_edge: bool = mode == int(MolotokBrushTool.ToolMode.EDGE)
	var show_face: bool = mode == int(MolotokBrushTool.ToolMode.FACE_PUSH_PULL)
	var show_merge: bool = show_select or show_vertex or show_edge or show_face
	var show_pick_plane: bool = mode == int(MolotokBrushTool.ToolMode.PICK_WORK_PLANE)

	if is_instance_valid(_clip_opts_box):
		_clip_opts_box.visible = show_clip
	if is_instance_valid(_arc_opts_box):
		_arc_opts_box.visible = show_arc
	if is_instance_valid(_vertex_opts_box):
		_vertex_opts_box.visible = show_vertex
	if is_instance_valid(_edge_opts_box):
		_edge_opts_box.visible = show_edge
	if is_instance_valid(_face_opts_box):
		_face_opts_box.visible = show_face
	if is_instance_valid(_merge_opts_box):
		_merge_opts_box.visible = show_merge
	if is_instance_valid(_work_plane_opts_box):
		_work_plane_opts_box.visible = show_pick_plane
	if is_instance_valid(_tool_options_bar):
		_tool_options_bar.visible = (
			show_clip
			or show_arc
			or show_vertex
			or show_edge
			or show_face
			or show_merge
			or show_pick_plane
		)


## Updates the inline arch height and steps SpinBoxes without emitting value signals.
func set_arch_values_ui(arch_height: float, arch_steps: int) -> void:
	if is_instance_valid(_arch_height_spin):
		_arch_height_spin.set_value_no_signal(clampf(arch_height, 0.0, 4.0))
	if is_instance_valid(_arch_steps_spin):
		_arch_steps_spin.set_value_no_signal(float(clampi(arch_steps, 2, 32)))


## Syncs the Face options bar UV inputs without triggering change signals or mesh rebuilds.
func set_face_uv_ui(uv_scale: Vector2, uv_offset: Vector2, uv_rotation_deg: float) -> void:
	_updating_uv_ui = true
	if is_instance_valid(_uv_scale_x_spin):
		_uv_scale_x_spin.set_value_no_signal(uv_scale.x)
	if is_instance_valid(_uv_scale_y_spin):
		_uv_scale_y_spin.set_value_no_signal(uv_scale.y)
	if is_instance_valid(_uv_offset_x_spin):
		_uv_offset_x_spin.set_value_no_signal(uv_offset.x)
	if is_instance_valid(_uv_offset_y_spin):
		_uv_offset_y_spin.set_value_no_signal(uv_offset.y)
	if is_instance_valid(_uv_rot_spin):
		_uv_rot_spin.set_value_no_signal(uv_rotation_deg)
	_updating_uv_ui = false


## Updates toolbar button tooltips using live shortcut labels from [param shortcuts].
func update_shortcut_tooltips(shortcuts: MolotokShortcuts) -> void:
	if not is_instance_valid(shortcuts):
		return
	if is_instance_valid(_grid_dec_btn):
		_grid_dec_btn.tooltip_text = (
			"Halve grid snap step (%s)" % shortcuts.format_shortcut(&"grid_smaller")
		)
	if is_instance_valid(_grid_inc_btn):
		_grid_inc_btn.tooltip_text = (
			"Double grid snap step (%s)" % shortcuts.format_shortcut(&"grid_larger")
		)
	if is_instance_valid(_delete_face_btn):
		_delete_face_btn.tooltip_text = (
			"Delete Selected Face or Cut (%s)" % shortcuts.format_shortcut(&"delete_element")
		)
	if is_instance_valid(_dissolve_edge_btn):
		_dissolve_edge_btn.tooltip_text = (
			"Dissolve Selected Interior Coplanar Edge (%s)"
			% shortcuts.format_shortcut(&"dissolve_edge")
		)
	if is_instance_valid(_loop_cut_btn):
		_loop_cut_btn.tooltip_text = (
			"Insert Midpoint Quad-Ring Loop Cut (%s)"
			% shortcuts.format_shortcut(&"connect_or_loop_cut")
		)
	if is_instance_valid(_bridge_edges_btn):
		_bridge_edges_btn.tooltip_text = (
			"Bridge Two Open Border Edges or Chains (%s)"
			% shortcuts.format_shortcut(&"bridge_edges")
		)
	if is_instance_valid(_connect_verts_btn):
		_connect_verts_btn.tooltip_text = (
			"Connect Two Selected Vertices Across Face (%s)"
			% shortcuts.format_shortcut(&"connect_or_loop_cut")
		)
	if is_instance_valid(_detach_faces_btn):
		_detach_faces_btn.tooltip_text = (
			"Detach Selected Faces into Sibling Brush (%s)"
			% shortcuts.format_shortcut(&"detach_faces")
		)
	if is_instance_valid(_merge_brushes_btn):
		_merge_brushes_btn.tooltip_text = (
			"Merge Selected Brushes and Weld Seams (%s)"
			% shortcuts.format_shortcut(&"merge_brushes")
		)
	if is_instance_valid(_flip_normals_btn):
		_flip_normals_btn.tooltip_text = (
			"Invert winding normals on selected face or brush (%s)"
			% shortcuts.format_shortcut(&"flip_normals")
		)
	if is_instance_valid(_quick_thicken_btn):
		_quick_thicken_btn.tooltip_text = (
			"Thicken selected face or brush by grid step (%s)"
			% shortcuts.format_shortcut(&"quick_thicken")
		)
	if is_instance_valid(_apply_material_btn):
		_apply_material_btn.tooltip_text = (
			"Apply Active Material to Selected Faces (%s)"
			% shortcuts.format_shortcut(&"apply_material")
		)
	if is_instance_valid(_texture_lock_check):
		_texture_lock_check.tooltip_text = (
			"Lock face UVs during geometry drags (%s)"
			% shortcuts.format_shortcut(&"toggle_texture_lock")
		)
	if is_instance_valid(_save_prefab_btn):
		_save_prefab_btn.tooltip_text = (
			"Save Selection as Prefab (%s)" % shortcuts.format_shortcut(&"save_prefab")
		)
	if is_instance_valid(_four_view_check):
		_four_view_check.tooltip_text = (
			"Toggle Hammer 4-Viewport Layout (%s)" % shortcuts.format_shortcut(&"viewport_maximize")
		)
	if is_instance_valid(_reset_ortho_btn):
		_reset_ortho_btn.tooltip_text = (
			"Re-snap Top/Front/Right Orthogonal views & lock roll (%s / %s / %s / %s)"
			% [
				shortcuts.format_shortcut(&"view_top"),
				shortcuts.format_shortcut(&"view_front"),
				shortcuts.format_shortcut(&"view_right"),
				shortcuts.format_shortcut(&"view_perspective"),
			]
		)
	if is_instance_valid(_ortho_mode_option):
		_ortho_mode_option.tooltip_text = (
			"Viewport Shading Mode (Wireframe: %s | Game View: %s)"
			% [
				shortcuts.format_shortcut(&"toggle_wireframe_overlay"),
				shortcuts.format_shortcut(&"toggle_game_view"),
			]
		)
	if is_instance_valid(_drop_to_floor_btn):
		_drop_to_floor_btn.tooltip_text = (
			"Drop selected nodes to floor below (%s)" % shortcuts.format_shortcut(&"drop_to_floor")
		)
	if is_instance_valid(_select_similar_btn):
		_select_similar_btn.tooltip_text = (
			"Select similar visible, unlocked nodes (%s)"
			% shortcuts.format_shortcut(&"select_similar")
		)
	if is_instance_valid(_play_from_camera_btn):
		_play_from_camera_btn.tooltip_text = (
			"Playtest current scene from 3D camera (%s)"
			% shortcuts.format_shortcut(&"play_from_camera")
		)
	if is_instance_valid(_reset_work_plane_btn):
		_reset_work_plane_btn.tooltip_text = (
			"Reset Work Plane to World Grid (%s)" % shortcuts.format_shortcut(&"reset_work_plane")
		)


## Returns true when the Quick Thicken Delete Backfaces option is checked.
func is_thicken_delete_backfaces_enabled() -> bool:
	if is_instance_valid(_delete_backfaces_check):
		return _delete_backfaces_check.button_pressed
	return false


## Syncs the Active Material picker UI to [param mat] without re-emitting change signals.
func set_active_material_ui(mat: Material) -> void:
	_active_material = mat
	if not is_instance_valid(_active_material_picker):
		return
	_updating_material_ui = true
	_active_material_picker.edited_resource = mat
	_updating_material_ui = false


## Syncs the Show Tool Faces checkbox state to [param enabled] without emitting toggled.
func set_show_tool_faces_ui(enabled: bool) -> void:
	_show_tool_faces_checked = enabled
	if is_instance_valid(_show_tool_faces_check):
		_show_tool_faces_check.set_pressed_no_signal(enabled)


## Returns true when the Show Tool Faces toolbar checkbox is enabled.
func is_show_tool_faces_enabled() -> bool:
	if is_instance_valid(_show_tool_faces_check):
		return _show_tool_faces_check.button_pressed
	return _show_tool_faces_checked


## Syncs the Show Unavailable checkbox state to [param enabled] without emitting toggled.
func set_show_unavailable_ui(enabled: bool) -> void:
	_show_unavailable_checked = enabled
	if is_instance_valid(_show_unavailable_check):
		_show_unavailable_check.set_pressed_no_signal(enabled)


## Returns true when the Show Unavailable toolbar checkbox is enabled.
func is_show_unavailable_enabled() -> bool:
	if is_instance_valid(_show_unavailable_check):
		return _show_unavailable_check.button_pressed
	return _show_unavailable_checked


## Maps an unavailable [param availability] classification to a concise display badge prefix.
static func get_unavailable_badge(availability: String) -> String:
	if availability == MolotokCatalog.AVAILABILITY_STUBBED:
		return "[Stub]"
	if availability == MolotokCatalog.AVAILABILITY_LFS_POINTER:
		return "[LFS]"
	if availability == MolotokCatalog.AVAILABILITY_MISSING_DEPENDENCY:
		return "[Missing]"
	return "[Unavailable]"


## Formats an actionable tooltip explaining why [param entry] is unavailable and how to install.
static func format_unavailable_tooltip(entry: Dictionary) -> String:
	var entry_name: String = MolotokGeometryUtils.get_str(entry, "name")
	var root_lbl: String = MolotokGeometryUtils.get_str(entry, "root_label")
	var cat: String = MolotokGeometryUtils.get_str(entry, "category")
	var path: String = MolotokGeometryUtils.get_str(entry, "path")
	var availability: String = MolotokGeometryUtils.get_str(entry, "availability")
	var reason_text: String = MolotokGeometryUtils.get_str(entry, "availability_reason")
	if reason_text.is_empty():
		reason_text = "Asset is unavailable (%s)" % availability
	var setup_hint: String = (
		"Unavailable — install full assets with %s" % MolotokCatalog.SETUP_ASSETS_COMMAND
	)
	return "%s (%s - %s)\n%s\n%s\n%s" % [entry_name, root_lbl, cat, reason_text, setup_hint, path]


## Returns the currently selected active material in the dock.
func get_active_material() -> Material:
	return _active_material


## Syncs the Texture Lock checkbox UI to [param enabled] without emitting toggled.
func set_texture_lock_ui(enabled: bool) -> void:
	_texture_lock_checked = enabled
	if is_instance_valid(_texture_lock_check):
		_texture_lock_check.set_pressed_no_signal(enabled)


## Returns true when the Texture Lock checkbox is checked.
func is_texture_lock_enabled() -> bool:
	if is_instance_valid(_texture_lock_check):
		return _texture_lock_check.button_pressed
	return _texture_lock_checked


## Updates the dock status label with a transient message.
func set_status_message(text: String) -> void:
	if is_instance_valid(_status_label):
		_status_label.text = text


## Rescans the active prefab catalog root and updates the grid display.
func refresh_catalog(clear_previews: bool = false) -> void:
	_refresh_catalog(clear_previews)


## Returns how many times this dock has invoked [method MolotokCatalog.scan_root].
func get_catalog_scan_count() -> int:
	return _catalog_scan_count


## Computes the [start_idx, end_exclusive) item range intersecting the viewport plus overscan rows.
static func compute_visible_item_range(
	item_count: int,
	viewport_size: Vector2,
	scroll_y: float,
	cell_width: float,
	cell_height: float,
	overscan_rows: int = VISIBLE_OVERSCAN_ROWS,
) -> Vector2i:
	if item_count <= 0:
		return Vector2i(0, 0)
	var safe_cell_w: float = maxf(cell_width, 1.0)
	var safe_cell_h: float = maxf(cell_height, 1.0)
	var eff_w: float = maxf(viewport_size.x, safe_cell_w)
	var eff_h: float = maxf(viewport_size.y, safe_cell_h)
	var columns: int = maxi(int(floor(eff_w / safe_cell_w)), 1)
	var total_rows: int = maxi(int(ceil(float(item_count) / float(columns))), 1)
	var clamped_scroll: float = maxf(scroll_y, 0.0)
	var first_visible_row: int = int(floor(clamped_scroll / safe_cell_h))
	var last_visible_row: int = int(floor((clamped_scroll + eff_h - 0.001) / safe_cell_h))
	var buf: int = maxi(overscan_rows, 0)
	var start_row: int = clampi(first_visible_row - buf, 0, total_rows - 1)
	var end_row: int = clampi(last_visible_row + buf, 0, total_rows - 1)
	var start_idx: int = clampi(start_row * columns, 0, item_count)
	var end_exclusive: int = clampi((end_row + 1) * columns, start_idx, item_count)
	return Vector2i(start_idx, end_exclusive)


## Returns the currently visible [start_idx, end_exclusive) window for [member _asset_list].
func get_visible_item_window() -> Vector2i:
	if not is_instance_valid(_asset_list) or _asset_list.item_count <= 0:
		return Vector2i(0, 0)
	var v_scroll: VScrollBar = _asset_list.get_v_scroll_bar()
	var scroll_y: float = v_scroll.value if is_instance_valid(v_scroll) else 0.0
	var vp_size: Vector2 = _asset_list.size
	if is_instance_valid(v_scroll) and v_scroll.visible:
		vp_size.x = maxf(vp_size.x - v_scroll.size.x, 0.0)
	if vp_size.x <= 1.0 and size.x > 1.0:
		vp_size.x = size.x
	if vp_size.y <= 1.0:
		vp_size.y = maxf(_asset_list.custom_minimum_size.y, float(THUMB_DEFAULT_PX))
	var h_sep: int = maxi(_asset_list.get_theme_constant(&"h_separation"), 4)
	var v_sep: int = maxi(_asset_list.get_theme_constant(&"v_separation"), 4)
	var cell_w: float = float(
		maxi(_asset_list.fixed_column_width, THUMB_MIN_PX + COLUMN_WIDTH_PAD) + h_sep
	)
	var cell_h: float = float(
		maxi(_asset_list.fixed_icon_size.y, THUMB_MIN_PX) + CELL_LABEL_HEIGHT_PAD + v_sep
	)
	var item_rect: Rect2 = _asset_list.get_item_rect(0, false)
	if item_rect.size.x > 1.0:
		cell_w = item_rect.size.x + float(h_sep)
	if item_rect.size.y > 1.0:
		cell_h = item_rect.size.y + float(v_sep)
	return compute_visible_item_range(
		_asset_list.item_count, vp_size, scroll_y, cell_w, cell_h, VISIBLE_OVERSCAN_ROWS
	)


## Returns true if [param asset_path] has a scene extension supported by Replace Selected.
static func is_replaceable_scene_asset(asset_path: String) -> bool:
	var ext: String = asset_path.strip_edges().get_extension().to_lower()
	return not ext.is_empty() and REPLACEABLE_SCENE_EXTENSIONS.has(ext)


## Returns true when the Save Prefab dialog's Replace Selection with Linked Prefab box is checked.
func is_save_replace_selection_enabled() -> bool:
	if is_instance_valid(_save_replace_check):
		return _save_replace_check.button_pressed and not _save_replace_check.disabled
	return false


## Opens a ConfirmationDialog prompting for a prefab name defaulting to [param default_name].
func open_save_prefab_dialog(default_name: String, allow_replace_selection: bool = true) -> void:
	if not is_instance_valid(_save_dialog):
		_save_dialog = ConfirmationDialog.new()
		_save_dialog.title = "Save Selection as Prefab"
		_save_dialog.min_size = Vector2i(380, 150)
		var vbox: VBoxContainer = VBoxContainer.new()
		var prompt_lbl: Label = Label.new()
		prompt_lbl.text = "Prefab name (saved under res://prefabs/custom/):"
		vbox.add_child(prompt_lbl)
		_save_name_edit = LineEdit.new()
		_save_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_save_name_edit.text_submitted.connect(_on_save_dialog_text_submitted)
		vbox.add_child(_save_name_edit)
		_save_replace_check = CheckBox.new()
		_save_replace_check.text = "Replace Selection with Linked Prefab"
		_save_replace_check.button_pressed = false
		_save_replace_check.tooltip_text = "Replace selection with one linked prefab instance"
		vbox.add_child(_save_replace_check)
		_save_dialog.add_child(vbox)
		_save_dialog.confirmed.connect(_on_save_dialog_confirmed)
		add_child(_save_dialog)

	if is_instance_valid(_save_replace_check):
		_save_replace_check.button_pressed = false
		_save_replace_check.disabled = not allow_replace_selection
	if is_instance_valid(_save_name_edit):
		_save_name_edit.text = default_name
		_save_name_edit.select_all()
	_save_dialog.popup_centered()
	if is_instance_valid(_save_name_edit):
		_save_name_edit.grab_focus()


## Opens a ConfirmationDialog warning that [param target_path] already exists before overwriting.
func open_overwrite_prefab_dialog(prefab_name: String, target_path: String) -> void:
	if not is_instance_valid(_overwrite_dialog):
		_overwrite_dialog = ConfirmationDialog.new()
		_overwrite_dialog.title = "Overwrite Existing Prefab?"
		_overwrite_dialog.ok_button_text = "Overwrite"
		_overwrite_dialog.min_size = Vector2i(380, 120)
		_overwrite_dialog.confirmed.connect(_on_overwrite_dialog_confirmed)
		_overwrite_dialog.canceled.connect(_on_overwrite_dialog_canceled)
		add_child(_overwrite_dialog)

	_pending_overwrite_name = prefab_name
	_overwrite_dialog.dialog_text = (
		"Prefab '%s' already exists at:\n%s\n\nOverwrite the existing file?"
		% [target_path.get_file(), target_path]
	)
	_overwrite_dialog.popup_centered()


## Constructs the grouped top toolbar with VSeparator dividers and a compact More overflow menu.
func _build_toolbar() -> void:
	_toolbar = HFlowContainer.new()
	_toolbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_toolbar)

	var catalog_group: HBoxContainer = _create_toolbar_group()
	_root_option = OptionButton.new()
	_root_option.tooltip_text = "Asset Root Folder"
	_rebuild_root_options(MolotokCatalog.ROOT_ALL)
	_root_option.item_selected.connect(_on_root_selected)
	catalog_group.add_child(_root_option)

	_type_option = OptionButton.new()
	_type_option.tooltip_text = "Filter by Asset Type"
	for idx: int in range(MolotokCatalog.ASSET_TYPE_FILTERS.size()):
		var type_label: String = MolotokCatalog.ASSET_TYPE_FILTERS[idx]
		_type_option.add_item(type_label, idx)
	_type_option.select(0)
	_type_option.item_selected.connect(_on_type_selected)
	catalog_group.add_child(_type_option)

	_category_option = OptionButton.new()
	_category_option.tooltip_text = "Filter by Category"
	_category_option.add_item("All Categories", 0)
	_category_option.item_selected.connect(_on_category_selected)
	catalog_group.add_child(_category_option)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Filter assets (drag to 3D)..."
	_search_edit.clear_button_enabled = true
	_search_edit.custom_minimum_size = Vector2(150.0, 0.0)
	_search_edit.text_changed.connect(_on_search_changed)
	catalog_group.add_child(_search_edit)

	_show_unavailable_check = CheckBox.new()
	_show_unavailable_check.text = "Show Unavailable"
	_show_unavailable_check.button_pressed = _show_unavailable_checked
	_show_unavailable_check.tooltip_text = (
		"Show assets with missing dependencies, " + "unpulled Git LFS pointers, or active stubs"
	)
	_show_unavailable_check.toggled.connect(_on_show_unavailable_toggled)
	catalog_group.add_child(_show_unavailable_check)

	_add_toolbar_separator()

	var grid_group: HBoxContainer = _create_toolbar_group()
	_grid_dec_btn = Button.new()
	_grid_dec_btn.text = "["
	_grid_dec_btn.tooltip_text = "Halve grid snap step ([)"
	_grid_dec_btn.pressed.connect(_on_grid_dec_pressed)
	grid_group.add_child(_grid_dec_btn)

	_grid_option = OptionButton.new()
	_grid_option.tooltip_text = "Grid Snap Step"
	for idx: int in range(MolotokGridMath.GRID_PRESETS.size()):
		var step_val: float = MolotokGridMath.GRID_PRESETS[idx]
		_grid_option.add_item("%sm" % String.num(step_val, 2), idx)
	_grid_option.select(0)
	_grid_option.item_selected.connect(_on_grid_option_selected)
	grid_group.add_child(_grid_option)

	_grid_inc_btn = Button.new()
	_grid_inc_btn.text = "]"
	_grid_inc_btn.tooltip_text = "Double grid snap step (])"
	_grid_inc_btn.pressed.connect(_on_grid_inc_pressed)
	grid_group.add_child(_grid_inc_btn)

	_sync_snap_check = CheckBox.new()
	_sync_snap_check.text = "Sync Snap"
	_sync_snap_check.icon = _get_editor_icon(&"SnapGrid")
	_sync_snap_check.button_pressed = true
	_sync_snap_check.tooltip_text = "Sync Godot 3D translate snap"
	_sync_snap_check.toggled.connect(_on_sync_snap_toggled)
	grid_group.add_child(_sync_snap_check)

	_work_plane_badge = Label.new()
	_work_plane_badge.text = "Plane: World"
	_work_plane_badge.modulate = WORK_PLANE_WORLD_MODULATE
	_work_plane_badge.tooltip_text = "Active Work Plane: World Grid"
	grid_group.add_child(_work_plane_badge)

	_reset_work_plane_btn = Button.new()
	_reset_work_plane_btn.text = "Reset Plane"
	_reset_work_plane_btn.disabled = true
	_reset_work_plane_btn.tooltip_text = "Reset Work Plane to World Grid (Shift+Alt+Q)"
	_reset_work_plane_btn.pressed.connect(_on_reset_work_plane_pressed)
	grid_group.add_child(_reset_work_plane_btn)

	_add_toolbar_separator()

	var material_group: HBoxContainer = _create_toolbar_group()
	var mat_lbl: Label = Label.new()
	mat_lbl.text = "Mat:"
	material_group.add_child(mat_lbl)

	if Engine.is_editor_hint():
		_active_material_picker = EditorResourcePicker.new()
		_active_material_picker.base_type = "Material"
		_active_material_picker.edited_resource = _active_material
		_active_material_picker.custom_minimum_size = Vector2(140.0, 0.0)
		_active_material_picker.tooltip_text = "Active Material (Shift+T apply, Shift+RMB pick)"
		_active_material_picker.resource_changed.connect(_on_active_material_picker_changed)
		material_group.add_child(_active_material_picker)

	_texture_lock_check = CheckBox.new()
	_texture_lock_check.text = "Texture Lock"
	_texture_lock_check.button_pressed = _texture_lock_checked
	_texture_lock_check.tooltip_text = "Lock face UVs during geometry drags (Shift+L)"
	_texture_lock_check.toggled.connect(_on_texture_lock_toggled)
	material_group.add_child(_texture_lock_check)

	_show_tool_faces_check = CheckBox.new()
	_show_tool_faces_check.text = "Show Tool Faces"
	_show_tool_faces_check.button_pressed = _show_tool_faces_checked
	_show_tool_faces_check.tooltip_text = (
		"Show or hide editor preview meshes for Nodraw, " + "Shadow Blocker, and Player Clip faces"
	)
	_show_tool_faces_check.toggled.connect(_on_show_tool_faces_toggled)
	material_group.add_child(_show_tool_faces_check)

	_add_toolbar_separator()

	var placement_group: HBoxContainer = _create_toolbar_group()
	_align_normal_check = CheckBox.new()
	_align_normal_check.text = "Align Normal"
	_align_normal_check.button_pressed = false
	_align_normal_check.tooltip_text = "Align nodes to the hit surface normal when dropping to floor"
	_align_normal_check.toggled.connect(_on_align_normal_toggled)
	placement_group.add_child(_align_normal_check)

	_drop_to_floor_btn = Button.new()
	_drop_to_floor_btn.text = "Drop to Floor"
	_drop_to_floor_btn.tooltip_text = "Drop selected nodes to floor below (Ctrl+Shift+D)"
	_drop_to_floor_btn.pressed.connect(_on_drop_to_floor_pressed)
	placement_group.add_child(_drop_to_floor_btn)

	_select_similar_btn = Button.new()
	_select_similar_btn.text = "Select Similar"
	_select_similar_btn.tooltip_text = "Select similar visible, unlocked nodes (Ctrl+Alt+O)"
	_select_similar_btn.pressed.connect(_on_select_similar_pressed)
	placement_group.add_child(_select_similar_btn)

	_add_toolbar_separator()

	var viewport_group: HBoxContainer = _create_toolbar_group()
	_four_view_check = CheckBox.new()
	_four_view_check.text = "4 Viewports"
	_four_view_check.icon = _get_editor_icon(&"Panels4")
	_four_view_check.button_pressed = false
	_four_view_check.tooltip_text = "Toggle Hammer 4-Viewport Layout"
	_four_view_check.toggled.connect(_on_four_view_toggled)
	viewport_group.add_child(_four_view_check)

	_ortho_mode_option = OptionButton.new()
	_ortho_mode_option.tooltip_text = "Viewport Shading Mode"
	_ortho_mode_option.add_item("Solid Unshaded", 0)
	_ortho_mode_option.add_item("Clay Grey", 1)
	_ortho_mode_option.add_item("Lit", 2)
	_ortho_mode_option.add_item("Wireframe", 3)
	_ortho_mode_option.select(0)
	_ortho_mode_option.item_selected.connect(_on_ortho_mode_selected)
	viewport_group.add_child(_ortho_mode_option)

	_more_btn = Button.new()
	_more_btn.text = "More"
	_more_btn.icon = _get_editor_icon(&"GuiTabMenuHl")
	_more_btn.tooltip_text = "More tools and thumbnail settings"
	_more_btn.pressed.connect(_on_more_pressed)
	viewport_group.add_child(_more_btn)

	_play_from_camera_btn = Button.new()
	_play_from_camera_btn.text = "Play from Camera"
	_play_from_camera_btn.icon = _get_editor_icon(&"PlayScene")
	_play_from_camera_btn.tooltip_text = "Playtest current scene from 3D camera (F9)"
	_play_from_camera_btn.pressed.connect(_on_play_from_camera_pressed)
	viewport_group.add_child(_play_from_camera_btn)

	_shortcuts_btn = Button.new()
	_shortcuts_btn.text = "Shortcuts"
	_shortcuts_btn.icon = _get_editor_icon(&"Shortcut")
	_shortcuts_btn.tooltip_text = "Configure Molotok Keyboard Shortcuts"
	_shortcuts_btn.pressed.connect(_on_shortcuts_pressed)
	viewport_group.add_child(_shortcuts_btn)

	_build_more_popup()

	_add_toolbar_separator()

	_status_label = Label.new()
	_status_label.text = "Ready (Drag prefab into 3D)"
	_toolbar.add_child(_status_label)


## Creates a horizontal control group container inside the toolbar.
func _create_toolbar_group() -> HBoxContainer:
	var group: HBoxContainer = HBoxContainer.new()
	group.add_theme_constant_override(&"separation", 4)
	_toolbar.add_child(group)
	return group


## Adds a vertical divider between primary toolbar control groups.
func _add_toolbar_separator() -> void:
	var sep: VSeparator = VSeparator.new()
	sep.custom_minimum_size = Vector2(0.0, 20.0)
	_toolbar.add_child(sep)


## Builds the compact More popup housing secondary utility actions and thumbnail size controls.
func _build_more_popup() -> void:
	_more_popup = PopupPanel.new()
	add_child(_more_popup)

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override(&"margin_left", 8)
	margin.add_theme_constant_override(&"margin_right", 8)
	margin.add_theme_constant_override(&"margin_top", 6)
	margin.add_theme_constant_override(&"margin_bottom", 6)
	_more_popup.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 4)
	margin.add_child(vbox)

	_reset_ortho_btn = Button.new()
	_reset_ortho_btn.text = "Reset Ortho"
	_reset_ortho_btn.icon = _get_editor_icon(&"RotateLeft")
	_reset_ortho_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_reset_ortho_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reset_ortho_btn.tooltip_text = "Re-snap Top/Front/Right Orthogonal views & lock roll"
	_reset_ortho_btn.pressed.connect(_on_reset_ortho_pressed)
	vbox.add_child(_reset_ortho_btn)

	_save_prefab_btn = Button.new()
	_save_prefab_btn.text = "Save Prefab"
	_save_prefab_btn.icon = _get_editor_icon(&"Save")
	_save_prefab_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_save_prefab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_prefab_btn.tooltip_text = "Save Selected Brush as Prefab"
	_save_prefab_btn.pressed.connect(_on_save_prefab_pressed)
	vbox.add_child(_save_prefab_btn)

	_shortcuts_btn = Button.new()
	_shortcuts_btn.text = "Shortcuts"
	_shortcuts_btn.icon = _get_editor_icon(&"Shortcut")
	_shortcuts_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_shortcuts_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shortcuts_btn.tooltip_text = "Configure Molotok Keyboard Shortcuts"
	_shortcuts_btn.pressed.connect(_on_shortcuts_pressed)
	vbox.add_child(_shortcuts_btn)

	_refresh_btn = Button.new()
	_refresh_btn.text = "Refresh"
	_refresh_btn.icon = _get_editor_icon(&"Reload")
	_refresh_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_refresh_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_refresh_btn.tooltip_text = "Rescan prefabs and regenerate thumbnails"
	_refresh_btn.pressed.connect(_on_refresh_pressed)
	vbox.add_child(_refresh_btn)

	var h_sep: HSeparator = HSeparator.new()
	vbox.add_child(h_sep)

	_thumb_size_label = Label.new()
	_thumb_size_label.text = "Thumbnail Size: %dpx" % THUMB_DEFAULT_PX
	vbox.add_child(_thumb_size_label)

	_thumb_slider = HSlider.new()
	_thumb_slider.min_value = float(THUMB_MIN_PX)
	_thumb_slider.max_value = float(THUMB_MAX_PX)
	_thumb_slider.step = float(THUMB_STEP_PX)
	_thumb_slider.value = float(THUMB_DEFAULT_PX)
	_thumb_slider.custom_minimum_size = Vector2(140.0, 0.0)
	_thumb_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_thumb_slider.tooltip_text = "Thumbnail Size"
	_thumb_slider.value_changed.connect(_on_thumb_size_changed)
	vbox.add_child(_thumb_slider)


## Constructs the contextual sub-bar shown only when Clip, Arc, Edge, or Face tool is active.
func _build_contextual_tool_bar() -> void:
	_tool_options_bar = PanelContainer.new()
	_tool_options_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tool_options_bar.visible = false
	add_child(_tool_options_bar)

	var container: HFlowContainer = HFlowContainer.new()
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tool_options_bar.add_child(container)

	_clip_opts_box = HBoxContainer.new()
	_clip_opts_box.visible = false
	container.add_child(_clip_opts_box)

	var clip_lbl: Label = Label.new()
	clip_lbl.text = "Clip Keep:"
	_clip_opts_box.add_child(clip_lbl)

	_clip_keep_option = OptionButton.new()
	_clip_keep_option.add_item("Both", 0)
	_clip_keep_option.add_item("Front", 1)
	_clip_keep_option.add_item("Back", 2)
	_clip_keep_option.select(0)
	_clip_keep_option.item_selected.connect(_on_clip_keep_selected)
	_clip_opts_box.add_child(_clip_keep_option)

	_halve_v_btn = Button.new()
	_halve_v_btn.text = "Halve V"
	_halve_v_btn.tooltip_text = "Bisect selected brush vertically down the middle"
	_halve_v_btn.pressed.connect(_on_halve_v_pressed)
	_clip_opts_box.add_child(_halve_v_btn)

	_halve_h_btn = Button.new()
	_halve_h_btn.text = "Halve H"
	_halve_h_btn.tooltip_text = "Bisect selected brush horizontally across the middle"
	_halve_h_btn.pressed.connect(_on_halve_h_pressed)
	_clip_opts_box.add_child(_halve_h_btn)

	_arc_opts_box = HBoxContainer.new()
	_arc_opts_box.visible = false
	container.add_child(_arc_opts_box)

	var h_lbl: Label = Label.new()
	h_lbl.text = "Arc H:"
	_arc_opts_box.add_child(h_lbl)

	_arch_height_spin = SpinBox.new()
	_arch_height_spin.min_value = 0.0
	_arch_height_spin.max_value = 4.0
	_arch_height_spin.step = 0.25
	_arch_height_spin.value = 0.5
	_arch_height_spin.custom_minimum_size = Vector2(68.0, 0.0)
	_arch_height_spin.tooltip_text = "Arch Height (m)"
	_arc_opts_box.add_child(_arch_height_spin)

	var steps_lbl: Label = Label.new()
	steps_lbl.text = "Steps:"
	_arc_opts_box.add_child(steps_lbl)

	_arch_steps_spin = SpinBox.new()
	_arch_steps_spin.min_value = 2.0
	_arch_steps_spin.max_value = 32.0
	_arch_steps_spin.step = 1.0
	_arch_steps_spin.value = 8.0
	_arch_steps_spin.custom_minimum_size = Vector2(60.0, 0.0)
	_arch_steps_spin.tooltip_text = "Arch Curve Segments"
	_arc_opts_box.add_child(_arch_steps_spin)

	_apply_arc_btn = Button.new()
	_apply_arc_btn.text = "Apply Arc"
	_apply_arc_btn.pressed.connect(_on_apply_arc_pressed)
	_arc_opts_box.add_child(_apply_arc_btn)

	_vertex_opts_box = HBoxContainer.new()
	_vertex_opts_box.visible = false
	container.add_child(_vertex_opts_box)

	_connect_verts_btn = Button.new()
	_connect_verts_btn.text = "Connect"
	_connect_verts_btn.tooltip_text = "Connect Two Selected Vertices Across Face (V)"
	_connect_verts_btn.pressed.connect(_on_connect_or_loop_cut_pressed)
	_vertex_opts_box.add_child(_connect_verts_btn)

	_edge_opts_box = HBoxContainer.new()
	_edge_opts_box.visible = false
	container.add_child(_edge_opts_box)

	_subdivide_edge_btn = Button.new()
	_subdivide_edge_btn.text = "Subdivide Edge"
	_subdivide_edge_btn.tooltip_text = "Insert midpoint vertex on selected edge"
	_subdivide_edge_btn.pressed.connect(_on_subdivide_edge_pressed)
	_edge_opts_box.add_child(_subdivide_edge_btn)

	_dissolve_edge_btn = Button.new()
	_dissolve_edge_btn.text = "Dissolve Edge"
	_dissolve_edge_btn.tooltip_text = "Dissolve Selected Interior Coplanar Edge (Backspace)"
	_dissolve_edge_btn.pressed.connect(_on_dissolve_edge_pressed)
	_edge_opts_box.add_child(_dissolve_edge_btn)

	_loop_cut_btn = Button.new()
	_loop_cut_btn.text = "Loop Cut"
	_loop_cut_btn.tooltip_text = "Insert Midpoint Quad-Ring Loop Cut (V)"
	_loop_cut_btn.pressed.connect(_on_connect_or_loop_cut_pressed)
	_edge_opts_box.add_child(_loop_cut_btn)

	_bridge_edges_btn = Button.new()
	_bridge_edges_btn.text = "Bridge"
	_bridge_edges_btn.tooltip_text = "Bridge Two Open Border Edges or Chains (B)"
	_bridge_edges_btn.pressed.connect(_on_bridge_edges_pressed)
	_edge_opts_box.add_child(_bridge_edges_btn)

	_face_opts_box = HFlowContainer.new()
	_face_opts_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_face_opts_box.visible = false
	container.add_child(_face_opts_box)

	_delete_face_btn = Button.new()
	_delete_face_btn.text = "Delete Face"
	_delete_face_btn.tooltip_text = "Delete selected face or cut (Delete)"
	_delete_face_btn.pressed.connect(_on_delete_face_pressed)
	_face_opts_box.add_child(_delete_face_btn)

	_apply_material_btn = Button.new()
	_apply_material_btn.text = "Apply Material"
	_apply_material_btn.tooltip_text = "Apply Active Material to Selected Faces (Shift+T)"
	_apply_material_btn.pressed.connect(_on_apply_material_pressed)
	_face_opts_box.add_child(_apply_material_btn)

	_nodraw_preset_btn = Button.new()
	_nodraw_preset_btn.text = "Nodraw"
	_nodraw_preset_btn.tooltip_text = (
		"Set active material to Nodraw (hidden at runtime, " + "solid collision) and apply to faces"
	)
	_nodraw_preset_btn.pressed.connect(_on_nodraw_preset_pressed)
	_face_opts_box.add_child(_nodraw_preset_btn)

	_shadow_blocker_preset_btn = Button.new()
	_shadow_blocker_preset_btn.text = "Shadow Blocker"
	_shadow_blocker_preset_btn.tooltip_text = (
		"Set active material to Shadow Blocker (shadows-only, " + "non-solid) and apply to faces"
	)
	_shadow_blocker_preset_btn.pressed.connect(_on_shadow_blocker_preset_pressed)
	_face_opts_box.add_child(_shadow_blocker_preset_btn)

	_player_clip_preset_btn = Button.new()
	_player_clip_preset_btn.text = "Player Clip"
	_player_clip_preset_btn.tooltip_text = (
		"Set active material to Player Clip (invisible solid " + "collision) and apply to faces"
	)
	_player_clip_preset_btn.pressed.connect(_on_player_clip_preset_pressed)
	_face_opts_box.add_child(_player_clip_preset_btn)

	_align_uv_btn = Button.new()
	_align_uv_btn.text = "Align UV"
	_align_uv_btn.tooltip_text = "Reset Selected Face UVs to Grid Alignment"
	_align_uv_btn.pressed.connect(_on_align_uv_pressed)
	_face_opts_box.add_child(_align_uv_btn)

	_fit_uv_btn = Button.new()
	_fit_uv_btn.text = "Fit UV"
	_fit_uv_btn.tooltip_text = "Fit Texture Cleanly Across [0, 1] on Selected Face(s)"
	_fit_uv_btn.pressed.connect(_on_fit_uv_pressed)
	_face_opts_box.add_child(_fit_uv_btn)

	_peel_uv_u_btn = Button.new()
	_peel_uv_u_btn.text = "Peel U"
	_peel_uv_u_btn.tooltip_text = "World Space UV Peel Connected Faces Along U Axis"
	_peel_uv_u_btn.pressed.connect(_on_peel_uv_u_pressed)
	_face_opts_box.add_child(_peel_uv_u_btn)

	_peel_uv_v_btn = Button.new()
	_peel_uv_v_btn.text = "Peel V"
	_peel_uv_v_btn.tooltip_text = "World Space UV Peel Connected Faces Along V Axis"
	_peel_uv_v_btn.pressed.connect(_on_peel_uv_v_pressed)
	_face_opts_box.add_child(_peel_uv_v_btn)

	var uv_scale_lbl: Label = Label.new()
	uv_scale_lbl.text = "UV Scale:"
	_face_opts_box.add_child(uv_scale_lbl)

	_uv_scale_x_spin = SpinBox.new()
	_uv_scale_x_spin.min_value = -100.0
	_uv_scale_x_spin.max_value = 100.0
	_uv_scale_x_spin.step = 0.05
	_uv_scale_x_spin.value = 1.0
	_uv_scale_x_spin.custom_minimum_size = Vector2(68.0, 0.0)
	_uv_scale_x_spin.tooltip_text = "Face UV Scale X"
	_uv_scale_x_spin.value_changed.connect(_on_uv_spin_changed)
	_face_opts_box.add_child(_uv_scale_x_spin)

	_uv_scale_y_spin = SpinBox.new()
	_uv_scale_y_spin.min_value = -100.0
	_uv_scale_y_spin.max_value = 100.0
	_uv_scale_y_spin.step = 0.05
	_uv_scale_y_spin.value = 1.0
	_uv_scale_y_spin.custom_minimum_size = Vector2(68.0, 0.0)
	_uv_scale_y_spin.tooltip_text = "Face UV Scale Y"
	_uv_scale_y_spin.value_changed.connect(_on_uv_spin_changed)
	_face_opts_box.add_child(_uv_scale_y_spin)

	var uv_off_lbl: Label = Label.new()
	uv_off_lbl.text = "Offset:"
	_face_opts_box.add_child(uv_off_lbl)

	_uv_offset_x_spin = SpinBox.new()
	_uv_offset_x_spin.min_value = -1000.0
	_uv_offset_x_spin.max_value = 1000.0
	_uv_offset_x_spin.step = 0.05
	_uv_offset_x_spin.value = 0.0
	_uv_offset_x_spin.custom_minimum_size = Vector2(68.0, 0.0)
	_uv_offset_x_spin.tooltip_text = "Face UV Offset U"
	_uv_offset_x_spin.value_changed.connect(_on_uv_spin_changed)
	_face_opts_box.add_child(_uv_offset_x_spin)

	_uv_offset_y_spin = SpinBox.new()
	_uv_offset_y_spin.min_value = -1000.0
	_uv_offset_y_spin.max_value = 1000.0
	_uv_offset_y_spin.step = 0.05
	_uv_offset_y_spin.value = 0.0
	_uv_offset_y_spin.custom_minimum_size = Vector2(68.0, 0.0)
	_uv_offset_y_spin.tooltip_text = "Face UV Offset V"
	_uv_offset_y_spin.value_changed.connect(_on_uv_spin_changed)
	_face_opts_box.add_child(_uv_offset_y_spin)

	_uv_shift_left_btn = Button.new()
	_uv_shift_left_btn.text = "-U"
	_uv_shift_left_btn.tooltip_text = "Shift UV Offset -U by Grid Step"
	_uv_shift_left_btn.pressed.connect(_on_uv_shift_left_pressed)
	_face_opts_box.add_child(_uv_shift_left_btn)

	_uv_shift_right_btn = Button.new()
	_uv_shift_right_btn.text = "+U"
	_uv_shift_right_btn.tooltip_text = "Shift UV Offset +U by Grid Step"
	_uv_shift_right_btn.pressed.connect(_on_uv_shift_right_pressed)
	_face_opts_box.add_child(_uv_shift_right_btn)

	_uv_shift_down_btn = Button.new()
	_uv_shift_down_btn.text = "-V"
	_uv_shift_down_btn.tooltip_text = "Shift UV Offset -V by Grid Step"
	_uv_shift_down_btn.pressed.connect(_on_uv_shift_down_pressed)
	_face_opts_box.add_child(_uv_shift_down_btn)

	_uv_shift_up_btn = Button.new()
	_uv_shift_up_btn.text = "+V"
	_uv_shift_up_btn.tooltip_text = "Shift UV Offset +V by Grid Step"
	_uv_shift_up_btn.pressed.connect(_on_uv_shift_up_pressed)
	_face_opts_box.add_child(_uv_shift_up_btn)

	var uv_rot_lbl: Label = Label.new()
	uv_rot_lbl.text = "Rot:"
	_face_opts_box.add_child(uv_rot_lbl)

	_uv_rot_spin = SpinBox.new()
	_uv_rot_spin.min_value = -360.0
	_uv_rot_spin.max_value = 360.0
	_uv_rot_spin.step = 15.0
	_uv_rot_spin.value = 0.0
	_uv_rot_spin.suffix = "°"
	_uv_rot_spin.custom_minimum_size = Vector2(72.0, 0.0)
	_uv_rot_spin.tooltip_text = "Face UV Rotation (Degrees)"
	_uv_rot_spin.value_changed.connect(_on_uv_spin_changed)
	_face_opts_box.add_child(_uv_rot_spin)

	_uv_rot_90_btn = Button.new()
	_uv_rot_90_btn.text = "+90°"
	_uv_rot_90_btn.tooltip_text = "Rotate Selected Face UVs by +90 Degrees"
	_uv_rot_90_btn.pressed.connect(_on_uv_rot_90_pressed)
	_face_opts_box.add_child(_uv_rot_90_btn)

	_detach_faces_btn = Button.new()
	_detach_faces_btn.text = "Detach Faces"
	_detach_faces_btn.tooltip_text = "Detach Selected Faces into Sibling Brush (Alt+N)"
	_detach_faces_btn.pressed.connect(_on_detach_faces_pressed)
	_face_opts_box.add_child(_detach_faces_btn)

	_flip_normals_btn = Button.new()
	_flip_normals_btn.text = "Flip Normals"
	_flip_normals_btn.tooltip_text = "Invert winding normals on selected face or brush (F)"
	_flip_normals_btn.pressed.connect(_on_flip_normals_pressed)
	_face_opts_box.add_child(_flip_normals_btn)

	_quick_thicken_btn = Button.new()
	_quick_thicken_btn.text = "Quick Thicken"
	_quick_thicken_btn.tooltip_text = "Thicken selected face or brush by grid step (G)"
	_quick_thicken_btn.pressed.connect(_on_quick_thicken_pressed)
	_face_opts_box.add_child(_quick_thicken_btn)

	_delete_backfaces_check = CheckBox.new()
	_delete_backfaces_check.text = "Delete Backfaces"
	_delete_backfaces_check.button_pressed = false
	_delete_backfaces_check.tooltip_text = "Remove original backfaces during Quick Thicken"
	_delete_backfaces_check.toggled.connect(_on_delete_backfaces_toggled)
	_face_opts_box.add_child(_delete_backfaces_check)

	_merge_opts_box = HBoxContainer.new()
	_merge_opts_box.visible = false
	container.add_child(_merge_opts_box)

	_merge_brushes_btn = Button.new()
	_merge_brushes_btn.text = "Merge Brushes"
	_merge_brushes_btn.tooltip_text = "Merge Selected Brushes and Weld Seams (M)"
	_merge_brushes_btn.pressed.connect(_on_merge_brushes_pressed)
	_merge_opts_box.add_child(_merge_brushes_btn)

	_work_plane_opts_box = HBoxContainer.new()
	_work_plane_opts_box.visible = false
	container.add_child(_work_plane_opts_box)

	_work_plane_hint_lbl = Label.new()
	_work_plane_hint_lbl.text = ("Pick Work Plane: Click a face or press Enter (Esc/RMB to cancel)")
	_work_plane_opts_box.add_child(_work_plane_hint_lbl)

	_cancel_work_plane_btn = Button.new()
	_cancel_work_plane_btn.text = "Cancel"
	_cancel_work_plane_btn.tooltip_text = "Cancel Work Plane face picking (Esc)"
	_cancel_work_plane_btn.pressed.connect(_on_cancel_work_plane_pressed)
	_work_plane_opts_box.add_child(_cancel_work_plane_btn)


## Constructs the tabbed Prefabs browser and Selection Sets panel inside the bottom dock.
func _build_asset_list() -> void:
	_content_tabs = TabContainer.new()
	_content_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_tabs.custom_minimum_size = Vector2(0.0, 140.0)
	add_child(_content_tabs)

	var prefabs_tab: VBoxContainer = VBoxContainer.new()
	prefabs_tab.name = &"Prefabs"
	prefabs_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prefabs_tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_tabs.add_child(prefabs_tab)
	_content_tabs.set_tab_title(0, "Prefabs")

	_asset_list = MolotokAssetList.new()
	_asset_list.icon_mode = ItemList.ICON_MODE_TOP
	_asset_list.max_columns = 0
	_asset_list.same_column_width = true
	_asset_list.fixed_icon_size = Vector2i(THUMB_DEFAULT_PX, THUMB_DEFAULT_PX)
	_asset_list.fixed_column_width = THUMB_DEFAULT_PX + COLUMN_WIDTH_PAD
	_asset_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_asset_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_asset_list.custom_minimum_size = Vector2(0.0, 140.0)
	_asset_list.allow_rmb_select = true
	_asset_list.drag_started.connect(_on_asset_drag_started)
	_asset_list.item_clicked.connect(_on_asset_list_item_clicked)
	_asset_list.resized.connect(_on_asset_list_resized)
	var v_scroll: VScrollBar = _asset_list.get_v_scroll_bar()
	if is_instance_valid(v_scroll):
		v_scroll.value_changed.connect(_on_asset_list_scrolled)
	prefabs_tab.add_child(_asset_list)

	_build_selection_sets_tab()

	_asset_context_menu = PopupMenu.new()
	_asset_context_menu.add_item("Replace Selected", _CONTEXT_MENU_REPLACE_SELECTED_ID)
	_asset_context_menu.id_pressed.connect(_on_asset_context_menu_id_pressed)
	add_child(_asset_context_menu)


## Builds the Selection Sets tab alongside Prefabs inside [member _content_tabs].
func _build_selection_sets_tab() -> void:
	_selection_sets_panel = VBoxContainer.new()
	_selection_sets_panel.name = &"Selection Sets"
	_selection_sets_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_selection_sets_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_tabs.add_child(_selection_sets_panel)
	_content_tabs.set_tab_title(1, "Selection Sets")

	var action_bar: HFlowContainer = HFlowContainer.new()
	action_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_selection_sets_panel.add_child(action_bar)

	_set_name_edit = LineEdit.new()
	_set_name_edit.placeholder_text = "New selection set name..."
	_set_name_edit.custom_minimum_size = Vector2(180.0, 0.0)
	_set_name_edit.text_submitted.connect(_on_create_set_submitted)
	action_bar.add_child(_set_name_edit)

	_create_set_btn = Button.new()
	_create_set_btn.text = "Create Set"
	_create_set_btn.tooltip_text = "Create a Selection Set from the current 3D selection"
	_create_set_btn.pressed.connect(_on_create_set_pressed)
	action_bar.add_child(_create_set_btn)

	_add_to_set_btn = Button.new()
	_add_to_set_btn.text = "+ Add Selected"
	_add_to_set_btn.tooltip_text = "Add selected Node3D nodes to the active Selection Set"
	_add_to_set_btn.disabled = true
	_add_to_set_btn.pressed.connect(_on_add_to_set_pressed)
	action_bar.add_child(_add_to_set_btn)

	_remove_from_set_btn = Button.new()
	_remove_from_set_btn.text = "- Remove Selected"
	_remove_from_set_btn.tooltip_text = "Remove selected Node3D nodes from the active Selection Set"
	_remove_from_set_btn.disabled = true
	_remove_from_set_btn.pressed.connect(_on_remove_from_set_pressed)
	action_bar.add_child(_remove_from_set_btn)

	_select_set_btn = Button.new()
	_select_set_btn.text = "Select Members"
	_select_set_btn.tooltip_text = "Select all members of the active Selection Set"
	_select_set_btn.disabled = true
	_select_set_btn.pressed.connect(_on_select_set_pressed)
	action_bar.add_child(_select_set_btn)

	_rename_set_btn = Button.new()
	_rename_set_btn.text = "Rename"
	_rename_set_btn.tooltip_text = "Rename the active Selection Set"
	_rename_set_btn.disabled = true
	_rename_set_btn.pressed.connect(_on_rename_set_pressed)
	action_bar.add_child(_rename_set_btn)

	_delete_set_btn = Button.new()
	_delete_set_btn.text = "Delete"
	_delete_set_btn.tooltip_text = "Delete the active Selection Set"
	_delete_set_btn.disabled = true
	_delete_set_btn.pressed.connect(_on_delete_set_pressed)
	action_bar.add_child(_delete_set_btn)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_selection_sets_panel.add_child(scroll)

	_selection_sets_list = VBoxContainer.new()
	_selection_sets_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_selection_sets_list.add_theme_constant_override(&"separation", 2)
	scroll.add_child(_selection_sets_list)

	_selection_sets_empty_label = Label.new()
	_selection_sets_empty_label.text = (
		"No Selection Sets in this scene. " + "Select Node3D nodes and click Create Set."
	)
	_selection_sets_empty_label.modulate = Color(0.72, 0.72, 0.75, 0.85)
	_selection_sets_list.add_child(_selection_sets_empty_label)


## Updates the Selection Sets tab list with [param sets_data] and [param member_counts].
func set_selection_sets_ui(sets_data: Array[Dictionary], member_counts: Dictionary) -> void:
	_selection_sets_data = []
	for entry: Dictionary in sets_data:
		_selection_sets_data.append(entry.duplicate(true))
	_selection_set_counts = member_counts.duplicate(true)
	if not is_instance_valid(_selection_sets_list):
		return

	var valid_active: bool = false
	for entry: Dictionary in _selection_sets_data:
		if str(entry.get("id", "")) == _active_selection_set_id:
			valid_active = true
			break
	if not valid_active:
		_active_selection_set_id = (
			str(_selection_sets_data[0].get("id", ""))
			if not _selection_sets_data.is_empty()
			else ""
		)

	_selection_set_row_controls.clear()
	for child: Node in _selection_sets_list.get_children():
		if child != _selection_sets_empty_label:
			_selection_sets_list.remove_child(child)
			child.queue_free()

	var has_sets: bool = not _selection_sets_data.is_empty()
	if is_instance_valid(_selection_sets_empty_label):
		_selection_sets_empty_label.visible = not has_sets

	for entry: Dictionary in _selection_sets_data:
		var set_id: String = str(entry.get("id", ""))
		var set_name: String = str(entry.get("name", ""))
		var is_vis: bool = bool(entry.get("visible", true))
		var is_locked: bool = bool(entry.get("locked", false))
		var is_excluded: bool = bool(entry.get("exclude_from_export", false))
		var count: int = int(_selection_set_counts.get(set_id, 0))

		var row: HBoxContainer = HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override(&"separation", 6)

		var name_btn: Button = Button.new()
		name_btn.toggle_mode = true
		name_btn.button_pressed = set_id == _active_selection_set_id
		name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_btn.text = "%s (%d)" % [set_name, count]
		name_btn.tooltip_text = "Click to focus Selection Set '%s'" % set_name
		name_btn.pressed.connect(_on_selection_set_row_selected.bind(set_id))
		row.add_child(name_btn)

		var select_btn: Button = Button.new()
		select_btn.text = "Select"
		select_btn.tooltip_text = "Select all members of '%s'" % set_name
		select_btn.pressed.connect(_on_selection_set_row_select_members.bind(set_id))
		row.add_child(select_btn)

		var show_check: CheckBox = CheckBox.new()
		show_check.text = "Show"
		show_check.set_pressed_no_signal(is_vis)
		show_check.tooltip_text = "Show or hide members of '%s'" % set_name
		show_check.toggled.connect(_on_selection_set_flag_toggled.bind(set_id, "visible"))
		row.add_child(show_check)

		var lock_check: CheckBox = CheckBox.new()
		lock_check.text = "Lock"
		lock_check.set_pressed_no_signal(is_locked)
		lock_check.tooltip_text = "Lock or unlock members of '%s' in the viewport" % set_name
		lock_check.toggled.connect(_on_selection_set_flag_toggled.bind(set_id, "locked"))
		row.add_child(lock_check)

		var exclude_check: CheckBox = CheckBox.new()
		exclude_check.text = "Exclude Export"
		exclude_check.set_pressed_no_signal(is_excluded)
		exclude_check.tooltip_text = (
			"Strip members of '%s' during project export without editing the scene" % set_name
		)
		exclude_check.toggled.connect(
			_on_selection_set_flag_toggled.bind(set_id, "exclude_from_export")
		)
		row.add_child(exclude_check)

		_selection_sets_list.add_child(row)
		_selection_set_row_controls[set_id] = {
			"row": row,
			"name_btn": name_btn,
			"select_btn": select_btn,
			"show_check": show_check,
			"lock_check": lock_check,
			"exclude_check": exclude_check,
		}

	_sync_selection_set_action_buttons()


## Returns the currently active Selection Set ID in the Selection Sets tab.
func get_active_selection_set_id() -> String:
	return _active_selection_set_id


## Sets the active Selection Set ID in the Selection Sets tab.
func set_active_selection_set_id(set_id: String) -> void:
	_active_selection_set_id = set_id
	for id_key: Variant in _selection_set_row_controls:
		var controls: Dictionary = _selection_set_row_controls[id_key] as Dictionary
		var name_btn: Button = controls.get("name_btn", null) as Button
		if is_instance_valid(name_btn):
			name_btn.set_pressed_no_signal(str(id_key) == _active_selection_set_id)
	_sync_selection_set_action_buttons()


## Switches the dock content tab (0 = Prefabs, 1 = Selection Sets).
func set_active_content_tab(tab_index: int) -> void:
	if (
		is_instance_valid(_content_tabs)
		and tab_index >= 0
		and tab_index < _content_tabs.get_tab_count()
	):
		_content_tabs.current_tab = tab_index


func _sync_selection_set_action_buttons() -> void:
	var has_active: bool = not _active_selection_set_id.is_empty()
	if is_instance_valid(_add_to_set_btn):
		_add_to_set_btn.disabled = not has_active
	if is_instance_valid(_remove_from_set_btn):
		_remove_from_set_btn.disabled = not has_active
	if is_instance_valid(_select_set_btn):
		_select_set_btn.disabled = not has_active
	if is_instance_valid(_rename_set_btn):
		_rename_set_btn.disabled = not has_active
	if is_instance_valid(_delete_set_btn):
		_delete_set_btn.disabled = not has_active


func _on_select_similar_pressed() -> void:
	select_similar_requested.emit()


func _on_create_set_pressed() -> void:
	var name_text: String = (
		_set_name_edit.text.strip_edges() if is_instance_valid(_set_name_edit) else ""
	)
	if is_instance_valid(_set_name_edit):
		_set_name_edit.clear()
	selection_set_create_requested.emit(name_text)


func _on_create_set_submitted(_text: String) -> void:
	_on_create_set_pressed()


func _on_add_to_set_pressed() -> void:
	if not _active_selection_set_id.is_empty():
		selection_set_add_selected_requested.emit(_active_selection_set_id)


func _on_remove_from_set_pressed() -> void:
	if not _active_selection_set_id.is_empty():
		selection_set_remove_selected_requested.emit(_active_selection_set_id)


func _on_select_set_pressed() -> void:
	if not _active_selection_set_id.is_empty():
		selection_set_select_members_requested.emit(_active_selection_set_id)


func _on_rename_set_pressed() -> void:
	if _active_selection_set_id.is_empty():
		return
	var current_name: String = ""
	for entry: Dictionary in _selection_sets_data:
		if str(entry.get("id", "")) == _active_selection_set_id:
			current_name = str(entry.get("name", ""))
			break
	if not is_instance_valid(_rename_set_dialog):
		_rename_set_dialog = ConfirmationDialog.new()
		_rename_set_dialog.title = "Rename Selection Set"
		_rename_set_dialog.min_size = Vector2i(320, 110)
		_rename_set_edit = LineEdit.new()
		_rename_set_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_rename_set_edit.text_submitted.connect(_on_rename_set_dialog_submitted)
		_rename_set_dialog.add_child(_rename_set_edit)
		_rename_set_dialog.confirmed.connect(_on_rename_set_dialog_confirmed)
		add_child(_rename_set_dialog)
	_pending_rename_set_id = _active_selection_set_id
	if is_instance_valid(_rename_set_edit):
		_rename_set_edit.text = current_name
		_rename_set_edit.select_all()
	_rename_set_dialog.popup_centered()
	if is_instance_valid(_rename_set_edit):
		_rename_set_edit.grab_focus()


func _on_rename_set_dialog_confirmed() -> void:
	var target_id: String = _pending_rename_set_id
	_pending_rename_set_id = ""
	if target_id.is_empty() or not is_instance_valid(_rename_set_edit):
		return
	var new_name: String = _rename_set_edit.text.strip_edges()
	if not new_name.is_empty():
		selection_set_rename_requested.emit(target_id, new_name)


func _on_rename_set_dialog_submitted(_text: String) -> void:
	if is_instance_valid(_rename_set_dialog):
		_rename_set_dialog.hide()
	_on_rename_set_dialog_confirmed()


func _on_delete_set_pressed() -> void:
	if not _active_selection_set_id.is_empty():
		selection_set_delete_requested.emit(_active_selection_set_id)


func _on_selection_set_row_selected(set_id: String) -> void:
	set_active_selection_set_id(set_id)


func _on_selection_set_row_select_members(set_id: String) -> void:
	set_active_selection_set_id(set_id)
	selection_set_select_members_requested.emit(set_id)


func _on_selection_set_flag_toggled(enabled: bool, set_id: String, flag_name: String) -> void:
	set_active_selection_set_id(set_id)
	selection_set_flag_toggled.emit(set_id, flag_name, enabled)


## Scans the active root preset, refreshes category items, and repopulates the grid.
func _refresh_catalog(clear_previews: bool) -> void:
	if clear_previews:
		_preview_cache.clear()
		if is_instance_valid(_thumb_renderer):
			_thumb_renderer.clear_disk_cache()
	var prev_root_id: String = _get_selected_root_id()
	_rebuild_root_options(prev_root_id)
	var root_id: String = _get_selected_root_id()
	_catalog_scan_count += 1
	_catalog_loaded = true
	_current_entries = MolotokCatalog.scan_root(root_id)
	_populate_categories(_get_type_filtered_entries())
	_populate_asset_list()


## Rebuilds the root dropdown from [method MolotokCatalog.get_root_presets], preserving selection.
func _rebuild_root_options(preferred_root_id: String = "") -> void:
	if not is_instance_valid(_root_option):
		return
	var target_id: String = preferred_root_id
	if target_id.is_empty():
		target_id = MolotokCatalog.ROOT_ALL
	_root_option.clear()
	var presets: Array[Dictionary] = MolotokCatalog.get_root_presets()
	var select_idx: int = 0
	for idx: int in range(presets.size()):
		var preset: Dictionary = presets[idx]
		var label: String = MolotokGeometryUtils.get_str(preset, "label")
		var root_id: String = MolotokGeometryUtils.get_str(preset, "id")
		_root_option.add_item(label, idx)
		_root_option.set_item_metadata(idx, root_id)
		if root_id == target_id:
			select_idx = idx
	if _root_option.item_count > 0:
		_root_option.select(select_idx)


## Rebuilds the category OptionButton from scanned [param entries].
func _populate_categories(entries: Array[Dictionary]) -> void:
	if not is_instance_valid(_category_option):
		return
	var prev_cat: String = ""
	if _category_option.selected > 0:
		prev_cat = _category_option.get_item_text(_category_option.selected)
	_category_option.clear()
	_category_option.add_item("All Categories", 0)
	var categories: Array[String] = MolotokCatalog.extract_categories(entries)
	var select_idx: int = 0
	for idx: int in range(categories.size()):
		var cat: String = categories[idx]
		var item_idx: int = idx + 1
		_category_option.add_item(cat, item_idx)
		if cat == prev_cat:
			select_idx = item_idx
	_category_option.select(select_idx)


## Filters current catalog entries and populates [member _asset_list] items.
func _populate_asset_list() -> void:
	if not is_instance_valid(_asset_list):
		return
	_asset_list.clear()
	_asset_list.clear_unavailable_paths()
	var selected_cat: String = "All Categories"
	if is_instance_valid(_category_option) and _category_option.selected >= 0:
		selected_cat = _category_option.get_item_text(_category_option.selected)
	var selected_type: String = _get_selected_asset_type()
	var query: String = _search_edit.text if is_instance_valid(_search_edit) else ""
	var show_unavailable: bool = is_show_unavailable_enabled()
	var filtered: Array[Dictionary] = MolotokCatalog.filter_entries(
		_current_entries, selected_cat, query, selected_type, show_unavailable
	)
	if is_instance_valid(_thumb_renderer):
		_thumb_renderer.clear_queue()
	_queued_paths.clear()
	_last_queued_window = Vector2i(-1, -1)
	var v_scroll: VScrollBar = _asset_list.get_v_scroll_bar()
	if is_instance_valid(v_scroll):
		v_scroll.set_value_no_signal(0.0)

	var available_count: int = 0
	for scanned_entry: Dictionary in _current_entries:
		if MolotokCatalog.is_entry_available(scanned_entry):
			available_count += 1
	var unavailable_count: int = _current_entries.size() - available_count
	var hidden_count: int = 0 if show_unavailable else unavailable_count

	for entry: Dictionary in filtered:
		var path: String = MolotokGeometryUtils.get_str(entry, "path")
		var entry_name: String = MolotokGeometryUtils.get_str(entry, "name")
		var cat: String = MolotokGeometryUtils.get_str(entry, "category")
		var root_lbl: String = MolotokGeometryUtils.get_str(entry, "root_label")
		var resource_kind: String = MolotokGeometryUtils.get_str(entry, "resource_kind")
		var is_available: bool = MolotokCatalog.is_entry_available(entry)
		var icon_tex: Texture2D = _get_fallback_icon_for_entry(entry)
		if _preview_cache.has(path):
			icon_tex = _preview_cache[path]
		if is_available:
			var item_idx: int = _asset_list.add_item(entry_name, icon_tex)
			_asset_list.set_item_metadata(item_idx, path)
			_asset_list.set_path_unavailable(path, false)
			var drag_hint: String = (
				"Drag onto a 3D mesh surface"
				if resource_kind == "material"
				else "Drag into 3D viewport"
			)
			_asset_list.set_item_tooltip(
				item_idx, "%s (%s - %s)\n%s\n%s" % [entry_name, root_lbl, cat, drag_hint, path]
			)
		else:
			var availability: String = MolotokGeometryUtils.get_str(entry, "availability")
			var display_name: String = "%s %s" % [get_unavailable_badge(availability), entry_name]
			var item_idx: int = _asset_list.add_item(display_name, icon_tex)
			_asset_list.set_item_metadata(item_idx, path)
			_asset_list.set_path_unavailable(path, true)
			_asset_list.set_item_custom_fg_color(item_idx, UNAVAILABLE_TEXT_COLOR)
			_asset_list.set_item_icon_modulate(item_idx, UNAVAILABLE_ICON_MODULATE)
			_asset_list.set_item_tooltip(item_idx, format_unavailable_tooltip(entry))

	if is_instance_valid(_status_label):
		if show_unavailable:
			_status_label.text = (
				"%d shown (%d available, %d unavailable, 0 hidden)"
				% [filtered.size(), available_count, unavailable_count]
			)
		else:
			_status_label.text = (
				"%d shown (%d available, %d hidden)"
				% [filtered.size(), available_count, hidden_count]
			)
	_queue_visible_thumbnails()


## Queues thumbnails only for uncached items inside the current visible scroll window plus overscan.
func _queue_visible_thumbnails() -> void:
	if not is_visible_in_tree():
		return
	if not is_instance_valid(_asset_list) or not is_instance_valid(_thumb_renderer):
		return
	var win: Vector2i = get_visible_item_window()
	if win == _last_queued_window:
		return
	_last_queued_window = win
	if win.y <= win.x:
		_thumb_renderer.clear_queue()
		_queued_paths.clear()
		return

	var wanted_paths: Dictionary[String, bool] = {}
	var ordered_wanted: Array[String] = []
	for idx: int in range(win.x, win.y):
		var raw_meta: Variant = _asset_list.get_item_metadata(idx)
		var path: String = raw_meta if raw_meta is String else ""
		if path.is_empty() or _preview_cache.has(path):
			continue
		if not wanted_paths.has(path):
			wanted_paths[path] = true
			ordered_wanted.append(path)

	_thumb_renderer.retain_only(wanted_paths)
	var stale_keys: Array[String] = []
	for queued_path: String in _queued_paths:
		if not wanted_paths.has(queued_path):
			stale_keys.append(queued_path)
	for stale_path: String in stale_keys:
		_queued_paths.erase(stale_path)

	for path: String in ordered_wanted:
		if _queued_paths.has(path):
			continue
		_queued_paths[path] = true
		_thumb_renderer.request_thumbnail(path)


## Returns the currently selected root preset identifier.
func _get_selected_root_id() -> String:
	if not is_instance_valid(_root_option) or _root_option.selected < 0:
		return MolotokCatalog.ROOT_ALL
	var raw_meta: Variant = _root_option.get_item_metadata(_root_option.selected)
	if raw_meta is String:
		return raw_meta
	return MolotokCatalog.ROOT_ALL


## Returns the currently selected asset type filter string.
func _get_selected_asset_type() -> String:
	if not is_instance_valid(_type_option) or _type_option.selected < 0:
		return MolotokCatalog.TYPE_ALL
	return _type_option.get_item_text(_type_option.selected)


## Returns [member _current_entries] narrowed by the active asset type and availability filters.
func _get_type_filtered_entries() -> Array[Dictionary]:
	return (
		MolotokCatalog
		. filter_entries(
			_current_entries,
			"All Categories",
			"",
			_get_selected_asset_type(),
			is_show_unavailable_enabled(),
		)
	)


## Returns an appropriate editor fallback icon for [param entry] before its thumbnail renders.
func _get_fallback_icon_for_entry(entry: Dictionary) -> Texture2D:
	var resource_kind: String = MolotokGeometryUtils.get_str(entry, "resource_kind")
	if resource_kind == "material":
		var mat_icon: Texture2D = _get_editor_icon(&"StandardMaterial3D")
		if is_instance_valid(mat_icon):
			return mat_icon
	var entry_path: String = MolotokGeometryUtils.get_str(entry, "path").to_lower()
	if entry_path.contains("/triggers/"):
		var area_icon: Texture2D = _get_editor_icon(&"Area3D")
		if is_instance_valid(area_icon):
			return area_icon
	return _get_fallback_icon()


## Returns the editor PackedScene icon as a fallback thumbnail when available.
func _get_fallback_icon() -> Texture2D:
	return _get_editor_icon(&"PackedScene")


## Safely fetches an EditorIcons theme icon when running inside the editor scene tree.
func _get_editor_icon(icon_name: StringName) -> Texture2D:
	if Engine.is_editor_hint() and is_inside_tree():
		if has_theme_icon(icon_name, &"EditorIcons"):
			return get_theme_icon(icon_name, &"EditorIcons")
	return null


## Callback invoked when [MolotokThumbnailRenderer] delivers a 3D prefab thumbnail.
func _on_thumbnail_ready(scene_path: String, tex: Texture2D) -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	if not is_instance_valid(_asset_list) or not is_instance_valid(tex):
		return
	_preview_cache[scene_path] = tex
	_queued_paths.erase(scene_path)
	var count: int = _asset_list.item_count
	for idx: int in range(count):
		var raw_meta: Variant = _asset_list.get_item_metadata(idx)
		var item_path: String = raw_meta if raw_meta is String else ""
		if item_path == scene_path:
			_asset_list.set_item_icon(idx, tex)


func _on_root_selected(_index: int) -> void:
	_refresh_catalog(false)


func _on_type_selected(_index: int) -> void:
	_populate_categories(_get_type_filtered_entries())
	_populate_asset_list()


func _on_category_selected(_index: int) -> void:
	_populate_asset_list()


func _on_search_changed(_new_text: String) -> void:
	_populate_asset_list()


func _on_show_unavailable_toggled(toggled_on: bool) -> void:
	_show_unavailable_checked = toggled_on
	_populate_categories(_get_type_filtered_entries())
	_populate_asset_list()


func _on_grid_dec_pressed() -> void:
	var next_step: float = MolotokGridMath.step_grid_preset(_current_grid_step, -1)
	set_grid_step_ui(next_step)
	grid_step_changed.emit(next_step)


func _on_grid_inc_pressed() -> void:
	var next_step: float = MolotokGridMath.step_grid_preset(_current_grid_step, 1)
	set_grid_step_ui(next_step)
	grid_step_changed.emit(next_step)


func _on_grid_option_selected(index: int) -> void:
	if index < 0 or index >= MolotokGridMath.GRID_PRESETS.size():
		return
	var step_val: float = MolotokGridMath.GRID_PRESETS[index]
	_current_grid_step = step_val
	grid_step_changed.emit(step_val)


func _on_sync_snap_toggled(toggled_on: bool) -> void:
	sync_snap_toggled.emit(toggled_on)


func _on_reset_work_plane_pressed() -> void:
	reset_work_plane_requested.emit()


func _on_cancel_work_plane_pressed() -> void:
	cancel_work_plane_pick_requested.emit()


func _on_align_normal_toggled(toggled_on: bool) -> void:
	align_normal_toggled.emit(toggled_on)


func _on_drop_to_floor_pressed() -> void:
	drop_to_floor_requested.emit()


func _on_visibility_changed() -> void:
	if not is_inside_tree():
		return
	if is_visible_in_tree():
		if is_instance_valid(_thumb_renderer):
			_thumb_renderer.set_paused(false)
		if not _catalog_loaded:
			_refresh_catalog(false)
		else:
			_last_queued_window = Vector2i(-1, -1)
			_queue_visible_thumbnails()
	else:
		if is_instance_valid(_thumb_renderer):
			_thumb_renderer.set_paused(true)
		_queued_paths.clear()
		_last_queued_window = Vector2i(-1, -1)


func _on_asset_list_scrolled(_value: float) -> void:
	_queue_visible_thumbnails()


func _on_asset_list_resized() -> void:
	_queue_visible_thumbnails()


func _on_thumb_size_changed(value: float) -> void:
	if not is_instance_valid(_asset_list):
		return
	var icon_px: int = clampi(int(value), THUMB_MIN_PX, THUMB_MAX_PX)
	if is_instance_valid(_thumb_size_label):
		_thumb_size_label.text = "Thumbnail Size: %dpx" % icon_px
	_asset_list.fixed_icon_size = Vector2i(icon_px, icon_px)
	_asset_list.fixed_column_width = icon_px + COLUMN_WIDTH_PAD
	_last_queued_window = Vector2i(-1, -1)
	_queue_visible_thumbnails()


func _on_more_pressed() -> void:
	if not is_instance_valid(_more_popup) or not is_instance_valid(_more_btn):
		return
	if _more_popup.visible:
		_more_popup.hide()
		return
	var btn_pos: Vector2 = _more_btn.get_screen_position()
	var btn_size: Vector2 = _more_btn.size
	_more_popup.position = Vector2i(
		int(btn_pos.x),
		int(btn_pos.y + btn_size.y),
	)
	_more_popup.reset_size()
	_more_popup.popup()


func _hide_more_popup() -> void:
	if is_instance_valid(_more_popup) and _more_popup.visible:
		_more_popup.hide()


func _on_four_view_toggled(toggled_on: bool) -> void:
	_four_view_checked = toggled_on
	hammer_four_view_toggled.emit(toggled_on)


func _on_reset_ortho_pressed() -> void:
	_hide_more_popup()
	reset_ortho_requested.emit()


func _on_ortho_mode_selected(index: int) -> void:
	ortho_shading_changed.emit(index)


func _on_refresh_pressed() -> void:
	_hide_more_popup()
	_refresh_catalog(true)


func _on_clip_keep_selected(index: int) -> void:
	clip_keep_mode_changed.emit(index)


func _on_halve_v_pressed() -> void:
	halve_vertical_requested.emit()


func _on_halve_h_pressed() -> void:
	halve_horizontal_requested.emit()


func _on_apply_arc_pressed() -> void:
	var arch_h: float = (
		float(_arch_height_spin.value) if is_instance_valid(_arch_height_spin) else 0.5
	)
	var arch_steps: int = int(_arch_steps_spin.value) if is_instance_valid(_arch_steps_spin) else 8
	apply_arch_requested.emit(arch_h, arch_steps)


func _on_subdivide_edge_pressed() -> void:
	subdivide_edge_requested.emit()


func _on_dissolve_edge_pressed() -> void:
	dissolve_edge_requested.emit()


func _on_connect_or_loop_cut_pressed() -> void:
	connect_or_loop_cut_requested.emit()


func _on_bridge_edges_pressed() -> void:
	bridge_edges_requested.emit()


func _on_delete_face_pressed() -> void:
	delete_face_requested.emit()


func _on_detach_faces_pressed() -> void:
	detach_faces_requested.emit()


func _on_merge_brushes_pressed() -> void:
	merge_brushes_requested.emit()


func _on_flip_normals_pressed() -> void:
	flip_normals_requested.emit()


func _on_quick_thicken_pressed() -> void:
	quick_thicken_requested.emit(is_thicken_delete_backfaces_enabled())


func _on_delete_backfaces_toggled(toggled_on: bool) -> void:
	thicken_delete_backfaces_toggled.emit(toggled_on)


func _on_active_material_picker_changed(resource: Resource) -> void:
	if _updating_material_ui:
		return
	var mat: Material = resource as Material
	_active_material = mat
	active_material_changed.emit(mat)


func _on_texture_lock_toggled(toggled_on: bool) -> void:
	_texture_lock_checked = toggled_on
	texture_lock_toggled.emit(toggled_on)


func _on_show_tool_faces_toggled(toggled_on: bool) -> void:
	_show_tool_faces_checked = toggled_on
	show_tool_faces_toggled.emit(toggled_on)


func _on_apply_material_pressed() -> void:
	apply_material_requested.emit()


func _on_nodraw_preset_pressed() -> void:
	_emit_tool_material_preset(MolotokBrush.TOOL_NODRAW_MATERIAL)


func _on_shadow_blocker_preset_pressed() -> void:
	_emit_tool_material_preset(MolotokBrush.TOOL_SHADOW_BLOCKER_MATERIAL)


func _on_player_clip_preset_pressed() -> void:
	_emit_tool_material_preset(MolotokBrush.TOOL_PLAYER_CLIP_MATERIAL)


func _emit_tool_material_preset(mat: Material) -> void:
	set_active_material_ui(mat)
	tool_material_preset_requested.emit(mat)


func _on_align_uv_pressed() -> void:
	align_uv_requested.emit()


func _on_uv_spin_changed(_value: float) -> void:
	if _updating_uv_ui:
		return
	var sx: float = float(_uv_scale_x_spin.value) if is_instance_valid(_uv_scale_x_spin) else 1.0
	var sy: float = float(_uv_scale_y_spin.value) if is_instance_valid(_uv_scale_y_spin) else 1.0
	var safe_scale: Vector2 = MolotokBrush.sanitize_uv_scale(Vector2(sx, sy))
	if safe_scale.x != sx and is_instance_valid(_uv_scale_x_spin):
		_updating_uv_ui = true
		_uv_scale_x_spin.set_value_no_signal(safe_scale.x)
		_updating_uv_ui = false
	if safe_scale.y != sy and is_instance_valid(_uv_scale_y_spin):
		_updating_uv_ui = true
		_uv_scale_y_spin.set_value_no_signal(safe_scale.y)
		_updating_uv_ui = false
	var ox: float = float(_uv_offset_x_spin.value) if is_instance_valid(_uv_offset_x_spin) else 0.0
	var oy: float = float(_uv_offset_y_spin.value) if is_instance_valid(_uv_offset_y_spin) else 0.0
	var rot_deg: float = float(_uv_rot_spin.value) if is_instance_valid(_uv_rot_spin) else 0.0
	face_uv_changed.emit(safe_scale, Vector2(ox, oy), rot_deg)


func _on_uv_shift_left_pressed() -> void:
	uv_shift_requested.emit(Vector2(-1.0, 0.0))


func _on_uv_shift_right_pressed() -> void:
	uv_shift_requested.emit(Vector2(1.0, 0.0))


func _on_uv_shift_down_pressed() -> void:
	uv_shift_requested.emit(Vector2(0.0, -1.0))


func _on_uv_shift_up_pressed() -> void:
	uv_shift_requested.emit(Vector2(0.0, 1.0))


func _on_uv_rot_90_pressed() -> void:
	uv_rotate_step_requested.emit(90.0)


func _on_fit_uv_pressed() -> void:
	fit_uv_requested.emit()


func _on_peel_uv_u_pressed() -> void:
	peel_uv_requested.emit(true)


func _on_peel_uv_v_pressed() -> void:
	peel_uv_requested.emit(false)


func _on_save_prefab_pressed() -> void:
	_hide_more_popup()
	save_prefab_requested.emit()


func _on_play_from_camera_pressed() -> void:
	play_from_camera_requested.emit()


func _on_shortcuts_pressed() -> void:
	_hide_more_popup()
	shortcuts_dialog_requested.emit()


func _on_asset_drag_started(scene_path: String) -> void:
	prefab_drag_started.emit(scene_path)


func _on_asset_list_item_clicked(
	index: int,
	at_position: Vector2,
	mouse_button_index: int,
) -> void:
	if mouse_button_index != MOUSE_BUTTON_RIGHT:
		return
	if not is_instance_valid(_asset_list) or index < 0 or index >= _asset_list.item_count:
		return
	var raw_meta: Variant = _asset_list.get_item_metadata(index)
	var asset_path: String = raw_meta if raw_meta is String else ""
	if asset_path.is_empty() or not is_instance_valid(_asset_context_menu):
		return

	var is_scene: bool = is_replaceable_scene_asset(asset_path)
	var item_idx: int = _asset_context_menu.get_item_index(_CONTEXT_MENU_REPLACE_SELECTED_ID)
	if item_idx >= 0:
		_asset_context_menu.set_item_disabled(item_idx, not is_scene)
	if is_scene:
		_context_menu_asset_path = asset_path
	else:
		_context_menu_asset_path = ""
		set_status_message("Replace Selected is only available for scene assets (not materials)")

	var popup_pos: Vector2i = Vector2i(_asset_list.get_screen_position() + at_position)
	_asset_context_menu.position = popup_pos
	_asset_context_menu.reset_size()
	_asset_context_menu.popup()


func _on_asset_context_menu_id_pressed(id: int) -> void:
	if id != _CONTEXT_MENU_REPLACE_SELECTED_ID:
		return
	if _context_menu_asset_path.is_empty():
		set_status_message("Replace Selected is only available for scene assets (not materials)")
		return
	var target_path: String = _context_menu_asset_path
	_context_menu_asset_path = ""
	replace_selected_requested.emit(target_path)


func _on_save_dialog_confirmed() -> void:
	if not is_instance_valid(_save_name_edit):
		return
	save_prefab_confirmed.emit(_save_name_edit.text)


func _on_save_dialog_text_submitted(_text: String) -> void:
	if is_instance_valid(_save_dialog):
		_save_dialog.hide()
	_on_save_dialog_confirmed()


func _on_overwrite_dialog_confirmed() -> void:
	var prefab_name: String = _pending_overwrite_name
	_pending_overwrite_name = ""
	save_prefab_overwrite_confirmed.emit(prefab_name)


func _on_overwrite_dialog_canceled() -> void:
	_pending_overwrite_name = ""
	save_prefab_overwrite_canceled.emit()


class MolotokAssetList:
	extends ItemList
	## ItemList subclass supporting native Godot drag-and-drop of scene and material file paths.

	## Emitted before returning drag payload so any active ghost placer is cancelled cleanly.
	signal drag_started(scene_path: String)

	var _unavailable_by_path: Dictionary[String, bool] = {}

	## Clears cached per-path unavailability flags before repopulating the list.
	func clear_unavailable_paths() -> void:
		_unavailable_by_path.clear()

	## Records whether [param asset_path] should be blocked from drag-and-drop.
	func set_path_unavailable(asset_path: String, unavailable: bool) -> void:
		if not asset_path.is_empty():
			_unavailable_by_path[asset_path] = unavailable

	## Returns true if the item at [param idx] is unavailable and must not be dragged.
	func is_item_unavailable(idx: int) -> bool:
		if idx < 0 or idx >= item_count:
			return true
		var raw_meta: Variant = get_item_metadata(idx)
		var asset_path: String = raw_meta if raw_meta is String else ""
		if asset_path.is_empty():
			return true
		if _unavailable_by_path.has(asset_path):
			return _unavailable_by_path[asset_path]
		var avail: Dictionary = MolotokCatalog.evaluate_asset_availability(asset_path)
		var unavailable: bool = not MolotokGeometryUtils.get_bool(avail, "ok", false)
		_unavailable_by_path[asset_path] = unavailable
		return unavailable

	## Builds the native Godot files drag payload for [param asset_path] without temporary staging.
	static func build_drag_payload(asset_path: String) -> Dictionary:
		return {"type": "files", "files": PackedStringArray([asset_path])}

	## Returns native files drag payload for the asset item under [param at_position].
	func _get_drag_data(at_position: Vector2) -> Variant:
		var idx: int = get_item_at_position(at_position, true)
		if idx < 0:
			return null
		if is_item_unavailable(idx):
			return null
		var raw_meta: Variant = get_item_metadata(idx)
		var asset_path: String = raw_meta if raw_meta is String else ""
		if asset_path.is_empty():
			return null
		drag_started.emit(asset_path)
		var preview_lbl: Label = Label.new()
		preview_lbl.text = asset_path.get_file()
		set_drag_preview(preview_lbl)
		return build_drag_payload(asset_path)
