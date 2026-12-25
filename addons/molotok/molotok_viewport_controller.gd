@tool
class_name MolotokViewportController
extends RefCounted
## Manages Hammer-style 4-viewport layout, ortho shading, grid overlays, and snap sync.

## Shading modes for orthogonal Hammer viewports and single-viewport preview.
enum OrthoShadingMode { SOLID_UNSHADED, CLAY_GREY, LIT, WIREFRAME }

## Viewport indices managed for Top, Front, and Right orthogonal views.
const ORTHO_VIEWPORT_INDICES: Array[int] = [1, 2, 3]

## All 3D editor viewport indices checked when refreshing orthogonal overlays.
const ALL_VIEWPORT_INDICES: Array[int] = [0, 1, 2, 3]

## Labels corresponding to orthogonal viewport indices 1, 2, and 3.
const ORTHO_VIEW_LABELS: Array[String] = ["Top", "Front", "Right"]

## Dark Hammer slate background color for crisp orthogonal grid and wireframe contrast.
const ORTHO_BG_COLOR: Color = Color(0.06, 0.07, 0.09)

## Minimum cursor drag distance in pixels before RMB switches from click to 1:1 ortho pan.
const RMB_PAN_DRAG_THRESHOLD_PX: float = 4.0

## Menu item labels used to toggle viewport rotation lock in Godot's 3D viewport menu.
const LOCK_ROTATION_LABELS: Array[String] = ["Lock Rotation", "Lock View Rotation"]

## Menu item labels used to toggle 3D editor gizmos in Game View mode.
const VIEW_GIZMOS_LABELS: Array[String] = ["View Gizmos", "Show Gizmos"]

## Menu item labels used to toggle the 3D editor world grid in Game View mode.
const VIEW_GRID_LABELS: Array[String] = ["View Grid", "Show Grid"]

## Menu item labels used to toggle the 3D editor world origin gizmo in Game View mode.
const VIEW_ORIGIN_LABELS: Array[String] = ["View Origin", "Show Origin"]

var _four_view_active: bool = false
var _game_view_active: bool = false
var _wireframe_overlay_active: bool = false
var _ortho_shading_mode: OrthoShadingMode = OrthoShadingMode.SOLID_UNSHADED
var _grid_step: float = 0.25
var _shared_ortho_env: Environment = null
var _overlays: Array[MolotokOrthoGridOverlay] = []
var _overlay_by_vp_id: Dictionary[int, MolotokOrthoGridOverlay] = {}
var _saved_environments: Dictionary[int, Environment] = {}
var _saved_debug_draws: Dictionary[int, int] = {}
var _saved_lock_rotations: Dictionary[int, bool] = {}
var _saved_game_view_checks: Dictionary[String, bool] = {}
var _saved_wireframe_debug_draws: Dictionary[int, int] = {}

var _synthetic_pan_active: bool = false
var _rmb_down: bool = false
var _rmb_dragging: bool = false
var _rmb_short_click: bool = false
var _rmb_start_pos: Vector2 = Vector2.ZERO
var _rmb_cam_id: int = 0
var _pan_gain: float = 1.0
var _pan_probe_pending: bool = false
var _pan_probe_cam_pos: Vector3 = Vector3.ZERO
var _pan_probe_expected_world: Vector3 = Vector3.ZERO


## Switches Godot 3D editor between single viewport and Hammer 4-view layout.
func set_hammer_four_view(enabled: bool) -> bool:
	if not Engine.is_editor_hint():
		return false
	var node_3d_editor: Node = _find_node_3d_editor()
	if not is_instance_valid(node_3d_editor):
		return false
	var view_btn: MenuButton = _find_menu_button_by_text(node_3d_editor, "View")
	if not is_instance_valid(view_btn):
		return false

	if enabled:
		_save_all_ortho_states()
		_restore_single_vp0_debug_draw()
		var triggered: bool = _trigger_menu_button_item(view_btn, ["4 Viewports"])
		if not triggered:
			return false
		_four_view_active = true
		Callable(self, &"_apply_four_view_layout").call_deferred()
		return true

	_four_view_active = false
	_remove_overlays()
	_restore_all_ortho_states()
	var single_ok: bool = _trigger_menu_button_item(view_btn, ["1 Viewport"])
	Callable(self, &"refresh_overlays").call_deferred()
	return single_ok


## Sets shading mode for orthogonal viewports (and viewport 0 in 1-view) immediately.
func set_ortho_shading_mode(mode: int) -> void:
	if mode == int(OrthoShadingMode.CLAY_GREY):
		_ortho_shading_mode = OrthoShadingMode.CLAY_GREY
	elif mode == int(OrthoShadingMode.LIT):
		_ortho_shading_mode = OrthoShadingMode.LIT
	elif mode == int(OrthoShadingMode.WIREFRAME):
		_ortho_shading_mode = OrthoShadingMode.WIREFRAME
	else:
		_ortho_shading_mode = OrthoShadingMode.SOLID_UNSHADED

	if not Engine.is_editor_hint():
		return
	var target_draw: Viewport.DebugDraw = _debug_draw_for_mode(_ortho_shading_mode)
	if _four_view_active:
		for vp_idx: int in ORTHO_VIEWPORT_INDICES:
			var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
			if is_instance_valid(vp):
				_save_viewport_state(vp_idx, vp)
				vp.debug_draw = target_draw
		return

	var vp0: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	if is_instance_valid(vp0):
		_save_viewport_state(0, vp0)
		vp0.debug_draw = target_draw


## Re-snaps Top/Front/Right orthogonal viewports (or cardinalizes 1-view ortho) and locks roll.
func reset_ortho_views() -> void:
	if not Engine.is_editor_hint():
		return
	if _four_view_active:
		_apply_four_view_layout()
		return
	var vp0: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	if not is_instance_valid(vp0):
		return
	var cam0: Camera3D = vp0.get_camera_3d()
	if not is_instance_valid(cam0) or cam0.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return
	var vp0_menu: MenuButton = _find_viewport_menu_button(vp0)
	if is_instance_valid(vp0_menu):
		var back_axis: Vector3 = cam0.global_transform.basis.z.normalized()
		var targets: Array[String] = _get_closest_cardinal_menu_targets(back_axis)
		_trigger_menu_button_item(vp0_menu, targets)
		_ensure_viewport_projection(vp0, vp0_menu, true)
	refresh_overlays()


## Intercepts RMB drag in orthogonal cameras for calibrated 1:1 mouse-tracking pan.
func handle_3d_gui_input(
	cam: Camera3D,
	event: InputEvent,
	has_active_drag: bool = false,
) -> int:
	if _synthetic_pan_active or not Engine.is_editor_hint() or not is_instance_valid(cam):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if cam.projection != Camera3D.PROJECTION_ORTHOGONAL:
		if _rmb_down:
			_reset_rmb_pan_state()
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_RIGHT:
			return EditorPlugin.AFTER_GUI_INPUT_PASS
		if mb.pressed:
			if (
				has_active_drag
				or mb.ctrl_pressed
				or mb.shift_pressed
				or mb.alt_pressed
				or mb.meta_pressed
			):
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			_rmb_down = true
			_rmb_dragging = false
			_rmb_short_click = false
			_rmb_start_pos = mb.position
			_rmb_cam_id = cam.get_instance_id()
			_pan_probe_pending = false
			return EditorPlugin.AFTER_GUI_INPUT_STOP

		if not _rmb_down:
			return EditorPlugin.AFTER_GUI_INPUT_PASS
		var was_dragging: bool = _rmb_dragging
		_reset_rmb_pan_state()
		if was_dragging:
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		_rmb_short_click = true
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventMouseMotion and _rmb_down:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		if cam.get_instance_id() != _rmb_cam_id:
			_reset_rmb_pan_state()
			return EditorPlugin.AFTER_GUI_INPUT_PASS
		if not _rmb_dragging:
			if motion.position.distance_to(_rmb_start_pos) < RMB_PAN_DRAG_THRESHOLD_PX:
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			_rmb_dragging = true
			var first_rel: Vector2 = motion.position - _rmb_start_pos
			_dispatch_calibrated_ortho_pan(cam, motion, first_rel)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		_dispatch_calibrated_ortho_pan(cam, motion, motion.relative)
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Returns true once if the last RMB interaction was a short (<4px) click, then clears the flag.
func consume_short_rmb_click() -> bool:
	var was_short: bool = _rmb_short_click
	_rmb_short_click = false
	return was_short


## Updates grid step on all mounted orthogonal grid overlays.
func set_grid_step(step: float) -> void:
	_grid_step = maxf(step, 0.01)
	if Engine.is_editor_hint() and _overlays.is_empty():
		refresh_overlays()
	for overlay: MolotokOrthoGridOverlay in _overlays:
		if is_instance_valid(overlay):
			overlay.set_grid_step(_grid_step)


## Mounts or refreshes grid overlays across all editor viewports for manual or 4-view ortho.
func refresh_overlays() -> void:
	if not Engine.is_editor_hint():
		return
	_prune_invalid_overlays()
	for vp_idx: int in ALL_VIEWPORT_INDICES:
		var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
		if not is_instance_valid(vp):
			continue
		var cam: Camera3D = vp.get_camera_3d()
		var label: String = "Ortho"
		if _four_view_active and vp_idx >= 1 and vp_idx <= 3:
			label = ORTHO_VIEW_LABELS[vp_idx - 1]
		var vp_id: int = vp.get_instance_id()
		var existing: MolotokOrthoGridOverlay = _overlay_by_vp_id.get(vp_id, null)
		if is_instance_valid(existing) and existing.is_inside_tree():
			existing.configure(cam, label, _grid_step, vp.get_parent() as Control)
			existing.visible = not _game_view_active
		else:
			_mount_overlay(vp, cam, label)


## Updates Godot Node3DEditor's translate snap dialog SpinBox to match step.
func sync_godot_translate_snap(step: float) -> bool:
	if not Engine.is_editor_hint():
		return false
	var node_3d_editor: Node = _find_node_3d_editor()
	if not is_instance_valid(node_3d_editor):
		return false
	var snap_dialog: ConfirmationDialog = _find_snap_dialog(node_3d_editor)
	if not is_instance_valid(snap_dialog):
		return false
	var spin_box: SpinBox = _find_first_spin_box(snap_dialog)
	if not is_instance_valid(spin_box):
		return false
	spin_box.value = step
	return true


## Toggles between Hammer 4-view layout and a single maximized viewport.
func toggle_maximize_active_viewport() -> bool:
	return set_hammer_four_view(not _four_view_active)


## Switches the active 3D viewport to Top, Front, Right, or Perspective and refreshes overlays.
func set_viewport_cardinal_view(view_name: String, active_cam: Camera3D = null) -> bool:
	if not Engine.is_editor_hint():
		return false
	var key: String = view_name.strip_edges().to_lower()
	var targets: Array[String] = []
	var want_orthogonal: bool = true
	if key == "top":
		targets = ["Top View", "View Top", "Top"]
	elif key == "front":
		targets = ["Front View", "View Front", "Front"]
	elif key == "right":
		targets = ["Right View", "View Right", "Right"]
	elif key == "perspective":
		want_orthogonal = false
	else:
		return false

	var vp: SubViewport = _resolve_active_viewport(active_cam)
	if not is_instance_valid(vp):
		return false
	var vp_menu: MenuButton = _find_viewport_menu_button(vp)
	if want_orthogonal:
		if is_instance_valid(vp_menu):
			_trigger_menu_button_item(vp_menu, targets)
			_ensure_viewport_projection(vp, vp_menu, true)
		else:
			var cam: Camera3D = vp.get_camera_3d()
			if is_instance_valid(cam):
				cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	else:
		if is_instance_valid(vp_menu):
			_ensure_viewport_projection(vp, vp_menu, false)
		else:
			var cam: Camera3D = vp.get_camera_3d()
			if is_instance_valid(cam):
				cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	refresh_overlays()
	return true


## Toggles clean Game View by hiding editor gizmos, world grid/origin, and Molotok grid overlays.
func toggle_game_view() -> bool:
	if _game_view_active:
		_restore_game_view_state()
		return false
	_game_view_active = true
	_apply_game_view_enabled()
	return true


## Returns whether Game View mode is currently active.
func is_game_view_active() -> bool:
	return _game_view_active


## Toggles Viewport.DEBUG_DRAW_WIREFRAME on the active 3D viewport, preserving prior debug draw.
func toggle_wireframe_overlay(active_cam: Camera3D = null) -> bool:
	if _wireframe_overlay_active:
		_restore_wireframe_overlay_state()
		return false
	_wireframe_overlay_active = true
	if Engine.is_editor_hint():
		var vp_idx: int = _resolve_active_viewport_index(active_cam)
		var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
		if is_instance_valid(vp):
			_save_viewport_state(vp_idx, vp)
			_saved_wireframe_debug_draws[vp_idx] = int(vp.debug_draw)
			vp.debug_draw = Viewport.DEBUG_DRAW_WIREFRAME
	return true


## Returns whether the F8 wireframe overlay toggle is currently active.
func is_wireframe_overlay_active() -> bool:
	return _wireframe_overlay_active


## Returns whether Hammer 4-view layout is currently active.
func is_four_view_active() -> bool:
	return _four_view_active


## Removes overlays and restores viewports, game view, wireframe, and 1-viewport layout on teardown.
func cleanup() -> void:
	_restore_game_view_state()
	_restore_wireframe_overlay_state()
	if _four_view_active:
		_four_view_active = false
		_restore_all_ortho_states()
		var node_3d_editor: Node = _find_node_3d_editor()
		if is_instance_valid(node_3d_editor):
			var view_btn: MenuButton = _find_menu_button_by_text(node_3d_editor, "View")
			if is_instance_valid(view_btn):
				_trigger_menu_button_item(view_btn, ["1 Viewport"])
	_remove_overlays()
	_restore_all_ortho_states()


## Deferred pass after enabling 4 viewports to configure cameras, shading, and grids.
func _apply_four_view_layout() -> void:
	if not _four_view_active or not Engine.is_editor_hint():
		return

	_configure_perspective_viewport()
	_remove_overlays()

	var vp0: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	if is_instance_valid(vp0):
		_mount_overlay(vp0, vp0.get_camera_3d(), "Ortho")

	var shared_env: Environment = _get_or_create_ortho_env()
	var target_draw: Viewport.DebugDraw = _debug_draw_for_mode(_ortho_shading_mode)

	for i: int in range(ORTHO_VIEWPORT_INDICES.size()):
		var vp_idx: int = ORTHO_VIEWPORT_INDICES[i]
		var label: String = ORTHO_VIEW_LABELS[i]
		var menu_targets: Array[String] = _get_ortho_menu_targets(i)
		var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
		if not is_instance_valid(vp):
			continue

		_save_viewport_state(vp_idx, vp)
		var vp_menu: MenuButton = _find_viewport_menu_button(vp)
		if is_instance_valid(vp_menu):
			_trigger_menu_button_item(vp_menu, menu_targets)
			_ensure_viewport_projection(vp, vp_menu, true)
			_set_viewport_lock_rotation(vp_idx, vp_menu, true)

		var cam: Camera3D = vp.get_camera_3d()
		if is_instance_valid(cam):
			if cam.projection != Camera3D.PROJECTION_ORTHOGONAL:
				cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.environment = shared_env
		vp.debug_draw = target_draw
		_mount_overlay(vp, cam, label)


## Configures viewport 0 as Perspective.
func _configure_perspective_viewport() -> void:
	var vp0: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	if not is_instance_valid(vp0):
		return
	var vp0_menu: MenuButton = _find_viewport_menu_button(vp0)
	if not is_instance_valid(vp0_menu):
		var cam0: Camera3D = vp0.get_camera_3d()
		if is_instance_valid(cam0) and cam0.projection != Camera3D.PROJECTION_PERSPECTIVE:
			cam0.projection = Camera3D.PROJECTION_PERSPECTIVE
		return
	_ensure_viewport_projection(vp0, vp0_menu, false)


## Ensures a viewport uses orthogonal or perspective projection via menu or camera fallback.
func _ensure_viewport_projection(
	vp: SubViewport, vp_menu: MenuButton, want_orthogonal: bool
) -> void:
	var btn_text: String = vp_menu.text.to_lower()
	var cam: Camera3D = vp.get_camera_3d()
	if want_orthogonal:
		var needs_ortho: bool = false
		if is_instance_valid(cam):
			needs_ortho = cam.projection != Camera3D.PROJECTION_ORTHOGONAL
		else:
			needs_ortho = btn_text.contains("perspective") or not btn_text.contains("orthogonal")
		if needs_ortho:
			_trigger_menu_button_item(
				vp_menu,
				[
					"Orthogonal",
					"Orthogonal View",
					"View Orthogonal",
					"Switch Perspective/Orthogonal View",
				]
			)
		if is_instance_valid(cam) and cam.projection != Camera3D.PROJECTION_ORTHOGONAL:
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		return

	var needs_persp: bool = false
	if is_instance_valid(cam):
		needs_persp = cam.projection != Camera3D.PROJECTION_PERSPECTIVE
	else:
		needs_persp = btn_text.contains("orthogonal") or not btn_text.contains("perspective")
	if needs_persp:
		_trigger_menu_button_item(
			vp_menu,
			[
				"Perspective",
				"Perspective View",
				"View Perspective",
				"Switch Perspective/Orthogonal View",
			]
		)
	if is_instance_valid(cam) and cam.projection != Camera3D.PROJECTION_PERSPECTIVE:
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE


## Mounts a MolotokOrthoGridOverlay on Node3DEditorViewport right after SubViewportContainer.
func _mount_overlay(vp: SubViewport, cam: Camera3D, label: String) -> void:
	var container: Control = vp.get_parent() as Control
	if not is_instance_valid(container):
		return

	var editor_vp: Control = _find_node_3d_editor_viewport(vp)
	var mount_parent: Control = editor_vp if is_instance_valid(editor_vp) else container
	var vp_id: int = vp.get_instance_id()
	var overlay_name: String = "MolotokOrthoGrid_%s_%d" % [label, vp_id]

	var stale_legacy: Node = container.get_node_or_null(NodePath("MolotokOrthoGrid_%s" % label))
	if is_instance_valid(stale_legacy):
		container.remove_child(stale_legacy)
		stale_legacy.queue_free()

	var existing: Node = mount_parent.get_node_or_null(NodePath(overlay_name))
	if is_instance_valid(existing):
		mount_parent.remove_child(existing)
		existing.queue_free()

	var prev_overlay: MolotokOrthoGridOverlay = _overlay_by_vp_id.get(vp_id, null)
	if is_instance_valid(prev_overlay):
		var prev_parent: Node = prev_overlay.get_parent()
		if is_instance_valid(prev_parent):
			prev_parent.remove_child(prev_overlay)
		prev_overlay.queue_free()

	var overlay: MolotokOrthoGridOverlay = MolotokOrthoGridOverlay.new()
	overlay.name = overlay_name
	mount_parent.add_child(overlay)
	if mount_parent != container:
		var anchor_child: Node = _find_direct_child_containing(mount_parent, container)
		if is_instance_valid(anchor_child):
			var target_idx: int = mini(
				anchor_child.get_index() + 1, mount_parent.get_child_count() - 1
			)
			mount_parent.move_child(overlay, target_idx)

	overlay.configure(cam, label, _grid_step, container)
	overlay.visible = not _game_view_active
	_overlays.append(overlay)
	_overlay_by_vp_id[vp_id] = overlay


## Removes and frees all mounted MolotokOrthoGridOverlay nodes.
func _remove_overlays() -> void:
	for overlay: MolotokOrthoGridOverlay in _overlays:
		if is_instance_valid(overlay):
			var parent_node: Node = overlay.get_parent()
			if is_instance_valid(parent_node):
				parent_node.remove_child(overlay)
			overlay.queue_free()
	_overlays.clear()
	_overlay_by_vp_id.clear()


## Drops freed overlay references from tracking arrays and dictionaries.
func _prune_invalid_overlays() -> void:
	var kept: Array[MolotokOrthoGridOverlay] = []
	for overlay: MolotokOrthoGridOverlay in _overlays:
		if is_instance_valid(overlay) and overlay.is_inside_tree():
			kept.append(overlay)
	_overlays = kept
	var stale_keys: Array[int] = []
	for vp_id: int in _overlay_by_vp_id.keys():
		var overlay: MolotokOrthoGridOverlay = _overlay_by_vp_id[vp_id]
		if not is_instance_valid(overlay) or not overlay.is_inside_tree():
			stale_keys.append(vp_id)
	for vp_id: int in stale_keys:
		_overlay_by_vp_id.erase(vp_id)


## Saves original Camera3D environment and SubViewport debug_draw for viewports 1..3.
func _save_all_ortho_states() -> void:
	for vp_idx: int in ORTHO_VIEWPORT_INDICES:
		var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
		if is_instance_valid(vp):
			_save_viewport_state(vp_idx, vp)


## Saves a single viewport's environment, debug_draw, and rotation lock if not already saved.
func _save_viewport_state(vp_idx: int, vp: SubViewport) -> void:
	if not _saved_debug_draws.has(vp_idx):
		_saved_debug_draws[vp_idx] = int(vp.debug_draw)
	if not _saved_environments.has(vp_idx):
		var cam: Camera3D = vp.get_camera_3d()
		if is_instance_valid(cam):
			_saved_environments[vp_idx] = cam.environment
	if vp_idx != 0 and not _saved_lock_rotations.has(vp_idx):
		var vp_menu: MenuButton = _find_viewport_menu_button(vp)
		if is_instance_valid(vp_menu):
			var lock_state: int = _get_menu_check_state(vp_menu, LOCK_ROTATION_LABELS)
			if lock_state >= 0:
				_saved_lock_rotations[vp_idx] = lock_state == 1


## Restores viewport 0 debug_draw if modified while in single-viewport mode.
func _restore_single_vp0_debug_draw() -> void:
	if not _saved_debug_draws.has(0) or not Engine.is_editor_hint():
		return
	var vp0: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	if is_instance_valid(vp0):
		var raw_draw: Variant = _saved_debug_draws.get(0)
		var saved_int: int = raw_draw if raw_draw is int else int(Viewport.DEBUG_DRAW_DISABLED)
		var restored_draw: Viewport.DebugDraw = saved_int as Viewport.DebugDraw
		vp0.debug_draw = restored_draw
	_saved_debug_draws.erase(0)
	_saved_environments.erase(0)


## Restores saved Camera3D environment, debug_draw, and rotation lock for all saved viewports.
func _restore_all_ortho_states() -> void:
	if Engine.is_editor_hint():
		_restore_single_vp0_debug_draw()
		for vp_idx: int in ORTHO_VIEWPORT_INDICES:
			var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
			if not is_instance_valid(vp):
				continue
			if _saved_debug_draws.has(vp_idx):
				var raw_draw: Variant = _saved_debug_draws.get(vp_idx)
				var saved_int: int = (
					raw_draw if raw_draw is int else int(Viewport.DEBUG_DRAW_DISABLED)
				)
				var restored_draw: Viewport.DebugDraw = saved_int as Viewport.DebugDraw
				vp.debug_draw = restored_draw
			if _saved_environments.has(vp_idx):
				var cam: Camera3D = vp.get_camera_3d()
				if is_instance_valid(cam):
					var raw_env: Variant = _saved_environments.get(vp_idx)
					var restored_env: Environment = (
						raw_env as Environment if raw_env is Environment else null
					)
					cam.environment = restored_env
			if _saved_lock_rotations.has(vp_idx):
				var vp_menu: MenuButton = _find_viewport_menu_button(vp)
				if is_instance_valid(vp_menu):
					var raw_lock: Variant = _saved_lock_rotations.get(vp_idx)
					var was_locked: bool = raw_lock if raw_lock is bool else false
					_set_viewport_lock_rotation(vp_idx, vp_menu, was_locked)

	_saved_environments.clear()
	_saved_debug_draws.clear()
	_saved_lock_rotations.clear()


## Returns the shared dark slate unlit-friendly Environment for ortho viewports.
func _get_or_create_ortho_env() -> Environment:
	if is_instance_valid(_shared_ortho_env):
		return _shared_ortho_env
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = ORTHO_BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_shared_ortho_env = env
	return _shared_ortho_env


## Maps OrthoShadingMode to Godot Viewport.DebugDraw enum value.
func _debug_draw_for_mode(mode: OrthoShadingMode) -> Viewport.DebugDraw:
	if mode == OrthoShadingMode.SOLID_UNSHADED:
		return Viewport.DEBUG_DRAW_UNSHADED
	if mode == OrthoShadingMode.CLAY_GREY:
		return Viewport.DEBUG_DRAW_LIGHTING
	if mode == OrthoShadingMode.WIREFRAME:
		return Viewport.DEBUG_DRAW_WIREFRAME
	return Viewport.DEBUG_DRAW_DISABLED


## Resolves the active editor SubViewport index for [param active_cam], defaulting to 0.
func _resolve_active_viewport_index(active_cam: Camera3D) -> int:
	if not Engine.is_editor_hint():
		return 0
	var cam_vp: Viewport = active_cam.get_viewport() if is_instance_valid(active_cam) else null
	if is_instance_valid(cam_vp):
		for vp_idx: int in ALL_VIEWPORT_INDICES:
			var editor_vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
			if is_instance_valid(editor_vp) and editor_vp == cam_vp:
				return vp_idx
	return 0


## Resolves the active editor SubViewport for [param active_cam], defaulting to viewport 0.
func _resolve_active_viewport(active_cam: Camera3D) -> SubViewport:
	if not Engine.is_editor_hint():
		return null
	var vp_idx: int = _resolve_active_viewport_index(active_cam)
	return EditorInterface.get_editor_viewport_3d(vp_idx)


## Hides editor gizmos, world grid/origin, and Molotok grid overlays while saving prior states.
func _apply_game_view_enabled() -> void:
	for overlay: MolotokOrthoGridOverlay in _overlays:
		if is_instance_valid(overlay):
			overlay.visible = false
	if not Engine.is_editor_hint():
		return
	var node_3d_editor: Node = _find_node_3d_editor()
	if not is_instance_valid(node_3d_editor):
		return
	var view_btn: MenuButton = _find_menu_button_by_text(node_3d_editor, "View")
	if is_instance_valid(view_btn):
		_save_and_set_menu_check(view_btn, "view_gizmos", VIEW_GIZMOS_LABELS, false)
		_save_and_set_menu_check(view_btn, "view_grid", VIEW_GRID_LABELS, false)
		_save_and_set_menu_check(view_btn, "view_origin", VIEW_ORIGIN_LABELS, false)


## Restores editor gizmos, world grid/origin, and Molotok grid overlays after Game View.
func _restore_game_view_state() -> void:
	var was_active: bool = _game_view_active
	_game_view_active = false
	for overlay: MolotokOrthoGridOverlay in _overlays:
		if is_instance_valid(overlay):
			overlay.visible = true
	if not Engine.is_editor_hint() or (not was_active and _saved_game_view_checks.is_empty()):
		_saved_game_view_checks.clear()
		return
	var node_3d_editor: Node = _find_node_3d_editor()
	if is_instance_valid(node_3d_editor):
		var view_btn: MenuButton = _find_menu_button_by_text(node_3d_editor, "View")
		if is_instance_valid(view_btn):
			_restore_saved_menu_check(view_btn, "view_gizmos", VIEW_GIZMOS_LABELS)
			_restore_saved_menu_check(view_btn, "view_grid", VIEW_GRID_LABELS)
			_restore_saved_menu_check(view_btn, "view_origin", VIEW_ORIGIN_LABELS)
	_saved_game_view_checks.clear()


## Saves the current check state of [param labels] under [param key] and sets it to [param checked].
func _save_and_set_menu_check(
	menu_btn: MenuButton,
	key: String,
	labels: Array[String],
	checked: bool,
) -> void:
	var state: int = _get_menu_check_state(menu_btn, labels)
	if state < 0:
		return
	var was_checked: bool = state == 1
	if not _saved_game_view_checks.has(key):
		_saved_game_view_checks[key] = was_checked
	if was_checked != checked:
		_trigger_menu_button_item(menu_btn, labels)


## Restores a saved checkable menu item under [param key] to its pre-Game-View state.
func _restore_saved_menu_check(menu_btn: MenuButton, key: String, labels: Array[String]) -> void:
	if not _saved_game_view_checks.has(key):
		return
	var target_checked: bool = _saved_game_view_checks[key]
	var state: int = _get_menu_check_state(menu_btn, labels)
	if state < 0:
		return
	var currently_checked: bool = state == 1
	if currently_checked != target_checked:
		_trigger_menu_button_item(menu_btn, labels)


## Restores Viewport.debug_draw values saved when F8 wireframe overlay was enabled.
func _restore_wireframe_overlay_state() -> void:
	_wireframe_overlay_active = false
	if Engine.is_editor_hint():
		for vp_idx: int in _saved_wireframe_debug_draws.keys():
			var vp: SubViewport = EditorInterface.get_editor_viewport_3d(vp_idx)
			if is_instance_valid(vp):
				var saved_int: int = _saved_wireframe_debug_draws[vp_idx]
				var restored_draw: Viewport.DebugDraw = saved_int as Viewport.DebugDraw
				vp.debug_draw = restored_draw
	_saved_wireframe_debug_draws.clear()


## Dispatches a calibrated synthetic pan InputEventMouseMotion for 1:1 mouse tracking.
func _dispatch_calibrated_ortho_pan(
	cam: Camera3D,
	motion: InputEventMouseMotion,
	rel_px: Vector2,
) -> void:
	if rel_px.length_squared() < 0.0001:
		return
	var vp: Viewport = cam.get_viewport()
	if not is_instance_valid(vp):
		return
	var vp_size: Vector2 = vp.get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return

	if _pan_probe_pending:
		var deferred_actual: Vector3 = cam.global_position - _pan_probe_cam_pos
		_update_pan_gain_from_delta(deferred_actual, _pan_probe_expected_world)
		_pan_probe_pending = false

	var expected_world_delta: Vector3 = MolotokGridMath.compute_ortho_pan_delta(
		rel_px, cam, vp_size
	)
	var expected_len: float = expected_world_delta.length()
	if expected_len <= 0.000001:
		return

	var synth: InputEventMouseMotion = InputEventMouseMotion.new()
	synth.position = motion.global_position
	synth.global_position = motion.global_position
	synth.relative = rel_px * _pan_gain
	_apply_editor_pan_modifiers(synth)

	var pos_before: Vector3 = cam.global_position
	_synthetic_pan_active = true
	Input.parse_input_event(synth)
	_synthetic_pan_active = false

	var actual_delta: Vector3 = cam.global_position - pos_before
	if actual_delta.length_squared() > 0.00000001:
		_update_pan_gain_from_delta(actual_delta, expected_world_delta)
		_pan_probe_pending = false
	else:
		_pan_probe_pending = true
		_pan_probe_cam_pos = pos_before
		_pan_probe_expected_world = expected_world_delta


## Updates [_pan_gain] by comparing actual camera translation against desired world pan delta.
func _update_pan_gain_from_delta(actual_delta: Vector3, expected_delta: Vector3) -> void:
	var actual_len: float = actual_delta.length()
	var expected_len: float = expected_delta.length()
	if actual_len <= 0.00001 or expected_len <= 0.00001:
		return
	var ratio: float = expected_len / actual_len
	_pan_gain = clampf(_pan_gain * ratio, 0.05, 32.0)


## Applies button mask and modifier keys matching Godot's active 3D navigation scheme.
func _apply_editor_pan_modifiers(synth: InputEventMouseMotion) -> void:
	var scheme: int = 0
	var settings: EditorSettings = EditorInterface.get_editor_settings()
	if (
		is_instance_valid(settings)
		and settings.has_setting("editors/3d/navigation/navigation_scheme")
	):
		var raw_scheme: Variant = settings.get_setting("editors/3d/navigation/navigation_scheme")
		if raw_scheme is int:
			scheme = raw_scheme
	if scheme == 1:
		synth.button_mask = MOUSE_BUTTON_MASK_MIDDLE
		synth.alt_pressed = true
	elif scheme == 2:
		synth.button_mask = MOUSE_BUTTON_MASK_LEFT
		synth.shift_pressed = true
		synth.alt_pressed = true
	else:
		synth.button_mask = MOUSE_BUTTON_MASK_MIDDLE
		synth.shift_pressed = true


## Clears active RMB ortho pan tracking state.
func _reset_rmb_pan_state() -> void:
	_rmb_down = false
	_rmb_dragging = false
	_rmb_cam_id = 0
	_pan_probe_pending = false


## Returns candidate menu labels for the closest cardinal axis to [param back_axis].
func _get_closest_cardinal_menu_targets(back_axis: Vector3) -> Array[String]:
	if absf(back_axis.y) >= absf(back_axis.x) and absf(back_axis.y) >= absf(back_axis.z):
		if back_axis.y >= 0.0:
			return ["Top View", "View Top", "Top"]
		return ["Bottom View", "View Bottom", "Bottom"]
	if absf(back_axis.z) >= absf(back_axis.x):
		if back_axis.z >= 0.0:
			return ["Front View", "View Front", "Front"]
		return ["Back View", "View Back", "Back"]
	if back_axis.x >= 0.0:
		return ["Right View", "View Right", "Right"]
	return ["Left View", "View Left", "Left"]


## Sets the checkable Lock Rotation item in [param vp_menu] to [param locked].
func _set_viewport_lock_rotation(vp_idx: int, vp_menu: MenuButton, locked: bool) -> void:
	var current_state: int = _get_menu_check_state(vp_menu, LOCK_ROTATION_LABELS)
	if current_state < 0:
		return
	var is_locked: bool = current_state == 1
	if is_locked != locked:
		_trigger_menu_button_item(vp_menu, LOCK_ROTATION_LABELS)
	if not _saved_lock_rotations.has(vp_idx):
		_saved_lock_rotations[vp_idx] = is_locked


## Returns 1 if checkable item matching [param labels] is checked, 0 if unchecked, -1 if absent.
func _get_menu_check_state(menu_btn: MenuButton, labels: Array[String]) -> int:
	if not is_instance_valid(menu_btn):
		return -1
	var popup: PopupMenu = menu_btn.get_popup()
	if not is_instance_valid(popup):
		return -1
	return _find_popup_check_state(popup, labels)


## Recursively inspects [param popup] and submenus for a matching checkable item state.
func _find_popup_check_state(popup: PopupMenu, labels: Array[String]) -> int:
	var count: int = popup.item_count
	for label: String in labels:
		var target_lower: String = label.strip_edges().to_lower()
		for idx: int in range(count):
			var item_lower: String = popup.get_item_text(idx).strip_edges().to_lower()
			if item_lower == target_lower or _is_flexible_menu_match(item_lower, target_lower):
				if popup.is_item_checkable(idx):
					return 1 if popup.is_item_checked(idx) else 0
	for idx: int in range(count):
		var sub: PopupMenu = popup.get_item_submenu_node(idx)
		if is_instance_valid(sub):
			var sub_state: int = _find_popup_check_state(sub, labels)
			if sub_state >= 0:
				return sub_state
	return -1


## Returns candidate menu item labels for orthogonal viewport index [param idx].
func _get_ortho_menu_targets(idx: int) -> Array[String]:
	if idx == 0:
		return ["Top View", "View Top", "Top"]
	if idx == 1:
		return ["Front View", "View Front", "Front"]
	if idx == 2:
		return ["Right View", "View Right", "Right"]
	return ["Orthogonal"]


## Walks ancestors from [param vp] to discover its owning Node3DEditorViewport Control.
func _find_node_3d_editor_viewport(vp: SubViewport) -> Control:
	var curr: Node = vp.get_parent()
	while is_instance_valid(curr):
		if curr.get_class() == "Node3DEditorViewport":
			return curr as Control
		if curr.get_class() == "Node3DEditor":
			return null
		curr = curr.get_parent()
	return null


## Returns the direct child of [param parent_node] that equals or contains [param target].
func _find_direct_child_containing(parent_node: Node, target: Node) -> Node:
	var curr: Node = target
	while is_instance_valid(curr):
		var curr_parent: Node = curr.get_parent()
		if curr_parent == parent_node:
			return curr
		curr = curr_parent
	return null


## Walks ancestors from editor viewport 0 to discover Node3DEditor.
func _find_node_3d_editor() -> Node:
	if not Engine.is_editor_hint():
		return null
	var vp0: SubViewport = EditorInterface.get_editor_viewport_3d(0)
	if not is_instance_valid(vp0):
		return null
	var curr: Node = vp0.get_parent()
	while is_instance_valid(curr):
		if curr.get_class() == "Node3DEditor":
			return curr
		curr = curr.get_parent()
	return null


## Discovers the view MenuButton belonging to a specific Node3DEditorViewport.
func _find_viewport_menu_button(vp: SubViewport) -> MenuButton:
	var editor_vp: Control = _find_node_3d_editor_viewport(vp)
	if not is_instance_valid(editor_vp):
		return null

	var fallback_btn: MenuButton = null
	var queue: Array[Node] = [editor_vp]
	while not queue.is_empty():
		var node: Node = queue.pop_front()
		if node is MenuButton:
			var menu_btn: MenuButton = node as MenuButton
			var popup: PopupMenu = menu_btn.get_popup()
			if is_instance_valid(popup):
				var has_view_dir: bool = _popup_has_any_item(
					popup, ["Top View", "View Top", "Top", "Front View", "Right View"]
				)
				var has_proj: bool = _popup_has_any_item(
					popup,
					[
						"Orthogonal",
						"Perspective",
						"Switch Perspective/Orthogonal View",
					]
				)
				if has_view_dir and has_proj:
					return menu_btn
				if (has_view_dir or has_proj) and not is_instance_valid(fallback_btn):
					fallback_btn = menu_btn
		for child: Node in node.get_children():
			queue.append(child)
	return fallback_btn


## Searches descendants breadth-first for a MenuButton with case-insensitive text.
func _find_menu_button_by_text(root: Node, target_text: String) -> MenuButton:
	var target_lower: String = target_text.strip_edges().to_lower()
	var queue: Array[Node] = [root]
	while not queue.is_empty():
		var node: Node = queue.pop_front()
		if node is MenuButton:
			var btn: MenuButton = node as MenuButton
			if btn.text.strip_edges().to_lower() == target_lower:
				return btn
		for child: Node in node.get_children():
			queue.append(child)
	return null


## Triggers the first matching popup item (recursing into submenus) by label.
func _trigger_menu_button_item(menu_btn: MenuButton, labels: Array[String]) -> bool:
	if not is_instance_valid(menu_btn):
		return false
	var popup: PopupMenu = menu_btn.get_popup()
	if not is_instance_valid(popup):
		return false
	return _trigger_popup_item(popup, labels)


## Searches a PopupMenu and submenus for an exact then flexible case-insensitive match.
func _trigger_popup_item(popup: PopupMenu, labels: Array[String]) -> bool:
	if _trigger_popup_item_pass(popup, labels, true):
		return true
	return _trigger_popup_item_pass(popup, labels, false)


## Runs either an exact or flexible label-matching pass over [param popup] and submenus.
func _trigger_popup_item_pass(popup: PopupMenu, labels: Array[String], exact_only: bool) -> bool:
	var count: int = popup.item_count
	for label: String in labels:
		var target_lower: String = label.strip_edges().to_lower()
		for idx: int in range(count):
			var item_lower: String = popup.get_item_text(idx).strip_edges().to_lower()
			var matched: bool = (
				item_lower == target_lower
				if exact_only
				else _is_flexible_menu_match(item_lower, target_lower)
			)
			if matched:
				popup.id_pressed.emit(popup.get_item_id(idx))
				return true

	for idx: int in range(count):
		var sub: PopupMenu = popup.get_item_submenu_node(idx)
		if is_instance_valid(sub) and _trigger_popup_item_pass(sub, labels, exact_only):
			return true
	return false


## Returns true if [param item_lower] matches [param target_lower] at word boundaries.
func _is_flexible_menu_match(item_lower: String, target_lower: String) -> bool:
	if target_lower.is_empty():
		return false
	if item_lower == target_lower:
		return true
	if item_lower.contains("/") and not target_lower.contains("/"):
		return false
	return (
		item_lower.begins_with(target_lower + " ")
		or item_lower.begins_with(target_lower + "(")
		or item_lower.ends_with(" " + target_lower)
		or item_lower.contains(" " + target_lower + " ")
	)


## Returns true if a PopupMenu or any submenu contains any candidate label.
func _popup_has_any_item(popup: PopupMenu, target_labels: Array[String]) -> bool:
	var count: int = popup.item_count
	for idx: int in range(count):
		var item_lower: String = popup.get_item_text(idx).strip_edges().to_lower()
		for label: String in target_labels:
			if _is_flexible_menu_match(item_lower, label.strip_edges().to_lower()):
				return true
		var sub: PopupMenu = popup.get_item_submenu_node(idx)
		if is_instance_valid(sub) and _popup_has_any_item(sub, target_labels):
			return true
	return false


## Searches descendants for a ConfirmationDialog whose title contains "Snap".
func _find_snap_dialog(root: Node) -> ConfirmationDialog:
	var queue: Array[Node] = [root]
	while not queue.is_empty():
		var node: Node = queue.pop_front()
		if node is ConfirmationDialog:
			var dlg: ConfirmationDialog = node as ConfirmationDialog
			if dlg.title.to_lower().contains("snap"):
				return dlg
		for child: Node in node.get_children():
			queue.append(child)
	return null


## Searches descendants breadth-first for the first SpinBox.
func _find_first_spin_box(root: Node) -> SpinBox:
	var queue: Array[Node] = [root]
	while not queue.is_empty():
		var node: Node = queue.pop_front()
		if node is SpinBox:
			return node as SpinBox
		for child: Node in node.get_children():
			queue.append(child)
	return null
