@tool
extends RefCounted

const TypeCodec = preload("../core/type_codec.gd")


static func find_node(root: Node, rel_path: String) -> Node:
	if root == null:
		return null
	var p := rel_path.strip_edges()
	if p.is_empty() or p == ".":
		return root
	return root.get_node_or_null(NodePath(p))


static func get_selected_node_paths(root: Node) -> Array[String]:
	var paths: Array[String] = []
	if root == null:
		return paths
	var sel := EditorInterface.get_selection()
	if sel == null:
		return paths
	for n in sel.get_selected_nodes():
		if n is Node and (n == root or root.is_ancestor_of(n)):
			paths.append("." if n == root else String(root.get_path_to(n)))
	return paths


static func get_outgoing_connections(node: Node, root: Node) -> Array[Dictionary]:
	var conns: Array[Dictionary] = []
	for sig_info in node.get_signal_list():
		var sig_name := String(sig_info.get("name", ""))
		if sig_name.is_empty():
			continue
		for c in node.get_signal_connection_list(sig_name):
			var callable_val: Variant = c.get("callable")
			if not (callable_val is Callable):
				continue
			var cb := callable_val as Callable
			var target := cb.get_object()
			var target_path := ""
			if target is Node and root != null:
				var target_node := target as Node
				if target_node == root:
					target_path = "."
				elif root.is_ancestor_of(target_node):
					target_path = String(root.get_path_to(target_node))
				else:
					target_path = String(target_node.name)
			elif target != null:
				target_path = target.get_class()
			conns.append({
				"signal": sig_name,
				"target": target_path,
				"method": String(cb.get_method()),
				"flags": int(c.get("flags", 0)),
			})
	return conns


static func serialize_node(
	node: Node,
	root: Node,
	depth: int,
	max_depth: int,
	include_connections: bool,
	include_properties: bool,
	counter: Array[int],
	max_nodes: int
) -> Dictionary:
	counter[0] += 1
	var rel_path := "." if node == root else String(root.get_path_to(node))
	var info: Dictionary = {
		"name": String(node.name),
		"path": rel_path,
		"type": node.get_class(),
	}
	if not node.scene_file_path.is_empty() and node != root:
		info["instance_scene"] = node.scene_file_path
	var script_res: Variant = node.get_script()
	if script_res is Script:
		info["script"] = (script_res as Script).resource_path

	var groups: Array[String] = []
	for g in node.get_groups():
		var gs := String(g)
		if not gs.begins_with("_"):
			groups.append(gs)
	if not groups.is_empty():
		info["groups"] = groups

	if include_connections:
		var conns := get_outgoing_connections(node, root)
		if not conns.is_empty():
			info["connections"] = conns

	if include_properties:
		for prop_name in ["visible", "position", "rotation", "scale", "text", "modulate", "disabled"]:
			if TypeCodec.has_property(node, prop_name):
				info[prop_name] = TypeCodec.json_safe(node.get(prop_name))

	var children: Array[Dictionary] = []
	var child_list := node.get_children()
	if max_depth >= 0 and depth >= max_depth:
		if not child_list.is_empty():
			info["child_count"] = child_list.size()
			info["truncated"] = true
	else:
		for child in child_list:
			if counter[0] >= max_nodes:
				info["truncated"] = true
				info["remaining_children"] = child_list.size() - children.size()
				break
			children.append(serialize_node(
				child, root, depth + 1, max_depth, include_connections, include_properties, counter, max_nodes
			))
	info["children"] = children
	return info


static func scene_tree(payload: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open in the editor"}}

	var start_path := String(payload.get("root_path", ".")).strip_edges()
	var start_node := find_node(root, start_path)
	if start_node == null:
		return {"status": 404, "data": {"ok": false, "error": "Root node not found: %s" % start_path}}

	var max_depth := int(payload.get("max_depth", -1))
	var max_nodes := clampi(int(payload.get("max_nodes", 500)), 1, 5000)
	var include_connections := bool(payload.get("include_connections", true))
	var include_properties := bool(payload.get("include_properties", true))
	var counter: Array[int] = [0]

	var tree := serialize_node(
		start_node, root, 0, max_depth, include_connections, include_properties, counter, max_nodes
	)
	return {
		"status": 200,
		"data": {
			"ok": true,
			"scene_path": root.scene_file_path,
			"selected_nodes": get_selected_node_paths(root),
			"node_count": counter[0],
			"truncated": counter[0] >= max_nodes,
			"tree": tree,
		},
	}


static func get_selection() -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	return {
		"status": 200,
		"data": {
			"ok": true,
			"selected_nodes": get_selected_node_paths(root),
		},
	}


static func set_selection(payload: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var sel := EditorInterface.get_selection()
	if sel == null:
		return {"status": 500, "data": {"ok": false, "error": "EditorSelection unavailable"}}
	sel.clear()
	var raw_paths: Variant = payload.get("paths", [])
	var selected: Array[String] = []
	if raw_paths is Array:
		for p in raw_paths:
			var sp := String(p).strip_edges()
			var node := find_node(root, sp)
			if node != null:
				sel.add_node(node)
				selected.append("." if node == root else String(root.get_path_to(node)))
	return {"status": 200, "data": {"ok": true, "selected_nodes": selected}}


static func scene_open(payload: Dictionary) -> Dictionary:
	var scene_path := String(payload.get("path", "")).strip_edges()
	if scene_path.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'path'"}}
	if not ResourceLoader.exists(scene_path):
		return {"status": 404, "data": {"ok": false, "error": "Scene does not exist: %s" % scene_path}}
	EditorInterface.open_scene_from_path(scene_path)
	return {"status": 200, "data": {"ok": true, "opened": scene_path}}


static func scene_create(payload: Dictionary) -> Dictionary:
	var scene_path := String(payload.get("path", "")).strip_edges()
	var root_type := String(payload.get("root_type", "Node2D")).strip_edges()
	var root_name := String(payload.get("root_name", "Main")).strip_edges()
	if scene_path.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'path'"}}
	if not ClassDB.class_exists(root_type) or not ClassDB.can_instantiate(root_type):
		return {"status": 400, "data": {"ok": false, "error": "Invalid root_type: %s" % root_type}}

	var inst: Variant = ClassDB.instantiate(root_type)
	if not (inst is Node):
		if inst is Object:
			(inst as Object).free()
		return {"status": 400, "data": {"ok": false, "error": "root_type is not a Node: %s" % root_type}}

	var root_node := inst as Node
	if not root_name.is_empty():
		root_node.name = root_name

	var dir_path := scene_path.get_base_dir()
	if not dir_path.is_empty() and dir_path != "res:":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))

	var packed := PackedScene.new()
	var pack_err := packed.pack(root_node)
	root_node.free()
	if pack_err != OK:
		return {"status": 500, "data": {"ok": false, "error": "Failed to pack scene (err %d)" % pack_err}}

	var save_err := ResourceSaver.save(packed, scene_path)
	if save_err != OK:
		return {"status": 500, "data": {"ok": false, "error": "Failed to save scene (err %d)" % save_err}}

	EditorInterface.get_resource_filesystem().scan()
	EditorInterface.open_scene_from_path(scene_path)
	return {"status": 200, "data": {"ok": true, "created": scene_path, "root_type": root_type}}


static func scene_save(payload: Dictionary) -> Dictionary:
	if bool(payload.get("all", false)):
		EditorInterface.save_all_scenes()
		return {"status": 200, "data": {"ok": true, "saved": "all"}}
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var save_as_path := String(payload.get("save_as", "")).strip_edges()
	if not save_as_path.is_empty():
		EditorInterface.save_scene_as(save_as_path)
		return {"status": 200, "data": {"ok": true, "saved": save_as_path}}
	var err := EditorInterface.save_scene()
	if err != OK:
		return {"status": 500, "data": {"ok": false, "error": "Failed to save scene (err %d)" % err}}
	return {"status": 200, "data": {"ok": true, "saved": root.scene_file_path}}


static func scene_close() -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var closed_path := root.scene_file_path
	if not EditorInterface.has_method("close_scene"):
		return {"status": 501, "data": {"ok": false, "error": "EditorInterface.close_scene() requires Godot 4.5+"}}
	var err := int(EditorInterface.call("close_scene"))
	if err != OK:
		return {"status": 500, "data": {"ok": false, "error": "Failed to close scene (err %d)" % err}}
	return {"status": 200, "data": {"ok": true, "closed": closed_path}}


static func scene_reload(payload: Dictionary) -> Dictionary:
	var scene_path := String(payload.get("path", "")).strip_edges()
	if scene_path.is_empty():
		var root := EditorInterface.get_edited_scene_root()
		if root == null:
			return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
		scene_path = root.scene_file_path
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		return {"status": 404, "data": {"ok": false, "error": "Scene not found: %s" % scene_path}}
	EditorInterface.reload_scene_from_path(scene_path)
	return {"status": 200, "data": {"ok": true, "reloaded": scene_path}}
