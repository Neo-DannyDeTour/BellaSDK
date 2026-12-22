@tool
class_name BakeLevelCsg
extends EditorScript
## Hierarchy-preserving static CSG baker callable from both the Godot Editor
## and headless [SceneTree] CLI runners.
##
## Replaces every static root [CSGShape3D] in place with a [StaticBody3D]
## (when [member CSGShape3D.use_collision] is true) or [MeshInstance3D]
## backed by compressed external [ArrayMesh] and [ConcavePolygonShape3D] `.res`
## resources, without reparenting top-level sequence containers.

## Base output directory for per-level baked CSG resources.
const BAKED_CSG_ROOT_DIR: String = "res://levels/baked_csg/"

## Procedural @tool CSG script paths kept live (matching OrganizeAndBakeTestbed).
const PROCEDURAL_CSG_SCRIPTS: Array[String] = [
	"res://environment/procedural_fence_csg.gd",
	"res://environment/procedural_monkey_bars.gd",
	"res://interactables/procedural_ladder.gd",
	"res://player/procedural_spiral_stairs_csg.gd",
	"res://player/procedural_stairs_csg.gd",
]


## Executes hierarchy-preserving CSG baking on the active scene in the Godot Editor.
func _run() -> void:
	var ei: Object = Engine.get_singleton(&"EditorInterface")
	if ei == null:
		push_error("BakeLevelCsg: EditorInterface singleton unavailable.")
		return
	var root: Node = ei.call(&"get_edited_scene_root") as Node
	if root == null:
		push_error("BakeLevelCsg: No active scene open in the editor.")
		return
	var base_ctrl: Control = ei.call(&"get_base_control") as Control
	if base_ctrl == null:
		push_error("BakeLevelCsg: Editor base control unavailable.")
		return

	var scene_stem: String = _resolve_scene_stem(root.scene_file_path, root.name)
	var out_dir: String = BAKED_CSG_ROOT_DIR + scene_stem + "/"
	var stats: Dictionary[StringName, int] = await bake_scene_root(
		base_ctrl.get_tree(), root, out_dir
	)
	var fs: Object = ei.call(&"get_resource_filesystem") as Object
	if fs != null:
		fs.call(&"scan")
	ei.call(&"mark_scene_as_unsaved")
	print(
		(
			"BakeLevelCsg Complete! Baked: %d | Converted Empty: %d | Removed: %d | Skipped: %d"
			% [
				stats.get(&"baked_csg", 0),
				stats.get(&"converted_empty", 0),
				stats.get(&"removed_nodes", 0),
				stats.get(&"skipped_procedural", 0),
			]
		)
	)


## Loads [param scene_path], removes [param remove_paths], bakes all static CSG roots
## into [param output_dir], and saves the updated [PackedScene] back to [param scene_path].
static func bake_scene_file(
	tree: SceneTree, scene_path: String, output_dir: String = "", remove_paths: Array[String] = []
) -> Error:
	if not ResourceLoader.exists(scene_path):
		push_error("BakeLevelCsg: Scene file not found: " + scene_path)
		return ERR_FILE_NOT_FOUND

	var original_uid: String = _extract_scene_uid(scene_path)
	var original_ext_uids: Dictionary[String, String] = _extract_ext_resource_uids(scene_path)

	var packed_src: PackedScene = (
		ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_REPLACE)
		as PackedScene
	)
	if packed_src == null:
		push_error("BakeLevelCsg: Failed to load PackedScene: " + scene_path)
		return ERR_CANT_OPEN

	var root: Node = packed_src.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	if root == null:
		push_error("BakeLevelCsg: Failed to instantiate scene: " + scene_path)
		return ERR_CANT_CREATE

	var resolved_dir: String = output_dir
	if resolved_dir.is_empty():
		var stem: String = _resolve_scene_stem(scene_path, root.name)
		resolved_dir = BAKED_CSG_ROOT_DIR + stem + "/"
	if not resolved_dir.ends_with("/"):
		resolved_dir += "/"

	var stats: Dictionary[StringName, int] = await bake_scene_root(
		tree, root, resolved_dir, remove_paths
	)

	var remaining: Array[Node] = root.find_children("*", "CSGShape3D", true, false)
	var remaining_static: int = 0
	for rem: Node in remaining:
		var rem_csg: CSGShape3D = rem as CSGShape3D
		if rem_csg != null and not _is_procedural_csg(rem_csg):
			remaining_static += 1

	_strip_all_subscene_persistent_signals(root, root)
	var pack_err: Error = packed_src.pack(root)
	root.free()
	if pack_err != OK:
		push_error("BakeLevelCsg: Failed to pack scene: " + scene_path)
		return pack_err

	var save_err: Error = ResourceSaver.save(packed_src, scene_path)
	if save_err != OK:
		push_error("BakeLevelCsg: Failed to save scene: " + scene_path)
		return save_err
	if not original_uid.is_empty():
		_preserve_scene_uid(scene_path, original_uid)
	if not original_ext_uids.is_empty():
		_preserve_ext_resource_uids(scene_path, original_ext_uids)

	print(
		(
			(
				"BakeLevelCsg: Saved %s | Baked: %d | Converted Empty: %d | Removed: %d"
				+ " | Skipped Procedural: %d | Remaining Static CSG: %d"
			)
			% [
				scene_path,
				stats.get(&"baked_csg", 0),
				stats.get(&"converted_empty", 0),
				stats.get(&"removed_nodes", 0),
				stats.get(&"skipped_procedural", 0),
				remaining_static,
			]
		)
	)
	return OK


## Bakes all static root [CSGShape3D] nodes under [param root] in place without
## reparenting sequence containers, saving `.res` assets to [param output_dir].
static func bake_scene_root(
	tree: SceneTree, root: Node, output_dir: String, remove_paths: Array[String] = []
) -> Dictionary[StringName, int]:
	var stats: Dictionary[StringName, int] = {
		&"baked_csg": 0,
		&"converted_empty": 0,
		&"removed_nodes": 0,
		&"skipped_procedural": 0,
	}
	if not is_instance_valid(root) or tree == null:
		return stats

	var normalized_dir: String = output_dir if output_dir.ends_with("/") else output_dir + "/"
	var abs_dir: String = ProjectSettings.globalize_path(normalized_dir)
	if not DirAccess.dir_exists_absolute(abs_dir):
		var mk_err: Error = DirAccess.make_dir_recursive_absolute(abs_dir)
		if mk_err != OK:
			push_error("BakeLevelCsg: Failed to create output directory: " + normalized_dir)
			return stats

	var links: Array[Dictionary] = _capture_all_nodepath_references(root)
	stats[&"removed_nodes"] = _remove_explicit_paths(root, remove_paths)

	var csg_roots: Array[CSGShape3D] = []
	_collect_csg_roots_post_order(root, root, csg_roots)

	var static_csgs: Array[CSGShape3D] = []
	for csg: CSGShape3D in csg_roots:
		if not is_instance_valid(csg):
			continue
		if _is_procedural_csg(csg):
			stats[&"skipped_procedural"] += 1
			continue
		static_csgs.append(csg)

	var baked_meshes: Dictionary[CSGShape3D, ArrayMesh] = await _evaluate_csg_meshes(
		tree, static_csgs
	)

	var used_stems: Dictionary[String, bool] = {}
	var replaced_map: Dictionary[Node, Node] = {}
	var nodes_to_free: Array[Node] = []

	for csg: CSGShape3D in static_csgs:
		if not is_instance_valid(csg) or csg.get_parent() == null:
			continue
		var array_mesh: ArrayMesh = baked_meshes.get(csg, null)
		var has_geo: bool = array_mesh != null and array_mesh.get_surface_count() > 0
		if not has_geo:
			var non_csg_children: Array[Node] = _get_non_csg_children(csg)
			if non_csg_children.is_empty():
				csg.get_parent().remove_child(csg)
				nodes_to_free.append(csg)
				stats[&"removed_nodes"] += 1
			else:
				var container: Node3D = _replace_with_container(csg, root)
				replaced_map[csg] = container
				nodes_to_free.append(csg)
				stats[&"converted_empty"] += 1
			continue

		var stem: String = _make_unique_stem(root, csg, used_stems)
		var replacement: Node3D = _replace_with_baked_node(
			csg, root, array_mesh, normalized_dir, stem
		)
		if replacement != null:
			replaced_map[csg] = replacement
			nodes_to_free.append(csg)
			stats[&"baked_csg"] += 1

	_restore_all_nodepath_references(links, replaced_map)
	for old_node: Node in nodes_to_free:
		if is_instance_valid(old_node):
			old_node.free()
	return stats


## Removes explicitly configured dead node paths under [param root].
static func _remove_explicit_paths(root: Node, remove_paths: Array[String]) -> int:
	var removed: int = 0
	for rel_path: String in remove_paths:
		if rel_path.is_empty():
			continue
		var target: Node = root.get_node_or_null(NodePath(rel_path))
		if is_instance_valid(target) and target != root and target.get_parent() != null:
			target.get_parent().remove_child(target)
			target.free()
			removed += 1
	return removed


## Recursively collects all root [CSGShape3D] nodes in post-order, including CSG
## roots nested under plain [Node3D] containers inside another CSG tree.
static func _collect_csg_roots_post_order(
	node: Node, scene_root: Node, out_roots: Array[CSGShape3D]
) -> void:
	if node != scene_root and not node.scene_file_path.is_empty():
		return
	for child: Node in node.get_children():
		_collect_csg_roots_post_order(child, scene_root, out_roots)
	if node is CSGShape3D:
		var csg: CSGShape3D = node as CSGShape3D
		if csg.is_root_shape():
			out_roots.append(csg)


## Evaluates CSG geometry for [param csg_roots] inside a temporary [SceneTree]
## host so non-CSG level scripts never run `_ready()` during baking.
static func _evaluate_csg_meshes(
	tree: SceneTree, csg_roots: Array[CSGShape3D]
) -> Dictionary[CSGShape3D, ArrayMesh]:
	var result: Dictionary[CSGShape3D, ArrayMesh] = {}
	if csg_roots.is_empty():
		return result

	var host: Node3D = Node3D.new()
	host.name = "TempBakeLevelCsgHost"
	tree.root.add_child(host)

	var clone_map: Dictionary[CSGShape3D, CSGShape3D] = {}
	for csg: CSGShape3D in csg_roots:
		var clone: CSGShape3D = _clone_csg_subtree_only(csg)
		if clone == null:
			continue
		clone.transform = Transform3D.IDENTITY
		clone.visible = true
		clone.use_collision = false
		host.add_child(clone)
		clone_map[csg] = clone

	await tree.process_frame
	await tree.process_frame

	for csg: CSGShape3D in clone_map.keys():
		var clone: CSGShape3D = clone_map[csg]
		if clone.has_method(&"_update_shape"):
			clone.call(&"_update_shape")
		var baked: ArrayMesh = clone.bake_static_mesh()
		if baked == null or baked.get_surface_count() == 0:
			var mesh_pair: Array = clone.get_meshes()
			var raw_mesh: Variant = mesh_pair[1] if mesh_pair.size() >= 2 else null
			if raw_mesh is ArrayMesh:
				baked = raw_mesh as ArrayMesh
		if baked != null and baked.get_surface_count() > 0:
			result[csg] = baked

	host.get_parent().remove_child(host)
	host.free()
	return result


## Duplicates [param csg] and keeps only direct [CSGShape3D] boolean operands.
static func _clone_csg_subtree_only(csg: CSGShape3D) -> CSGShape3D:
	var dup: Node = csg.duplicate(0)
	var clone: CSGShape3D = dup as CSGShape3D
	if clone == null:
		if is_instance_valid(dup):
			dup.free()
		return null
	_strip_non_csg_descendants(clone)
	return clone


## Removes all non-[CSGShape3D] children recursively from [param csg_node].
static func _strip_non_csg_descendants(csg_node: CSGShape3D) -> void:
	for child: Node in csg_node.get_children():
		if child is CSGShape3D:
			_strip_non_csg_descendants(child as CSGShape3D)
		else:
			csg_node.remove_child(child)
			child.free()


## Replaces an empty [CSGShape3D] that still owns non-CSG children with a [Node3D].
static func _replace_with_container(csg: CSGShape3D, root: Node) -> Node3D:
	var parent: Node = csg.get_parent()
	var orig_name: String = csg.name
	var orig_idx: int = csg.get_index()
	var container: Node3D = Node3D.new()
	container.transform = csg.transform
	container.visible = csg.visible
	_copy_gameplay_groups(csg, container)

	parent.add_child(container)
	parent.move_child(container, orig_idx)
	container.owner = root
	_transfer_non_csg_children(csg, container, root)
	parent.remove_child(csg)
	container.name = orig_name
	return container


## Saves compressed mesh/collision `.res` assets and replaces [param csg] in place.
static func _replace_with_baked_node(
	csg: CSGShape3D, root: Node, array_mesh: ArrayMesh, output_dir: String, stem: String
) -> Node3D:
	var mesh_path: String = "%s%s.res" % [output_dir, stem]
	var save_err: Error = ResourceSaver.save(array_mesh, mesh_path, ResourceSaver.FLAG_COMPRESS)
	if save_err != OK:
		push_error("BakeLevelCsg: Failed to save baked mesh: " + mesh_path)
		return null

	var saved_mesh: ArrayMesh = (
		ResourceLoader.load(mesh_path, "ArrayMesh", ResourceLoader.CACHE_MODE_REPLACE) as ArrayMesh
	)
	if saved_mesh == null:
		push_error("BakeLevelCsg: Failed to reload baked mesh: " + mesh_path)
		return null

	var parent: Node = csg.get_parent()
	var orig_name: String = csg.name
	var orig_idx: int = csg.get_index()
	var replacement: Node3D = null

	if csg.use_collision:
		var static_body: StaticBody3D = StaticBody3D.new()
		static_body.collision_layer = csg.collision_layer
		static_body.collision_mask = csg.collision_mask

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
			var col_path: String = "%s%s_col.res" % [output_dir, stem]
			if ResourceSaver.save(concave, col_path, ResourceSaver.FLAG_COMPRESS) == OK:
				col_shape.shape = (
					ResourceLoader.load(
						col_path, "ConcavePolygonShape3D", ResourceLoader.CACHE_MODE_REPLACE
					)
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
	_copy_gameplay_groups(csg, replacement)

	parent.add_child(replacement)
	parent.move_child(replacement, orig_idx)
	replacement.owner = root
	for child: Node in replacement.get_children():
		child.owner = root

	_transfer_non_csg_children(csg, replacement, root)
	parent.remove_child(csg)
	replacement.name = orig_name
	return replacement


## Moves non-[CSGShape3D] children from [param source] to [param target] preserving ownership.
static func _transfer_non_csg_children(source: Node, target: Node, root: Node) -> void:
	for child: Node in _get_non_csg_children(source):
		_set_owner_recursive(child, null)
		source.remove_child(child)
		target.add_child(child)
		_set_owner_recursive(child, root)


## Returns direct children of [param node] that are not [CSGShape3D].
static func _get_non_csg_children(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child: Node in node.get_children():
		if not (child is CSGShape3D):
			result.append(child)
	return result


## Copies non-internal scene groups from [param source] to [param target].
static func _copy_gameplay_groups(source: Node, target: Node) -> void:
	for grp: StringName in source.get_groups():
		if not String(grp).begins_with("_"):
			target.add_to_group(grp, true)


## Returns true if [param csg] runs a live procedural CSG script that must not be baked.
static func _is_procedural_csg(csg: CSGShape3D) -> bool:
	var raw_scr: Variant = csg.get_script()
	var scr: Script = raw_scr if raw_scr is Script else null
	if scr == null:
		return false
	return scr.resource_path in PROCEDURAL_CSG_SCRIPTS


## Derives a deterministic, collision-free resource filename stem from [param csg]'s path.
static func _make_unique_stem(
	root: Node, csg: CSGShape3D, used_stems: Dictionary[String, bool]
) -> String:
	var rel_path: String = String(root.get_path_to(csg))
	var parts: PackedStringArray = rel_path.split("/", false)
	var clean_parts: PackedStringArray = PackedStringArray()
	for part: String in parts:
		clean_parts.append(part.to_snake_case().validate_filename())
	var base_stem: String = "__".join(clean_parts)
	if base_stem.is_empty():
		base_stem = csg.name.to_snake_case().validate_filename()
	var candidate: String = base_stem
	var suffix: int = 2
	while used_stems.has(candidate):
		candidate = "%s_%d" % [base_stem, suffix]
		suffix += 1
	used_stems[candidate] = true
	return candidate


## Resolves the snake_case directory stem from a scene path or root node name.
static func _resolve_scene_stem(scene_path: String, fallback_name: String) -> String:
	if not scene_path.is_empty():
		return scene_path.get_file().get_basename().to_snake_case().validate_filename()
	return fallback_name.to_snake_case().validate_filename()


## Scans [param root] descendants and records resolved targets for all NodePath properties.
static func _capture_all_nodepath_references(root: Node) -> Array[Dictionary]:
	var links: Array[Dictionary] = []
	var all_nodes: Array[Node] = _get_all_descendants(root)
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


## Recomputes relative NodePath values after in-place CSG replacement.
static func _restore_all_nodepath_references(
	links: Array[Dictionary], replaced_map: Dictionary[Node, Node]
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
static func _get_all_descendants(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child: Node in node.get_children():
		result.append(child)
		result.append_array(_get_all_descendants(child))
	return result


## Sets [param new_owner] recursively on [param node] without entering instanced sub-scenes.
static func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	node.owner = new_owner
	if node.scene_file_path.is_empty():
		for child: Node in node.get_children():
			_set_owner_recursive(child, new_owner)


## Disconnects persistent internal signal connections on instanced sub-scenes under [param current].
static func _strip_all_subscene_persistent_signals(root: Node, current: Node) -> void:
	if current != root and not current.scene_file_path.is_empty():
		_strip_subscene_persistent_signals(current)
	for child: Node in current.get_children():
		_strip_all_subscene_persistent_signals(root, child)


## Disconnects persistent internal signal connections on an instanced sub-scene root.
static func _strip_subscene_persistent_signals(sub_root: Node) -> void:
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


## Extracts the `uid="uid://..."` attribute from the first line of a `.tscn` file if present.
static func _extract_scene_uid(scene_path: String) -> String:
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
static func _preserve_scene_uid(scene_path: String, uid_str: String) -> void:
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
static func _extract_ext_resource_uids(scene_path: String) -> Dictionary[String, String]:
	var uids: Dictionary[String, String] = {}
	if not scene_path.ends_with(".tscn"):
		return uids
	var text: String = FileAccess.get_file_as_string(scene_path)
	if text.is_empty():
		return uids
	for line: String in text.split("\n"):
		if not line.begins_with("[ext_resource "):
			continue
		var uid_val: String = _extract_quoted_attr(line, "uid")
		if uid_val.is_empty():
			continue
		var path_val: String = _extract_quoted_attr(line, "path")
		if not path_val.is_empty():
			uids[path_val] = uid_val
	return uids


## Restores `uid="uid://..."` attributes on `[ext_resource ...]` lines in [param scene_path].
static func _preserve_ext_resource_uids(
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
		var path_val: String = _extract_quoted_attr(line, "path")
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
static func _extract_quoted_attr(line: String, attr: String) -> String:
	var token: String = attr + '="'
	var pos: int = line.find(token)
	if pos < 0:
		return ""
	var start: int = pos + token.length()
	var end: int = line.find('"', start)
	if end <= start:
		return ""
	return line.substr(start, end - start)
