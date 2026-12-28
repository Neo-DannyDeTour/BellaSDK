@tool
extends RefCounted

const TypeCodec = preload("../core/type_codec.gd")
const SceneHandler = preload("scene_handler.gd")


static func _path_to_uid(res_path: String) -> String:
	if ResourceUID.has_method("path_to_uid"):
		return String(ResourceUID.call("path_to_uid", res_path))
	var id := ResourceLoader.get_resource_uid(res_path)
	return ResourceUID.id_to_text(id) if id != ResourceUID.INVALID_ID else ""


static func _uid_to_path(uid_str: String) -> String:
	if ResourceUID.has_method("uid_to_path"):
		return String(ResourceUID.call("uid_to_path", uid_str))
	var id := ResourceUID.text_to_id(uid_str)
	return ResourceUID.get_id_path(id) if (id != ResourceUID.INVALID_ID and ResourceUID.has_id(id)) else ""


static func resource_inspect(payload: Dictionary) -> Dictionary:
	var res_path := String(payload.get("path", "")).strip_edges()
	if res_path.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'path'"}}
	if not ResourceLoader.exists(res_path):
		return {"status": 404, "data": {"ok": false, "error": "Resource not found: %s" % res_path}}
	var res := ResourceLoader.load(res_path)
	if res == null:
		return {"status": 500, "data": {"ok": false, "error": "Failed to load resource: %s" % res_path}}

	var props_out: Dictionary = {}
	var skip_mask := PROPERTY_USAGE_GROUP | PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_SUBGROUP
	for p in res.get_property_list():
		var usage := int(p.get("usage", 0))
		var pname := String(p.get("name", ""))
		if pname.is_empty() or pname.begins_with("_") or (usage & skip_mask) != 0:
			continue
		if (usage & PROPERTY_USAGE_EDITOR) != 0 or (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			props_out[pname] = TypeCodec.json_safe(res.get(pname))

	var deps: Array[String] = []
	for d in ResourceLoader.get_dependencies(res_path):
		deps.append(d)

	return {
		"status": 200,
		"data": {
			"ok": true,
			"path": res_path,
			"uid": _path_to_uid(res_path),
			"type": res.get_class(),
			"dependencies": deps,
			"properties": props_out,
		},
	}


static func resource_create(payload: Dictionary) -> Dictionary:
	var res_path := String(payload.get("path", "")).strip_edges()
	var res_type := String(payload.get("type", "")).strip_edges()
	if res_path.is_empty() or res_type.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'path' or 'type'"}}
	if not ClassDB.class_exists(res_type) or not ClassDB.can_instantiate(res_type):
		return {"status": 400, "data": {"ok": false, "error": "Cannot instantiate resource class: %s" % res_type}}

	var inst: Variant = ClassDB.instantiate(res_type)
	if not (inst is Resource):
		if inst is Object:
			(inst as Object).free()
		return {"status": 400, "data": {"ok": false, "error": "Class is not a Resource: %s" % res_type}}

	var res := inst as Resource
	var warnings: Array[String] = []
	var props: Variant = payload.get("properties", {})
	if props is Dictionary:
		warnings = TypeCodec.apply_properties_direct(res, props as Dictionary)

	var dir_path := res_path.get_base_dir()
	if not dir_path.is_empty() and dir_path != "res:":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))

	var err := ResourceSaver.save(res, res_path)
	if err != OK:
		return {"status": 500, "data": {"ok": false, "error": "ResourceSaver.save failed (err %d)" % err}}
	EditorInterface.get_resource_filesystem().scan()
	var out := {"ok": true, "created": res_path, "type": res_type}
	if not warnings.is_empty():
		out["warnings"] = warnings
	return {"status": 200, "data": out}


static func resource_update(payload: Dictionary) -> Dictionary:
	var res_path := String(payload.get("path", "")).strip_edges()
	if res_path.is_empty() or not ResourceLoader.exists(res_path):
		return {"status": 404, "data": {"ok": false, "error": "Resource not found: %s" % res_path}}
	var res := ResourceLoader.load(res_path)
	if res == null:
		return {"status": 500, "data": {"ok": false, "error": "Failed to load resource"}}

	var warnings: Array[String] = []
	var props: Variant = payload.get("properties", {})
	if props is Dictionary:
		warnings = TypeCodec.apply_properties_direct(res, props as Dictionary)

	var err := ResourceSaver.save(res, res_path)
	if err != OK:
		return {"status": 500, "data": {"ok": false, "error": "ResourceSaver.save failed (err %d)" % err}}
	var out := {"ok": true, "updated": res_path, "type": res.get_class()}
	if not warnings.is_empty():
		out["warnings"] = warnings
	return {"status": 200, "data": out}


static func resource_reimport(payload: Dictionary) -> Dictionary:
	var raw_files: Variant = payload.get("files", [])
	var files := PackedStringArray()
	if raw_files is Array:
		for f in raw_files:
			var fs := String(f).strip_edges()
			if not fs.is_empty():
				files.append(fs)
	if files.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing non-empty 'files' array"}}
	EditorInterface.get_resource_filesystem().reimport_files(files)
	return {"status": 200, "data": {"ok": true, "reimported": files.size()}}


static func resource_uid(payload: Dictionary) -> Dictionary:
	var res_path := String(payload.get("path", "")).strip_edges()
	var uid_str := String(payload.get("uid", "")).strip_edges()
	if not res_path.is_empty():
		return {
			"status": 200,
			"data": {
				"ok": true,
				"path": res_path,
				"uid": _path_to_uid(res_path),
			},
		}
	if not uid_str.is_empty():
		return {
			"status": 200,
			"data": {
				"ok": true,
				"uid": uid_str,
				"path": _uid_to_path(uid_str),
			},
		}
	return {"status": 400, "data": {"ok": false, "error": "Provide either 'path' or 'uid'"}}


static func shader_uniforms(payload: Dictionary) -> Dictionary:
	var action := String(payload.get("action", "get")).strip_edges().to_lower()
	var mat: ShaderMaterial = null

	var res_path := String(payload.get("material_path", "")).strip_edges()
	if not res_path.is_empty():
		var loaded := ResourceLoader.load(res_path)
		if loaded is ShaderMaterial:
			mat = loaded as ShaderMaterial
	else:
		var root := EditorInterface.get_edited_scene_root()
		var node_path := String(payload.get("node_path", "")).strip_edges()
		var node := SceneHandler.find_node(root, node_path)
		if node != null:
			var surface_idx := int(payload.get("surface_index", 0))
			if node is MeshInstance3D:
				var mi := node as MeshInstance3D
				var m := mi.get_surface_override_material(surface_idx)
				if m == null and mi.material_override is ShaderMaterial:
					m = mi.material_override
				if m == null and mi.mesh != null and surface_idx < mi.mesh.get_surface_count():
					m = mi.mesh.surface_get_material(surface_idx)
				if m is ShaderMaterial:
					mat = m as ShaderMaterial
			elif node is CanvasItem and (node as CanvasItem).material is ShaderMaterial:
				mat = (node as CanvasItem).material as ShaderMaterial

	if mat == null:
		return {"status": 404, "data": {"ok": false, "error": "ShaderMaterial not found on target node or path"}}

	if action == "set":
		var uniforms: Variant = payload.get("uniforms", {})
		if not (uniforms is Dictionary):
			return {"status": 400, "data": {"ok": false, "error": "Missing 'uniforms' dictionary"}}
		var updated_keys: Array[String] = []
		for k in (uniforms as Dictionary).keys():
			var uname := String(k)
			var cur_val: Variant = mat.get_shader_parameter(uname)
			var target_type := typeof(cur_val)
			var new_val: Variant = TypeCodec.coerce_value((uniforms as Dictionary)[k], target_type)
			mat.set_shader_parameter(uname, new_val)
			updated_keys.append(uname)
		if not res_path.is_empty():
			ResourceSaver.save(mat, res_path)
		else:
			EditorInterface.mark_scene_as_unsaved()
		return {"status": 200, "data": {"ok": true, "updated_uniforms": updated_keys}}

	var out_uniforms: Dictionary = {}
	if mat.shader != null:
		for u in mat.shader.get_shader_uniform_list(true):
			var uname := String(u.get("name", ""))
			if not uname.is_empty():
				out_uniforms[uname] = {
					"type": type_string(int(u.get("type", TYPE_NIL))),
					"value": TypeCodec.json_safe(mat.get_shader_parameter(uname)),
				}
	return {
		"status": 200,
		"data": {
			"ok": true,
			"shader": mat.shader.resource_path if mat.shader != null else "",
			"uniforms": out_uniforms,
		},
	}
