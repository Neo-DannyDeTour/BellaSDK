extends Node

## High-speed debug-only runtime playtest companion for Godot Antigravity MCP.
## Automatically frees itself in release builds or when the Godot Debugger is inactive.
## Zero extra network ports — piggybacks directly on EngineDebugger.

const CHANNEL_PREFIX := "godot_antigravity_mcp"
const TypeCodec = preload("../core/type_codec.gd")

var _registered: bool = false


func _enter_tree() -> void:
	if Engine.is_editor_hint() or not OS.is_debug_build() or not EngineDebugger.is_active():
		queue_free()
		return
	# Stay responsive even when the game SceneTree is paused
	process_mode = Node.PROCESS_MODE_ALWAYS
	EngineDebugger.register_message_capture(CHANNEL_PREFIX, _on_debugger_message)
	_registered = true


func _ready() -> void:
	if not _registered:
		return
	var scene_path := ""
	if get_tree() != null and get_tree().current_scene != null:
		scene_path = get_tree().current_scene.scene_file_path
	EngineDebugger.send_message(CHANNEL_PREFIX + ":ready", [{
		"scene_path": scene_path,
		"pid": OS.get_process_id(),
	}])


func _exit_tree() -> void:
	if _registered and EngineDebugger.is_active():
		EngineDebugger.unregister_message_capture(CHANNEL_PREFIX)
		_registered = false


func _on_debugger_message(message: String, data: Array) -> bool:
	if message != "cmd" or data.size() < 3:
		return false
	var req_id := int(data[0])
	var cmd := String(data[1])
	var parsed: Variant = JSON.parse_string(String(data[2]))
	var params: Dictionary = parsed if parsed is Dictionary else {}
	# Execute fast synchronous read/mutate commands immediately (avoids 1-frame call_deferred delay)
	if cmd in ["performance", "tree", "inspect", "set_property"]:
		_handle_command(req_id, cmd, params)
	else:
		_handle_command.call_deferred(req_id, cmd, params)
	return true


func _send_reply(req_id: int, payload: Dictionary) -> void:
	if EngineDebugger.is_active():
		EngineDebugger.send_message(CHANNEL_PREFIX + ":res", [req_id, JSON.stringify(payload)])


func _handle_command(req_id: int, cmd: String, params: Dictionary) -> void:
	match cmd:
		"tree":
			_send_reply(req_id, _cmd_tree(params))
		"inspect":
			_send_reply(req_id, _cmd_inspect(params))
		"set_property":
			_send_reply(req_id, _cmd_set_property(params))
		"call_method":
			_send_reply(req_id, _cmd_call_method(params))
		"input":
			_cmd_input(req_id, params)
		"screenshot":
			_cmd_screenshot(req_id, params)
		"performance":
			_send_reply(req_id, _cmd_performance())
		"eval":
			_send_reply(req_id, _cmd_eval(params))
		_:
			_send_reply(req_id, {"ok": false, "error": "Unknown runtime command: %s" % cmd})


func _find_runtime_node(path_str: String) -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var p := path_str.strip_edges()
	if p.is_empty() or p == ".":
		return tree.current_scene if tree.current_scene != null else tree.root
	if p.begins_with("/root"):
		return tree.root.get_node_or_null(NodePath(p))
	var base := tree.current_scene if tree.current_scene != null else tree.root
	return base.get_node_or_null(NodePath(p))


func _serialize_runtime_node(node: Node, base: Node, depth: int, max_depth: int, counter: Array[int], max_nodes: int) -> Dictionary:
	counter[0] += 1
	var rel := "." if node == base else String(base.get_path_to(node))
	var out: Dictionary = {
		"name": String(node.name),
		"path": rel,
		"abs_path": String(node.get_path()),
		"type": node.get_class(),
	}
	for prop_name in ["visible", "position", "global_position", "velocity", "rotation", "text"]:
		if TypeCodec.has_property(node, prop_name):
			out[prop_name] = TypeCodec.json_safe(node.get(prop_name))
	var children: Array[Dictionary] = []
	if max_depth >= 0 and depth >= max_depth:
		if node.get_child_count() > 0:
			out["child_count"] = node.get_child_count()
			out["truncated"] = true
	else:
		for ch in node.get_children():
			if counter[0] >= max_nodes:
				out["truncated"] = true
				break
			children.append(_serialize_runtime_node(ch, base, depth + 1, max_depth, counter, max_nodes))
	out["children"] = children
	return out


func _cmd_tree(params: Dictionary) -> Dictionary:
	var root_path := String(params.get("root_path", ".")).strip_edges()
	var base := _find_runtime_node(root_path)
	if base == null:
		return {"ok": false, "error": "Runtime node not found: %s" % root_path}
	var max_depth := int(params.get("max_depth", 6))
	var max_nodes := clampi(int(params.get("max_nodes", 300)), 1, 2000)
	var counter: Array[int] = [0]
	var tree_data := _serialize_runtime_node(base, base, 0, max_depth, counter, max_nodes)
	return {
		"ok": true,
		"current_scene": get_tree().current_scene.scene_file_path if get_tree().current_scene != null else "",
		"node_count": counter[0],
		"tree": tree_data,
	}


func _cmd_inspect(params: Dictionary) -> Dictionary:
	var node_path := String(params.get("node_path", ".")).strip_edges()
	var node := _find_runtime_node(node_path)
	if node == null:
		return {"ok": false, "error": "Runtime node not found: %s" % node_path}
	var props: Dictionary = {}
	var skip_mask := PROPERTY_USAGE_GROUP | PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_SUBGROUP
	for p in node.get_property_list():
		var usage := int(p.get("usage", 0))
		var pname := String(p.get("name", ""))
		if pname.is_empty() or pname.begins_with("_") or (usage & skip_mask) != 0:
			continue
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 or (usage & PROPERTY_USAGE_EDITOR) != 0:
			var val: Variant = node.get(pname)
			# Avoid serializing huge packed arrays/images over debugger IPC
			if val is PackedByteArray or val is PackedVector2Array or val is PackedVector3Array or val is PackedColorArray:
				var arr_len := int(val.size())
				if arr_len > 64:
					props[pname] = "<%s len=%d>" % [type_string(typeof(val)), arr_len]
					continue
			props[pname] = TypeCodec.json_safe(val)
	return {
		"ok": true,
		"name": String(node.name),
		"abs_path": String(node.get_path()),
		"type": node.get_class(),
		"properties": props,
	}


func _cmd_set_property(params: Dictionary) -> Dictionary:
	var node_path := String(params.get("node_path", ".")).strip_edges()
	var prop_name := String(params.get("property", "")).strip_edges()
	var node := _find_runtime_node(node_path)
	if node == null:
		return {"ok": false, "error": "Runtime node not found: %s" % node_path}
	if prop_name.is_empty():
		return {"ok": false, "error": "Missing 'property'"}
	var target_type := TypeCodec.get_property_type(node, prop_name)
	var coerced: Variant = TypeCodec.coerce_value(params.get("value", null), target_type)
	node.set(prop_name, coerced)
	return {"ok": true, "node_path": node_path, "property": prop_name, "value": TypeCodec.json_safe(node.get(prop_name))}


func _cmd_call_method(params: Dictionary) -> Dictionary:
	var node_path := String(params.get("node_path", ".")).strip_edges()
	var method_name := String(params.get("method", "")).strip_edges()
	var node := _find_runtime_node(node_path)
	if node == null:
		return {"ok": false, "error": "Runtime node not found: %s" % node_path}
	if method_name.is_empty() or not node.has_method(method_name):
		return {"ok": false, "error": "Method not found: %s" % method_name}
	var args: Array = params.get("args", []) if params.get("args") is Array else []
	var result: Variant = node.callv(method_name, args)
	return {"ok": true, "result": TypeCodec.json_safe(result)}


func _cmd_input(req_id: int, params: Dictionary) -> void:
	var kind := String(params.get("kind", "action")).strip_edges().to_lower()
	var duration_ms := clampi(int(params.get("duration_ms", 120)), 0, 5000)

	match kind:
		"action":
			var act := String(params.get("action_name", "")).strip_edges()
			if act.is_empty():
				_send_reply(req_id, {"ok": false, "error": "Missing 'action_name'"})
				return
			var strength := float(params.get("strength", 1.0))
			Input.action_press(act, strength)
			if duration_ms > 0:
				await get_tree().create_timer(float(duration_ms) / 1000.0, true).timeout
				Input.action_release(act)
			_send_reply(req_id, {"ok": true, "kind": "action", "action_name": act, "duration_ms": duration_ms})
		"key":
			var key_str := String(params.get("key", "")).strip_edges()
			var kc := OS.find_keycode_from_string(key_str)
			if kc == KEY_NONE:
				_send_reply(req_id, {"ok": false, "error": "Unknown key: %s" % key_str})
				return
			var ev_down := InputEventKey.new()
			ev_down.keycode = kc
			ev_down.physical_keycode = kc
			ev_down.pressed = true
			Input.parse_input_event(ev_down)
			if duration_ms > 0:
				await get_tree().create_timer(float(duration_ms) / 1000.0, true).timeout
				var ev_up := InputEventKey.new()
				ev_up.keycode = kc
				ev_up.physical_keycode = kc
				ev_up.pressed = false
				Input.parse_input_event(ev_up)
			_send_reply(req_id, {"ok": true, "kind": "key", "key": key_str, "duration_ms": duration_ms})
		"mouse_click":
			var pos := Vector2(float(params.get("x", 0.0)), float(params.get("y", 0.0)))
			var btn := int(params.get("button", MOUSE_BUTTON_LEFT))
			var ev_d := InputEventMouseButton.new()
			ev_d.position = pos
			ev_d.global_position = pos
			ev_d.button_index = btn
			ev_d.pressed = true
			Input.parse_input_event(ev_d)
			if duration_ms > 0:
				await get_tree().create_timer(float(duration_ms) / 1000.0, true).timeout
			var ev_u := InputEventMouseButton.new()
			ev_u.position = pos
			ev_u.global_position = pos
			ev_u.button_index = btn
			ev_u.pressed = false
			Input.parse_input_event(ev_u)
			_send_reply(req_id, {"ok": true, "kind": "mouse_click", "x": pos.x, "y": pos.y})
		_:
			_send_reply(req_id, {"ok": false, "error": "Unknown input kind: %s" % kind})


func _cmd_screenshot(req_id: int, params: Dictionary) -> void:
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if vp == null or vp.get_texture() == null:
		_send_reply(req_id, {"ok": false, "error": "Game viewport unavailable"})
		return
	var img := vp.get_texture().get_image()
	if img == null or img.is_empty():
		_send_reply(req_id, {"ok": false, "error": "Game screenshot image is empty"})
		return
	var return_b64 := bool(params.get("return_base64", false))
	var max_width := int(params.get("max_width", 0))
	# Smart 1280px cap for fast IPC + vision base64 when caller omits max_width (pass max_width=-1 for native full-res)
	if max_width == 0 and return_b64:
		max_width = 1280
	if max_width > 0 and img.get_width() > max_width:
		var s := float(max_width) / float(img.get_width())
		img.resize(max_width, maxi(1, int(round(float(img.get_height()) * s))), Image.INTERPOLATE_BILINEAR)

	# Encode PNG ONCE and reuse the buffer for both disk write and base64 (cuts CPU time in half)
	var out_path := String(params.get("output_path", "")).strip_edges()
	var png_bytes := PackedByteArray()
	if not out_path.is_empty() or return_b64:
		png_bytes = img.save_png_to_buffer()
	if not out_path.is_empty():
		var dir := out_path.get_base_dir()
		if not dir.is_empty():
			DirAccess.make_dir_recursive_absolute(dir)
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(png_bytes)
			f.close()

	var out: Dictionary = {
		"ok": true,
		"target": "runtime",
		"width": img.get_width(),
		"height": img.get_height(),
	}
	if not out_path.is_empty():
		out["output_path"] = out_path
	if return_b64:
		out["mime_type"] = "image/png"
		out["base64"] = Marshalls.raw_to_base64(png_bytes)
	_send_reply(req_id, out)


func _cmd_performance() -> Dictionary:
	return {
		"ok": true,
		"fps": Performance.get_monitor(Performance.TIME_FPS),
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"memory_static_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / (1024.0 * 1024.0),
		"video_mem_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / (1024.0 * 1024.0),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"orphan_nodes": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"physics_2d_active": Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS),
		"physics_3d_active": Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
	}


func _cmd_eval(params: Dictionary) -> Dictionary:
	var code := String(params.get("code", "")).strip_edges()
	if code.is_empty():
		return {"ok": false, "error": "Missing 'code'"}
	var indented: Array[String] = []
	for line in code.split("\n"):
		indented.append("\t" + line)
	var wrapped := (
		"extends RefCounted\n\n"
		+ "var _tree: SceneTree\n"
		+ "func get_tree() -> SceneTree:\n\treturn _tree\n\n"
		+ "func run(tree: SceneTree, current_scene: Node) -> Variant:\n"
		+ "\t_tree = tree\n"
		+ "\n".join(indented)
		+ "\n\treturn null\n"
	)
	var scr := GDScript.new()
	scr.source_code = wrapped
	var err := scr.reload()
	if err != OK:
		return {"ok": false, "error": "Runtime GDScript compile failed (err %d). Hint: use untyped `var x = ...` for dynamic properties." % err}
	var runner: Variant = scr.new()
	var res: Variant = (runner as Object).call("run", get_tree(), get_tree().current_scene)
	return {"ok": true, "result": TypeCodec.json_safe(res)}
