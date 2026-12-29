@tool
extends RefCounted

## Persistent bridge configuration stored in Godot EditorSettings + env var overrides.
## Seamlessly migrates legacy `godot_live_mcp/` EditorSettings keys on read.

const PREFIX := "godot_antigravity_mcp/"
const LEGACY_PREFIX := "godot_live_mcp/"
const DEFAULT_HOST := "127.0.0.1"
const DEFAULT_WS_PORT := 6572
const DEFAULT_HTTP_PORT := 6571

var ws_port: int = DEFAULT_WS_PORT
var http_port: int = DEFAULT_HTTP_PORT
var http_enabled: bool = true
var allow_eval: bool = false
var read_only: bool = false
var auth_token: String = ""
var language: String = "auto"
var runtime_bridge_enabled: bool = false
var max_event_history: int = 120


func load_settings() -> void:
	var es := EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null

	ws_port = _read_int(es, "ws_port", DEFAULT_WS_PORT, "GODOT_BRIDGE_WS_PORT")
	http_port = _read_int(es, "http_port", DEFAULT_HTTP_PORT, "GODOT_BRIDGE_PORT")
	http_enabled = _read_bool(es, "http_enabled", true, "GODOT_BRIDGE_HTTP_ENABLED")
	allow_eval = _read_bool(es, "allow_eval", false, "GODOT_BRIDGE_ALLOW_EVAL")
	read_only = _read_bool(es, "read_only", false, "GODOT_BRIDGE_READ_ONLY")
	auth_token = _read_string(es, "auth_token", "", "GODOT_BRIDGE_TOKEN").strip_edges()
	if auth_token.is_empty():
		generate_token()
	language = _read_string(es, "language", "auto", "GODOT_BRIDGE_LANG")
	runtime_bridge_enabled = _read_bool(es, "runtime_bridge_enabled", false, "")


func save_settings() -> void:
	if not Engine.is_editor_hint():
		return
	var es := EditorInterface.get_editor_settings()
	if es == null:
		return
	_write_setting(es, "ws_port", ws_port)
	_write_setting(es, "http_port", http_port)
	_write_setting(es, "http_enabled", http_enabled)
	_write_setting(es, "allow_eval", allow_eval)
	_write_setting(es, "read_only", read_only)
	_write_setting(es, "auth_token", auth_token)
	_write_setting(es, "language", language)
	_write_setting(es, "runtime_bridge_enabled", runtime_bridge_enabled)


func generate_token() -> String:
	var rng := Crypto.new()
	var bytes := rng.generate_random_bytes(24)
	auth_token = bytes.hex_encode()
	save_settings()
	return auth_token


func clear_token() -> void:
	generate_token()


func to_dict() -> Dictionary:
	return {
		"host": DEFAULT_HOST,
		"ws_port": ws_port,
		"http_port": http_port,
		"http_enabled": http_enabled,
		"allow_eval": allow_eval,
		"read_only": read_only,
		"has_auth_token": not auth_token.is_empty(),
		"auth_token": auth_token,
		"language": language,
		"runtime_bridge_enabled": runtime_bridge_enabled,
	}


func _write_setting(es: EditorSettings, key: String, val: Variant) -> void:
	var full := PREFIX + key
	if not es.has_setting(full):
		es.set_setting(full, val)
		es.set_initial_value(full, val, false)
	else:
		es.set_setting(full, val)


func _read_setting_raw(es: EditorSettings, key: String) -> Dictionary:
	if es == null:
		return {"found": false, "value": null}
	if es.has_setting(PREFIX + key):
		return {"found": true, "value": es.get_setting(PREFIX + key)}
	if es.has_setting(LEGACY_PREFIX + key):
		return {"found": true, "value": es.get_setting(LEGACY_PREFIX + key)}
	return {"found": false, "value": null}


func _read_int(es: EditorSettings, key: String, default_val: int, env_key: String) -> int:
	if not env_key.is_empty():
		var env_v := OS.get_environment(env_key).strip_edges()
		if env_v.is_valid_int():
			var parsed := int(env_v)
			if parsed > 0 and parsed < 65536:
				return parsed
	var raw := _read_setting_raw(es, key)
	if bool(raw["found"]):
		var iv := int(raw["value"])
		if iv > 0 and iv < 65536:
			return iv
	return default_val


func _read_bool(es: EditorSettings, key: String, default_val: bool, env_key: String) -> bool:
	if not env_key.is_empty():
		var env_v := OS.get_environment(env_key).strip_edges().to_lower()
		if env_v in ["1", "true", "yes", "on"]:
			return true
		if env_v in ["0", "false", "no", "off"]:
			return false
	var raw := _read_setting_raw(es, key)
	if bool(raw["found"]):
		return bool(raw["value"])
	return default_val


func _read_string(es: EditorSettings, key: String, default_val: String, env_key: String) -> String:
	if not env_key.is_empty():
		var env_v := OS.get_environment(env_key).strip_edges()
		if not env_v.is_empty():
			return env_v
	var raw := _read_setting_raw(es, key)
	if bool(raw["found"]):
		return String(raw["value"])
	return default_val
