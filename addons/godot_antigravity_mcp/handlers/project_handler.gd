@tool
extends RefCounted

const TypeCodec = preload("../core/type_codec.gd")
const SceneHandler = preload("scene_handler.gd")


static func project_settings(payload: Dictionary) -> Dictionary:
	var action := String(payload.get("action", "get")).strip_edges().to_lower()
	var key := String(payload.get("key", "")).strip_edges()
	match action:
		"get":
			if key.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'key'"}}
			return {
				"status": 200,
				"data": {
					"ok": true,
					"key": key,
					"exists": ProjectSettings.has_setting(key),
					"value": TypeCodec.json_safe(ProjectSettings.get_setting(key)) if ProjectSettings.has_setting(key) else null,
				},
			}
		"set":
			if key.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'key'"}}
			var val: Variant = payload.get("value", null)
			if ProjectSettings.has_setting(key):
				var existing: Variant = ProjectSettings.get_setting(key)
				val = TypeCodec.coerce_value(val, typeof(existing))
			ProjectSettings.set_setting(key, val)
			var err := ProjectSettings.save()
			if err != OK:
				return {"status": 500, "data": {"ok": false, "error": "ProjectSettings.save() failed (err %d)" % err}}
			return {"status": 200, "data": {"ok": true, "key": key, "value": TypeCodec.json_safe(ProjectSettings.get_setting(key))}}
		"remove":
			if key.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'key'"}}
			ProjectSettings.set_setting(key, null)
			ProjectSettings.save()
			return {"status": 200, "data": {"ok": true, "removed": key}}
		"list_prefix":
			var prefix := key
			var matched: Dictionary = {}
			for p in ProjectSettings.get_property_list():
				var pname := String(p.get("name", ""))
				if prefix.is_empty() or pname.begins_with(prefix):
					if ProjectSettings.has_setting(pname):
						matched[pname] = TypeCodec.json_safe(ProjectSettings.get_setting(pname))
			return {"status": 200, "data": {"ok": true, "prefix": prefix, "settings": matched}}
	return {"status": 400, "data": {"ok": false, "error": "Unknown settings action: %s" % action}}


static func project_autoload(plugin: EditorPlugin, payload: Dictionary) -> Dictionary:
	var action := String(payload.get("action", "list")).strip_edges().to_lower()
	var singleton_name := String(payload.get("name", "")).strip_edges()
	var singleton_path := String(payload.get("path", "")).strip_edges()
	match action:
		"list":
			var autoloads: Dictionary = {}
			for p in ProjectSettings.get_property_list():
				var pname := String(p.get("name", ""))
				if pname.begins_with("autoload/"):
					autoloads[pname.substr(9)] = String(ProjectSettings.get_setting(pname))
			return {"status": 200, "data": {"ok": true, "autoloads": autoloads}}
		"add":
			if singleton_name.is_empty() or singleton_path.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'name' or 'path'"}}
			plugin.add_autoload_singleton(singleton_name, singleton_path)
			return {"status": 200, "data": {"ok": true, "added": singleton_name, "path": singleton_path}}
		"remove":
			if singleton_name.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'name'"}}
			plugin.remove_autoload_singleton(singleton_name)
			return {"status": 200, "data": {"ok": true, "removed": singleton_name}}
	return {"status": 400, "data": {"ok": false, "error": "Unknown autoload action: %s" % action}}


static func project_input_map(payload: Dictionary) -> Dictionary:
	var action := String(payload.get("action", "list")).strip_edges().to_lower()
	var action_name := String(payload.get("action_name", "")).strip_edges()
	match action:
		"list":
			var include_ui := bool(payload.get("include_ui", false))
			var actions: Dictionary = {}
			for act in InputMap.get_actions():
				var act_str := String(act)
				if not include_ui and act_str.begins_with("ui_"):
					continue
				var evs: Array[String] = []
				for ev in InputMap.action_get_events(act):
					evs.append(ev.as_text())
				actions[act_str] = evs
			return {"status": 200, "data": {"ok": true, "actions": actions}}
		"add", "append":
			if action_name.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'action_name'"}}
			var deadzone := float(payload.get("deadzone", 0.5))
			var events_arr: Array = []
			if action == "append" and ProjectSettings.has_setting("input/" + action_name):
				var existing: Variant = ProjectSettings.get_setting("input/" + action_name)
				if existing is Dictionary and existing.get("events") is Array:
					events_arr = (existing["events"] as Array).duplicate()
			var keys_raw: Variant = payload.get("keys", [])
			if keys_raw is Array:
				for k in (keys_raw as Array):
					var ev := _parse_input_event(String(k))
					if ev != null:
						events_arr.append(ev)
			ProjectSettings.set_setting("input/" + action_name, {"deadzone": deadzone, "events": events_arr})
			ProjectSettings.save()
			InputMap.load_from_project_settings()
			return {"status": 200, "data": {"ok": true, "action_name": action_name, "event_count": events_arr.size()}}
		"remove":
			if action_name.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'action_name'"}}
			var setting_key := "input/" + action_name
			if ProjectSettings.has_setting(setting_key):
				ProjectSettings.set_setting(setting_key, null)
				ProjectSettings.save()
				InputMap.load_from_project_settings()
			return {"status": 200, "data": {"ok": true, "removed": action_name}}
	return {"status": 400, "data": {"ok": false, "error": "Unknown input_map action: %s" % action}}


static func _parse_input_event(raw_spec: String) -> InputEvent:
	var spec := raw_spec.strip_edges()
	var lower := spec.to_lower()
	match lower:
		"mouse_left":
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_LEFT
			return mb
		"mouse_right":
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_RIGHT
			return mb
		"mouse_middle":
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_MIDDLE
			return mb
		"mouse_wheel_up":
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_WHEEL_UP
			return mb
		"mouse_wheel_down":
			var mb := InputEventMouseButton.new()
			mb.button_index = MOUSE_BUTTON_WHEEL_DOWN
			return mb

	# Joypad buttons (e.g. joy_a, joy_b, joy_x, joy_y, joy_start, joy_lb, joy_rb, joy_dpad_up...)
	var joy_buttons := {
		"joy_a": JOY_BUTTON_A, "joy_b": JOY_BUTTON_B, "joy_x": JOY_BUTTON_X, "joy_y": JOY_BUTTON_Y,
		"joy_back": JOY_BUTTON_BACK, "joy_start": JOY_BUTTON_START,
		"joy_lb": JOY_BUTTON_LEFT_SHOULDER, "joy_rb": JOY_BUTTON_RIGHT_SHOULDER,
		"joy_lstick": JOY_BUTTON_LEFT_STICK, "joy_rstick": JOY_BUTTON_RIGHT_STICK,
		"joy_dpad_up": JOY_BUTTON_DPAD_UP, "joy_dpad_down": JOY_BUTTON_DPAD_DOWN,
		"joy_dpad_left": JOY_BUTTON_DPAD_LEFT, "joy_dpad_right": JOY_BUTTON_DPAD_RIGHT,
	}
	if joy_buttons.has(lower):
		var jb := InputEventJoypadButton.new()
		jb.button_index = int(joy_buttons[lower])
		return jb

	# Joypad axis (e.g. joy_lx_pos, joy_lx_neg, joy_ly_pos, joy_ly_neg, joy_lt, joy_rt)
	var joy_axes := {
		"joy_lx_neg": [JOY_AXIS_LEFT_X, -1.0], "joy_lx_pos": [JOY_AXIS_LEFT_X, 1.0],
		"joy_ly_neg": [JOY_AXIS_LEFT_Y, -1.0], "joy_ly_pos": [JOY_AXIS_LEFT_Y, 1.0],
		"joy_rx_neg": [JOY_AXIS_RIGHT_X, -1.0], "joy_rx_pos": [JOY_AXIS_RIGHT_X, 1.0],
		"joy_ry_neg": [JOY_AXIS_RIGHT_Y, -1.0], "joy_ry_pos": [JOY_AXIS_RIGHT_Y, 1.0],
		"joy_lt": [JOY_AXIS_TRIGGER_LEFT, 1.0], "joy_rt": [JOY_AXIS_TRIGGER_RIGHT, 1.0],
	}
	if joy_axes.has(lower):
		var jm := InputEventJoypadMotion.new()
		var pair: Array = joy_axes[lower]
		jm.axis = int(pair[0])
		jm.axis_value = float(pair[1])
		return jm

	# Keyboard with optional modifiers: "Ctrl+Shift+S", "Alt+Enter", "Space"
	var parts := spec.split("+", false)
	var ik := InputEventKey.new()
	var key_token := spec
	if parts.size() > 1:
		key_token = parts[parts.size() - 1].strip_edges()
		for i in range(parts.size() - 1):
			match parts[i].strip_edges().to_lower():
				"ctrl", "control": ik.ctrl_pressed = true
				"shift": ik.shift_pressed = true
				"alt": ik.alt_pressed = true
				"meta", "cmd", "super": ik.meta_pressed = true

	var kc := OS.find_keycode_from_string(key_token)
	if kc == KEY_NONE:
		return null
	ik.keycode = kc
	ik.physical_keycode = kc
	return ik


static func project_audio_buses(payload: Dictionary) -> Dictionary:
	var action := String(payload.get("action", "list")).strip_edges().to_lower()
	match action:
		"list":
			var buses: Array[Dictionary] = []
			for i in range(AudioServer.bus_count):
				var effects: Array[String] = []
				for e_idx in range(AudioServer.get_bus_effect_count(i)):
					var eff := AudioServer.get_bus_effect(i, e_idx)
					effects.append(eff.get_class() if eff != null else "")
				buses.append({
					"index": i,
					"name": AudioServer.get_bus_name(i),
					"volume_db": AudioServer.get_bus_volume_db(i),
					"mute": AudioServer.is_bus_mute(i),
					"solo": AudioServer.is_bus_solo(i),
					"send": String(AudioServer.get_bus_send(i)),
					"effects": effects,
				})
			return {"status": 200, "data": {"ok": true, "buses": buses}}
		"add":
			var bus_name := String(payload.get("name", "")).strip_edges()
			if bus_name.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'name'"}}
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			if payload.has("send"):
				AudioServer.set_bus_send(idx, String(payload["send"]))
			if payload.has("volume_db"):
				AudioServer.set_bus_volume_db(idx, float(payload["volume_db"]))
			return {"status": 200, "data": {"ok": true, "index": idx, "name": bus_name}}
		"set":
			var bus_name := String(payload.get("name", "")).strip_edges()
			var idx := AudioServer.get_bus_index(bus_name) if not bus_name.is_empty() else int(payload.get("index", -1))
			if idx < 0 or idx >= AudioServer.bus_count:
				return {"status": 404, "data": {"ok": false, "error": "Audio bus not found"}}
			if payload.has("volume_db"):
				AudioServer.set_bus_volume_db(idx, float(payload["volume_db"]))
			if payload.has("mute"):
				AudioServer.set_bus_mute(idx, bool(payload["mute"]))
			if payload.has("solo"):
				AudioServer.set_bus_solo(idx, bool(payload["solo"]))
			if payload.has("send"):
				AudioServer.set_bus_send(idx, String(payload["send"]))
			return {"status": 200, "data": {"ok": true, "index": idx, "name": AudioServer.get_bus_name(idx)}}
	return {"status": 400, "data": {"ok": false, "error": "Unknown audio_buses action: %s" % action}}


static func project_layers(payload: Dictionary) -> Dictionary:
	var action := String(payload.get("action", "list")).strip_edges().to_lower()
	var category := String(payload.get("category", "3d_physics")).strip_edges()
	var prefix := "layer_names/" + category + "/"
	if action == "set":
		var layer_num := int(payload.get("layer", 0))
		var layer_name := String(payload.get("name", "")).strip_edges()
		if layer_num < 1 or layer_num > 32:
			return {"status": 400, "data": {"ok": false, "error": "'layer' must be 1..32"}}
		ProjectSettings.set_setting(prefix + "layer_%d" % layer_num, layer_name)
		ProjectSettings.save()
		return {"status": 200, "data": {"ok": true, "category": category, "layer": layer_num, "name": layer_name}}

	var layers: Dictionary = {}
	for i in range(1, 33):
		var k := prefix + "layer_%d" % i
		if ProjectSettings.has_setting(k):
			var v := String(ProjectSettings.get_setting(k))
			if not v.is_empty():
				layers[str(i)] = v
	return {"status": 200, "data": {"ok": true, "category": category, "layers": layers}}


static func project_plugins(payload: Dictionary) -> Dictionary:
	var action := String(payload.get("action", "list")).strip_edges().to_lower()
	if action == "set":
		var plugin_name := String(payload.get("plugin", "")).strip_edges()
		var enabled := bool(payload.get("enabled", true))
		if plugin_name.is_empty():
			return {"status": 400, "data": {"ok": false, "error": "Missing 'plugin'"}}
		EditorInterface.set_plugin_enabled(plugin_name, enabled)
		return {"status": 200, "data": {"ok": true, "plugin": plugin_name, "enabled": EditorInterface.is_plugin_enabled(plugin_name)}}

	var found: Array[Dictionary] = []
	var da := DirAccess.open("res://addons")
	if da != null:
		da.list_dir_begin()
		var entry := da.get_next()
		while not entry.is_empty():
			if da.current_is_dir() and not entry.begins_with("."):
				var cfg_path := "res://addons/%s/plugin.cfg" % entry
				if FileAccess.file_exists(cfg_path):
					found.append({
						"id": entry,
						"cfg": cfg_path,
						"enabled": EditorInterface.is_plugin_enabled(entry),
					})
			entry = da.get_next()
		da.list_dir_end()
	return {"status": 200, "data": {"ok": true, "plugins": found}}


static func editor_play(payload: Dictionary) -> Dictionary:
	var mode := String(payload.get("mode", "main")).strip_edges().to_lower()
	match mode:
		"main":
			EditorInterface.play_main_scene()
		"current":
			EditorInterface.play_current_scene()
		"custom":
			var scene_path := String(payload.get("scene_path", "")).strip_edges()
			if scene_path.is_empty():
				return {"status": 400, "data": {"ok": false, "error": "Missing 'scene_path' for custom mode"}}
			EditorInterface.play_custom_scene(scene_path)
		"stop":
			EditorInterface.stop_playing_scene()
		_:
			return {"status": 400, "data": {"ok": false, "error": "Unknown play mode: %s" % mode}}
	return {"status": 200, "data": {"ok": true, "mode": mode}}


static func editor_screen(payload: Dictionary) -> Dictionary:
	var screen := String(payload.get("screen", "")).strip_edges()
	if not screen.is_empty():
		EditorInterface.set_main_screen_editor(screen)
	var inspect_path := String(payload.get("inspect_node", "")).strip_edges()
	if not inspect_path.is_empty():
		var root := EditorInterface.get_edited_scene_root()
		var node := SceneHandler.find_node(root, inspect_path)
		if node != null:
			EditorInterface.edit_node(node)
	return {"status": 200, "data": {"ok": true, "screen": screen}}


static func editor_rescan() -> Dictionary:
	EditorInterface.get_resource_filesystem().scan()
	return {"status": 200, "data": {"ok": true}}


static func capture_viewport_image(target: String, viewport_index: int) -> Dictionary:
	var vp: Viewport = null
	match target:
		"2d":
			vp = EditorInterface.get_editor_viewport_2d()
		"3d":
			vp = EditorInterface.get_editor_viewport_3d(viewport_index)
		_:
			var base := EditorInterface.get_base_control()
			if base != null:
				vp = base.get_viewport()
	if vp == null:
		return {"ok": false, "status": 409, "error": "Target viewport unavailable: %s" % target}
	var tex := vp.get_texture()
	if tex == null:
		return {"ok": false, "status": 500, "error": "Viewport texture is null"}
	var img := tex.get_image()
	if img == null or img.is_empty():
		return {"ok": false, "status": 500, "error": "Captured image is empty"}
	return {"ok": true, "image": img}


static func finalize_screenshot(img: Image, target: String, payload: Dictionary) -> Dictionary:
	var return_b64 := bool(payload.get("return_base64", false))
	var max_width := int(payload.get("max_width", 0))
	if max_width == 0 and return_b64:
		max_width = 1280
	if max_width > 0 and img.get_width() > max_width:
		var scale := float(max_width) / float(img.get_width())
		var new_h := maxi(1, int(round(float(img.get_height()) * scale)))
		img.resize(max_width, new_h, Image.INTERPOLATE_BILINEAR)

	var output_path := String(payload.get("output_path", "")).strip_edges()
	var global_out := ""
	var png_bytes := PackedByteArray()
	if not output_path.is_empty() or return_b64:
		png_bytes = img.save_png_to_buffer()

	if not output_path.is_empty():
		global_out = ProjectSettings.globalize_path(output_path) if (output_path.begins_with("res://") or output_path.begins_with("user://")) else output_path
		var parent_dir := global_out.get_base_dir()
		if not parent_dir.is_empty():
			DirAccess.make_dir_recursive_absolute(parent_dir)
		var f := FileAccess.open(global_out, FileAccess.WRITE)
		if f == null:
			return {"status": 500, "data": {"ok": false, "error": "Failed to save PNG to %s" % global_out}}
		f.store_buffer(png_bytes)
		f.close()

	var out: Dictionary = {
		"ok": true,
		"target": target,
		"width": img.get_width(),
		"height": img.get_height(),
	}
	if not global_out.is_empty():
		out["output_path"] = global_out
	if return_b64:
		out["mime_type"] = "image/png"
		out["base64"] = Marshalls.raw_to_base64(png_bytes)
	return {"status": 200, "data": out}


static func editor_eval(plugin: EditorPlugin, settings: RefCounted, payload: Dictionary) -> Dictionary:
	if bool(settings.read_only):
		return {"status": 403, "data": {"ok": false, "error": "Read-Only Safe Mode is enabled in Bridge settings"}}
	if not bool(settings.allow_eval):
		return {"status": 403, "data": {"ok": false, "error": "Live GDScript eval is disabled in Bridge settings. Enable 'Allow Live GDScript Eval' in the Bridge popup."}}

	var code := String(payload.get("code", "")).strip_edges()
	if code.is_empty():
		return {"status": 400, "data": {"ok": false, "error": "Missing 'code'"}}

	var wrapped := code
	if not code.contains("func run("):
		var indented_lines: Array[String] = []
		for line in code.split("\n"):
			indented_lines.append("\t" + line)
		wrapped = (
			"@tool\nextends RefCounted\n\n"
			+ "func run(editor_plugin: EditorPlugin, scene_root: Node) -> Variant:\n"
			+ "\n".join(indented_lines)
			+ "\n\treturn null\n"
		)

	var scr := GDScript.new()
	scr.source_code = wrapped
	var err := scr.reload()
	if err != OK:
		return {"status": 400, "data": {"ok": false, "error": "GDScript compile failed (err %d)" % err}}

	var runner: Variant = scr.new()
	if runner == null or not (runner is Object) or not (runner as Object).has_method("run"):
		return {"status": 500, "data": {"ok": false, "error": "Compiled script must define func run(editor_plugin, scene_root)"}}

	var scene_root := EditorInterface.get_edited_scene_root()
	var result: Variant = (runner as Object).call("run", plugin, scene_root)
	if bool(payload.get("mark_unsaved", false)):
		EditorInterface.mark_scene_as_unsaved()
	return {"status": 200, "data": {"ok": true, "result": TypeCodec.json_safe(result)}}
