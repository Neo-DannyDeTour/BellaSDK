@tool
extends EditorPlugin

## Godot Antigravity MCP v3.2.1
## Real-time bidirectional WebSocket JSON-RPC 2.0 + Push Events + High-Speed Runtime Playtest Bridge
## + Direct Android ADB Integration + Directory Hub + GDScript Custom Tool Extension API.

const BRIDGE_VERSION := "3.2.1"
const BRAND_NAME := "Godot Antigravity MCP"
const RUNTIME_AUTOLOAD_NAME := "GodotAntigravityRuntime"
const LEGACY_RUNTIME_AUTOLOAD_NAME := "GodotLiveMCPRuntime"
const HEARTBEAT_TTL_MS := 14000
const MAX_UI_LOG := 80

const I18nScript = preload("core/i18n.gd")
const SettingsScript = preload("core/settings.gd")
const AntigravitySetup = preload("core/antigravity_setup.gd")
const TypeCodec = preload("core/type_codec.gd")
const WsServerScript = preload("core/ws_server.gd")
const HttpServerScript = preload("core/http_server.gd")
const EventBusScript = preload("core/event_bus.gd")
const DebuggerBridgeScript = preload("core/debugger_bridge.gd")
const SceneHandler = preload("handlers/scene_handler.gd")
const NodeHandlerScript = preload("handlers/node_handler.gd")
const ScriptHandler = preload("handlers/script_handler.gd")
const ResourceHandler = preload("handlers/resource_handler.gd")
const TileMapHandler = preload("handlers/tilemap_handler.gd")
const AnimationHandler = preload("handlers/animation_handler.gd")
const ProjectHandler = preload("handlers/project_handler.gd")
const AndroidHandler = preload("handlers/android_handler.gd")
const StatusBadgeScript = preload("status_badge.gd")

const WRITE_METHODS := [
	"scene.create", "scene.save", "scene.close",
	"node.add", "node.instantiate", "node.update", "node.delete", "node.duplicate", "node.reorder",
	"signal.connect", "signal.disconnect", "batch.execute",
	"script.save_all", "resource.create", "resource.update", "resource.reimport",
	"tilemap.action", "gridmap.action", "animation.action",
	"project.settings", "project.autoload", "project.input_map", "project.audio_buses", "project.layers", "project.plugins",
	"editor.eval", "runtime.set_property", "runtime.call_method", "runtime.input", "runtime.eval",
]

static var _instance: EditorPlugin = null

var _i18n: RefCounted
var _settings: RefCounted
var _ws_server: RefCounted
var _http_server: RefCounted
var _event_bus: RefCounted
var _debugger_bridge: EditorDebuggerPlugin
var _node_handler: RefCounted
var _badge: Control = null

var _http_clients: Dictionary = {} # key -> info dict for legacy HTTP heartbeat clients
var _custom_tools: Dictionary = {} # tool_name -> { description, input_schema, handler: Callable }
var _total_requests: int = 0
var _error_count: int = 0
var _last_command: String = "-"
var _last_error: String = ""
var _ui_log: Array[Dictionary] = []
var _last_badge_sync_ms: int = 0
var _antigravity_info: Dictionary = {}
var _android_info: Dictionary = {}
var _directories_cache: Array[Dictionary] = []


## --- Public GDScript Extension API ---
## Any plugin or @tool script can register project-specific MCP tools at runtime!

static func get_bridge() -> EditorPlugin:
	return _instance


func register_custom_tool(tool_name: String, description: String, input_schema: Dictionary, handler: Callable) -> void:
	var clean_name := tool_name.strip_edges()
	if clean_name.is_empty() or not handler.is_valid():
		return
	_custom_tools[clean_name] = {
		"name": clean_name,
		"description": description,
		"input_schema": input_schema,
		"handler": handler,
	}
	if _event_bus != null:
		_event_bus.emit_event("bridge.custom_tools_changed", {"tools": list_custom_tools()})


func unregister_custom_tool(tool_name: String) -> void:
	if _custom_tools.erase(tool_name.strip_edges()) and _event_bus != null:
		_event_bus.emit_event("bridge.custom_tools_changed", {"tools": list_custom_tools()})


func list_custom_tools() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in _custom_tools.keys():
		var t: Dictionary = _custom_tools[k]
		out.append({
			"name": t["name"],
			"description": t["description"],
			"input_schema": t["input_schema"],
		})
	return out


func push_custom_event(event_name: String, data: Dictionary) -> void:
	if _event_bus != null:
		_event_bus.emit_event("custom." + event_name, data)


## --- EditorPlugin Lifecycle ---

func _enter_tree() -> void:
	_instance = self
	_i18n = I18nScript.new()
	_settings = SettingsScript.new()
	_settings.load_settings()
	_i18n.set_language(String(_settings.language))

	_node_handler = NodeHandlerScript.new()
	_ws_server = WsServerScript.new()
	_ws_server.rpc_request_received.connect(_on_ws_rpc_request)
	_ws_server.client_connected.connect(_on_ws_client_connected)
	_ws_server.client_disconnected.connect(_on_ws_client_disconnected)
	_ws_server.auth_rejected.connect(_on_security_rejected)

	_http_server = HttpServerScript.new()
	_http_server.http_request_received.connect(_on_http_request)
	_http_server.security_rejected.connect(_on_security_rejected)

	_event_bus = EventBusScript.new()
	_event_bus.event_pushed.connect(_on_event_pushed)
	_event_bus.attach(self, _ws_server, int(_settings.max_event_history))

	_debugger_bridge = DebuggerBridgeScript.new()
	_debugger_bridge.runtime_event_received.connect(_on_runtime_event)
	_debugger_bridge.session_state_changed.connect(_on_runtime_session_changed)
	add_debugger_plugin(_debugger_bridge)

	_sync_runtime_autoload()

	_antigravity_info = AntigravitySetup.detect_antigravity_install()
	_android_info = AndroidHandler.get_android_editor_info().get("data", {})
	_directories_cache = AntigravitySetup.get_mcp_directories(_get_addon_dir(), _android_info)

	_badge = StatusBadgeScript.new()
	_badge.configure(_i18n, BRAND_NAME, BRIDGE_VERSION, _get_addon_dir())
	_badge.restart_requested.connect(_on_restart_requested)
	_badge.clear_errors_requested.connect(_on_clear_errors_requested)
	_badge.clear_log_requested.connect(_on_clear_log_requested)
	_badge.rescan_requested.connect(_on_rescan_requested)
	_badge.push_context_requested.connect(_on_push_context_requested)
	_badge.settings_changed.connect(_on_settings_changed)
	_badge.regenerate_token_requested.connect(_on_regenerate_token)
	_badge.clear_token_requested.connect(_on_clear_token)
	_badge.setup_antigravity_requested.connect(_on_setup_antigravity_requested)
	_badge.launch_antigravity_requested.connect(_on_launch_antigravity_requested)
	_badge.open_directory_requested.connect(_on_open_directory_requested)
	add_control_to_container(CONTAINER_TOOLBAR, _badge)

	_start_servers()
	_sync_badge()


func _exit_tree() -> void:
	if _instance == self:
		_instance = null

	if _badge != null:
		remove_control_from_container(CONTAINER_TOOLBAR, _badge)
		_badge.queue_free()
		_badge = null

	if _event_bus != null:
		_event_bus.detach()
		_event_bus = null

	if _debugger_bridge != null:
		remove_debugger_plugin(_debugger_bridge)
		_debugger_bridge = null

	if _ws_server != null:
		_ws_server.stop()
	if _http_server != null:
		_http_server.stop()

	_http_clients.clear()
	_custom_tools.clear()


func _get_addon_dir() -> String:
	var scr: Resource = get_script()
	if scr != null:
		return scr.resource_path.get_base_dir()
	return "res://addons/godot_antigravity_mcp"


func _sync_runtime_autoload() -> void:
	# Clean up legacy v3.0/v3.1 autoload entry cleanly if migrating
	var legacy_key := "autoload/" + LEGACY_RUNTIME_AUTOLOAD_NAME
	if ProjectSettings.has_setting(legacy_key):
		remove_autoload_singleton(LEGACY_RUNTIME_AUTOLOAD_NAME)

	var runtime_script_path := _get_addon_dir().path_join("runtime/runtime_bridge.gd")
	var setting_key := "autoload/" + RUNTIME_AUTOLOAD_NAME
	if bool(_settings.runtime_bridge_enabled):
		if FileAccess.file_exists(runtime_script_path):
			var expected := "*" + runtime_script_path
			if not ProjectSettings.has_setting(setting_key) or String(ProjectSettings.get_setting(setting_key)) != expected:
				add_autoload_singleton(RUNTIME_AUTOLOAD_NAME, runtime_script_path)
	else:
		if ProjectSettings.has_setting(setting_key):
			remove_autoload_singleton(RUNTIME_AUTOLOAD_NAME)


func _start_servers() -> void:
	var host := String(_settings.DEFAULT_HOST)
	var tok := String(_settings.auth_token).strip_edges()
	if tok.is_empty():
		tok = String(_settings.generate_token())

	var ws_err := int(_ws_server.start(int(_settings.ws_port), host, tok))
	if ws_err != OK:
		_push_ui_log("error", _i18n.t("ev_ws_failed", [int(_settings.ws_port), ws_err]))
		push_warning("%s: WebSocket bind failed on %s:%d (err %d)" % [BRAND_NAME, host, int(_settings.ws_port), ws_err])
	else:
		_push_ui_log("ok", _i18n.t("ev_ws_started", [host, int(_settings.ws_port)]))
		print("%s listening on ws://%s:%d" % [BRAND_NAME, host, int(_settings.ws_port)])

	if bool(_settings.http_enabled):
		var http_err := int(_http_server.start(int(_settings.http_port), host, tok))
		if http_err != OK:
			_push_ui_log("warn", _i18n.t("ev_http_failed", [int(_settings.http_port), http_err]))
		else:
			_push_ui_log("info", _i18n.t("ev_http_started", [host, int(_settings.http_port)]))
	else:
		_http_server.stop()


func _process(_delta: float) -> void:
	if _ws_server != null:
		_ws_server.poll()
	if _http_server != null:
		_http_server.poll()
	if _event_bus != null:
		_event_bus.poll_play_state()
	if _debugger_bridge != null:
		_debugger_bridge.poll_timeouts()

	var now_ms := Time.get_ticks_msec()
	if _prune_http_clients(now_ms) or now_ms - _last_badge_sync_ms >= 500:
		_last_badge_sync_ms = now_ms
		_sync_badge()


## --- UI & Event Callbacks ---

func _on_restart_requested() -> void:
	_start_servers()
	_sync_badge()


func _on_clear_errors_requested() -> void:
	_error_count = 0
	_last_error = ""
	_push_ui_log("info", _i18n.t("ev_errors_cleared"))
	_sync_badge()


func _on_clear_log_requested() -> void:
	_ui_log.clear()
	_sync_badge()


func _on_open_directory_requested(dir_label: String, dir_path: String, create_if_missing: bool) -> void:
	var res := AntigravitySetup.open_directory(dir_path, create_if_missing)
	if bool(res.get("ok", false)):
		_directories_cache = AntigravitySetup.get_mcp_directories(_get_addon_dir(), _android_info)
		_push_ui_log("info", "Opened folder [%s] -> %s" % [dir_label, String(res.get("opened_path", dir_path))])
		if _badge != null:
			_badge.show_toast(_i18n.t("toast_dir_opened", [dir_label]), false)
	else:
		var err_msg := String(res.get("error", "Unknown error"))
		_push_ui_log("error", "Open folder failed [%s]: %s" % [dir_label, err_msg])
		if _badge != null:
			_badge.show_toast(_i18n.t("toast_dir_err", [err_msg]), true)
	_sync_badge()


func _on_rescan_requested() -> void:
	EditorInterface.get_resource_filesystem().scan()
	_push_ui_log("info", _i18n.t("ev_rescan"))
	_sync_badge()


func _on_push_context_requested(note: String) -> void:
	var root := EditorInterface.get_edited_scene_root()
	var snapshot := {
		"note": note,
		"health": _build_health_data(),
		"selected_nodes": SceneHandler.get_selected_node_paths(root),
		"open_scripts": ScriptHandler.script_list_open().get("data", {}),
	}
	_event_bus.emit_event("user.context_push", snapshot)
	_push_ui_log("push", _i18n.t("ev_context_pushed") + ((": " + note) if not note.is_empty() else ""))
	if _badge != null:
		_badge.trigger_activity_pulse("push")
	_sync_badge()


func _on_settings_changed(patch: Dictionary) -> void:
	var need_restart := false
	if patch.has("allow_eval"):
		_settings.allow_eval = bool(patch["allow_eval"])
	if patch.has("read_only"):
		_settings.read_only = bool(patch["read_only"])
	if patch.has("http_enabled"):
		_settings.http_enabled = bool(patch["http_enabled"])
		need_restart = true
	if patch.has("ws_port"):
		var p := int(patch["ws_port"])
		if p != int(_settings.ws_port):
			_settings.ws_port = p
			need_restart = true
	if patch.has("http_port"):
		var hp := int(patch["http_port"])
		if hp != int(_settings.http_port):
			_settings.http_port = hp
			need_restart = true
	if patch.has("language"):
		_settings.language = String(patch["language"])
		_i18n.set_language(String(_settings.language))
	if patch.has("runtime_bridge_enabled"):
		_settings.runtime_bridge_enabled = bool(patch["runtime_bridge_enabled"])
		_sync_runtime_autoload()

	_settings.save_settings()
	if need_restart:
		_start_servers()
	_sync_badge()


func _on_regenerate_token() -> void:
	var tok := String(_settings.generate_token())
	_ws_server.set_required_token(tok)
	_http_server.set_required_token(tok)
	_push_ui_log("warn", "Auth token regenerated (update MCP client config)")
	_sync_badge()


func _on_clear_token() -> void:
	var tok := String(_settings.generate_token())
	_ws_server.set_required_token(tok)
	_http_server.set_required_token(tok)
	_push_ui_log("warn", "Auth token is mandatory and cannot be disabled; generated a new token")
	_sync_badge()


func _on_setup_antigravity_requested() -> void:
	var res := AntigravitySetup.install_antigravity_plugin(_get_addon_dir(), _settings.to_dict())
	_antigravity_info = AntigravitySetup.detect_antigravity_install()
	_directories_cache = AntigravitySetup.get_mcp_directories(_get_addon_dir(), _android_info)
	if bool(res.get("ok", false)):
		if bool(res.get("already_configured", false)):
			var src := String(res.get("source", "plugin"))
			_push_ui_log("info", _i18n.t("toast_already_configured", [src]))
			if _badge != null:
				_badge.show_toast(_i18n.t("toast_already_configured", [src]), false)
		else:
			_push_ui_log("ok", "Installed Antigravity plugin -> %s" % String(res.get("plugin_dir", "")))
			if _badge != null:
				_badge.show_toast(_i18n.t("toast_installed"), false)
	else:
		var err_msg := String(res.get("error", "Unknown error"))
		_push_ui_log("error", "Antigravity setup failed: %s" % err_msg)
		if _badge != null:
			_badge.show_toast(_i18n.t("toast_install_fail", [err_msg]), true)
	_sync_badge()


func _on_launch_antigravity_requested() -> void:
	var res := AntigravitySetup.launch_antigravity("res://")
	if bool(res.get("ok", false)):
		_push_ui_log("ok", "Launched Antigravity (PID %d)" % int(res.get("pid", 0)))
		if _badge != null:
			_badge.show_toast(_i18n.t("toast_launched"), false)
	else:
		var err_msg := String(res.get("error", "Unknown error"))
		_push_ui_log("error", "Launch Antigravity failed: %s" % err_msg)
		if _badge != null:
			_badge.show_toast(_i18n.t("toast_launch_fail", [err_msg]), true)
	_sync_badge()


func _on_ws_client_connected(client_id: int, info: Dictionary) -> void:
	_push_ui_log("ok", _i18n.t("ev_client_joined", ["WS", String(info.get("client", "mcp")), String(info.get("pid", "?"))]))
	# Immediately push initial Editor state snapshot to the newly connected client!
	_ws_server.broadcast_notification("event.bridge.welcome", {
		"client_id": client_id,
		"bridge_version": BRIDGE_VERSION,
		"health": _build_health_data(),
		"custom_tools": list_custom_tools(),
	})
	if _badge != null:
		_badge.trigger_activity_pulse("rpc")
	_sync_badge()


func _on_ws_client_disconnected(_client_id: int, info: Dictionary) -> void:
	_push_ui_log("warn", _i18n.t("ev_client_left", [String(info.get("client", "mcp")), String(info.get("pid", "?"))]))
	_sync_badge()


func _on_security_rejected(reason: String) -> void:
	_error_count += 1
	_last_error = reason
	_push_ui_log("error", reason)
	if _badge != null:
		_badge.trigger_activity_pulse("error")
	_sync_badge()


func _on_event_pushed(record: Dictionary) -> void:
	var ev_name := String(record.get("event", ""))
	if ev_name == "editor.filesystem_changed":
		return # avoid spamming UI log on noisy filesystem ticks
	_push_ui_log("push", "PUSH %s" % ev_name)
	if _badge != null:
		_badge.trigger_activity_pulse("push")


func _on_runtime_event(event_name: String, payload: Dictionary) -> void:
	if _event_bus != null:
		_event_bus.emit_event(event_name, payload)


func _on_runtime_session_changed(_active: bool, _count: int) -> void:
	_sync_badge()


func _push_ui_log(level: String, message: String) -> void:
	var dt := Time.get_time_dict_from_system()
	var stamp := "%02d:%02d:%02d" % [int(dt["hour"]), int(dt["minute"]), int(dt["second"])]
	_ui_log.append({"time": stamp, "level": level, "message": message})
	while _ui_log.size() > MAX_UI_LOG:
		_ui_log.remove_at(0)


func _touch_http_client(client_name: String, pid_str: String, version_str: String) -> void:
	if client_name.is_empty() and pid_str.is_empty():
		return
	var key := "%s:%s" % [client_name if not client_name.is_empty() else "mcp", pid_str if not pid_str.is_empty() else "0"]
	var is_new := not _http_clients.has(key)
	_http_clients[key] = {
		"transport": "http",
		"client": client_name if not client_name.is_empty() else "mcp-http",
		"pid": pid_str if not pid_str.is_empty() else "?",
		"version": version_str,
		"last_seen_ms": Time.get_ticks_msec(),
		"rtt_ms": 0.0,
	}
	if is_new:
		_push_ui_log("ok", _i18n.t("ev_client_joined", ["HTTP", String(_http_clients[key]["client"]), String(_http_clients[key]["pid"])]))


func _prune_http_clients(now_ms: int) -> bool:
	var removed := false
	for key in _http_clients.keys():
		var info: Dictionary = _http_clients[key]
		if now_ms - int(info.get("last_seen_ms", 0)) > HEARTBEAT_TTL_MS:
			_http_clients.erase(key)
			removed = true
	return removed


func _get_all_clients() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _ws_server != null:
		out.append_array(_ws_server.get_active_clients())
	var now_ms := Time.get_ticks_msec()
	for key in _http_clients.keys():
		var info: Dictionary = _http_clients[key]
		var copy := info.duplicate()
		copy["age_sec"] = maxi(0, int((now_ms - int(info.get("last_seen_ms", now_ms))) / 1000))
		out.append(copy)
	return out


func _sync_badge() -> void:
	if _badge == null:
		return
	var clients := _get_all_clients()
	_badge.update_state({
		"ws_listening": _ws_server.is_listening() if _ws_server != null else false,
		"http_listening": _http_server.is_listening() if _http_server != null else false,
		"listen_error": _ws_server.get_listen_error() if _ws_server != null else "",
		"ws_port": int(_settings.ws_port),
		"http_port": int(_settings.http_port),
		"active_count": clients.size(),
		"clients": clients,
		"total_requests": _total_requests,
		"pushed_count": _ws_server.get_pushed_count() if _ws_server != null else 0,
		"last_rtt_ms": _ws_server.get_last_rtt_ms() if _ws_server != null else 0.0,
		"error_count": _error_count,
		"last_command": _last_command,
		"last_error": _last_error,
		"runtime_active": _debugger_bridge.has_active_session() if _debugger_bridge != null else false,
		"antigravity": _antigravity_info,
		"android": _android_info,
		"directories": _directories_cache,
		"events": _ui_log,
		"settings": _settings.to_dict(),
	})


## --- Unified RPC Dispatcher (WebSocket JSON-RPC 2.0 + Legacy HTTP Fallback) ---

func _on_ws_rpc_request(client_id: int, req_id: Variant, method: String, params: Dictionary) -> void:
	_dispatch_rpc(method, params, func(status_code: int, data: Dictionary) -> void:
		var is_err := status_code >= 400 or not bool(data.get("ok", true))
		_record_rpc_metrics("WS " + method, status_code, data, method in ["bridge.hello", "bridge.health"])
		if req_id != null:
			_ws_server.send_response(client_id, req_id, data, is_err, -32000 - (status_code % 100))
	)


func _on_http_request(req_id: int, http_method: String, http_path: String, headers: Dictionary, body_text: String) -> void:
	var h_client := String(headers.get("x-mcp-client", ""))
	var h_pid := String(headers.get("x-mcp-pid", ""))
	if not h_client.is_empty() or not h_pid.is_empty():
		_touch_http_client(h_client, h_pid, "")

	var payload: Dictionary = {}
	if not body_text.strip_edges().is_empty():
		var parsed: Variant = JSON.parse_string(body_text)
		if typeof(parsed) != TYPE_DICTIONARY:
			_http_server.send_response(req_id, 400, {"ok": false, "error": "Invalid JSON body"})
			return
		payload = parsed

	if http_method == "POST" and http_path == "/heartbeat":
		var cname := String(payload.get("client", "mcp-http")).strip_edges()
		var pid_v: Variant = payload.get("pid", "0")
		var pid_s := str(int(pid_v)) if (pid_v is int or pid_v is float) else str(pid_v).strip_edges()
		_touch_http_client(cname, pid_s, String(payload.get("version", "")).strip_edges())
		_sync_badge()
		_http_server.send_response(req_id, 200, {
			"ok": true,
			"bridge_version": BRIDGE_VERSION,
			"ws_port": int(_settings.ws_port),
			"active_mcp_clients": _get_all_clients().size(),
		})
		return

	var rpc_method := _map_http_to_rpc(http_method, http_path)
	if rpc_method.is_empty():
		_http_server.send_response(req_id, 404, {"ok": false, "error": "Unknown route: %s %s" % [http_method, http_path]})
		return

	_dispatch_rpc(rpc_method, payload, func(status_code: int, data: Dictionary) -> void:
		_record_rpc_metrics("%s %s" % [http_method, http_path], status_code, data, http_path == "/health")
		_http_server.send_response(req_id, status_code, data)
	)


func _map_http_to_rpc(http_method: String, http_path: String) -> String:
	match [http_method, http_path]:
		["GET", "/health"]: return "bridge.health"
		["GET", "/events"]: return "events.list"
		["POST", "/events"]: return "events.list"
		["GET", "/scene/tree"]: return "scene.tree"
		["POST", "/scene/tree"]: return "scene.tree"
		["GET", "/editor/selection"]: return "scene.selection.get"
		["POST", "/editor/selection"]: return "scene.selection.set"
		["POST", "/scene/open"]: return "scene.open"
		["POST", "/scene/create"]: return "scene.create"
		["POST", "/scene/save"]: return "scene.save"
		["POST", "/scene/close"]: return "scene.close"
		["POST", "/scene/reload"]: return "scene.reload"
		["POST", "/node/add"]: return "node.add"
		["POST", "/node/instantiate"]: return "node.instantiate"
		["POST", "/node/update"]: return "node.update"
		["POST", "/node/delete"]: return "node.delete"
		["POST", "/node/duplicate"]: return "node.duplicate"
		["POST", "/node/reorder"]: return "node.reorder"
		["POST", "/node/find"]: return "node.find"
		["POST", "/node/inspect"]: return "node.inspect"
		["POST", "/batch"]: return "batch.execute"
		["POST", "/classdb/inspect"]: return "classdb.inspect"
		["POST", "/signal/connect"]: return "signal.connect"
		["POST", "/signal/disconnect"]: return "signal.disconnect"
		["POST", "/script/open"]: return "script.open"
		["GET", "/script/list"]: return "script.list_open"
		["POST", "/script/save_all"]: return "script.save_all"
		["POST", "/script/reload"]: return "script.reload_open"
		["POST", "/script/breakpoints"]: return "script.breakpoints"
		["POST", "/resource/inspect"]: return "resource.inspect"
		["POST", "/resource/create"]: return "resource.create"
		["POST", "/resource/update"]: return "resource.update"
		["POST", "/resource/reimport"]: return "resource.reimport"
		["POST", "/resource/uid"]: return "resource.uid"
		["POST", "/shader/uniforms"]: return "shader.uniforms"
		["POST", "/tilemap"]: return "tilemap.action"
		["POST", "/gridmap"]: return "gridmap.action"
		["POST", "/animation"]: return "animation.action"
		["POST", "/project/settings"]: return "project.settings"
		["POST", "/project/autoload"]: return "project.autoload"
		["POST", "/project/input_map"]: return "project.input_map"
		["POST", "/project/audio_buses"]: return "project.audio_buses"
		["POST", "/project/layers"]: return "project.layers"
		["POST", "/project/plugins"]: return "project.plugins"
		["POST", "/editor/play"]: return "editor.play"
		["POST", "/editor/screen"]: return "editor.screen"
		["POST", "/filesystem/rescan"]: return "editor.rescan"
		["POST", "/editor/screenshot"]: return "editor.screenshot"
		["POST", "/editor/eval"]: return "editor.eval"
		["GET", "/editor/directories"]: return "editor.directories"
		["POST", "/editor/open_dir"]: return "editor.open_dir"
		["GET", "/android/info"]: return "android.editor_info"
		["POST", "/runtime"]: return "runtime.command"
		["POST", "/custom/call"]: return "custom.call"
	return ""


func _record_rpc_metrics(cmd_label: String, status_code: int, data: Dictionary, silent_ok: bool) -> void:
	_total_requests += 1
	_last_command = cmd_label
	var is_err := status_code >= 400 or not bool(data.get("ok", true))
	if is_err:
		_error_count += 1
		_last_error = String(data.get("error", "Error %d" % status_code))
		_push_ui_log("error", "%s -> %s" % [cmd_label, _last_error])
		if _badge != null:
			_badge.trigger_activity_pulse("error")
	elif not silent_ok:
		_push_ui_log("ok", cmd_label)
		if _badge != null:
			_badge.trigger_activity_pulse("rpc")
	_sync_badge()


func _is_blocked_by_readonly(method: String, params: Dictionary) -> bool:
	if not bool(_settings.read_only):
		return false
	if method in WRITE_METHODS:
		# Allow read actions on multi-action endpoints
		var act := String(params.get("action", "")).to_lower()
		if method in ["tilemap.action", "gridmap.action", "animation.action", "project.settings", "project.autoload", "project.input_map", "project.audio_buses", "project.layers", "project.plugins"]:
			if act in ["info", "list", "get", "get_cells", "inspect", "list_prefix"]:
				return false
		return true
	if method == "shader.uniforms" and String(params.get("action", "get")).to_lower() == "set":
		return true
	return false


func _build_health_data() -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	var scene_path := root.scene_file_path if root != null else ""
	var open_scenes: Array[String] = []
	for s in EditorInterface.get_open_scenes():
		open_scenes.append(String(s))
	return {
		"ok": true,
		"bridge_version": BRIDGE_VERSION,
		"transport": "websocket",
		"ws_port": int(_settings.ws_port),
		"http_port": int(_settings.http_port),
		"http_enabled": bool(_settings.http_enabled),
		"read_only": bool(_settings.read_only),
		"allow_eval": bool(_settings.allow_eval),
		"active_mcp_clients": _get_all_clients().size(),
		"runtime_active": _debugger_bridge.has_active_session() if _debugger_bridge != null else false,
		"error_count": _error_count,
		"pushed_events": _ws_server.get_pushed_count() if _ws_server != null else 0,
		"latest_event_seq": _event_bus.get_latest_seq() if _event_bus != null else 0,
		"godot_version": Engine.get_version_info().get("string", ""),
		"project_name": String(ProjectSettings.get_setting("application/config/name", "")),
		"project_path": ProjectSettings.globalize_path("res://"),
		"current_scene": scene_path,
		"open_scenes": open_scenes,
		"selected_nodes": SceneHandler.get_selected_node_paths(root),
		"is_playing": EditorInterface.is_playing_scene(),
		"playing_scene": EditorInterface.get_playing_scene() if EditorInterface.is_playing_scene() else "",
		"custom_tools": list_custom_tools(),
	}


func _dispatch_rpc(method: String, params: Dictionary, reply: Callable) -> void:
	if _is_blocked_by_readonly(method, params):
		reply.call(403, {"ok": false, "error": "Blocked by Read-Only Safe Mode (toggle off in Bridge popup to allow edits)"})
		return

	# Async methods first
	if method == "editor.screenshot":
		_handle_screenshot_async(params, reply)
		return

	if method == "runtime.logs":
		var limit := clampi(int(params.get("limit", 100)), 1, 250)
		reply.call(200, {"ok": true, "logs": _debugger_bridge.get_runtime_logs(limit)})
		return

	if method.begins_with("runtime."):
		var sub_cmd := String(params.get("cmd", method.substr(8))) if method == "runtime.command" else method.substr(8)
		var sub_params: Dictionary = params.get("params", params) if params.get("params") is Dictionary else params
		if sub_cmd == "eval" and not bool(_settings.allow_eval):
			reply.call(403, {"ok": false, "error": "Live GDScript eval is disabled in Bridge settings"})
			return
		_debugger_bridge.send_runtime_command(sub_cmd, sub_params, func(res: Dictionary) -> void:
			var ok := bool(res.get("ok", false))
			reply.call(200 if ok else 409, res)
		)
		return

	# Synchronous methods
	var res: Dictionary
	match method:
		"bridge.hello", "bridge.health":
			res = {"status": 200, "data": _build_health_data()}
		"events.list":
			var since_seq := int(params.get("since_seq", 0))
			var ev_filter := String(params.get("filter", "")).strip_edges()
			var limit := clampi(int(params.get("limit", 50)), 1, 200)
			res = {
				"status": 200,
				"data": {
					"ok": true,
					"latest_seq": _event_bus.get_latest_seq(),
					"events": _event_bus.get_history(since_seq, ev_filter, limit),
				},
			}
		"scene.tree":
			res = SceneHandler.scene_tree(params)
		"scene.selection.get":
			res = SceneHandler.get_selection()
		"scene.selection.set":
			res = SceneHandler.set_selection(params)
		"scene.open":
			res = SceneHandler.scene_open(params)
		"scene.create":
			res = SceneHandler.scene_create(params)
		"scene.save":
			res = SceneHandler.scene_save(params)
		"scene.close":
			res = SceneHandler.scene_close()
		"scene.reload":
			res = SceneHandler.scene_reload(params)
		"node.add":
			res = _node_handler.node_add(self, params)
		"node.instantiate":
			res = _node_handler.node_instantiate(self, params)
		"node.update":
			res = _node_handler.node_update(self, params)
		"node.delete":
			res = _node_handler.node_delete(self, params)
		"node.duplicate":
			res = _node_handler.node_duplicate(self, params)
		"node.reorder":
			res = _node_handler.node_reorder(self, params)
		"node.find":
			res = _node_handler.node_find(params)
		"node.inspect":
			res = _node_handler.node_inspect(params)
		"signal.connect":
			res = _node_handler.signal_connect(self, params)
		"signal.disconnect":
			res = _node_handler.signal_disconnect(self, params)
		"batch.execute":
			res = _node_handler.batch_execute(self, params)
		"script.open":
			res = ScriptHandler.script_open(params)
		"script.list_open":
			res = ScriptHandler.script_list_open()
		"script.save_all":
			res = ScriptHandler.script_save_all()
		"script.reload_open":
			res = ScriptHandler.script_reload_open()
		"script.breakpoints":
			res = ScriptHandler.script_breakpoints(params, _debugger_bridge)
		"classdb.inspect":
			res = ScriptHandler.classdb_inspect(params)
		"resource.inspect":
			res = ResourceHandler.resource_inspect(params)
		"resource.create":
			res = ResourceHandler.resource_create(params)
		"resource.update":
			res = ResourceHandler.resource_update(params)
		"resource.reimport":
			res = ResourceHandler.resource_reimport(params)
		"resource.uid":
			res = ResourceHandler.resource_uid(params)
		"shader.uniforms":
			res = ResourceHandler.shader_uniforms(params)
		"tilemap.action":
			res = TileMapHandler.handle_tilemap(self, params)
		"gridmap.action":
			res = TileMapHandler.handle_gridmap(self, params)
		"animation.action":
			res = AnimationHandler.handle_animation(params)
		"project.settings":
			res = ProjectHandler.project_settings(params)
		"project.autoload":
			res = ProjectHandler.project_autoload(self, params)
		"project.input_map":
			res = ProjectHandler.project_input_map(params)
		"project.audio_buses":
			res = ProjectHandler.project_audio_buses(params)
		"project.layers":
			res = ProjectHandler.project_layers(params)
		"project.plugins":
			res = ProjectHandler.project_plugins(params)
		"editor.play":
			res = ProjectHandler.editor_play(params)
		"editor.screen":
			res = ProjectHandler.editor_screen(params)
		"editor.rescan":
			res = ProjectHandler.editor_rescan()
		"editor.eval":
			res = ProjectHandler.editor_eval(self, _settings, params)
		"editor.directories":
			res = {"status": 200, "data": {"ok": true, "directories": AntigravitySetup.get_mcp_directories(_get_addon_dir(), _android_info)}}
		"editor.open_dir":
			var target_p := String(params.get("path", "")).strip_edges()
			var open_r := AntigravitySetup.open_directory(target_p, bool(params.get("create_if_missing", false)))
			res = {"status": 200 if bool(open_r.get("ok", false)) else 400, "data": open_r}
		"android.editor_info":
			res = AndroidHandler.get_android_editor_info()
			_android_info = res.get("data", {})
		"custom.list":
			res = {"status": 200, "data": {"ok": true, "tools": list_custom_tools()}}
		"custom.call":
			res = _handle_custom_tool(params)
		_:
			res = {"status": 404, "data": {"ok": false, "error": "Unknown RPC method: %s" % method}}

	reply.call(int(res.get("status", 200)), res.get("data", {}))


func _handle_screenshot_async(params: Dictionary, reply: Callable) -> void:
	var target := String(params.get("target", "editor")).strip_edges().to_lower()
	if target == "runtime":
		_debugger_bridge.send_runtime_command("screenshot", params, func(res: Dictionary) -> void:
			reply.call(200 if bool(res.get("ok", false)) else 409, res)
		)
		return
	var viewport_index := int(params.get("viewport_index", 0))
	if bool(params.get("wait_frame", true)):
		await RenderingServer.frame_post_draw
	var cap := ProjectHandler.capture_viewport_image(target, viewport_index)
	if not bool(cap.get("ok", false)):
		reply.call(int(cap.get("status", 500)), {"ok": false, "error": String(cap.get("error", "Capture failed"))})
		return
	var img: Image = cap["image"]
	var res := ProjectHandler.finalize_screenshot(img, target, params)
	reply.call(int(res.get("status", 200)), res.get("data", {}))


func _handle_custom_tool(params: Dictionary) -> Dictionary:
	var tool_name := String(params.get("name", "")).strip_edges()
	if not _custom_tools.has(tool_name):
		return {"status": 404, "data": {"ok": false, "error": "Custom tool not registered: %s" % tool_name}}
	var entry: Dictionary = _custom_tools[tool_name]
	var cb: Callable = entry["handler"]
	if not cb.is_valid():
		return {"status": 500, "data": {"ok": false, "error": "Custom tool handler is no longer valid"}}
	var tool_args: Dictionary = params.get("arguments", {}) if params.get("arguments") is Dictionary else {}
	var result: Variant = cb.call(tool_args)
	return {"status": 200, "data": {"ok": true, "tool": tool_name, "result": TypeCodec.json_safe(result)}}
