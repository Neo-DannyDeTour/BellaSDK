@tool
class_name MolotokSelectionSets
extends RefCounted
## Scene-persisted Selection Sets (visibility, lock, export exclusion) and Select Similar logic.

## Metadata key stored on the edited scene root holding the Array of set definition Dictionaries.
const SCENE_SETS_META_KEY: StringName = &"molotok_selection_sets"

## Metadata key stored on member Node3D nodes holding their PackedStringArray of set IDs.
const NODE_SET_IDS_META_KEY: StringName = &"molotok_selection_set_ids"

## Godot's native node lock metadata key checked by the 3D viewport selection/transform gizmo.
const GODOT_LOCK_META_KEY: StringName = &"_edit_lock_"

## Valid boolean flag names on a Selection Set definition dictionary.
const VALID_FLAGS: PackedStringArray = [
	"visible",
	"locked",
	"exclude_from_export",
]

static var _id_counter: int = 0


## Returns normalized copies of all Selection Set dictionaries stored on [param scene_root].
static func get_sets(scene_root: Node) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not is_instance_valid(scene_root) or not scene_root.has_meta(SCENE_SETS_META_KEY):
		return result
	var raw: Variant = scene_root.get_meta(SCENE_SETS_META_KEY)
	if not (raw is Array):
		return result
	var seen_ids: Dictionary[String, bool] = {}
	for entry: Variant in raw as Array:
		if not (entry is Dictionary):
			continue
		var norm: Dictionary = _normalize_set_dict(entry as Dictionary)
		var set_id: String = str(norm.get("id", ""))
		if set_id.is_empty() or seen_ids.has(set_id):
			continue
		seen_ids[set_id] = true
		result.append(norm)
	return result


## Returns a copy of the Selection Set dictionary matching [param set_id], or empty if not found.
static func get_set_by_id(scene_root: Node, set_id: String) -> Dictionary:
	if set_id.is_empty():
		return {}
	for entry: Dictionary in get_sets(scene_root):
		if str(entry.get("id", "")) == set_id:
			return entry
	return {}


## Returns the list of Selection Set IDs assigned to [param node].
static func get_node_set_ids(node: Node) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	if not is_instance_valid(node) or not node.has_meta(NODE_SET_IDS_META_KEY):
		return result
	var raw: Variant = node.get_meta(NODE_SET_IDS_META_KEY)
	if raw is PackedStringArray:
		for item: String in raw as PackedStringArray:
			var cleaned: String = item.strip_edges()
			if not cleaned.is_empty() and not result.has(cleaned):
				result.append(cleaned)
	elif raw is Array:
		for item: Variant in raw as Array:
			if item is String:
				var cleaned: String = (item as String).strip_edges()
				if not cleaned.is_empty() and not result.has(cleaned):
					result.append(cleaned)
	return result


## Returns true if [param node] belongs to at least one defined Selection Set in [param scene_root].
static func has_any_set_membership(scene_root: Node, node: Node) -> bool:
	var ids: PackedStringArray = get_node_set_ids(node)
	if ids.is_empty():
		return false
	var sets_by_id: Dictionary = _index_sets_by_id(get_sets(scene_root))
	for set_id: String in ids:
		if sets_by_id.has(set_id):
			return true
	return false


## Returns all descendant [Node3D] nodes in [param scene_root] belonging to [param set_id].
static func get_set_members(scene_root: Node, set_id: String) -> Array[Node3D]:
	var members: Array[Node3D] = []
	if not is_instance_valid(scene_root) or set_id.is_empty():
		return members
	var queue: Array[Node] = []
	for child: Node in scene_root.get_children():
		queue.append(child)
	while not queue.is_empty():
		var curr: Node = queue.pop_front()
		if not is_instance_valid(curr):
			continue
		if curr is Node3D:
			var ids: PackedStringArray = get_node_set_ids(curr)
			if ids.has(set_id):
				members.append(curr as Node3D)
		for child: Node in curr.get_children():
			queue.append(child)
	return members


## Returns a Dictionary mapping each set_id (String) in [param scene_root] to its member count.
static func get_set_member_counts(scene_root: Node) -> Dictionary:
	var counts: Dictionary = {}
	if not is_instance_valid(scene_root):
		return counts
	var sets: Array[Dictionary] = get_sets(scene_root)
	for entry: Dictionary in sets:
		counts[str(entry.get("id", ""))] = 0
	if counts.is_empty():
		return counts
	var queue: Array[Node] = []
	for child: Node in scene_root.get_children():
		queue.append(child)
	while not queue.is_empty():
		var curr: Node = queue.pop_front()
		if not is_instance_valid(curr):
			continue
		if curr is Node3D:
			var ids: PackedStringArray = get_node_set_ids(curr)
			for set_id: String in ids:
				if counts.has(set_id):
					counts[set_id] = int(counts[set_id]) + 1
		for child: Node in curr.get_children():
			queue.append(child)
	return counts


## Computes effective visibility for [param node] across all sets it belongs to.
## Returns false if any assigned set has visible == false; otherwise returns true.
static func compute_effective_visibility(
	scene_root: Node, node: Node, sets_override: Array[Dictionary] = []
) -> bool:
	var ids: PackedStringArray = get_node_set_ids(node)
	if ids.is_empty():
		return true
	var sets_list: Array[Dictionary] = (
		sets_override if not sets_override.is_empty() else get_sets(scene_root)
	)
	var sets_by_id: Dictionary = _index_sets_by_id(sets_list)
	for set_id: String in ids:
		if sets_by_id.has(set_id):
			var set_dict: Dictionary = sets_by_id[set_id] as Dictionary
			if not bool(set_dict.get("visible", true)):
				return false
	return true


## Returns true when [param node] belongs to any Selection Set marked hidden (visible == false).
static func is_node_hidden_by_sets(scene_root: Node, node: Node) -> bool:
	return not compute_effective_visibility(scene_root, node)


## Computes effective lock state for [param node] across all sets it belongs to.
## Returns true if any assigned set has locked == true; otherwise returns false.
static func compute_effective_locked(
	scene_root: Node, node: Node, sets_override: Array[Dictionary] = []
) -> bool:
	var ids: PackedStringArray = get_node_set_ids(node)
	if ids.is_empty():
		return false
	var sets_list: Array[Dictionary] = (
		sets_override if not sets_override.is_empty() else get_sets(scene_root)
	)
	var sets_by_id: Dictionary = _index_sets_by_id(sets_list)
	for set_id: String in ids:
		if sets_by_id.has(set_id):
			var set_dict: Dictionary = sets_by_id[set_id] as Dictionary
			if bool(set_dict.get("locked", false)):
				return true
	return false


## Returns true if [param node] is locked via Godot's native _edit_lock_ metadata or a locked set.
static func is_node_locked(node: Node, scene_root: Node = null) -> bool:
	if not is_instance_valid(node):
		return false
	if node.has_meta(GODOT_LOCK_META_KEY) and bool(node.get_meta(GODOT_LOCK_META_KEY)):
		return true
	if is_instance_valid(scene_root) and compute_effective_locked(scene_root, node):
		return true
	return false


## Returns true when [param node] belongs to any Selection Set marked exclude_from_export == true.
static func is_node_excluded_from_export(scene_root: Node, node: Node) -> bool:
	var ids: PackedStringArray = get_node_set_ids(node)
	if ids.is_empty():
		return false
	var sets_by_id: Dictionary = _index_sets_by_id(get_sets(scene_root))
	for set_id: String in ids:
		if sets_by_id.has(set_id):
			var set_dict: Dictionary = sets_by_id[set_id] as Dictionary
			if bool(set_dict.get("exclude_from_export", false)):
				return true
	return false


## Creates a new Selection Set in [param scene_root] with [param initial_nodes] and UndoRedo.
## Returns the newly generated set ID, or empty string on invalid input.
static func create_set(
	scene_root: Node,
	set_name: String,
	initial_nodes: Array[Node] = [],
	undo_redo: Object = null,
) -> String:
	if not is_instance_valid(scene_root):
		return ""
	var existing_sets: Array[Dictionary] = get_sets(scene_root)
	var trimmed: String = set_name.strip_edges()
	if trimmed.is_empty():
		trimmed = _generate_default_set_name(existing_sets)
	var set_id: String = _generate_unique_set_id(existing_sets)
	var new_entry: Dictionary = {
		"id": set_id,
		"name": trimmed,
		"visible": true,
		"locked": false,
		"exclude_from_export": false,
	}
	var new_sets: Array = _clone_sets_for_meta(existing_sets)
	new_sets.append(new_entry)
	var old_has_meta: bool = scene_root.has_meta(SCENE_SETS_META_KEY)
	var old_sets: Array = _clone_sets_for_meta(existing_sets)

	var valid_nodes: Array[Node3D] = _filter_valid_member_nodes(scene_root, initial_nodes)

	if is_instance_valid(undo_redo):
		undo_redo.call(&"create_action", "Molotok Create Selection Set '%s'" % trimmed)
		_ur_record_scene_sets(undo_redo, scene_root, old_has_meta, old_sets, new_sets)
		for node_3d: Node3D in valid_nodes:
			var old_has_node_meta: bool = node_3d.has_meta(NODE_SET_IDS_META_KEY)
			var old_ids: PackedStringArray = get_node_set_ids(node_3d)
			if old_ids.has(set_id):
				continue
			var new_ids: PackedStringArray = old_ids.duplicate()
			new_ids.append(set_id)
			_ur_record_node_ids(undo_redo, node_3d, old_has_node_meta, old_ids, new_ids)
		undo_redo.call(&"commit_action")
	else:
		_set_scene_sets_meta(scene_root, new_sets)
		for node_3d: Node3D in valid_nodes:
			var ids: PackedStringArray = get_node_set_ids(node_3d)
			if not ids.has(set_id):
				ids.append(set_id)
				_set_node_ids_meta(node_3d, ids)
	return set_id


## Renames Selection Set [param set_id] to [param new_name] with UndoRedo support.
static func rename_set(
	scene_root: Node,
	set_id: String,
	new_name: String,
	undo_redo: Object = null,
) -> bool:
	if not is_instance_valid(scene_root) or set_id.is_empty():
		return false
	var trimmed: String = new_name.strip_edges()
	if trimmed.is_empty():
		return false
	var existing_sets: Array[Dictionary] = get_sets(scene_root)
	var found_idx: int = _find_set_index(existing_sets, set_id)
	if found_idx < 0:
		return false
	if str(existing_sets[found_idx].get("name", "")) == trimmed:
		return false
	var old_has_meta: bool = scene_root.has_meta(SCENE_SETS_META_KEY)
	var old_sets: Array = _clone_sets_for_meta(existing_sets)
	var new_sets: Array = _clone_sets_for_meta(existing_sets)
	(new_sets[found_idx] as Dictionary)["name"] = trimmed

	if is_instance_valid(undo_redo):
		undo_redo.call(&"create_action", "Molotok Rename Selection Set '%s'" % trimmed)
		_ur_record_scene_sets(undo_redo, scene_root, old_has_meta, old_sets, new_sets)
		undo_redo.call(&"commit_action")
	else:
		_set_scene_sets_meta(scene_root, new_sets)
	return true


## Deletes Selection Set [param set_id], strips its ID from members, and restores member states.
static func delete_set(
	scene_root: Node,
	set_id: String,
	undo_redo: Object = null,
) -> bool:
	if not is_instance_valid(scene_root) or set_id.is_empty():
		return false
	var existing_sets: Array[Dictionary] = get_sets(scene_root)
	var found_idx: int = _find_set_index(existing_sets, set_id)
	if found_idx < 0:
		return false
	var set_name: String = str(existing_sets[found_idx].get("name", set_id))
	var old_has_meta: bool = scene_root.has_meta(SCENE_SETS_META_KEY)
	var old_sets: Array = _clone_sets_for_meta(existing_sets)
	var remaining_typed: Array[Dictionary] = []
	for idx: int in range(existing_sets.size()):
		if idx != found_idx:
			remaining_typed.append(existing_sets[idx].duplicate(true))
	var new_sets: Array = _clone_sets_for_meta(remaining_typed)
	var members: Array[Node3D] = get_set_members(scene_root, set_id)

	if is_instance_valid(undo_redo):
		undo_redo.call(&"create_action", "Molotok Delete Selection Set '%s'" % set_name)
		_ur_record_scene_sets(undo_redo, scene_root, old_has_meta, old_sets, new_sets)
		for member: Node3D in members:
			var old_has_node_meta: bool = member.has_meta(NODE_SET_IDS_META_KEY)
			var old_ids: PackedStringArray = get_node_set_ids(member)
			var new_ids: PackedStringArray = _remove_id_from_array(old_ids, set_id)
			_ur_record_node_ids(undo_redo, member, old_has_node_meta, old_ids, new_ids)

			var new_vis: bool = _compute_visibility_for_ids(new_ids, remaining_typed)
			var old_vis: bool = member.visible
			if old_vis != new_vis:
				undo_redo.call(&"add_do_property", member, &"visible", new_vis)
				undo_redo.call(&"add_undo_property", member, &"visible", old_vis)

			var old_has_lock: bool = member.has_meta(GODOT_LOCK_META_KEY)
			var old_lock_val: Variant = (
				member.get_meta(GODOT_LOCK_META_KEY) if old_has_lock else false
			)
			var new_locked: bool = _compute_locked_for_ids(new_ids, remaining_typed)
			_ur_record_node_lock(undo_redo, member, old_has_lock, old_lock_val, new_locked)
		undo_redo.call(&"commit_action")
	else:
		_set_scene_sets_meta(scene_root, new_sets)
		for member: Node3D in members:
			var new_ids: PackedStringArray = _remove_id_from_array(get_node_set_ids(member), set_id)
			_set_node_ids_meta(member, new_ids)
			member.visible = _compute_visibility_for_ids(new_ids, remaining_typed)
			_apply_node_lock_meta(member, _compute_locked_for_ids(new_ids, remaining_typed))
	return true


## Adds valid [Node3D] entries from [param nodes] to [param set_id], syncing visibility and lock.
## Returns the count of nodes newly added to the set.
static func add_nodes_to_set(
	scene_root: Node,
	set_id: String,
	nodes: Array[Node],
	undo_redo: Object = null,
) -> int:
	if not is_instance_valid(scene_root) or set_id.is_empty():
		return 0
	var sets_list: Array[Dictionary] = get_sets(scene_root)
	var found_idx: int = _find_set_index(sets_list, set_id)
	if found_idx < 0:
		return 0
	var set_name: String = str(sets_list[found_idx].get("name", set_id))
	var valid_nodes: Array[Node3D] = _filter_valid_member_nodes(scene_root, nodes)
	var to_add: Array[Node3D] = []
	for node_3d: Node3D in valid_nodes:
		if not get_node_set_ids(node_3d).has(set_id):
			to_add.append(node_3d)
	if to_add.is_empty():
		return 0

	if is_instance_valid(undo_redo):
		undo_redo.call(&"create_action", "Molotok Add to Selection Set '%s'" % set_name)
		for node_3d: Node3D in to_add:
			var old_has_meta: bool = node_3d.has_meta(NODE_SET_IDS_META_KEY)
			var old_ids: PackedStringArray = get_node_set_ids(node_3d)
			var new_ids: PackedStringArray = old_ids.duplicate()
			new_ids.append(set_id)
			_ur_record_node_ids(undo_redo, node_3d, old_has_meta, old_ids, new_ids)

			var new_vis: bool = _compute_visibility_for_ids(new_ids, sets_list)
			if not new_vis and node_3d.visible:
				undo_redo.call(&"add_do_property", node_3d, &"visible", false)
				undo_redo.call(&"add_undo_property", node_3d, &"visible", true)

			var new_locked: bool = _compute_locked_for_ids(new_ids, sets_list)
			if new_locked:
				var old_has_lock: bool = node_3d.has_meta(GODOT_LOCK_META_KEY)
				var old_lock_val: Variant = (
					node_3d.get_meta(GODOT_LOCK_META_KEY) if old_has_lock else false
				)
				_ur_record_node_lock(undo_redo, node_3d, old_has_lock, old_lock_val, true)
		undo_redo.call(&"commit_action")
	else:
		for node_3d: Node3D in to_add:
			var new_ids: PackedStringArray = get_node_set_ids(node_3d)
			new_ids.append(set_id)
			_set_node_ids_meta(node_3d, new_ids)
			if not _compute_visibility_for_ids(new_ids, sets_list):
				node_3d.visible = false
			if _compute_locked_for_ids(new_ids, sets_list):
				_apply_node_lock_meta(node_3d, true)
	return to_add.size()


## Removes valid [Node3D] entries in [param nodes] from [param set_id], updating visibility/lock.
## Returns the count of nodes removed from the set.
static func remove_nodes_from_set(
	scene_root: Node,
	set_id: String,
	nodes: Array[Node],
	undo_redo: Object = null,
) -> int:
	if not is_instance_valid(scene_root) or set_id.is_empty():
		return 0
	var sets_list: Array[Dictionary] = get_sets(scene_root)
	var found_idx: int = _find_set_index(sets_list, set_id)
	if found_idx < 0:
		return 0
	var set_name: String = str(sets_list[found_idx].get("name", set_id))
	var valid_nodes: Array[Node3D] = _filter_valid_member_nodes(scene_root, nodes)
	var to_remove: Array[Node3D] = []
	for node_3d: Node3D in valid_nodes:
		if get_node_set_ids(node_3d).has(set_id):
			to_remove.append(node_3d)
	if to_remove.is_empty():
		return 0

	if is_instance_valid(undo_redo):
		undo_redo.call(&"create_action", "Molotok Remove from Selection Set '%s'" % set_name)
		for node_3d: Node3D in to_remove:
			var old_has_meta: bool = node_3d.has_meta(NODE_SET_IDS_META_KEY)
			var old_ids: PackedStringArray = get_node_set_ids(node_3d)
			var new_ids: PackedStringArray = _remove_id_from_array(old_ids, set_id)
			_ur_record_node_ids(undo_redo, node_3d, old_has_meta, old_ids, new_ids)

			var new_vis: bool = _compute_visibility_for_ids(new_ids, sets_list)
			if node_3d.visible != new_vis:
				undo_redo.call(&"add_do_property", node_3d, &"visible", new_vis)
				undo_redo.call(&"add_undo_property", node_3d, &"visible", node_3d.visible)

			var old_has_lock: bool = node_3d.has_meta(GODOT_LOCK_META_KEY)
			var old_lock_val: Variant = (
				node_3d.get_meta(GODOT_LOCK_META_KEY) if old_has_lock else false
			)
			var new_locked: bool = _compute_locked_for_ids(new_ids, sets_list)
			_ur_record_node_lock(undo_redo, node_3d, old_has_lock, old_lock_val, new_locked)
		undo_redo.call(&"commit_action")
	else:
		for node_3d: Node3D in to_remove:
			var new_ids: PackedStringArray = _remove_id_from_array(
				get_node_set_ids(node_3d), set_id
			)
			_set_node_ids_meta(node_3d, new_ids)
			node_3d.visible = _compute_visibility_for_ids(new_ids, sets_list)
			_apply_node_lock_meta(node_3d, _compute_locked_for_ids(new_ids, sets_list))
	return to_remove.size()


## Updates [param flag_name] ("visible", "locked", or "exclude_from_export") on [param set_id].
## Syncs affected member visibility or Godot _edit_lock_ metadata with full UndoRedo support.
static func set_flag(
	scene_root: Node,
	set_id: String,
	flag_name: String,
	value: bool,
	undo_redo: Object = null,
) -> bool:
	if not is_instance_valid(scene_root) or set_id.is_empty():
		return false
	if not VALID_FLAGS.has(flag_name):
		return false
	var existing_sets: Array[Dictionary] = get_sets(scene_root)
	var found_idx: int = _find_set_index(existing_sets, set_id)
	if found_idx < 0:
		return false
	if bool(existing_sets[found_idx].get(flag_name, false)) == value:
		return false

	var set_name: String = str(existing_sets[found_idx].get("name", set_id))
	var old_has_meta: bool = scene_root.has_meta(SCENE_SETS_META_KEY)
	var old_sets: Array = _clone_sets_for_meta(existing_sets)
	var updated_typed: Array[Dictionary] = []
	for idx: int in range(existing_sets.size()):
		var copy_dict: Dictionary = existing_sets[idx].duplicate(true)
		if idx == found_idx:
			copy_dict[flag_name] = value
		updated_typed.append(copy_dict)
	var new_sets: Array = _clone_sets_for_meta(updated_typed)
	var members: Array[Node3D] = get_set_members(scene_root, set_id)

	if is_instance_valid(undo_redo):
		(
			undo_redo
			. call(
				&"create_action",
				"Molotok Set '%s' %s = %s" % [set_name, flag_name, "on" if value else "off"],
			)
		)
		_ur_record_scene_sets(undo_redo, scene_root, old_has_meta, old_sets, new_sets)
		if flag_name == "visible":
			for member: Node3D in members:
				var ids: PackedStringArray = get_node_set_ids(member)
				var new_vis: bool = _compute_visibility_for_ids(ids, updated_typed)
				if member.visible != new_vis:
					undo_redo.call(&"add_do_property", member, &"visible", new_vis)
					undo_redo.call(&"add_undo_property", member, &"visible", member.visible)
		elif flag_name == "locked":
			for member: Node3D in members:
				var ids: PackedStringArray = get_node_set_ids(member)
				var new_locked: bool = _compute_locked_for_ids(ids, updated_typed)
				var old_has_lock: bool = member.has_meta(GODOT_LOCK_META_KEY)
				var old_lock_val: Variant = (
					member.get_meta(GODOT_LOCK_META_KEY) if old_has_lock else false
				)
				_ur_record_node_lock(undo_redo, member, old_has_lock, old_lock_val, new_locked)
		undo_redo.call(&"commit_action")
	else:
		_set_scene_sets_meta(scene_root, new_sets)
		if flag_name == "visible":
			for member: Node3D in members:
				var ids: PackedStringArray = get_node_set_ids(member)
				member.visible = _compute_visibility_for_ids(ids, updated_typed)
		elif flag_name == "locked":
			for member: Node3D in members:
				var ids: PackedStringArray = get_node_set_ids(member)
				_apply_node_lock_meta(member, _compute_locked_for_ids(ids, updated_typed))
	return true


## Re-applies effective Selection Set visibility and _edit_lock_ states across [param scene_root].
static func sync_scene_set_states(scene_root: Node) -> void:
	if not is_instance_valid(scene_root):
		return
	var sets_list: Array[Dictionary] = get_sets(scene_root)
	if sets_list.is_empty():
		return
	var queue: Array[Node] = []
	for child: Node in scene_root.get_children():
		queue.append(child)
	while not queue.is_empty():
		var curr: Node = queue.pop_front()
		if not is_instance_valid(curr):
			continue
		if curr is Node3D:
			var ids: PackedStringArray = get_node_set_ids(curr)
			if not ids.is_empty() and _has_any_known_id(ids, sets_list):
				var node_3d: Node3D = curr as Node3D
				node_3d.visible = _compute_visibility_for_ids(ids, sets_list)
				_apply_node_lock_meta(node_3d, _compute_locked_for_ids(ids, sets_list))
		for child: Node in curr.get_children():
			queue.append(child)


## Strips all descendant nodes belonging to any set with exclude_from_export == true.
## Intended for use on a temporary export copy inside EditorExportPlugin._customize_scene().
## Returns the number of top-level excluded nodes stripped.
static func strip_excluded_nodes_for_export(scene_root: Node) -> int:
	if not is_instance_valid(scene_root):
		return 0
	var sets_list: Array[Dictionary] = get_sets(scene_root)
	var excluded_ids: Dictionary[String, bool] = {}
	for entry: Dictionary in sets_list:
		if bool(entry.get("exclude_from_export", false)):
			excluded_ids[str(entry.get("id", ""))] = true
	if excluded_ids.is_empty():
		return 0

	var to_strip: Array[Node] = []
	var queue: Array[Node] = []
	for child: Node in scene_root.get_children():
		queue.append(child)
	while not queue.is_empty():
		var curr: Node = queue.pop_front()
		if not is_instance_valid(curr):
			continue
		var ids: PackedStringArray = get_node_set_ids(curr)
		var is_excluded: bool = false
		for set_id: String in ids:
			if excluded_ids.has(set_id):
				is_excluded = true
				break
		if is_excluded:
			to_strip.append(curr)
			continue
		for child: Node in curr.get_children():
			queue.append(child)

	var stripped_count: int = 0
	for node: Node in to_strip:
		if not is_instance_valid(node):
			continue
		var parent_node: Node = node.get_parent()
		if is_instance_valid(parent_node):
			parent_node.remove_child(node)
		node.free()
		stripped_count += 1
	return stripped_count


## Finds visible, unlocked [Node3D] nodes in [param scene_root] matching [param seed_nodes].
## Match priority per seed:
##   1. Instanced scene_file_path
##   2. MeshInstance3D.mesh resource path (or shared Mesh instance)
##   3. MolotokBrush primary material
static func find_similar_nodes(scene_root: Node, seed_nodes: Array[Node]) -> Array[Node3D]:
	var matches: Array[Node3D] = []
	if not is_instance_valid(scene_root) or seed_nodes.is_empty():
		return matches

	var target_scene_paths: Dictionary[String, bool] = {}
	var target_mesh_keys: Dictionary[String, bool] = {}
	var target_brush_mat_keys: Dictionary[String, bool] = {}

	for seed: Node in seed_nodes:
		if not is_instance_valid(seed) or not (seed is Node3D) or seed == scene_root:
			continue
		var seed_3d: Node3D = seed as Node3D
		var scene_path: String = seed_3d.scene_file_path.strip_edges()
		if not scene_path.is_empty():
			target_scene_paths[scene_path] = true
			continue
		if seed_3d is MeshInstance3D:
			var mesh_key: String = _get_mesh_match_key(seed_3d as MeshInstance3D)
			if not mesh_key.is_empty():
				target_mesh_keys[mesh_key] = true
				continue
		if seed_3d is MolotokBrush:
			var mat_key: String = get_brush_primary_material_key(seed_3d as MolotokBrush)
			if not mat_key.is_empty():
				target_brush_mat_keys[mat_key] = true

	if (
		target_scene_paths.is_empty()
		and target_mesh_keys.is_empty()
		and target_brush_mat_keys.is_empty()
	):
		return matches

	var queue: Array[Node] = []
	for child: Node in scene_root.get_children():
		queue.append(child)
	while not queue.is_empty():
		var curr: Node = queue.pop_front()
		if not is_instance_valid(curr):
			continue
		var is_instanced_child: bool = not curr.scene_file_path.strip_edges().is_empty()
		if curr is Node3D:
			var cand: Node3D = curr as Node3D
			if _is_candidate_selectable(scene_root, cand):
				if _matches_similar_targets(
					cand, target_scene_paths, target_mesh_keys, target_brush_mat_keys
				):
					matches.append(cand)
		if is_instanced_child:
			# Skip internal children of instanced scenes unless explicitly owned by scene_root.
			for child: Node in curr.get_children():
				if is_instance_valid(child) and child.owner == scene_root:
					queue.append(child)
		else:
			for child: Node in curr.get_children():
				queue.append(child)
	return matches


## Returns a stable match key for [param brush]'s primary material (most frequent standard face
## material, falling back to tool material, brush_material, or DEFAULT_BRUSH_MATERIAL).
static func get_brush_primary_material_key(brush: MolotokBrush) -> String:
	if not is_instance_valid(brush):
		return ""
	var fallback: Material = (
		brush.brush_material
		if is_instance_valid(brush.brush_material)
		else MolotokBrush.DEFAULT_BRUSH_MATERIAL
	)
	var std_counts: Dictionary[String, int] = {}
	var any_counts: Dictionary[String, int] = {}
	for f_dict: Dictionary in brush.faces:
		var raw_mat: Variant = f_dict.get("material", null)
		var mat: Material = (
			raw_mat as Material
			if raw_mat is Material and is_instance_valid(raw_mat as Material)
			else fallback
		)
		var key: String = _get_material_key(mat)
		if key.is_empty():
			continue
		any_counts[key] = int(any_counts.get(key, 0)) + 1
		if MolotokBrush.get_material_tool_role(mat) == MolotokBrush.TOOL_ROLE_NONE:
			std_counts[key] = int(std_counts.get(key, 0)) + 1

	var chosen: String = _pick_most_frequent_key(std_counts)
	if not chosen.is_empty():
		return chosen
	chosen = _pick_most_frequent_key(any_counts)
	if not chosen.is_empty():
		return chosen
	return _get_material_key(fallback)


## Returns true if [param cand] matches any of the collected Select Similar target keys.
static func _matches_similar_targets(
	cand: Node3D,
	target_scene_paths: Dictionary[String, bool],
	target_mesh_keys: Dictionary[String, bool],
	target_brush_mat_keys: Dictionary[String, bool],
) -> bool:
	var scene_path: String = cand.scene_file_path.strip_edges()
	if not scene_path.is_empty():
		return target_scene_paths.has(scene_path)
	if not target_mesh_keys.is_empty() and cand is MeshInstance3D:
		var mesh_key: String = _get_mesh_match_key(cand as MeshInstance3D)
		if not mesh_key.is_empty() and target_mesh_keys.has(mesh_key):
			return true
	if not target_brush_mat_keys.is_empty() and cand is MolotokBrush:
		var mat_key: String = get_brush_primary_material_key(cand as MolotokBrush)
		if not mat_key.is_empty() and target_brush_mat_keys.has(mat_key):
			return true
	return false


## Returns true if [param node] is visible (self, ancestors up to root, sets) and unlocked.
static func _is_candidate_selectable(scene_root: Node, node: Node3D) -> bool:
	if not is_instance_valid(node):
		return false
	if is_node_locked(node, scene_root):
		return false
	if is_node_hidden_by_sets(scene_root, node):
		return false
	var curr: Node = node
	while is_instance_valid(curr):
		if curr is Node3D and not (curr as Node3D).visible:
			return false
		if curr == scene_root:
			break
		curr = curr.get_parent()
	return true


## Returns a stable match key for a MeshInstance3D's mesh resource.
static func _get_mesh_match_key(mesh_inst: MeshInstance3D) -> String:
	if not is_instance_valid(mesh_inst) or not is_instance_valid(mesh_inst.mesh):
		return ""
	var path: String = mesh_inst.mesh.resource_path.strip_edges()
	if not path.is_empty():
		return "path:%s" % path
	return "id:%d" % mesh_inst.mesh.get_instance_id()


## Returns a stable match key for a Material resource.
static func _get_material_key(mat: Material) -> String:
	if not is_instance_valid(mat):
		return ""
	var path: String = mat.resource_path.strip_edges()
	if not path.is_empty():
		return "path:%s" % path
	return "id:%d" % mat.get_instance_id()


## Returns the key with the highest count in [param counts], or empty string if empty.
static func _pick_most_frequent_key(counts: Dictionary[String, int]) -> String:
	var best_key: String = ""
	var best_count: int = -1
	for key: String in counts:
		var count: int = counts[key]
		if count > best_count:
			best_count = count
			best_key = key
	return best_key


static func _normalize_set_dict(raw: Dictionary) -> Dictionary:
	var raw_id: Variant = raw.get("id", "")
	var raw_name: Variant = raw.get("name", "")
	var raw_vis: Variant = raw.get("visible", true)
	var raw_locked: Variant = raw.get("locked", false)
	var raw_exclude: Variant = raw.get("exclude_from_export", false)
	return {
		"id": (raw_id as String).strip_edges() if raw_id is String else "",
		"name": (raw_name as String).strip_edges() if raw_name is String else "",
		"visible": raw_vis as bool if raw_vis is bool else true,
		"locked": raw_locked as bool if raw_locked is bool else false,
		"exclude_from_export": raw_exclude as bool if raw_exclude is bool else false,
	}


static func _index_sets_by_id(sets_list: Array[Dictionary]) -> Dictionary:
	var by_id: Dictionary = {}
	for entry: Dictionary in sets_list:
		var set_id: String = str(entry.get("id", ""))
		if not set_id.is_empty():
			by_id[set_id] = entry
	return by_id


static func _find_set_index(sets_list: Array[Dictionary], set_id: String) -> int:
	for idx: int in range(sets_list.size()):
		if str(sets_list[idx].get("id", "")) == set_id:
			return idx
	return -1


static func _has_any_known_id(ids: PackedStringArray, sets_list: Array[Dictionary]) -> bool:
	var by_id: Dictionary = _index_sets_by_id(sets_list)
	for set_id: String in ids:
		if by_id.has(set_id):
			return true
	return false


static func _compute_visibility_for_ids(
	ids: PackedStringArray, sets_list: Array[Dictionary]
) -> bool:
	var by_id: Dictionary = _index_sets_by_id(sets_list)
	for set_id: String in ids:
		if by_id.has(set_id):
			var set_dict: Dictionary = by_id[set_id] as Dictionary
			if not bool(set_dict.get("visible", true)):
				return false
	return true


static func _compute_locked_for_ids(ids: PackedStringArray, sets_list: Array[Dictionary]) -> bool:
	var by_id: Dictionary = _index_sets_by_id(sets_list)
	for set_id: String in ids:
		if by_id.has(set_id):
			var set_dict: Dictionary = by_id[set_id] as Dictionary
			if bool(set_dict.get("locked", false)):
				return true
	return false


static func _clone_sets_for_meta(sets_list: Array[Dictionary]) -> Array:
	var out: Array = []
	for entry: Dictionary in sets_list:
		out.append(entry.duplicate(true))
	return out


static func _generate_default_set_name(existing_sets: Array[Dictionary]) -> String:
	var used: Dictionary[String, bool] = {}
	for entry: Dictionary in existing_sets:
		used[str(entry.get("name", ""))] = true
	var idx: int = existing_sets.size() + 1
	var candidate: String = "Set %d" % idx
	while used.has(candidate):
		idx += 1
		candidate = "Set %d" % idx
	return candidate


static func _generate_unique_set_id(existing_sets: Array[Dictionary]) -> String:
	var used: Dictionary[String, bool] = {}
	for entry: Dictionary in existing_sets:
		used[str(entry.get("id", ""))] = true
	_id_counter += 1
	var candidate: String = "set_%d_%d" % [Time.get_ticks_usec(), _id_counter]
	while used.has(candidate):
		_id_counter += 1
		candidate = "set_%d_%d" % [Time.get_ticks_usec(), _id_counter]
	return candidate


static func _filter_valid_member_nodes(scene_root: Node, nodes: Array[Node]) -> Array[Node3D]:
	var result: Array[Node3D] = []
	var seen: Dictionary[int, bool] = {}
	for node: Node in nodes:
		if not is_instance_valid(node) or not (node is Node3D) or node == scene_root:
			continue
		if not scene_root.is_ancestor_of(node):
			continue
		var iid: int = node.get_instance_id()
		if seen.has(iid):
			continue
		seen[iid] = true
		result.append(node as Node3D)
	return result


static func _remove_id_from_array(ids: PackedStringArray, set_id: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for item: String in ids:
		if item != set_id:
			out.append(item)
	return out


static func _set_scene_sets_meta(scene_root: Node, sets_array: Array) -> void:
	if sets_array.is_empty():
		if scene_root.has_meta(SCENE_SETS_META_KEY):
			scene_root.remove_meta(SCENE_SETS_META_KEY)
	else:
		scene_root.set_meta(SCENE_SETS_META_KEY, sets_array.duplicate(true))


static func _set_node_ids_meta(node: Node, ids: PackedStringArray) -> void:
	if ids.is_empty():
		if node.has_meta(NODE_SET_IDS_META_KEY):
			node.remove_meta(NODE_SET_IDS_META_KEY)
	else:
		node.set_meta(NODE_SET_IDS_META_KEY, ids.duplicate())


static func _apply_node_lock_meta(node: Node, locked: bool) -> void:
	if locked:
		node.set_meta(GODOT_LOCK_META_KEY, true)
	elif node.has_meta(GODOT_LOCK_META_KEY):
		node.remove_meta(GODOT_LOCK_META_KEY)


static func _ur_record_scene_sets(
	undo_redo: Object,
	scene_root: Node,
	old_has_meta: bool,
	old_sets: Array,
	new_sets: Array,
) -> void:
	if new_sets.is_empty():
		_ur_add_do_method(undo_redo, scene_root, &"remove_meta", [SCENE_SETS_META_KEY])
	else:
		_ur_add_do_method(
			undo_redo, scene_root, &"set_meta", [SCENE_SETS_META_KEY, new_sets.duplicate(true)]
		)
	if old_has_meta and not old_sets.is_empty():
		_ur_add_undo_method(
			undo_redo, scene_root, &"set_meta", [SCENE_SETS_META_KEY, old_sets.duplicate(true)]
		)
	else:
		_ur_add_undo_method(undo_redo, scene_root, &"remove_meta", [SCENE_SETS_META_KEY])


static func _ur_record_node_ids(
	undo_redo: Object,
	node: Node,
	old_has_meta: bool,
	old_ids: PackedStringArray,
	new_ids: PackedStringArray,
) -> void:
	if new_ids.is_empty():
		_ur_add_do_method(undo_redo, node, &"remove_meta", [NODE_SET_IDS_META_KEY])
	else:
		_ur_add_do_method(
			undo_redo, node, &"set_meta", [NODE_SET_IDS_META_KEY, new_ids.duplicate()]
		)
	if old_has_meta and not old_ids.is_empty():
		_ur_add_undo_method(
			undo_redo, node, &"set_meta", [NODE_SET_IDS_META_KEY, old_ids.duplicate()]
		)
	else:
		_ur_add_undo_method(undo_redo, node, &"remove_meta", [NODE_SET_IDS_META_KEY])


static func _ur_record_node_lock(
	undo_redo: Object,
	node: Node,
	old_has_lock: bool,
	old_lock_val: Variant,
	new_locked: bool,
) -> void:
	if new_locked:
		_ur_add_do_method(undo_redo, node, &"set_meta", [GODOT_LOCK_META_KEY, true])
	elif old_has_lock:
		_ur_add_do_method(undo_redo, node, &"remove_meta", [GODOT_LOCK_META_KEY])
	if old_has_lock:
		_ur_add_undo_method(undo_redo, node, &"set_meta", [GODOT_LOCK_META_KEY, old_lock_val])
	elif new_locked:
		_ur_add_undo_method(undo_redo, node, &"remove_meta", [GODOT_LOCK_META_KEY])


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
