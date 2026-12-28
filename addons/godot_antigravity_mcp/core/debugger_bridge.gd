@tool
extends EditorDebuggerPlugin

## Native Godot 4 EditorDebuggerPlugin bridging running game sessions directly
## to the WebSocket MCP server with zero extra sockets or ports.

signal runtime_event_received(event_name: String, payload: Dictionary)
signal session_state_changed(active: bool, session_count: int)

const CHANNEL_PREFIX := "godot_antigravity_mcp"
const REQUEST_TIMEOUT_MS := 10000

var _active_sessions: Dictionary = {} # session_id -> EditorDebuggerSession
var _pending_requests: Dictionary = {} # req_id -> { callback: Callable, started_ms: int }
var _next_req_id: int = 1
var _runtime_logs: Array[Dictionary] = []
const MAX_RUNTIME_LOGS := 250


func _setup_session(session_id: int) -> void:
	var session := get_session(session_id)
	if session == null:
		return
	session.started.connect(_on_session_started.bind(session_id))
	session.stopped.connect(_on_session_stopped.bind(session_id))
	session.breaked.connect(_on_session_breaked.bind(session_id))
	session.continued.connect(_on_session_continued.bind(session_id))


func _has_capture(capture: String) -> bool:
	return capture == CHANNEL_PREFIX


func _capture(message: String, data: Array, session_id: int) -> bool:
	if not message.begins_with(CHANNEL_PREFIX + ":"):
		return false

	var sub := message.substr(CHANNEL_PREFIX.length() + 1)
	match sub:
		"ready":
			var info: Dictionary = data[0] if (data.size() > 0 and data[0] is Dictionary) else {}
			info["session_id"] = session_id
			runtime_event_received.emit("runtime.ready", info)
			return true
		"res":
			if data.size() >= 2:
				var req_id := int(data[0])
				var payload_str := String(data[1])
				var parsed: Variant = JSON.parse_string(payload_str)
				var res_dict: Dictionary = parsed if parsed is Dictionary else {"ok": true, "raw": payload_str}
				_resolve_pending(req_id, res_dict)
			return true
		"log":
			if data.size() >= 2:
				var entry := {
					"level": String(data[0]),
					"message": String(data[1]),
					"session_id": session_id,
					"timestamp_ms": Time.get_ticks_msec(),
				}
				_runtime_logs.append(entry)
				while _runtime_logs.size() > MAX_RUNTIME_LOGS:
					_runtime_logs.remove_at(0)
				runtime_event_received.emit("runtime.log", entry)
			return true
		"event":
			if data.size() >= 2:
				var ev_name := String(data[0])
				var parsed_ev: Variant = JSON.parse_string(String(data[1]))
				var ev_dict: Dictionary = parsed_ev if parsed_ev is Dictionary else {"value": data[1]}
				ev_dict["session_id"] = session_id
				runtime_event_received.emit("runtime." + ev_name, ev_dict)
			return true
	return false


func has_active_session() -> bool:
	for sid in _active_sessions.keys():
		var s: EditorDebuggerSession = _active_sessions[sid]
		if s != null and s.is_active():
			return true
	return false


func get_active_session_count() -> int:
	var count := 0
	for sid in _active_sessions.keys():
		var s: EditorDebuggerSession = _active_sessions[sid]
		if s != null and s.is_active():
			count += 1
	return count


func get_first_active_session() -> EditorDebuggerSession:
	for sid in _active_sessions.keys():
		var s: EditorDebuggerSession = _active_sessions[sid]
		if s != null and s.is_active():
			return s
	return null


func set_breakpoint(script_path: String, line: int, enabled: bool) -> bool:
	var any_set := false
	for sid in _active_sessions.keys():
		var s: EditorDebuggerSession = _active_sessions[sid]
		if s != null and s.is_active():
			s.set_breakpoint(script_path, line, enabled)
			any_set = true
	return any_set


func send_runtime_command(cmd: String, params: Dictionary, callback: Callable) -> void:
	var session := get_first_active_session()
	if session == null:
		callback.call({
			"ok": false,
			"error": "No running game session connected. Start the game with Play (or enable Runtime Playtest Bridge in settings).",
		})
		return
	var req_id := _next_req_id
	_next_req_id += 1
	_pending_requests[req_id] = {
		"callback": callback,
		"started_ms": Time.get_ticks_msec(),
	}
	session.send_message(CHANNEL_PREFIX + ":cmd", [req_id, cmd, JSON.stringify(params)])


func poll_timeouts() -> void:
	if _pending_requests.is_empty():
		return
	var now_ms := Time.get_ticks_msec()
	var expired: Array[int] = []
	for req_id in _pending_requests.keys():
		var info: Dictionary = _pending_requests[req_id]
		if now_ms - int(info["started_ms"]) > REQUEST_TIMEOUT_MS:
			expired.append(req_id)
	for req_id in expired:
		_resolve_pending(req_id, {
			"ok": false,
			"error": "Runtime command timed out (ensure Runtime Playtest Bridge autoload is enabled in Bridge settings).",
		})


func get_runtime_logs(limit: int = 100) -> Array[Dictionary]:
	if _runtime_logs.size() <= limit:
		return _runtime_logs.duplicate()
	return _runtime_logs.slice(_runtime_logs.size() - limit)


func clear_runtime_logs() -> void:
	_runtime_logs.clear()


func _resolve_pending(req_id: int, res: Dictionary) -> void:
	if not _pending_requests.has(req_id):
		return
	var info: Dictionary = _pending_requests[req_id]
	_pending_requests.erase(req_id)
	var cb: Callable = info["callback"]
	if cb.is_valid():
		cb.call(res)


func _on_session_started(session_id: int) -> void:
	var s := get_session(session_id)
	if s != null:
		_active_sessions[session_id] = s
	session_state_changed.emit(true, get_active_session_count())
	runtime_event_received.emit("debugger.session_started", {"session_id": session_id})


func _on_session_stopped(session_id: int) -> void:
	_active_sessions.erase(session_id)
	# Fail any pending runtime requests immediately
	for req_id in _pending_requests.keys():
		_resolve_pending(req_id, {"ok": false, "error": "Game session stopped"})
	session_state_changed.emit(has_active_session(), get_active_session_count())
	runtime_event_received.emit("debugger.session_stopped", {"session_id": session_id})


func _on_session_breaked(can_debug: bool, session_id: int) -> void:
	runtime_event_received.emit("debugger.breaked", {
		"session_id": session_id,
		"can_debug": can_debug,
	})


func _on_session_continued(session_id: int) -> void:
	runtime_event_received.emit("debugger.continued", {"session_id": session_id})
