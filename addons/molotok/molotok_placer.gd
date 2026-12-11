@tool
class_name MolotokPlacer
extends RefCounted
## Ghost preview and grid-snapped 3D prefab placement controller for Molotok.

## Maximum raycast distance in meters for perspective surface placement.
const RAYCAST_LENGTH: float = 500.0

## When true, left-click stamps once and exits ghost mode (Shift+Click keeps multi-stamp).
var single_shot: bool = true

var _ghost_root: Node3D = null
var _ghost_material: StandardMaterial3D = null
var _armed_scene_path: String = ""
var _armed_packed_scene: PackedScene = null
var _grid_step: float = MolotokGridMath.DEFAULT_GRID_STEP
var _yaw_deg: float = 0.0
var _elevation_y: float = 0.0
var _last_snapped_pos: Vector3 = Vector3.ZERO
var _has_snapped_pos: bool = false
var _last_stamped_node: Node = null


## Arms placement for [param scene_path] and spawns a ghost preview under [param edited_root].
func arm(scene_path: String, edited_root: Node) -> bool:
	cancel()
	if scene_path.is_empty() or not is_instance_valid(edited_root):
		return false
	var res: Resource = ResourceLoader.load(scene_path)
	var packed: PackedScene = res as PackedScene
	if not is_instance_valid(packed):
		return false
	var inst: Node = packed.instantiate()
	if not is_instance_valid(inst):
		return false
	if not (inst is Node3D):
		inst.queue_free()
		return false

	var ghost_node: Node3D = inst as Node3D
	ghost_node.name = &"MolotokGhostPreview"
	edited_root.add_child(ghost_node)
	_prepare_ghost_subtree(ghost_node, _get_ghost_material())

	_ghost_root = ghost_node
	_armed_scene_path = scene_path
	_armed_packed_scene = packed
	_yaw_deg = 0.0
	_elevation_y = 0.0
	_last_snapped_pos = Vector3(0.0, _elevation_y, 0.0)
	_has_snapped_pos = false
	_last_stamped_node = null
	_apply_ghost_transform()
	return true


## Frees any active ghost preview and clears armed placement state.
func cancel() -> void:
	if is_instance_valid(_ghost_root):
		var parent_node: Node = _ghost_root.get_parent()
		if is_instance_valid(parent_node):
			parent_node.remove_child(_ghost_root)
		_ghost_root.queue_free()
	_ghost_root = null
	_armed_scene_path = ""
	_armed_packed_scene = null
	_has_snapped_pos = false
	_last_stamped_node = null


## Returns true when a ghost preview and packed scene are actively armed for placement.
func is_armed() -> bool:
	return is_instance_valid(_ghost_root) and is_instance_valid(_armed_packed_scene)


## Updates the active placement grid step in meters and re-snaps the current ghost position.
func set_grid_step(step: float) -> void:
	if step <= 0.0:
		return
	_grid_step = step
	if is_armed() and _has_snapped_pos:
		_last_snapped_pos = MolotokGridMath.snap_vector3(_last_snapped_pos, _grid_step, true)
		_apply_ghost_transform()


## Processes 3D viewport mouse and keyboard events while armed; returns EditorPlugin input code.
func handle_3d_input(
	viewport_camera: Camera3D,
	event: InputEvent,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> int:
	if not is_armed() or not is_instance_valid(viewport_camera):
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	if not is_instance_valid(edited_root):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		_update_ghost_from_cursor(viewport_camera, motion.position)
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if (
			key_event.pressed
			and not key_event.echo
			and not key_event.ctrl_pressed
			and not key_event.alt_pressed
			and not key_event.meta_pressed
		):
			return _handle_key_press(key_event.keycode)
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if not mb.pressed:
			return EditorPlugin.AFTER_GUI_INPUT_PASS
		return _handle_mouse_button(mb, edited_root, selection, undo_redo)

	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Handles placement hotkeys Q/E/R, PageUp/PageDown, and Escape.
func _handle_key_press(keycode: int) -> int:
	match keycode:
		KEY_Q:
			_yaw_deg = wrapf(_yaw_deg - 90.0, 0.0, 360.0)
			_apply_ghost_transform()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		KEY_E, KEY_R:
			_yaw_deg = wrapf(_yaw_deg + 90.0, 0.0, 360.0)
			_apply_ghost_transform()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		KEY_PAGEUP:
			_step_elevation(_grid_step)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		KEY_PAGEDOWN:
			_step_elevation(-_grid_step)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		KEY_ESCAPE:
			cancel()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Handles mouse button placement, elevation wheel, and right-click cancel.
func _handle_mouse_button(
	mb: InputEventMouseButton,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> int:
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		cancel()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.shift_pressed:
		_step_elevation(_grid_step)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.shift_pressed:
		_step_elevation(-_grid_step)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if (
		mb.button_index == MOUSE_BUTTON_LEFT
		and not mb.alt_pressed
		and not mb.ctrl_pressed
		and not mb.meta_pressed
	):
		_stamp_instance(edited_root, selection, undo_redo)
		if single_shot and not mb.shift_pressed:
			cancel()
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	return EditorPlugin.AFTER_GUI_INPUT_PASS


## Adjusts elevation plane offset by [param delta_y] and updates ghost position.
func _step_elevation(delta_y: float) -> void:
	_elevation_y += delta_y
	_last_snapped_pos.y = _elevation_y
	_has_snapped_pos = true
	_apply_ghost_transform()


## Updates snapped ghost world position from the viewport cursor ray.
func _update_ghost_from_cursor(viewport_camera: Camera3D, cursor_pos: Vector2) -> void:
	var ray_origin: Vector3 = viewport_camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = viewport_camera.project_ray_normal(cursor_pos)

	if viewport_camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var plane_normal: Vector3 = -viewport_camera.global_transform.basis.z.normalized()
		var ref_point: Vector3 = (
			_last_snapped_pos if _has_snapped_pos else Vector3(0.0, _elevation_y, 0.0)
		)
		var plane_d: float = plane_normal.dot(ref_point)
		var hit_res: Dictionary = MolotokGridMath.intersect_plane(
			ray_origin, ray_dir, plane_normal, plane_d
		)
		var raw_hit: Variant = hit_res.get("hit", false)
		var is_hit: bool = raw_hit if raw_hit is bool else false
		if is_hit:
			var raw_pt: Variant = hit_res.get("point", Vector3.ZERO)
			var pt: Vector3 = raw_pt if raw_pt is Vector3 else Vector3.ZERO
			_last_snapped_pos = MolotokGridMath.snap_vector3(pt, _grid_step, true)
			_has_snapped_pos = true
		_apply_ghost_transform()
		return

	var ray_hit: Dictionary = _raycast_perspective(viewport_camera, ray_origin, ray_dir)
	if not ray_hit.is_empty() and ray_hit.has("position"):
		var raw_pos: Variant = ray_hit.get("position", Vector3.ZERO)
		var hit_pos: Vector3 = raw_pos if raw_pos is Vector3 else Vector3.ZERO
		_last_snapped_pos = MolotokGridMath.snap_vector3(hit_pos, _grid_step, true)
		_has_snapped_pos = true
		_apply_ghost_transform()
		return

	var fallback_res: Dictionary = MolotokGridMath.intersect_plane(
		ray_origin, ray_dir, Vector3.UP, _elevation_y
	)
	var raw_fb_hit: Variant = fallback_res.get("hit", false)
	var is_fb_hit: bool = raw_fb_hit if raw_fb_hit is bool else false
	if is_fb_hit:
		var raw_fb_pt: Variant = fallback_res.get("point", Vector3.ZERO)
		var fb_pt: Vector3 = raw_fb_pt if raw_fb_pt is Vector3 else Vector3.ZERO
		var snapped_fb: Vector3 = MolotokGridMath.snap_vector3(fb_pt, _grid_step, false)
		snapped_fb.y = _elevation_y
		_last_snapped_pos = snapped_fb
		_has_snapped_pos = true
	_apply_ghost_transform()


## Performs a full-mask physics raycast in [param viewport_camera]'s World3D.
func _raycast_perspective(
	viewport_camera: Camera3D,
	ray_origin: Vector3,
	ray_dir: Vector3,
) -> Dictionary:
	var world: World3D = viewport_camera.get_world_3d()
	if not is_instance_valid(world):
		return {}
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if not is_instance_valid(space_state):
		return {}
	var ray_end: Vector3 = ray_origin + ray_dir * RAYCAST_LENGTH
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		ray_origin, ray_end, 0xFFFFFFFF
	)
	return space_state.intersect_ray(query)


## Instantiates a real copy of the armed prefab at the ghost pose using EditorUndoRedoManager.
func _stamp_instance(
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> void:
	if not is_armed():
		return
	var inst: Node = _armed_packed_scene.instantiate()
	if not is_instance_valid(inst):
		return
	var target_parent: Node = _resolve_target_parent(edited_root, selection)
	if inst is Node3D:
		var inst_3d: Node3D = inst as Node3D
		if target_parent is Node3D:
			var parent_3d: Node3D = target_parent as Node3D
			inst_3d.transform = (
				parent_3d.global_transform.affine_inverse() * _ghost_root.global_transform
			)
		else:
			inst_3d.transform = _ghost_root.global_transform

	if is_instance_valid(undo_redo):
		var short_name: String = _armed_scene_path.get_file().get_basename()
		undo_redo.create_action("Molotok Stamp %s" % short_name)
		undo_redo.add_do_method(target_parent, &"add_child", inst, true)
		undo_redo.add_do_property(inst, &"owner", edited_root)
		undo_redo.add_do_reference(inst)
		undo_redo.add_undo_method(target_parent, &"remove_child", inst)
		undo_redo.commit_action()
	else:
		target_parent.add_child(inst, true)
		inst.owner = edited_root

	_last_stamped_node = inst
	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(inst)


## Returns the first non-instanced Node3D inside [param edited_root] excluding the ghost, or root.
func _resolve_target_parent(edited_root: Node, selection: EditorSelection) -> Node:
	if not is_instance_valid(selection):
		return edited_root
	var selected: Array[Node] = selection.get_selected_nodes()
	for node: Node in selected:
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		if node == _ghost_root:
			continue
		if is_instance_valid(_ghost_root) and _ghost_root.is_ancestor_of(node):
			continue
		if is_instance_valid(_last_stamped_node) and node == _last_stamped_node:
			var stamped_parent: Node = node.get_parent()
			if (
				is_instance_valid(stamped_parent)
				and (stamped_parent == edited_root or edited_root.is_ancestor_of(stamped_parent))
			):
				return _climb_out_of_instanced_prefab(stamped_parent, edited_root)
			continue
		if node == edited_root or edited_root.is_ancestor_of(node):
			return _climb_out_of_instanced_prefab(node, edited_root)
	return edited_root


## Walks upward from [param candidate] until outside any instanced prefab scene root.
func _climb_out_of_instanced_prefab(candidate: Node, edited_root: Node) -> Node:
	var result: Node = candidate
	var curr: Node = candidate
	while is_instance_valid(curr) and curr != edited_root:
		if not curr.scene_file_path.is_empty():
			var outside: Node = curr.get_parent()
			if (
				is_instance_valid(outside)
				and (outside == edited_root or edited_root.is_ancestor_of(outside))
			):
				result = outside
			else:
				result = edited_root
		curr = curr.get_parent()
	return result


## Applies [_last_snapped_pos] and [_yaw_deg] to the active ghost root.
func _apply_ghost_transform() -> void:
	if not is_instance_valid(_ghost_root):
		return
	_ghost_root.global_position = _last_snapped_pos
	_ghost_root.rotation_degrees = Vector3(0.0, _yaw_deg, 0.0)


## Returns or lazily creates the shared translucent cyan ghost material.
func _get_ghost_material() -> StandardMaterial3D:
	if is_instance_valid(_ghost_material):
		return _ghost_material
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_material.albedo_color = Color(0.2, 0.85, 1.0, 0.45)
	return _ghost_material


## Recursively disables collisions and overrides mesh materials on ghost preview nodes.
func _prepare_ghost_subtree(node: Node, ghost_mat: StandardMaterial3D) -> void:
	if node is CollisionShape3D:
		var shape: CollisionShape3D = node as CollisionShape3D
		shape.disabled = true
	if node is CollisionObject3D:
		var col_obj: CollisionObject3D = node as CollisionObject3D
		col_obj.collision_layer = 0
		col_obj.collision_mask = 0
	if node is MeshInstance3D:
		var mesh_inst: MeshInstance3D = node as MeshInstance3D
		mesh_inst.material_override = ghost_mat
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if node is CSGShape3D:
		var csg_shape: CSGShape3D = node as CSGShape3D
		csg_shape.use_collision = false
		csg_shape.material_override = ghost_mat
		csg_shape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child: Node in node.get_children():
		_prepare_ghost_subtree(child, ghost_mat)
