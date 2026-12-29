@tool
class_name SceneBakeUtils
extends RefCounted
## Shared scene baking helpers for NodePath preservation, tree traversal,
## sub-scene signal sanitization, and static CSG replacement.
##
## Extends [RefCounted] so both editor scripts and headless [SceneTree] CLI
## runners / GUT unit tests can load it without editor singletons.

## Procedural @tool CSG script paths kept live rather than baked to static meshes.
const PROCEDURAL_CSG_SCRIPTS: Array[String] = [
	"res://environment/procedural_fence_csg.gd",
	"res://environment/procedural_monkey_bars.gd",
	"res://interactables/procedural_ladder.gd",
	"res://player/procedural_spiral_stairs_csg.gd",
	"res://player/procedural_stairs_csg.gd",
]


## Returns true if [param csg] runs a live procedural CSG script that must not be baked.
static func is_procedural_csg(csg: CSGShape3D) -> bool:
	if csg == null:
		return false
	var raw_scr: Variant = csg.get_script()
	var scr: Script = raw_scr if raw_scr is Script else null
	if scr == null:
		return false
	return scr.resource_path in PROCEDURAL_CSG_SCRIPTS


## Scans [param root] descendants and records resolved targets for all NodePath properties.
static func capture_nodepath_references(root: Node) -> Array[Dictionary]:
	var links: Array[Dictionary] = []
	if not is_instance_valid(root):
		return links
	var all_nodes: Array[Node] = get_all_descendants(root)
	all_nodes.push_front(root)

	for node: Node in all_nodes:
		for prop: Dictionary in node.get_property_list():
			var raw_usage: Variant = prop.get("usage", 0)
			var usage: int = raw_usage if raw_usage is int else 0
			if (usage & PROPERTY_USAGE_STORAGE) == 0:
				continue

			var raw_name: Variant = prop.get("name", &"")
			var prop_name: StringName = StringName(raw_name) if raw_name is StringName else &""
			if prop_name == &"" and raw_name is String:
				prop_name = StringName(raw_name as String)

			var raw_type: Variant = prop.get("type", TYPE_NIL)
			var prop_type: int = raw_type if raw_type is int else TYPE_NIL

			if prop_type == TYPE_NODE_PATH:
				if node is AnimationPlayer and prop_name == &"root_node":
					continue
				var raw_np: Variant = node.get(prop_name)
				if raw_np is NodePath:
					var np: NodePath = raw_np
					if not np.is_empty():
						var target: Node = node.get_node_or_null(np)
						if is_instance_valid(target):
							(
								links
								. append(
									{
										"source": node,
										"property": prop_name,
										"is_array": false,
										"target": target,
									}
								)
							)
			elif prop_type == TYPE_ARRAY:
				var raw_arr: Variant = node.get(prop_name)
				if raw_arr is Array:
					var arr: Array = raw_arr
					if not arr.is_empty() and arr[0] is NodePath:
						var targets: Array[Node] = []
						var has_valid: bool = false
						for item: Variant in arr:
							if item is NodePath:
								var item_np: NodePath = item
								if not item_np.is_empty():
									var tgt: Node = node.get_node_or_null(item_np)
									targets.append(tgt)
									if is_instance_valid(tgt):
										has_valid = true
									continue
							targets.append(null)
						if has_valid:
							(
								links
								. append(
									{
										"source": node,
										"property": prop_name,
										"is_array": true,
										"targets": targets,
									}
								)
							)
	return links


## Recomputes relative NodePath values after hierarchy reorganization or in-place node replacement.
static func restore_nodepath_references(
	links: Array[Dictionary], replaced_map: Dictionary[Node, Node] = {}
) -> void:
	for entry: Dictionary in links:
		var raw_source: Variant = entry.get("source")
		var source: Node = raw_source if raw_source is Node else null
		if source != null and replaced_map.has(source):
			source = replaced_map[source]
		if not is_instance_valid(source) or source.get_parent() == null:
			continue

		var raw_prop: Variant = entry.get("property", &"")
		var prop_name: StringName = raw_prop if raw_prop is StringName else &""
		var raw_is_arr: Variant = entry.get("is_array", false)
		var is_array: bool = raw_is_arr if raw_is_arr is bool else false

		if not is_array:
			var raw_target: Variant = entry.get("target")
			var target: Node = raw_target if raw_target is Node else null
			if target != null and replaced_map.has(target):
				target = replaced_map[target]
			if is_instance_valid(target):
				source.set(prop_name, source.get_path_to(target))
		else:
			var raw_targets: Variant = entry.get("targets")
			var raw_current: Variant = source.get(prop_name)
			if raw_targets is Array and raw_current is Array:
				var targets: Array = raw_targets
				var current_arr: Array = (raw_current as Array).duplicate()
				for i: int in range(mini(targets.size(), current_arr.size())):
					var raw_t: Variant = targets[i]
					var tgt: Node = raw_t if raw_t is Node else null
					if tgt != null and replaced_map.has(tgt):
						tgt = replaced_map[tgt]
					if is_instance_valid(tgt):
						current_arr[i] = source.get_path_to(tgt)
				source.set(prop_name, current_arr)


## Collects all descendants of [param node] recursively.
static func get_all_descendants(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child: Node in node.get_children():
		result.append(child)
		result.append_array(get_all_descendants(child))
	return result


## Sets [param new_owner] recursively on [param node] without entering instanced sub-scenes.
static func set_owner_recursive(node: Node, new_owner: Node) -> void:
	node.owner = new_owner
	if node.scene_file_path.is_empty():
		for child: Node in node.get_children():
			set_owner_recursive(child, new_owner)


## Disconnects persistent internal signal connections on an instanced sub-scene root.
static func strip_subscene_persistent_signals(sub_root: Node) -> void:
	for sig_dict: Dictionary in sub_root.get_signal_list():
		var raw_sig: Variant = sig_dict.get("name", "")
		var sig_str: String = ""
		if raw_sig is String:
			sig_str = raw_sig
		elif raw_sig is StringName:
			var sn: StringName = raw_sig
			sig_str = String(sn)
		if sig_str.is_empty():
			continue
		var sig_name: StringName = StringName(sig_str)
		for conn: Dictionary in sub_root.get_signal_connection_list(sig_name):
			var raw_flags: Variant = conn.get("flags", 0)
			var flags: int = raw_flags if raw_flags is int else 0
			if (flags & Object.CONNECT_PERSIST) == 0:
				continue
			var raw_cb: Variant = conn.get("callable", Callable())
			if not (raw_cb is Callable):
				continue
			var cb: Callable = raw_cb
			var target: Object = cb.get_object()
			if target is Node:
				var target_node: Node = target
				if target_node == sub_root or target_node.owner == sub_root:
					sub_root.disconnect(sig_name, cb)


## Returns direct children of [param node] that are not [CSGShape3D].
static func get_non_csg_children(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child: Node in node.get_children():
		if not (child is CSGShape3D):
			result.append(child)
	return result


## Moves non-[CSGShape3D] children from [param source] to [param target] preserving ownership.
static func transfer_non_csg_children(source: Node, target: Node, root: Node) -> void:
	for child: Node in get_non_csg_children(source):
		set_owner_recursive(child, null)
		source.remove_child(child)
		target.add_child(child)
		set_owner_recursive(child, root)


## Copies non-internal scene groups from [param source] to [param target].
static func copy_gameplay_groups(source: Node, target: Node) -> void:
	for grp: StringName in source.get_groups():
		if not String(grp).begins_with("_"):
			target.add_to_group(grp, true)


## Saves compressed mesh and collision `.res` assets and replaces [param csg] in place.
## Leaves [param csg] detached so callers can defer freeing until after NodePath restoration.
static func replace_csg_with_baked_node(
	csg: CSGShape3D,
	root: Node,
	array_mesh: ArrayMesh,
	mesh_path: String,
	col_path: String,
	collision_layer: int = -1,
	collision_mask: int = -1,
	cache_mode: ResourceLoader.CacheMode = ResourceLoader.CACHE_MODE_REUSE,
) -> Node3D:
	if csg == null or csg.get_parent() == null or array_mesh == null:
		return null

	var save_err: Error = ResourceSaver.save(array_mesh, mesh_path, ResourceSaver.FLAG_COMPRESS)
	if save_err != OK:
		push_error("SceneBakeUtils: Failed to save baked mesh: " + mesh_path)
		return null

	var saved_mesh: ArrayMesh = ResourceLoader.load(mesh_path, "ArrayMesh", cache_mode) as ArrayMesh
	if saved_mesh == null:
		push_error("SceneBakeUtils: Failed to reload baked mesh: " + mesh_path)
		return null

	var parent: Node = csg.get_parent()
	var orig_name: String = csg.name
	var orig_idx: int = csg.get_index()
	var resolved_layer: int = collision_layer if collision_layer >= 0 else csg.collision_layer
	var resolved_mask: int = collision_mask if collision_mask >= 0 else csg.collision_mask
	var replacement: Node3D = null

	if csg.use_collision:
		var static_body: StaticBody3D = StaticBody3D.new()
		static_body.collision_layer = resolved_layer
		static_body.collision_mask = resolved_mask

		var mesh_inst: MeshInstance3D = MeshInstance3D.new()
		mesh_inst.name = "MeshInstance3D"
		mesh_inst.mesh = saved_mesh
		mesh_inst.gi_mode = csg.gi_mode
		mesh_inst.cast_shadow = csg.cast_shadow
		mesh_inst.layers = csg.layers
		static_body.add_child(mesh_inst)

		var col_shape: CollisionShape3D = CollisionShape3D.new()
		col_shape.name = "CollisionShape3D"
		var concave: ConcavePolygonShape3D = saved_mesh.create_trimesh_shape()
		if concave != null:
			concave.backface_collision = true
			if ResourceSaver.save(concave, col_path, ResourceSaver.FLAG_COMPRESS) == OK:
				col_shape.shape = (
					ResourceLoader.load(col_path, "ConcavePolygonShape3D", cache_mode)
					as ConcavePolygonShape3D
				)
			else:
				col_shape.shape = concave
		static_body.add_child(col_shape)
		replacement = static_body
	else:
		var mesh_inst: MeshInstance3D = MeshInstance3D.new()
		mesh_inst.mesh = saved_mesh
		mesh_inst.gi_mode = csg.gi_mode
		mesh_inst.cast_shadow = csg.cast_shadow
		mesh_inst.layers = csg.layers
		replacement = mesh_inst

	replacement.transform = csg.transform
	replacement.visible = csg.visible
	copy_gameplay_groups(csg, replacement)

	parent.add_child(replacement)
	parent.move_child(replacement, orig_idx)
	replacement.owner = root
	for child: Node in replacement.get_children():
		child.owner = root

	transfer_non_csg_children(csg, replacement, root)
	parent.remove_child(csg)
	replacement.name = orig_name
	return replacement


## Recursively disconnects persistent internal signal connections on all instanced sub-scenes.
static func strip_all_subscene_persistent_signals(root: Node, current: Node) -> void:
	if current != root and not current.scene_file_path.is_empty():
		strip_subscene_persistent_signals(current)
	for child: Node in current.get_children():
		strip_all_subscene_persistent_signals(root, child)


## Extracts the `uid="uid://..."` attribute from the first line of a `.tscn` file if present.
static func extract_scene_uid(scene_path: String) -> String:
	if not scene_path.ends_with(".tscn"):
		return ""
	var file: FileAccess = FileAccess.open(scene_path, FileAccess.READ)
	if file == null:
		return ""
	var header: String = file.get_line()
	file.close()
	var uid_pos: int = header.find('uid="')
	if uid_pos < 0:
		return ""
	var start: int = uid_pos + 5
	var end: int = header.find('"', start)
	if end <= start:
		return ""
	return header.substr(start, end - start)


## Ensures [param scene_path]'s `[gd_scene ...]` header retains [param uid_str].
static func preserve_scene_uid(scene_path: String, uid_str: String) -> void:
	if not scene_path.ends_with(".tscn") or uid_str.is_empty():
		return
	var text: String = FileAccess.get_file_as_string(scene_path)
	var newline_idx: int = text.find("\n")
	if newline_idx < 0:
		return
	var header: String = text.substr(0, newline_idx)
	if header.contains('uid="') or not header.ends_with("]"):
		return
	var updated_header: String = header.substr(0, header.length() - 1) + ' uid="' + uid_str + '"]'
	var file: FileAccess = FileAccess.open(scene_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(updated_header + text.substr(newline_idx))
	file.close()


## Extracts a `path -> uid` mapping from `[ext_resource ...]` lines in a `.tscn` file.
static func extract_ext_resource_uids(scene_path: String) -> Dictionary[String, String]:
	var uids: Dictionary[String, String] = {}
	if not scene_path.ends_with(".tscn"):
		return uids
	var text: String = FileAccess.get_file_as_string(scene_path)
	if text.is_empty():
		return uids
	for line: String in text.split("\n"):
		if not line.begins_with("[ext_resource "):
			continue
		var uid_val: String = extract_quoted_attr(line, "uid")
		if uid_val.is_empty():
			continue
		var path_val: String = extract_quoted_attr(line, "path")
		if not path_val.is_empty():
			uids[path_val] = uid_val
	return uids


## Restores `uid="uid://..."` attributes on `[ext_resource ...]` lines in [param scene_path].
static func preserve_ext_resource_uids(
	scene_path: String, ext_uids: Dictionary[String, String]
) -> void:
	if not scene_path.ends_with(".tscn") or ext_uids.is_empty():
		return
	var text: String = FileAccess.get_file_as_string(scene_path)
	if text.is_empty():
		return
	var lines: PackedStringArray = text.split("\n")
	var changed: bool = false
	for i: int in range(lines.size()):
		var line: String = lines[i]
		if not line.begins_with("[ext_resource ") or line.contains('uid="'):
			continue
		var path_val: String = extract_quoted_attr(line, "path")
		if path_val.is_empty() or not ext_uids.has(path_val):
			continue
		var uid_val: String = ext_uids[path_val]
		var path_token: String = 'path="'
		var path_idx: int = line.find(path_token)
		if path_idx >= 0:
			lines[i] = (line.substr(0, path_idx) + 'uid="' + uid_val + '" ' + line.substr(path_idx))
			changed = true
	if not changed:
		return
	var file: FileAccess = FileAccess.open(scene_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string("\n".join(lines))
	file.close()


## Extracts the value of a quoted attribute `attr="value"` from [param line], or `""` if absent.
static func extract_quoted_attr(line: String, attr: String) -> String:
	var token: String = attr + '="'
	var pos: int = line.find(token)
	if pos < 0:
		return ""
	var start: int = pos + token.length()
	var end: int = line.find('"', start)
	if end <= start:
		return ""
	return line.substr(start, end - start)
