@tool
class_name MolotokPlacer
extends RefCounted
## Ghost preview and grid-snapped 3D prefab placement controller for Molotok.

## Maximum raycast distance in meters for perspective surface placement.
const RAYCAST_LENGTH: float = 500.0

## Vertical offset above AABB bottom when starting downward floor-drop raycasts.
const FLOOR_DROP_RAY_OFFSET: float = 0.05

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
var _align_to_surface_normal: bool = false
var _last_surface_normal: Vector3 = Vector3.UP
var _work_plane: Transform3D = Transform3D.IDENTITY


## Arms placement for [param scene_path] and spawns a ghost preview under [param edited_root].
func arm(scene_path: String, edited_root: Node) -> bool:
	cancel()
	if scene_path.is_empty() or not is_instance_valid(edited_root):
		return false
	var avail: Dictionary = MolotokCatalog.evaluate_asset_availability(scene_path)
	if not MolotokGeometryUtils.get_bool(avail, "ok", false):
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
	_last_surface_normal = Vector3.UP
	_apply_ghost_transform()
	return true


## Frees any active ghost preview and clears armed placement state.
func cancel() -> void:
	if is_instance_valid(_ghost_root):
		var parent_node: Node = _ghost_root.get_parent()
		if is_instance_valid(parent_node):
			parent_node.remove_child(_ghost_root)
		if _ghost_root.is_inside_tree():
			_ghost_root.queue_free()
		else:
			_ghost_root.free()
	_ghost_root = null
	_armed_scene_path = ""
	_armed_packed_scene = null
	_has_snapped_pos = false
	_last_stamped_node = null
	_last_surface_normal = Vector3.UP


## Returns true when a ghost preview and packed scene are actively armed for placement.
func is_armed() -> bool:
	return is_instance_valid(_ghost_root) and is_instance_valid(_armed_packed_scene)


## Returns the active ghost preview root node, or null when not armed.
func get_ghost_root() -> Node3D:
	return _ghost_root if is_instance_valid(_ghost_root) else null


## Returns true if [param node] is a replaceable Node3D inside [param edited_root].
func is_node_replaceable(node: Node, edited_root: Node) -> bool:
	if not is_instance_valid(node) or not is_instance_valid(edited_root):
		return false
	if not (node is Node3D):
		return false
	if not node.is_inside_tree():
		return false
	if node == edited_root or node == _ghost_root:
		return false
	if is_instance_valid(_ghost_root) and _ghost_root.is_ancestor_of(node):
		return false
	if not edited_root.is_ancestor_of(node):
		return false
	var parent_node: Node = node.get_parent()
	if not is_instance_valid(parent_node):
		return false
	var curr: Node = parent_node
	while is_instance_valid(curr) and curr != edited_root:
		if not curr.scene_file_path.is_empty():
			if not edited_root.is_editable_instance(curr):
				return false
			if is_instance_valid(node.owner) and node.owner != edited_root:
				return false
		curr = curr.get_parent()
	return true


## Returns the lowest common non-instanced parent of [param targets] under [param edited_root].
func find_common_parent(targets: Array[Node3D], edited_root: Node) -> Node:
	if not is_instance_valid(edited_root) or targets.is_empty():
		return edited_root
	var common: Node = targets[0].get_parent()
	if not is_instance_valid(common):
		return edited_root
	for idx: int in range(1, targets.size()):
		var target_parent: Node = targets[idx].get_parent()
		if not is_instance_valid(target_parent):
			return edited_root
		while (
			is_instance_valid(common)
			and common != edited_root
			and common != target_parent
			and not common.is_ancestor_of(target_parent)
		):
			common = common.get_parent()
		if not is_instance_valid(common) or common == edited_root:
			return edited_root
	if common != edited_root and not edited_root.is_ancestor_of(common):
		return edited_root
	return _climb_out_of_instanced_prefab(common, edited_root)


## Replaces selected top-level Node3D targets in place with [param scene_path] in one undo step.
func replace_nodes_with_scene(
	nodes: Array[Node],
	scene_path: String,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> Dictionary:
	return _replace_nodes_with_scene_impl(nodes, scene_path, edited_root, selection, undo_redo)


## Replaces selected top-level Node3D targets with one linked instance of [param scene_path].
func replace_selection_with_linked_prefab(
	nodes: Array[Node],
	scene_path: String,
	anchor_transform: Transform3D,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: EditorUndoRedoManager,
) -> Dictionary:
	return _replace_selection_with_linked_prefab_impl(
		nodes, scene_path, anchor_transform, edited_root, selection, undo_redo
	)


## Internal implementation of [method replace_nodes_with_scene] supporting UndoRedo in tests.
func _replace_nodes_with_scene_impl(
	nodes: Array[Node],
	scene_path: String,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: Object,
) -> Dictionary:
	if not is_instance_valid(edited_root):
		return {"ok": false, "count": 0, "nodes": [], "error": "No active scene to modify."}
	if scene_path.is_empty():
		return {"ok": false, "count": 0, "nodes": [], "error": "No replacement scene specified."}

	var packed: PackedScene = ResourceLoader.load(scene_path) as PackedScene
	if not is_instance_valid(packed):
		return {
			"ok": false,
			"count": 0,
			"nodes": [],
			"error": "Cannot load scene asset: %s" % scene_path.get_file(),
		}

	var replaceable_candidates: Array[Node] = []
	for node: Node in nodes:
		if is_node_replaceable(node, edited_root):
			replaceable_candidates.append(node)
	var valid_targets: Array[Node3D] = filter_top_level_nodes(replaceable_candidates)

	if valid_targets.is_empty():
		return {
			"ok": false,
			"count": 0,
			"nodes": [],
			"error": "Select one or more replaceable 3D nodes first.",
		}

	var entries: Array[Dictionary] = []
	var new_nodes: Array[Node3D] = []
	for target: Node3D in valid_targets:
		var inst: Node = packed.instantiate()
		if not is_instance_valid(inst) or not (inst is Node3D):
			if is_instance_valid(inst):
				inst.free()
			for created: Node3D in new_nodes:
				if is_instance_valid(created):
					created.free()
			return {
				"ok": false,
				"count": 0,
				"nodes": [],
				"error": "Replacement scene root must be a Node3D: %s" % scene_path.get_file(),
			}
		var inst_3d: Node3D = inst as Node3D
		inst_3d.transform = target.transform
		new_nodes.append(inst_3d)
		(
			entries
			. append(
				{
					"old_node": target,
					"new_node": inst_3d,
					"parent": target.get_parent(),
					"child_idx": target.get_index(),
					"owned_nodes": _collect_owned_nodes(target, edited_root),
				}
			)
		)

	var short_name: String = scene_path.get_file().get_basename()
	if is_instance_valid(undo_redo):
		undo_redo.call(&"create_action", "Molotok Replace Selected (%s)" % short_name)
		for entry: Dictionary in entries:
			var old_node: Node3D = entry["old_node"] as Node3D
			var new_node: Node3D = entry["new_node"] as Node3D
			var parent_node: Node = entry["parent"] as Node
			var child_idx: int = entry["child_idx"] as int
			var owned_nodes: Array = entry["owned_nodes"] as Array
			_ur_add_do_method(undo_redo, parent_node, &"remove_child", [old_node])
			_ur_add_do_method(undo_redo, parent_node, &"add_child", [new_node, true])
			_ur_add_do_method(undo_redo, parent_node, &"move_child", [new_node, child_idx])
			undo_redo.call(&"add_do_property", new_node, &"owner", edited_root)
			undo_redo.call(&"add_do_reference", new_node)
			_ur_add_undo_method(undo_redo, parent_node, &"remove_child", [new_node])
			_ur_add_undo_method(undo_redo, parent_node, &"add_child", [old_node, true])
			_ur_add_undo_method(undo_redo, parent_node, &"move_child", [old_node, child_idx])
			for owned_entry: Variant in owned_nodes:
				if owned_entry is Dictionary:
					var owned_dict: Dictionary = owned_entry as Dictionary
					var owned_node: Node = owned_dict.get("node", null) as Node
					var orig_owner: Node = owned_dict.get("owner", null) as Node
					if is_instance_valid(owned_node):
						undo_redo.call(&"add_undo_property", owned_node, &"owner", orig_owner)
			undo_redo.call(&"add_undo_reference", old_node)
		undo_redo.call(&"commit_action")
	else:
		for entry: Dictionary in entries:
			var old_node: Node3D = entry["old_node"] as Node3D
			var new_node: Node3D = entry["new_node"] as Node3D
			var parent_node: Node = entry["parent"] as Node
			var child_idx: int = entry["child_idx"] as int
			parent_node.remove_child(old_node)
			parent_node.add_child(new_node, true)
			parent_node.move_child(new_node, child_idx)
			new_node.owner = edited_root
			old_node.queue_free()

	if is_instance_valid(selection):
		selection.clear()
		for new_node: Node3D in new_nodes:
			if is_instance_valid(new_node):
				selection.add_node(new_node)

	return {"ok": true, "count": new_nodes.size(), "nodes": new_nodes, "error": ""}


## Internal implementation of [method replace_selection_with_linked_prefab] supporting UndoRedo.
func _replace_selection_with_linked_prefab_impl(
	nodes: Array[Node],
	scene_path: String,
	anchor_transform: Transform3D,
	edited_root: Node,
	selection: EditorSelection,
	undo_redo: Object,
) -> Dictionary:
	if not is_instance_valid(edited_root):
		return {"ok": false, "node": null, "replaced_count": 0, "error": "No active scene."}
	if scene_path.is_empty():
		return {"ok": false, "node": null, "replaced_count": 0, "error": "Invalid prefab path."}

	var replaceable_candidates: Array[Node] = []
	for node: Node in nodes:
		if is_node_replaceable(node, edited_root):
			replaceable_candidates.append(node)
	var valid_targets: Array[Node3D] = filter_top_level_nodes(replaceable_candidates)

	if valid_targets.is_empty():
		return {
			"ok": false,
			"node": null,
			"replaced_count": 0,
			"error": "Selection cannot be replaced (scene root or uneditable instance).",
		}

	var packed: PackedScene = (
		ResourceLoader.load(scene_path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	)
	if not is_instance_valid(packed):
		return {
			"ok": false,
			"node": null,
			"replaced_count": 0,
			"error": "Failed to load saved prefab: %s" % scene_path.get_file(),
		}

	var inst: Node = packed.instantiate()
	if not is_instance_valid(inst) or not (inst is Node3D):
		if is_instance_valid(inst):
			inst.free()
		return {
			"ok": false,
			"node": null,
			"replaced_count": 0,
			"error": "Saved prefab root is not a Node3D.",
		}

	var inst_3d: Node3D = inst as Node3D
	var common_parent: Node = find_common_parent(valid_targets, edited_root)
	if common_parent is Node3D:
		var parent_3d: Node3D = common_parent as Node3D
		inst_3d.transform = parent_3d.global_transform.affine_inverse() * anchor_transform
	else:
		inst_3d.transform = anchor_transform

	var target_records: Array[Dictionary] = []
	for target: Node3D in valid_targets:
		(
			target_records
			. append(
				{
					"node": target,
					"parent": target.get_parent(),
					"child_idx": target.get_index(),
					"owned_nodes": _collect_owned_nodes(target, edited_root),
				}
			)
		)

	target_records.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.get("child_idx", 0)) < int(b.get("child_idx", 0))
	)

	var insert_idx: int = -1
	var all_share_common: bool = true
	for rec: Dictionary in target_records:
		if rec["parent"] != common_parent:
			all_share_common = false
			break
	if all_share_common and not target_records.is_empty():
		insert_idx = int(target_records[0]["child_idx"])

	var short_name: String = scene_path.get_file().get_basename()
	if is_instance_valid(undo_redo):
		undo_redo.call(&"create_action", "Molotok Replace with Prefab (%s)" % short_name)
		for rec: Dictionary in target_records:
			var old_node: Node3D = rec["node"] as Node3D
			var old_parent: Node = rec["parent"] as Node
			_ur_add_do_method(undo_redo, old_parent, &"remove_child", [old_node])
			undo_redo.call(&"add_undo_reference", old_node)
		_ur_add_do_method(undo_redo, common_parent, &"add_child", [inst_3d, true])
		if insert_idx >= 0:
			_ur_add_do_method(undo_redo, common_parent, &"move_child", [inst_3d, insert_idx])
		undo_redo.call(&"add_do_property", inst_3d, &"owner", edited_root)
		undo_redo.call(&"add_do_reference", inst_3d)
		_ur_add_undo_method(undo_redo, common_parent, &"remove_child", [inst_3d])
		for rec: Dictionary in target_records:
			var old_node: Node3D = rec["node"] as Node3D
			var old_parent: Node = rec["parent"] as Node
			var old_idx: int = rec["child_idx"] as int
			var owned_nodes: Array = rec["owned_nodes"] as Array
			_ur_add_undo_method(undo_redo, old_parent, &"add_child", [old_node, true])
			_ur_add_undo_method(undo_redo, old_parent, &"move_child", [old_node, old_idx])
			for owned_entry: Variant in owned_nodes:
				if owned_entry is Dictionary:
					var owned_dict: Dictionary = owned_entry as Dictionary
					var owned_node: Node = owned_dict.get("node", null) as Node
					var orig_owner: Node = owned_dict.get("owner", null) as Node
					if is_instance_valid(owned_node):
						undo_redo.call(&"add_undo_property", owned_node, &"owner", orig_owner)
		undo_redo.call(&"commit_action")
	else:
		for rec: Dictionary in target_records:
			var old_node: Node3D = rec["node"] as Node3D
			var old_parent: Node = rec["parent"] as Node
			old_parent.remove_child(old_node)
			old_node.queue_free()
		common_parent.add_child(inst_3d, true)
		if insert_idx >= 0:
			common_parent.move_child(inst_3d, insert_idx)
		inst_3d.owner = edited_root

	if is_instance_valid(selection):
		selection.clear()
		selection.add_node(inst_3d)

	return {
		"ok": true,
		"node": inst_3d,
		"replaced_count": target_records.size(),
		"error": "",
	}


## Dispatches add_do_method on either [EditorUndoRedoManager] or headless [UndoRedo].
static func _ur_add_do_method(
	undo_redo: Object,
	target: Object,
	method: StringName,
	args: Array,
) -> void:
	if undo_redo is UndoRedo:
		var ur: UndoRedo = undo_redo as UndoRedo
		ur.add_do_method(Callable(target, method).bindv(args))
	else:
		var call_args: Array = [target, method]
		call_args.append_array(args)
		undo_redo.callv(&"add_do_method", call_args)


## Dispatches add_undo_method on either [EditorUndoRedoManager] or headless [UndoRedo].
static func _ur_add_undo_method(
	undo_redo: Object,
	target: Object,
	method: StringName,
	args: Array,
) -> void:
	if undo_redo is UndoRedo:
		var ur: UndoRedo = undo_redo as UndoRedo
		ur.add_undo_method(Callable(target, method).bindv(args))
	else:
		var call_args: Array = [target, method]
		call_args.append_array(args)
		undo_redo.callv(&"add_undo_method", call_args)


## Records [param root] and all descendants whose owner is [param edited_root] for Undo restoration.
static func _collect_owned_nodes(root: Node, edited_root: Node) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	_collect_owned_nodes_recursive(root, edited_root, result)
	return result


static func _collect_owned_nodes_recursive(
	node: Node,
	edited_root: Node,
	out: Array[Dictionary],
) -> void:
	if not is_instance_valid(node):
		return
	if node.owner == edited_root or not is_instance_valid(node.owner):
		out.append({"node": node, "owner": node.owner})
	if not node.scene_file_path.is_empty():
		return
	for child: Node in node.get_children():
		_collect_owned_nodes_recursive(child, edited_root, out)


## Toggles surface-normal alignment for floor drops (and ghost placement) and refreshes any ghost.
func set_align_to_surface_normal(enabled: bool) -> void:
	_align_to_surface_normal = enabled
	if is_armed():
		_apply_ghost_transform()


## Returns true when surface-normal alignment is enabled for floor drops and prefab placement.
func is_align_to_surface_normal_enabled() -> bool:
	return _align_to_surface_normal


## Filters [param nodes] to unique top-level Node3D instances, excluding selected descendants.
static func filter_top_level_nodes(nodes: Array[Node]) -> Array[Node3D]:
	var candidates: Array[Node3D] = []
	for node: Node in nodes:
		if is_instance_valid(node) and node is Node3D:
			var node_3d: Node3D = node as Node3D
			if not candidates.has(node_3d):
				candidates.append(node_3d)
	var result: Array[Node3D] = []
	for candidate: Node3D in candidates:
		var has_selected_ancestor: bool = false
		for other: Node3D in candidates:
			if other != candidate and other.is_ancestor_of(candidate):
				has_selected_ancestor = true
				break
		if not has_selected_ancestor:
			result.append(candidate)
	return result


## Computes the merged world-space AABB across all VisualInstance3D descendants of [param root].
static func compute_world_aabb(root: Node3D) -> Dictionary:
	if not is_instance_valid(root):
		return {"valid": false, "aabb": AABB()}
	var state: Dictionary = {"valid": false, "aabb": AABB()}
	var root_xform: Transform3D = root.global_transform if root.is_inside_tree() else root.transform
	_accumulate_world_aabb(root, root_xform, true, state)
	return state


## Drops selected top-level Node3D instances onto the first surface below under one undo action.
## When surface-normal alignment is enabled, tilts each node to match the hit surface normal
## while preserving its local yaw and scale.
func drop_nodes_to_floor(
	nodes: Array[Node],
	world: World3D,
	undo_redo: Object = null,
) -> int:
	if not is_instance_valid(world):
		return 0
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if not is_instance_valid(space_state):
		return 0

	var targets: Array[Node3D] = filter_top_level_nodes(nodes)
	if targets.is_empty():
		return 0

	var changes: Array[Dictionary] = []
	for node_3d: Node3D in targets:
		if not is_instance_valid(node_3d) or not node_3d.is_inside_tree():
			continue
		if node_3d == _ghost_root:
			continue
		var bounds_info: Dictionary = compute_world_aabb(node_3d)
		var raw_valid: Variant = bounds_info.get("valid", false)
		var has_bounds: bool = raw_valid if raw_valid is bool else false
		var bottom_y: float = node_3d.global_position.y
		var ray_origin: Vector3 = node_3d.global_position + Vector3(0.0, FLOOR_DROP_RAY_OFFSET, 0.0)
		if has_bounds:
			var raw_aabb: Variant = bounds_info.get("aabb", AABB())
			var bounds: AABB = raw_aabb if raw_aabb is AABB else AABB()
			bottom_y = bounds.position.y
			var center: Vector3 = bounds.get_center()
			ray_origin = Vector3(center.x, bottom_y + FLOOR_DROP_RAY_OFFSET, center.z)

		var ray_end: Vector3 = ray_origin + Vector3.DOWN * RAYCAST_LENGTH
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			ray_origin, ray_end, 0xFFFFFFFF
		)
		var exclude_rids: Array[RID] = []
		_collect_collision_rids(node_3d, exclude_rids)
		query.exclude = exclude_rids

		var hit: Dictionary = space_state.intersect_ray(query)
		if hit.is_empty() or not hit.has("position"):
			continue
		var raw_hit_pos: Variant = hit.get("position", Vector3.ZERO)
		var hit_pos: Vector3 = raw_hit_pos if raw_hit_pos is Vector3 else Vector3.ZERO
		var delta_y: float = hit_pos.y - bottom_y
		var old_transform: Transform3D = node_3d.global_transform
		var old_pos: Vector3 = old_transform.origin
		var new_pos: Vector3 = Vector3(old_pos.x, old_pos.y + delta_y, old_pos.z)
		var new_basis: Basis = old_transform.basis
		if _align_to_surface_normal:
			var raw_hit_normal: Variant = hit.get("normal", Vector3.UP)
			var hit_normal: Vector3 = raw_hit_normal if raw_hit_normal is Vector3 else Vector3.UP
			var saved_scale: Vector3 = old_transform.basis.get_scale()
			var yaw_deg: float = rad_to_deg(old_transform.basis.orthonormalized().get_euler().y)
			var aligned: Basis = MolotokGridMath.compute_surface_aligned_basis(hit_normal, yaw_deg)
			new_basis = aligned.scaled_local(saved_scale)
		var new_transform: Transform3D = Transform3D(new_basis, new_pos)
		(
			changes
			. append(
				{
					"node": node_3d,
					"old_transform": old_transform,
					"new_transform": new_transform,
				}
			)
		)

	if changes.is_empty():
		return 0

	if is_instance_valid(undo_redo) and undo_redo is EditorUndoRedoManager:
		var editor_ur: EditorUndoRedoManager = undo_redo as EditorUndoRedoManager
		editor_ur.create_action("Molotok Drop to Floor")
		for change: Dictionary in changes:
			var target: Node3D = change["node"] as Node3D
			var old_xform: Transform3D = change["old_transform"] as Transform3D
			var new_xform: Transform3D = change["new_transform"] as Transform3D
			editor_ur.add_do_property(target, &"global_transform", new_xform)
			editor_ur.add_undo_property(target, &"global_transform", old_xform)
		editor_ur.commit_action()
	elif is_instance_valid(undo_redo) and undo_redo is UndoRedo:
		var ur: UndoRedo = undo_redo as UndoRedo
		ur.create_action("Molotok Drop to Floor")
		for change: Dictionary in changes:
			var target: Node3D = change["node"] as Node3D
			var old_xform: Transform3D = change["old_transform"] as Transform3D
			var new_xform: Transform3D = change["new_transform"] as Transform3D
			ur.add_do_property(target, &"global_transform", new_xform)
			ur.add_undo_property(target, &"global_transform", old_xform)
		ur.commit_action()
	else:
		for change: Dictionary in changes:
			var target: Node3D = change["node"] as Node3D
			var new_xform: Transform3D = change["new_transform"] as Transform3D
			target.global_transform = new_xform

	return changes.size()


## Updates the active placement grid step in meters and re-snaps the current ghost position.
func set_grid_step(step: float) -> void:
	if step <= 0.0:
		return
	_grid_step = step
	if is_armed() and _has_snapped_pos:
		_last_snapped_pos = MolotokGridMath.snap_vector3_on_plane(
			_last_snapped_pos, _grid_step, _work_plane, true
		)
		_apply_ghost_transform()


## Updates the active work plane transform and re-snaps any armed ghost preview.
func set_work_plane(work_plane: Transform3D) -> void:
	_work_plane = work_plane
	if is_armed():
		if _has_snapped_pos:
			_last_snapped_pos = MolotokGridMath.snap_vector3_on_plane(
				_last_snapped_pos, _grid_step, _work_plane, true
			)
		_apply_ghost_transform()


## Returns the active work plane transform used for placement snapping.
func get_work_plane() -> Transform3D:
	return _work_plane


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
	if _work_plane == Transform3D.IDENTITY:
		_last_snapped_pos.y = _elevation_y
	else:
		var local_pos: Vector3 = MolotokGridMath.world_to_work_plane(_last_snapped_pos, _work_plane)
		local_pos.y = _elevation_y
		_last_snapped_pos = MolotokGridMath.work_plane_to_world(local_pos, _work_plane)
	_has_snapped_pos = true
	_apply_ghost_transform()


## Updates snapped ghost world position from the viewport cursor ray.
func _update_ghost_from_cursor(viewport_camera: Camera3D, cursor_pos: Vector2) -> void:
	var ray_origin: Vector3 = viewport_camera.project_ray_origin(cursor_pos)
	var ray_dir: Vector3 = viewport_camera.project_ray_normal(cursor_pos)
	var plane_up: Vector3 = (
		Vector3.UP if _work_plane == Transform3D.IDENTITY else _work_plane.basis.y.normalized()
	)

	if viewport_camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var plane_normal: Vector3 = -viewport_camera.global_transform.basis.z.normalized()
		var default_ref: Vector3 = (
			Vector3(0.0, _elevation_y, 0.0)
			if _work_plane == Transform3D.IDENTITY
			else MolotokGridMath.work_plane_to_world(Vector3(0.0, _elevation_y, 0.0), _work_plane)
		)
		var ref_point: Vector3 = _last_snapped_pos if _has_snapped_pos else default_ref
		var plane_d: float = plane_normal.dot(ref_point)
		var hit_res: Dictionary = MolotokGridMath.intersect_plane(
			ray_origin, ray_dir, plane_normal, plane_d
		)
		var raw_hit: Variant = hit_res.get("hit", false)
		var is_hit: bool = raw_hit if raw_hit is bool else false
		if is_hit:
			var raw_pt: Variant = hit_res.get("point", Vector3.ZERO)
			var pt: Vector3 = raw_pt if raw_pt is Vector3 else Vector3.ZERO
			_last_snapped_pos = MolotokGridMath.snap_vector3_on_plane(
				pt, _grid_step, _work_plane, true
			)
			_has_snapped_pos = true
		_last_surface_normal = plane_up
		_apply_ghost_transform()
		return

	var ray_hit: Dictionary = _raycast_perspective(viewport_camera, ray_origin, ray_dir)
	if not ray_hit.is_empty() and ray_hit.has("position"):
		var raw_pos: Variant = ray_hit.get("position", Vector3.ZERO)
		var hit_pos: Vector3 = raw_pos if raw_pos is Vector3 else Vector3.ZERO
		var raw_norm: Variant = ray_hit.get("normal", Vector3.UP)
		var hit_norm: Vector3 = raw_norm if raw_norm is Vector3 else Vector3.UP
		_last_surface_normal = (
			hit_norm.normalized() if hit_norm.length_squared() > 1e-6 else plane_up
		)
		_last_snapped_pos = MolotokGridMath.snap_vector3_on_plane(
			hit_pos, _grid_step, _work_plane, true
		)
		_has_snapped_pos = true
		_apply_ghost_transform()
		return

	var fb_plane_d: float = (
		_elevation_y
		if _work_plane == Transform3D.IDENTITY
		else plane_up.dot(_work_plane.origin + plane_up * _elevation_y)
	)
	var fallback_res: Dictionary = MolotokGridMath.intersect_plane(
		ray_origin, ray_dir, plane_up, fb_plane_d
	)
	var raw_fb_hit: Variant = fallback_res.get("hit", false)
	var is_fb_hit: bool = raw_fb_hit if raw_fb_hit is bool else false
	if is_fb_hit:
		var raw_fb_pt: Variant = fallback_res.get("point", Vector3.ZERO)
		var fb_pt: Vector3 = raw_fb_pt if raw_fb_pt is Vector3 else Vector3.ZERO
		if _work_plane == Transform3D.IDENTITY:
			var snapped_fb: Vector3 = MolotokGridMath.snap_vector3(fb_pt, _grid_step, false)
			snapped_fb.y = _elevation_y
			_last_snapped_pos = snapped_fb
		else:
			var local_fb: Vector3 = MolotokGridMath.world_to_work_plane(fb_pt, _work_plane)
			var snapped_local: Vector3 = MolotokGridMath.snap_vector3(local_fb, _grid_step, false)
			snapped_local.y = _elevation_y
			_last_snapped_pos = MolotokGridMath.work_plane_to_world(snapped_local, _work_plane)
		_has_snapped_pos = true
	_last_surface_normal = plane_up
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


## Applies [_last_snapped_pos] and orientation to the active ghost root.
func _apply_ghost_transform() -> void:
	if not is_instance_valid(_ghost_root):
		return
	_ghost_root.global_position = _last_snapped_pos
	if _align_to_surface_normal:
		var saved_scale: Vector3 = _ghost_root.scale
		var aligned: Basis = MolotokGridMath.compute_surface_aligned_basis(
			_last_surface_normal, _yaw_deg
		)
		_ghost_root.global_basis = aligned.scaled_local(saved_scale)
	elif _work_plane != Transform3D.IDENTITY:
		var saved_scale: Vector3 = _ghost_root.scale
		var plane_basis: Basis = (
			(_work_plane.basis * Basis(Vector3.UP, deg_to_rad(_yaw_deg))).orthonormalized()
		)
		_ghost_root.global_basis = plane_basis.scaled_local(saved_scale)
	else:
		_ghost_root.rotation_degrees = Vector3(0.0, _yaw_deg, 0.0)


## Recursively accumulates world-space VisualInstance3D AABBs into [param state].
static func _accumulate_world_aabb(
	node: Node,
	parent_xform: Transform3D,
	is_root: bool,
	state: Dictionary,
) -> void:
	var xform: Transform3D = parent_xform
	if not is_root and node is Node3D:
		var node_3d: Node3D = node as Node3D
		if node_3d.is_inside_tree():
			xform = node_3d.global_transform
		elif node_3d.top_level:
			xform = node_3d.transform
		else:
			xform = parent_xform * node_3d.transform
	if node is VisualInstance3D:
		var vis: VisualInstance3D = node as VisualInstance3D
		var local_aabb: AABB = vis.get_aabb()
		if local_aabb.size.length_squared() > 1e-10:
			var world_aabb: AABB = xform * local_aabb
			var raw_valid: Variant = state.get("valid", false)
			var has_bounds: bool = raw_valid if raw_valid is bool else false
			if not has_bounds:
				state["aabb"] = world_aabb
				state["valid"] = true
			else:
				var existing: AABB = state["aabb"] as AABB
				state["aabb"] = existing.merge(world_aabb)
	for child: Node in node.get_children():
		_accumulate_world_aabb(child, xform, false, state)


## Recursively collects all CollisionObject3D RIDs under [param node] into [param out_rids].
static func _collect_collision_rids(node: Node, out_rids: Array[RID]) -> void:
	if node is CollisionObject3D:
		var col_obj: CollisionObject3D = node as CollisionObject3D
		out_rids.append(col_obj.get_rid())
	for child: Node in node.get_children():
		_collect_collision_rids(child, out_rids)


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
