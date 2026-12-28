@tool
extends RefCounted

const TypeCodec = preload("../core/type_codec.gd")
const SceneHandler = preload("scene_handler.gd")


func _collect_owned_descendants(node: Node, scene_root: Node, out: Array[Node]) -> void:
	for child in node.get_children():
		if child.owner == scene_root:
			out.append(child)
			_collect_owned_descendants(child, scene_root, out)


func _restore_node_with_descendants(parent: Node, node: Node, scene_root: Node, owned_descendants: Array[Node], sibling_index: int) -> void:
	if node.get_parent() == null:
		parent.add_child(node, true)
	if sibling_index >= 0 and sibling_index < parent.get_child_count():
		parent.move_child(node, sibling_index)
	node.owner = scene_root
	for desc in owned_descendants:
		if is_instance_valid(desc):
			desc.owner = scene_root


func _reparent_helper(node: Node, target_parent: Node, scene_root: Node) -> void:
	var old_parent := node.get_parent()
	if old_parent == target_parent:
		return
	var owned_descendants: Array[Node] = []
	_collect_owned_descendants(node, scene_root, owned_descendants)
	if old_parent != null:
		old_parent.remove_child(node)
	target_parent.add_child(node, true)
	node.owner = scene_root
	for desc in owned_descendants:
		if is_instance_valid(desc):
			desc.owner = scene_root


func _connect_signal_helper(source: Node, signal_name: String, target: Node, method_name: String) -> void:
	var cb := Callable(target, method_name)
	if not source.is_connected(signal_name, cb):
		source.connect(signal_name, cb, Object.CONNECT_PERSIST)


func _disconnect_signal_helper(source: Node, signal_name: String, target: Node, method_name: String) -> void:
	var cb := Callable(target, method_name)
	if source.is_connected(signal_name, cb):
		source.disconnect(signal_name, cb)


func node_add(plugin: EditorPlugin, payload: Dictionary, shared_ur: EditorUndoRedoManager = null) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}

	var parent_path := String(payload.get("parent_path", ".")).strip_edges()
	var node_type := String(payload.get("type", "")).strip_edges()
	var node_name := String(payload.get("name", "")).strip_edges()
	if node_type.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'type'"}}
	if not ClassDB.class_exists(node_type) or not ClassDB.can_instantiate(node_type):
		return {"status": 400, "data": {"ok": false, "error": "Cannot instantiate class: %s" % node_type}}

	var parent := SceneHandler.find_node(root, parent_path)
	if parent == null:
		return {"status": 404, "data": {"ok": false, "error": "Parent node not found: %s" % parent_path}}

	var inst: Variant = ClassDB.instantiate(node_type)
	if not (inst is Node):
		if inst is Object:
			(inst as Object).free()
		return {"status": 400, "data": {"ok": false, "error": "Class is not a Node: %s" % node_type}}

	var node := inst as Node
	if not node_name.is_empty():
		node.name = node_name

	var script_path := String(payload.get("script_path", "")).strip_edges()
	if not script_path.is_empty():
		var scr := ResourceLoader.load(script_path)
		if scr == null:
			node.free()
			return {"status": 404, "data": {"ok": false, "error": "Script not found: %s" % script_path}}
		node.set_script(scr)

	var groups: Variant = payload.get("groups", [])
	if groups is Array:
		for g in groups:
			var gs := String(g).strip_edges()
			if not gs.is_empty():
				node.add_to_group(gs, true)

	var own_ur := shared_ur == null
	var ur := plugin.get_undo_redo() if own_ur else shared_ur
	if own_ur:
		ur.create_action("Godot Antigravity MCP: Add %s" % node_type, UndoRedo.MERGE_DISABLE, root)
	ur.add_do_method(parent, "add_child", node, true)
	ur.add_do_property(node, "owner", root)
	ur.add_do_reference(node)
	ur.add_undo_method(parent, "remove_child", node)

	var warnings: Array[String] = []
	var props: Variant = payload.get("properties", {})
	if props is Dictionary:
		for key_var in (props as Dictionary).keys():
			var prop_name := String(key_var)
			if not TypeCodec.has_property(node, prop_name):
				warnings.append("Property '%s' not found on %s" % [prop_name, node.get_class()])
				continue
			var target_type := TypeCodec.get_property_type(node, prop_name)
			var coerced: Variant = TypeCodec.coerce_value((props as Dictionary)[key_var], target_type)
			ur.add_do_property(node, prop_name, coerced)

	if own_ur:
		ur.commit_action()
		EditorInterface.mark_scene_as_unsaved()

	var node_path := String(root.get_path_to(node)) if node.is_inside_tree() else (
		(parent_path + "/" + String(node.name)) if parent_path != "." else String(node.name)
	)
	var out := {
		"ok": true,
		"node_path": node_path,
		"name": String(node.name),
		"type": node.get_class(),
	}
	if not warnings.is_empty():
		out["warnings"] = warnings
	return {"status": 200, "data": out}


func node_instantiate(plugin: EditorPlugin, payload: Dictionary, shared_ur: EditorUndoRedoManager = null) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}

	var scene_path := String(payload.get("scene_path", "")).strip_edges()
	var parent_path := String(payload.get("parent_path", ".")).strip_edges()
	var node_name := String(payload.get("name", "")).strip_edges()
	if scene_path.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'scene_path'"}}
	if not ResourceLoader.exists(scene_path):
		return {"status": 404, "data": {"ok": false, "error": "Scene not found: %s" % scene_path}}

	var parent := SceneHandler.find_node(root, parent_path)
	if parent == null:
		return {"status": 404, "data": {"ok": false, "error": "Parent node not found: %s" % parent_path}}

	var packed: Variant = ResourceLoader.load(scene_path)
	if not (packed is PackedScene):
		return {"status": 400, "data": {"ok": false, "error": "Resource is not a PackedScene: %s" % scene_path}}

	var node := (packed as PackedScene).instantiate()
	if node == null:
		return {"status": 500, "data": {"ok": false, "error": "Failed to instantiate scene: %s" % scene_path}}

	if not node_name.is_empty():
		node.name = node_name

	var groups: Variant = payload.get("groups", [])
	if groups is Array:
		for g in groups:
			var gs := String(g).strip_edges()
			if not gs.is_empty():
				node.add_to_group(gs, true)

	var own_ur := shared_ur == null
	var ur := plugin.get_undo_redo() if own_ur else shared_ur
	if own_ur:
		ur.create_action("Godot Antigravity MCP: Instantiate %s" % scene_path.get_file(), UndoRedo.MERGE_DISABLE, root)
	ur.add_do_method(parent, "add_child", node, true)
	ur.add_do_property(node, "owner", root)
	ur.add_do_reference(node)
	ur.add_undo_method(parent, "remove_child", node)

	var warnings: Array[String] = []
	var props: Variant = payload.get("properties", {})
	if props is Dictionary:
		for key_var in (props as Dictionary).keys():
			var prop_name := String(key_var)
			if not TypeCodec.has_property(node, prop_name):
				warnings.append("Property '%s' not found on %s" % [prop_name, node.get_class()])
				continue
			var target_type := TypeCodec.get_property_type(node, prop_name)
			var coerced: Variant = TypeCodec.coerce_value((props as Dictionary)[key_var], target_type)
			ur.add_do_property(node, prop_name, coerced)

	if own_ur:
		ur.commit_action()
		EditorInterface.mark_scene_as_unsaved()

	var node_path := String(root.get_path_to(node)) if node.is_inside_tree() else (
		(parent_path + "/" + String(node.name)) if parent_path != "." else String(node.name)
	)
	var out := {
		"ok": true,
		"node_path": node_path,
		"name": String(node.name),
		"type": node.get_class(),
		"scene_path": scene_path,
	}
	if not warnings.is_empty():
		out["warnings"] = warnings
	return {"status": 200, "data": out}


func node_update(plugin: EditorPlugin, payload: Dictionary, shared_ur: EditorUndoRedoManager = null) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}

	var node_path := String(payload.get("node_path", "")).strip_edges()
	if node_path.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'node_path'"}}

	var node := SceneHandler.find_node(root, node_path)
	if node == null:
		return {"status": 404, "data": {"ok": false, "error": "Node not found: %s" % node_path}}

	var new_parent: Node = null
	var has_reparent := payload.has("new_parent_path") and not String(payload.get("new_parent_path", "")).strip_edges().is_empty()
	if has_reparent:
		if node == root:
			return {"status": 400, "data": {"ok": false, "error": "Cannot reparent the scene root"}}
		var new_parent_path := String(payload.get("new_parent_path", "")).strip_edges()
		new_parent = SceneHandler.find_node(root, new_parent_path)
		if new_parent == null:
			return {"status": 404, "data": {"ok": false, "error": "New parent not found: %s" % new_parent_path}}
		if new_parent == node or node.is_ancestor_of(new_parent):
			return {"status": 400, "data": {"ok": false, "error": "Cannot reparent node into itself or its descendant"}}

	var new_script: Variant = null
	var change_script := payload.has("script_path")
	if change_script:
		var script_path := String(payload.get("script_path", "")).strip_edges()
		if not script_path.is_empty():
			new_script = ResourceLoader.load(script_path)
			if new_script == null:
				return {"status": 404, "data": {"ok": false, "error": "Script not found: %s" % script_path}}

	var script_prop_types: Dictionary = {}
	if change_script and new_script is Script:
		for sp in (new_script as Script).get_script_property_list():
			script_prop_types[String(sp.get("name", ""))] = int(sp.get("type", TYPE_NIL))

	var own_ur := shared_ur == null
	var ur := plugin.get_undo_redo() if own_ur else shared_ur
	if own_ur:
		ur.create_action("Godot Antigravity MCP: Update %s" % node.name, UndoRedo.MERGE_DISABLE, root)

	var new_name := String(payload.get("new_name", "")).strip_edges()
	if not new_name.is_empty() and new_name != String(node.name):
		ur.add_do_property(node, "name", new_name)
		ur.add_undo_property(node, "name", node.name)

	if change_script:
		ur.add_do_property(node, "script", new_script)
		ur.add_undo_property(node, "script", node.get_script())

	var warnings: Array[String] = []
	var props: Variant = payload.get("properties", {})
	if props is Dictionary:
		for key_var in (props as Dictionary).keys():
			var prop_name := String(key_var)
			var target_type := TYPE_NIL
			if script_prop_types.has(prop_name):
				target_type = int(script_prop_types[prop_name])
			elif TypeCodec.has_property(node, prop_name):
				target_type = TypeCodec.get_property_type(node, prop_name)
			else:
				warnings.append("Property '%s' not found on %s (set attempted anyway)" % [prop_name, node.get_class()])
			var new_val: Variant = TypeCodec.coerce_value((props as Dictionary)[key_var], target_type)
			var old_val: Variant = node.get(prop_name)
			ur.add_do_property(node, prop_name, new_val)
			ur.add_undo_property(node, prop_name, old_val)

	var groups_add: Variant = payload.get("groups_add", [])
	if groups_add is Array:
		for g in groups_add:
			var gs := String(g).strip_edges()
			if not gs.is_empty() and not node.is_in_group(gs):
				ur.add_do_method(node, "add_to_group", gs, true)
				ur.add_undo_method(node, "remove_from_group", gs)

	var groups_remove: Variant = payload.get("groups_remove", [])
	if groups_remove is Array:
		for g in groups_remove:
			var gs := String(g).strip_edges()
			if not gs.is_empty() and node.is_in_group(gs):
				ur.add_do_method(node, "remove_from_group", gs)
				ur.add_undo_method(node, "add_to_group", gs, true)

	if has_reparent and new_parent != null:
		var old_parent := node.get_parent()
		ur.add_do_method(self, "_reparent_helper", node, new_parent, root)
		ur.add_undo_method(self, "_reparent_helper", node, old_parent, root)

	if own_ur:
		ur.commit_action()
		EditorInterface.mark_scene_as_unsaved()

	var updated_path := "." if node == root else String(root.get_path_to(node))
	var out := {"ok": true, "node_path": updated_path}
	if not warnings.is_empty():
		out["warnings"] = warnings
	return {"status": 200, "data": out}


func node_delete(plugin: EditorPlugin, payload: Dictionary, shared_ur: EditorUndoRedoManager = null) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}

	var node_path := String(payload.get("node_path", "")).strip_edges()
	if node_path.is_empty() or node_path == ".":
		return {"status": 400, "data": {"ok": false, "error": "Cannot delete the scene root"}}

	var node := SceneHandler.find_node(root, node_path)
	if node == null:
		return {"status": 404, "data": {"ok": false, "error": "Node not found: %s" % node_path}}

	var parent := node.get_parent()
	if parent == null:
		return {"status": 409, "data": {"ok": false, "error": "Node has no parent"}}

	var owned_descendants: Array[Node] = []
	_collect_owned_descendants(node, root, owned_descendants)
	var sibling_idx := node.get_index()

	var own_ur := shared_ur == null
	var ur := plugin.get_undo_redo() if own_ur else shared_ur
	if own_ur:
		ur.create_action("Godot Antigravity MCP: Delete %s" % node.name, UndoRedo.MERGE_DISABLE, root)
	ur.add_do_method(parent, "remove_child", node)
	ur.add_undo_method(self, "_restore_node_with_descendants", parent, node, root, owned_descendants, sibling_idx)
	ur.add_undo_reference(node)
	if own_ur:
		ur.commit_action()
		EditorInterface.mark_scene_as_unsaved()

	return {"status": 200, "data": {"ok": true, "deleted": node_path, "preserved_descendants": owned_descendants.size()}}


func node_duplicate(plugin: EditorPlugin, payload: Dictionary, shared_ur: EditorUndoRedoManager = null) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}

	var node_path := String(payload.get("node_path", "")).strip_edges()
	if node_path.is_empty() or node_path == ".":
		return {"status": 400, "data": {"ok": false, "error": "Cannot duplicate the scene root"}}

	var node := SceneHandler.find_node(root, node_path)
	if node == null:
		return {"status": 404, "data": {"ok": false, "error": "Node not found: %s" % node_path}}

	var parent_path := String(payload.get("parent_path", "")).strip_edges()
	var target_parent := node.get_parent() if parent_path.is_empty() else SceneHandler.find_node(root, parent_path)
	if target_parent == null:
		return {"status": 404, "data": {"ok": false, "error": "Target parent not found"}}

	var dup := node.duplicate()
	if dup == null:
		return {"status": 500, "data": {"ok": false, "error": "Failed to duplicate node"}}

	var new_name := String(payload.get("new_name", "")).strip_edges()
	if not new_name.is_empty():
		dup.name = new_name

	var dup_descendants: Array[Node] = []
	_collect_all_non_instance_descendants(dup, dup_descendants)

	var own_ur := shared_ur == null
	var ur := plugin.get_undo_redo() if own_ur else shared_ur
	if own_ur:
		ur.create_action("Godot Antigravity MCP: Duplicate %s" % node.name, UndoRedo.MERGE_DISABLE, root)
	ur.add_do_method(self, "_restore_node_with_descendants", target_parent, dup, root, dup_descendants, -1)
	ur.add_do_reference(dup)
	ur.add_undo_method(target_parent, "remove_child", dup)
	if own_ur:
		ur.commit_action()
		EditorInterface.mark_scene_as_unsaved()

	return {
		"status": 200,
		"data": {
			"ok": true,
			"source": node_path,
			"node_path": String(root.get_path_to(dup)) if dup.is_inside_tree() else String(dup.name),
			"name": String(dup.name),
		},
	}


func _collect_all_non_instance_descendants(node: Node, out: Array[Node]) -> void:
	for child in node.get_children():
		out.append(child)
		if child.scene_file_path.is_empty():
			_collect_all_non_instance_descendants(child, out)


func node_reorder(plugin: EditorPlugin, payload: Dictionary, shared_ur: EditorUndoRedoManager = null) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var node_path := String(payload.get("node_path", "")).strip_edges()
	var node := SceneHandler.find_node(root, node_path)
	if node == null or node == root:
		return {"status": 404, "data": {"ok": false, "error": "Child node not found: %s" % node_path}}
	var parent := node.get_parent()
	if parent == null:
		return {"status": 409, "data": {"ok": false, "error": "Node has no parent"}}
	var old_index := node.get_index()
	var new_index := clampi(int(payload.get("index", old_index)), 0, parent.get_child_count() - 1)

	var own_ur := shared_ur == null
	var ur := plugin.get_undo_redo() if own_ur else shared_ur
	if own_ur:
		ur.create_action("Godot Antigravity MCP: Reorder %s" % node.name, UndoRedo.MERGE_DISABLE, root)
	ur.add_do_method(parent, "move_child", node, new_index)
	ur.add_undo_method(parent, "move_child", node, old_index)
	if own_ur:
		ur.commit_action()
		EditorInterface.mark_scene_as_unsaved()
	return {"status": 200, "data": {"ok": true, "node_path": node_path, "old_index": old_index, "new_index": new_index}}


func node_find(payload: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var name_query := String(payload.get("name_contains", "")).strip_edges().to_lower()
	var type_query := String(payload.get("type", "")).strip_edges()
	var group_query := String(payload.get("group", "")).strip_edges()
	var script_query := String(payload.get("script_contains", "")).strip_edges().to_lower()
	var limit := clampi(int(payload.get("limit", 100)), 1, 1000)

	var matches: Array[Dictionary] = []
	_search_recursive(root, root, name_query, type_query, group_query, script_query, matches, limit)
	return {"status": 200, "data": {"ok": true, "count": matches.size(), "matches": matches}}


func _search_recursive(
	node: Node,
	root: Node,
	name_q: String,
	type_q: String,
	group_q: String,
	script_q: String,
	out: Array[Dictionary],
	limit: int
) -> void:
	if out.size() >= limit:
		return
	var ok := true
	if not name_q.is_empty() and not String(node.name).to_lower().contains(name_q):
		ok = false
	if ok and not type_q.is_empty() and not node.is_class(type_q):
		ok = false
	if ok and not group_q.is_empty() and not node.is_in_group(group_q):
		ok = false
	var scr_path := ""
	var scr: Variant = node.get_script()
	if scr is Script:
		scr_path = (scr as Script).resource_path
	if ok and not script_q.is_empty() and not scr_path.to_lower().contains(script_q):
		ok = false

	if ok:
		out.append({
			"name": String(node.name),
			"path": "." if node == root else String(root.get_path_to(node)),
			"type": node.get_class(),
			"script": scr_path,
		})
	for child in node.get_children():
		_search_recursive(child, root, name_q, type_q, group_q, script_q, out, limit)


func node_inspect(payload: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var node_path := String(payload.get("node_path", ".")).strip_edges()
	var node := SceneHandler.find_node(root, node_path)
	if node == null:
		return {"status": 404, "data": {"ok": false, "error": "Node not found: %s" % node_path}}

	var props_out: Dictionary = {}
	var skip_mask := PROPERTY_USAGE_GROUP | PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_SUBGROUP
	for p in node.get_property_list():
		var usage := int(p.get("usage", 0))
		var pname := String(p.get("name", ""))
		if pname.is_empty() or pname.begins_with("_") or (usage & skip_mask) != 0:
			continue
		if (usage & PROPERTY_USAGE_EDITOR) != 0 or (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			props_out[pname] = TypeCodec.json_safe(node.get(pname))

	var groups: Array[String] = []
	for g in node.get_groups():
		var gs := String(g)
		if not gs.begins_with("_"):
			groups.append(gs)

	var available_signals: Array[String] = []
	for s in node.get_signal_list():
		available_signals.append(String(s.get("name", "")))

	var children: Array[String] = []
	for c in node.get_children():
		children.append(String(c.name))

	var script_path := ""
	var script_res: Variant = node.get_script()
	if script_res is Script:
		script_path = (script_res as Script).resource_path

	return {
		"status": 200,
		"data": {
			"ok": true,
			"name": String(node.name),
			"path": "." if node == root else String(root.get_path_to(node)),
			"type": node.get_class(),
			"script": script_path,
			"groups": groups,
			"children": children,
			"connections": SceneHandler.get_outgoing_connections(node, root),
			"available_signals": available_signals,
			"properties": props_out,
		},
	}


func signal_connect(plugin: EditorPlugin, payload: Dictionary, shared_ur: EditorUndoRedoManager = null) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var source_path := String(payload.get("source_path", "")).strip_edges()
	var signal_name := String(payload.get("signal_name", "")).strip_edges()
	var target_path := String(payload.get("target_path", ".")).strip_edges()
	var method_name := String(payload.get("method_name", "")).strip_edges()

	var source := SceneHandler.find_node(root, source_path)
	var target := SceneHandler.find_node(root, target_path)
	if source == null:
		return {"status": 404, "data": {"ok": false, "error": "Source node not found: %s" % source_path}}
	if target == null:
		return {"status": 404, "data": {"ok": false, "error": "Target node not found: %s" % target_path}}
	if not source.has_signal(signal_name):
		return {"status": 400, "data": {"ok": false, "error": "Source node does not have signal: %s" % signal_name}}
	if method_name.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'method_name'"}}

	var cb := Callable(target, method_name)
	if source.is_connected(signal_name, cb):
		return {"status": 200, "data": {"ok": true, "already_connected": true}}

	var own_ur := shared_ur == null
	var ur := plugin.get_undo_redo() if own_ur else shared_ur
	if own_ur:
		ur.create_action("Godot Antigravity MCP: Connect %s" % signal_name, UndoRedo.MERGE_DISABLE, root)
	ur.add_do_method(self, "_connect_signal_helper", source, signal_name, target, method_name)
	ur.add_undo_method(self, "_disconnect_signal_helper", source, signal_name, target, method_name)
	if own_ur:
		ur.commit_action()
		EditorInterface.mark_scene_as_unsaved()

	return {
		"status": 200,
		"data": {
			"ok": true,
			"source_path": source_path,
			"signal_name": signal_name,
			"target_path": target_path,
			"method_name": method_name,
		},
	}


func signal_disconnect(plugin: EditorPlugin, payload: Dictionary, shared_ur: EditorUndoRedoManager = null) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}
	var source_path := String(payload.get("source_path", "")).strip_edges()
	var signal_name := String(payload.get("signal_name", "")).strip_edges()
	var target_path := String(payload.get("target_path", ".")).strip_edges()
	var method_name := String(payload.get("method_name", "")).strip_edges()

	var source := SceneHandler.find_node(root, source_path)
	var target := SceneHandler.find_node(root, target_path)
	if source == null or target == null:
		return {"status": 404, "data": {"ok": false, "error": "Source or target node not found"}}

	var cb := Callable(target, method_name)
	if not source.is_connected(signal_name, cb):
		return {"status": 404, "data": {"ok": false, "error": "Signal connection not found"}}

	var own_ur := shared_ur == null
	var ur := plugin.get_undo_redo() if own_ur else shared_ur
	if own_ur:
		ur.create_action("Godot Antigravity MCP: Disconnect %s" % signal_name, UndoRedo.MERGE_DISABLE, root)
	ur.add_do_method(self, "_disconnect_signal_helper", source, signal_name, target, method_name)
	ur.add_undo_method(self, "_connect_signal_helper", source, signal_name, target, method_name)
	if own_ur:
		ur.commit_action()
		EditorInterface.mark_scene_as_unsaved()
	return {"status": 200, "data": {"ok": true, "disconnected": true}}


func batch_execute(plugin: EditorPlugin, payload: Dictionary) -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return {"status": 409, "data": {"ok": false, "error": "No scene is currently open"}}

	var ops_raw: Variant = payload.get("operations", [])
	if not (ops_raw is Array) or (ops_raw as Array).is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing non-empty 'operations' array"}}

	var label := String(payload.get("label", "Godot Antigravity MCP: Batch (%d ops)" % (ops_raw as Array).size()))
	var ur := plugin.get_undo_redo()
	ur.create_action(label, UndoRedo.MERGE_DISABLE, root)

	var results: Array[Dictionary] = []
	var errors: Array[Dictionary] = []
	var idx := 0
	for item in (ops_raw as Array):
		if not (item is Dictionary):
			errors.append({"index": idx, "error": "Operation must be a dictionary"})
			idx += 1
			continue
		var op_dict := item as Dictionary
		var op_name := String(op_dict.get("op", op_dict.get("method", ""))).strip_edges()
		var params: Dictionary = op_dict.get("params", op_dict) if op_dict.get("params") is Dictionary else op_dict
		var res: Dictionary
		match op_name:
			"node.add", "add":
				res = node_add(plugin, params, ur)
			"node.instantiate", "instantiate":
				res = node_instantiate(plugin, params, ur)
			"node.update", "update":
				res = node_update(plugin, params, ur)
			"node.delete", "delete":
				res = node_delete(plugin, params, ur)
			"node.duplicate", "duplicate":
				res = node_duplicate(plugin, params, ur)
			"node.reorder", "reorder":
				res = node_reorder(plugin, params, ur)
			"signal.connect", "connect":
				res = signal_connect(plugin, params, ur)
			"signal.disconnect", "disconnect":
				res = signal_disconnect(plugin, params, ur)
			_:
				res = {"status": 400, "data": {"ok": false, "error": "Unsupported batch op: %s" % op_name}}
		var data: Dictionary = res.get("data", {})
		results.append({"index": idx, "op": op_name, "result": data})
		if int(res.get("status", 200)) >= 400 or not bool(data.get("ok", false)):
			errors.append({"index": idx, "op": op_name, "error": String(data.get("error", "Unknown error"))})
		idx += 1

	ur.commit_action()
	EditorInterface.mark_scene_as_unsaved()
	return {
		"status": 200 if errors.is_empty() else 207,
		"data": {
			"ok": errors.is_empty(),
			"label": label,
			"executed": results.size(),
			"error_count": errors.size(),
			"errors": errors,
			"results": results,
		},
	}
