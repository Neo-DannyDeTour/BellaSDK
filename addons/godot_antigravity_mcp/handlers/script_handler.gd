@tool
extends RefCounted


static func script_open(payload: Dictionary) -> Dictionary:
	var script_path := String(payload.get("path", "")).strip_edges()
	var line := int(payload.get("line", -1))
	var column := int(payload.get("column", 0))
	if script_path.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'path'"}}
	if not ResourceLoader.exists(script_path):
		return {"status": 404, "data": {"ok": false, "error": "Script not found: %s" % script_path}}
	var res := ResourceLoader.load(script_path)
	if not (res is Script):
		return {"status": 400, "data": {"ok": false, "error": "Resource is not a Script: %s" % script_path}}
	EditorInterface.set_main_screen_editor("Script")
	EditorInterface.edit_script(res as Script, line, column, true)
	if line > 0:
		var se := EditorInterface.get_script_editor()
		if se != null:
			se.goto_line(line - 1)
	return {"status": 200, "data": {"ok": true, "opened": script_path, "line": line}}


static func script_list_open() -> Dictionary:
	var se := EditorInterface.get_script_editor()
	if se == null:
		return {"status": 500, "data": {"ok": false, "error": "ScriptEditor unavailable"}}
	var open_paths: Array[String] = []
	for scr in se.get_open_scripts():
		if scr != null:
			open_paths.append(scr.resource_path)
	var cur := se.get_current_script()
	var unsaved: Array[String] = []
	if se.has_method("get_unsaved_files"):
		for u in se.call("get_unsaved_files"):
			unsaved.append(String(u))
	return {
		"status": 200,
		"data": {
			"ok": true,
			"current_script": cur.resource_path if cur != null else "",
			"open_scripts": open_paths,
			"unsaved_files": unsaved,
		},
	}


static func script_save_all() -> Dictionary:
	var se := EditorInterface.get_script_editor()
	if se == null:
		return {"status": 500, "data": {"ok": false, "error": "ScriptEditor unavailable"}}
	if se.has_method("save_all_scripts"):
		se.call("save_all_scripts")
		return {"status": 200, "data": {"ok": true, "saved": "all_scripts"}}
	return {"status": 501, "data": {"ok": false, "error": "ScriptEditor.save_all_scripts() requires Godot 4.5+"}}


static func script_reload_open() -> Dictionary:
	var se := EditorInterface.get_script_editor()
	if se == null:
		return {"status": 500, "data": {"ok": false, "error": "ScriptEditor unavailable"}}
	if se.has_method("reload_open_files"):
		se.call("reload_open_files")
		return {"status": 200, "data": {"ok": true, "reloaded": true}}
	EditorInterface.get_resource_filesystem().scan()
	return {"status": 200, "data": {"ok": true, "reloaded": true, "fallback": "filesystem_scan"}}


static func script_breakpoints(payload: Dictionary, debugger_bridge: RefCounted) -> Dictionary:
	var action := String(payload.get("action", "list")).strip_edges().to_lower()
	var se := EditorInterface.get_script_editor()
	if se == null:
		return {"status": 500, "data": {"ok": false, "error": "ScriptEditor unavailable"}}

	if action == "list":
		var bps: Array[String] = []
		for bp in se.get_breakpoints():
			bps.append(bp)
		return {"status": 200, "data": {"ok": true, "breakpoints": bps}}

	var script_path := String(payload.get("path", "")).strip_edges()
	var line := int(payload.get("line", 0))
	if script_path.is_empty() or line <= 0:
		return {"status": 400, "data": {"ok": false, "error": "Missing 'path' or positive 'line'"}}
	var enabled := action != "remove"
	var pushed := false
	if debugger_bridge != null and debugger_bridge.has_method("set_breakpoint"):
		pushed = bool(debugger_bridge.call("set_breakpoint", script_path, line, enabled))
	return {
		"status": 200,
		"data": {
			"ok": true,
			"action": action,
			"path": script_path,
			"line": line,
			"applied_to_active_session": pushed,
		},
	}


static func classdb_inspect(payload: Dictionary) -> Dictionary:
	var cls_name := String(payload.get("class_name", "")).strip_edges()
	var include_inherited := bool(payload.get("include_inherited", false))
	if cls_name.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'class_name'"}}
	if not ClassDB.class_exists(cls_name):
		return {"status": 404, "data": {"ok": false, "error": "Unknown Godot class: %s" % cls_name}}

	var no_inheritance := not include_inherited
	var props: Array[Dictionary] = []
	for p in ClassDB.class_get_property_list(cls_name, no_inheritance):
		var usage := int(p.get("usage", 0))
		var pname := String(p.get("name", ""))
		if pname.is_empty() or (usage & PROPERTY_USAGE_GROUP) != 0 or (usage & PROPERTY_USAGE_CATEGORY) != 0:
			continue
		props.append({
			"name": pname,
			"type": type_string(int(p.get("type", TYPE_NIL))),
			"hint_string": String(p.get("hint_string", "")),
		})

	var methods: Array[String] = []
	for m in ClassDB.class_get_method_list(cls_name, no_inheritance):
		methods.append(String(m.get("name", "")))

	var sigs: Array[String] = []
	for s in ClassDB.class_get_signal_list(cls_name, no_inheritance):
		sigs.append(String(s.get("name", "")))

	var constants: Array[String] = []
	for c in ClassDB.class_get_integer_constant_list(cls_name, no_inheritance):
		constants.append(String(c))

	return {
		"status": 200,
		"data": {
			"ok": true,
			"class_name": cls_name,
			"parent_class": String(ClassDB.get_parent_class(cls_name)),
			"can_instantiate": ClassDB.can_instantiate(cls_name),
			"properties": props,
			"methods": methods,
			"signals": sigs,
			"constants": constants,
		},
	}
