@tool
extends RefCounted

## Hooks Godot Editor signals and broadcasts instant WebSocket push notifications
## to connected MCP clients (without polling), plus keeps a filterable event ring buffer.

signal event_pushed(event_record: Dictionary)

var _plugin: EditorPlugin
var _ws_server: RefCounted
var _history: Array[Dictionary] = []
var _max_history: int = 120
var _seq: int = 0
var _connected: bool = false
var _last_playing_state: bool = false
var _last_playing_scene: String = ""


func attach(plugin: EditorPlugin, ws_server: RefCounted, max_history: int = 120) -> void:
	_plugin = plugin
	_ws_server = ws_server
	_max_history = max_history
	if _connected:
		return
	_connected = true

	_plugin.scene_changed.connect(_on_scene_changed)
	_plugin.scene_closed.connect(_on_scene_closed)
	_plugin.scene_saved.connect(_on_scene_saved)
	_plugin.resource_saved.connect(_on_resource_saved)
	_plugin.main_screen_changed.connect(_on_main_screen_changed)
	_plugin.project_settings_changed.connect(_on_project_settings_changed)

	var sel := EditorInterface.get_selection()
	if sel != null:
		sel.selection_changed.connect(_on_selection_changed)

	var fs := EditorInterface.get_resource_filesystem()
	if fs != null:
		fs.filesystem_changed.connect(_on_filesystem_changed)
		fs.resources_reimported.connect(_on_resources_reimported)
		fs.script_classes_updated.connect(_on_script_classes_updated)

	var se := EditorInterface.get_script_editor()
	if se != null:
		se.editor_script_changed.connect(_on_script_changed)
		se.script_close.connect(_on_script_closed)

	_last_playing_state = EditorInterface.is_playing_scene()
	_last_playing_scene = EditorInterface.get_playing_scene()


func detach() -> void:
	if not _connected:
		return
	_connected = false

	if _plugin != null:
		_safe_disconnect(_plugin.scene_changed, _on_scene_changed)
		_safe_disconnect(_plugin.scene_closed, _on_scene_closed)
		_safe_disconnect(_plugin.scene_saved, _on_scene_saved)
		_safe_disconnect(_plugin.resource_saved, _on_resource_saved)
		_safe_disconnect(_plugin.main_screen_changed, _on_main_screen_changed)
		_safe_disconnect(_plugin.project_settings_changed, _on_project_settings_changed)

	var sel := EditorInterface.get_selection()
	if sel != null:
		_safe_disconnect(sel.selection_changed, _on_selection_changed)

	var fs := EditorInterface.get_resource_filesystem()
	if fs != null:
		_safe_disconnect(fs.filesystem_changed, _on_filesystem_changed)
		_safe_disconnect(fs.resources_reimported, _on_resources_reimported)
		_safe_disconnect(fs.script_classes_updated, _on_script_classes_updated)

	var se := EditorInterface.get_script_editor()
	if se != null:
		_safe_disconnect(se.editor_script_changed, _on_script_changed)
		_safe_disconnect(se.script_close, _on_script_closed)


func poll_play_state() -> void:
	var playing := EditorInterface.is_playing_scene()
	var playing_scene := EditorInterface.get_playing_scene() if playing else ""
	if playing != _last_playing_state or playing_scene != _last_playing_scene:
		_last_playing_state = playing
		_last_playing_scene = playing_scene
		emit_event("editor.play_state_changed", {
			"is_playing": playing,
			"playing_scene": playing_scene,
		})


func emit_event(event_name: String, data: Dictionary, level: String = "push") -> Dictionary:
	_seq += 1
	var dt := Time.get_time_dict_from_system()
	var stamp := "%02d:%02d:%02d" % [int(dt["hour"]), int(dt["minute"]), int(dt["second"])]
	var record := {
		"seq": _seq,
		"event": event_name,
		"time": stamp,
		"timestamp_ms": Time.get_ticks_msec(),
		"level": level,
		"data": data,
	}
	_history.append(record)
	while _history.size() > _max_history:
		_history.remove_at(0)

	if _ws_server != null:
		_ws_server.broadcast_notification("event." + event_name, record)

	event_pushed.emit(record)
	return record


func get_history(since_seq: int = 0, event_filter: String = "", limit: int = 50) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in _history:
		if int(item.get("seq", 0)) <= since_seq:
			continue
		if not event_filter.is_empty() and not String(item.get("event", "")).contains(event_filter):
			continue
		out.append(item)
	if out.size() > limit:
		return out.slice(out.size() - limit)
	return out


func get_latest_seq() -> int:
	return _seq


func _safe_disconnect(sig: Signal, cb: Callable) -> void:
	if sig.is_connected(cb):
		sig.disconnect(cb)


func _selected_paths() -> Array[String]:
	var root := EditorInterface.get_edited_scene_root()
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


func _on_scene_changed(scene_root: Node) -> void:
	var open_scenes: Array[String] = []
	for s in EditorInterface.get_open_scenes():
		open_scenes.append(String(s))
	emit_event("editor.scene_changed", {
		"scene_path": scene_root.scene_file_path if scene_root != null else "",
		"root_name": String(scene_root.name) if scene_root != null else "",
		"root_type": scene_root.get_class() if scene_root != null else "",
		"open_scenes": open_scenes,
		"selected_nodes": _selected_paths(),
	})


func _on_scene_closed(filepath: String) -> void:
	emit_event("editor.scene_closed", {"path": filepath})


func _on_scene_saved(filepath: String) -> void:
	emit_event("editor.scene_saved", {"path": filepath})


func _on_resource_saved(resource: Resource) -> void:
	emit_event("editor.resource_saved", {
		"path": resource.resource_path if resource != null else "",
		"type": resource.get_class() if resource != null else "",
	})


func _on_main_screen_changed(screen_name: String) -> void:
	emit_event("editor.main_screen_changed", {"screen": screen_name})


func _on_project_settings_changed() -> void:
	emit_event("editor.project_settings_changed", {})


func _on_selection_changed() -> void:
	var root := EditorInterface.get_edited_scene_root()
	var items: Array[Dictionary] = []
	var sel := EditorInterface.get_selection()
	if root != null and sel != null:
		for n in sel.get_selected_nodes():
			if n is Node and (n == root or root.is_ancestor_of(n)):
				items.append({
					"path": "." if n == root else String(root.get_path_to(n)),
					"name": String(n.name),
					"type": n.get_class(),
				})
	emit_event("editor.selection_changed", {
		"scene_path": root.scene_file_path if root != null else "",
		"selected_nodes": _selected_paths(),
		"nodes": items,
	})


func _on_filesystem_changed() -> void:
	emit_event("editor.filesystem_changed", {})


func _on_resources_reimported(resources: PackedStringArray) -> void:
	var arr: Array[String] = []
	for r in resources:
		arr.append(r)
	emit_event("editor.resources_reimported", {"resources": arr})


func _on_script_classes_updated() -> void:
	emit_event("editor.script_classes_updated", {})


func _on_script_changed(script: Script) -> void:
	emit_event("editor.script_changed", {
		"path": script.resource_path if script != null else "",
	})


func _on_script_closed(script: Script) -> void:
	emit_event("editor.script_closed", {
		"path": script.resource_path if script != null else "",
	})
