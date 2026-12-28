@tool
extends RefCounted

## Antigravity-only detector, launcher, 1-Click Plugin configurator, and MCP directory hub.
## Cross-platform (Windows, macOS, Linux) with zero hardcoded user paths.

const PLUGIN_FOLDER_NAME := "godot-antigravity-mcp"
const SERVER_KEY := "godot-antigravity-mcp"
const ADDON_VERSION := "3.2.1"


static func _get_home_dir() -> String:
	var h := OS.get_environment("USERPROFILE").strip_edges()
	if h.is_empty():
		h = OS.get_environment("HOME").strip_edges()
	return h.replace("\\", "/")


static func resolve_server_script_path(addon_dir_res: String) -> String:
	var candidates: Array[String] = [
		addon_dir_res.path_join("server/godot-antigravity-mcp.mjs"),
		"res://addons/godot_antigravity_mcp/server/godot-antigravity-mcp.mjs",
	]
	for res_p in candidates:
		var abs_p := ProjectSettings.globalize_path(res_p)
		if FileAccess.file_exists(abs_p):
			return abs_p
	return ProjectSettings.globalize_path(addon_dir_res.path_join("server/godot-antigravity-mcp.mjs"))


static func get_config_root_path() -> String:
	return _get_home_dir().path_join(".gemini/config")


static func get_global_mcp_config_path() -> String:
	return get_config_root_path().path_join("mcp_config.json")


static func get_plugin_dir_path() -> String:
	return get_config_root_path().path_join("plugins/" + PLUGIN_FOLDER_NAME)


static func get_default_memory_dir_path() -> String:
	var home := _get_home_dir()
	var os_name := OS.get_name()
	var base := ""
	if os_name == "Windows":
		base = OS.get_environment("LOCALAPPDATA").strip_edges().replace("\\", "/")
		if base.is_empty():
			base = home.path_join("AppData/Local")
	elif os_name == "macOS":
		base = home.path_join("Library/Application Support")
	else:
		base = OS.get_environment("XDG_DATA_HOME").strip_edges().replace("\\", "/")
		if base.is_empty():
			base = home.path_join(".local/share")

	var preferred := base.path_join("godot-antigravity-mcp")
	var legacy := base.path_join("godot-live-mcp")
	if not DirAccess.dir_exists_absolute(preferred) and DirAccess.dir_exists_absolute(legacy):
		return legacy
	return preferred


static func detect_antigravity_install() -> Dictionary:
	var home := _get_home_dir()
	var os_name := OS.get_name()
	var exe_path := ""
	var launch_mode := "direct" # "direct" | "mac_open" | "cli"

	if os_name == "Windows":
		var local_app := OS.get_environment("LOCALAPPDATA").strip_edges().replace("\\", "/")
		if local_app.is_empty():
			local_app = home.path_join("AppData/Local")
		var prog_files := OS.get_environment("ProgramFiles").strip_edges().replace("\\", "/")
		if prog_files.is_empty():
			prog_files = "C:/Program Files"
		var candidates: Array[String] = [
			local_app.path_join("Programs/antigravity/Antigravity.exe"),
			local_app.path_join("Programs/Antigravity/Antigravity.exe"),
			local_app.path_join("Antigravity/Antigravity.exe"),
			prog_files.path_join("Antigravity/Antigravity.exe"),
			prog_files.path_join("antigravity/Antigravity.exe"),
		]
		for c in candidates:
			if FileAccess.file_exists(c):
				exe_path = c
				break
	elif os_name == "macOS":
		var mac_apps: Array[String] = [
			"/Applications/Antigravity.app",
			home.path_join("Applications/Antigravity.app"),
		]
		for app_dir in mac_apps:
			if DirAccess.dir_exists_absolute(app_dir):
				exe_path = app_dir
				launch_mode = "mac_open"
				break
		if exe_path.is_empty():
			for bin_p in ["/usr/local/bin/antigravity", "/opt/homebrew/bin/antigravity", "/usr/local/bin/agy"]:
				if FileAccess.file_exists(bin_p):
					exe_path = bin_p
					launch_mode = "cli"
					break
	else:
		var linux_bins: Array[String] = [
			"/usr/bin/antigravity",
			"/usr/local/bin/antigravity",
			home.path_join(".local/bin/antigravity"),
			"/opt/antigravity/antigravity",
			"/usr/bin/agy",
			home.path_join(".local/bin/agy"),
		]
		for b in linux_bins:
			if FileAccess.file_exists(b):
				exe_path = b
				break

	var config_dir := get_config_root_path()
	var has_config_dir := DirAccess.dir_exists_absolute(config_dir)
	var mcp_status := detect_mcp_configured()

	return {
		"installed": not exe_path.is_empty() or has_config_dir,
		"executable": exe_path,
		"can_launch": not exe_path.is_empty(),
		"launch_mode": launch_mode,
		"has_config_dir": has_config_dir,
		"mcp_configured": bool(mcp_status["configured"]),
		"mcp_source": String(mcp_status["source"]),
		"mcp_config_path": String(mcp_status["path"]),
		"plugin_dir": String(mcp_status["plugin_dir"]),
		"memory_dir": String(mcp_status["memory_dir"]),
	}


static func detect_mcp_configured() -> Dictionary:
	var plugins_root := get_config_root_path().path_join("plugins")
	var da := DirAccess.open(plugins_root)
	if da != null:
		da.list_dir_begin()
		var entry := da.get_next()
		while not entry.is_empty():
			if da.current_is_dir() and not entry.begins_with("."):
				var p_dir := plugins_root.path_join(entry)
				var cfg_p := p_dir.path_join("mcp_config.json")
				var found := _inspect_mcp_json(cfg_p)
				if bool(found["matched"]):
					da.list_dir_end()
					var mem_dir := String(found["memory_dir"])
					if mem_dir.is_empty():
						mem_dir = get_default_memory_dir_path()
					return {
						"configured": true,
						"source": "plugin:" + entry,
						"path": cfg_p,
						"plugin_dir": p_dir,
						"memory_dir": mem_dir,
					}
			entry = da.get_next()
		da.list_dir_end()

	var global_cfg := get_global_mcp_config_path()
	var global_found := _inspect_mcp_json(global_cfg)
	if bool(global_found["matched"]):
		var mem_dir := String(global_found["memory_dir"])
		if mem_dir.is_empty():
			mem_dir = get_default_memory_dir_path()
		return {
			"configured": true,
			"source": "global",
			"path": global_cfg,
			"plugin_dir": get_plugin_dir_path(),
			"memory_dir": mem_dir,
		}

	return {
		"configured": false,
		"source": "none",
		"path": get_plugin_dir_path().path_join("mcp_config.json"),
		"plugin_dir": get_plugin_dir_path(),
		"memory_dir": get_default_memory_dir_path(),
	}


static func _inspect_mcp_json(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		return {"matched": false, "memory_dir": ""}
	var raw := FileAccess.get_file_as_string(file_path)
	if raw.strip_edges().is_empty():
		return {"matched": false, "memory_dir": ""}
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return {"matched": false, "memory_dir": ""}
	var servers: Variant = (parsed as Dictionary).get("mcpServers", {})
	if servers is Dictionary:
		var d := servers as Dictionary
		for key in ["godot-antigravity-mcp", "godot-live-mcp", "godot-bridge"]:
			if d.has(key):
				var mem_dir := ""
				var entry: Variant = d[key]
				if entry is Dictionary:
					var env_v: Variant = (entry as Dictionary).get("env", {})
					if env_v is Dictionary:
						mem_dir = String((env_v as Dictionary).get("GODOT_MEMORY_DIR", "")).strip_edges().replace("\\", "/")
				return {"matched": true, "memory_dir": mem_dir}
	return {"matched": false, "memory_dir": ""}


static func get_mcp_directories(addon_dir_res: String, android_info: Dictionary = {}) -> Array[Dictionary]:
	var agy := detect_antigravity_install()
	var addon_abs := ProjectSettings.globalize_path(addon_dir_res).replace("\\", "/").trim_suffix("/")
	var server_abs := addon_abs.path_join("server")
	var plugin_abs := String(agy.get("plugin_dir", get_plugin_dir_path())).replace("\\", "/").trim_suffix("/")
	var config_abs := get_config_root_path().replace("\\", "/").trim_suffix("/")
	var memory_abs := String(agy.get("memory_dir", get_default_memory_dir_path())).replace("\\", "/").trim_suffix("/")
	var project_abs := ProjectSettings.globalize_path("res://").replace("\\", "/").trim_suffix("/")
	var logs_abs := ProjectSettings.globalize_path("user://logs").replace("\\", "/").trim_suffix("/")

	var sdk_abs := String(android_info.get("android_sdk_path", "")).strip_edges().replace("\\", "/").trim_suffix("/")
	if sdk_abs.is_empty():
		sdk_abs = OS.get_environment("ANDROID_HOME").strip_edges().replace("\\", "/").trim_suffix("/")
	if sdk_abs.is_empty():
		sdk_abs = OS.get_environment("ANDROID_SDK_ROOT").strip_edges().replace("\\", "/").trim_suffix("/")
	if sdk_abs.is_empty() and OS.get_name() == "Windows":
		var local_app := OS.get_environment("LOCALAPPDATA").strip_edges().replace("\\", "/")
		if not local_app.is_empty():
			var guess := local_app.path_join("Android/Sdk")
			if DirAccess.dir_exists_absolute(guess):
				sdk_abs = guess

	return [
		{
			"id": "addon",
			"title_key": "dir_addon",
			"path": addon_abs,
			"exists": DirAccess.dir_exists_absolute(addon_abs),
			"can_create": false,
		},
		{
			"id": "server",
			"title_key": "dir_server",
			"path": server_abs,
			"exists": DirAccess.dir_exists_absolute(server_abs),
			"can_create": false,
		},
		{
			"id": "plugin",
			"title_key": "dir_plugin",
			"path": plugin_abs,
			"exists": DirAccess.dir_exists_absolute(plugin_abs),
			"can_create": true,
		},
		{
			"id": "config",
			"title_key": "dir_config",
			"path": config_abs,
			"exists": DirAccess.dir_exists_absolute(config_abs),
			"can_create": true,
		},
		{
			"id": "memory",
			"title_key": "dir_memory",
			"path": memory_abs,
			"exists": DirAccess.dir_exists_absolute(memory_abs),
			"can_create": true,
		},
		{
			"id": "project",
			"title_key": "dir_project",
			"path": project_abs,
			"exists": DirAccess.dir_exists_absolute(project_abs),
			"can_create": false,
		},
		{
			"id": "logs",
			"title_key": "dir_logs",
			"path": logs_abs,
			"exists": DirAccess.dir_exists_absolute(logs_abs),
			"can_create": true,
		},
		{
			"id": "android_sdk",
			"title_key": "dir_android_sdk",
			"path": sdk_abs,
			"exists": (not sdk_abs.is_empty()) and DirAccess.dir_exists_absolute(sdk_abs),
			"can_create": false,
		},
	]


static func open_directory(abs_path: String, create_if_missing: bool = false) -> Dictionary:
	var clean := abs_path.strip_edges().replace("\\", "/")
	if clean.is_empty():
		return {"ok": false, "error": "Directory path is not configured."}
	if not DirAccess.dir_exists_absolute(clean):
		if create_if_missing:
			var mk_err := DirAccess.make_dir_recursive_absolute(clean)
			if mk_err != OK:
				return {"ok": false, "error": "Could not create directory: %s" % clean}
		else:
			var parent := clean.get_base_dir()
			if not parent.is_empty() and DirAccess.dir_exists_absolute(parent):
				clean = parent
			else:
				return {"ok": false, "error": "Directory does not exist: %s" % clean}

	var os_path := clean.replace("/", "\\") if OS.get_name() == "Windows" else clean
	var err := OS.shell_open(os_path)
	if err != OK:
		return {"ok": false, "error": "Failed to open folder (err %d): %s" % [err, os_path]}
	return {"ok": true, "opened_path": os_path}


static func launch_antigravity(project_dir_res: String = "res://") -> Dictionary:
	var info := detect_antigravity_install()
	var exe_path := String(info.get("executable", ""))
	if exe_path.is_empty():
		return {
			"ok": false,
			"error": "Antigravity executable not found on this computer.",
		}
	var proj_abs := ProjectSettings.globalize_path(project_dir_res)
	var pid := -1
	if String(info.get("launch_mode", "direct")) == "mac_open":
		pid = OS.create_process("open", PackedStringArray(["-a", exe_path, proj_abs]))
	else:
		pid = OS.create_process(exe_path, PackedStringArray([proj_abs]))
	if pid <= 0:
		return {"ok": false, "error": "Failed to launch Antigravity: %s" % exe_path}
	return {"ok": true, "pid": pid, "executable": exe_path, "project_path": proj_abs}


static func build_env_block(cfg: Dictionary) -> Dictionary:
	var env_block: Dictionary = {
		"GODOT_BRIDGE_HOST": "127.0.0.1",
		"GODOT_BRIDGE_WS_PORT": str(int(cfg.get("ws_port", 6572))),
		"GODOT_BRIDGE_PORT": str(int(cfg.get("http_port", 6571))),
	}
	var token := String(cfg.get("auth_token", "")).strip_edges()
	if not token.is_empty():
		env_block["GODOT_BRIDGE_TOKEN"] = token
	return env_block


static func build_antigravity_snippet(addon_dir_res: String, cfg: Dictionary) -> String:
	var server_path := resolve_server_script_path(addon_dir_res)
	return JSON.stringify({
		"mcpServers": {
			SERVER_KEY: {
				"command": "node",
				"args": [server_path],
				"env": build_env_block(cfg),
			},
		},
	}, "  ")


static func install_antigravity_plugin(addon_dir_res: String, cfg: Dictionary) -> Dictionary:
	var server_path := resolve_server_script_path(addon_dir_res)
	if not FileAccess.file_exists(server_path):
		return {"ok": false, "error": "Bundled MCP server not found at: %s" % server_path}

	# Avoid creating a duplicate MCP server if another Antigravity Godot plugin is already active
	var existing := detect_mcp_configured()
	if bool(existing["configured"]) and String(existing["source"]) != "plugin:" + PLUGIN_FOLDER_NAME:
		return {
			"ok": true,
			"already_configured": true,
			"source": String(existing["source"]),
			"config_path": String(existing["path"]),
		}

	var plugin_dir := get_plugin_dir_path()
	var rules_dir := plugin_dir.path_join("rules")
	var skills_dir := plugin_dir.path_join("skills/godot-workflow")
	for d in [plugin_dir, rules_dir, skills_dir]:
		var mk_err := DirAccess.make_dir_recursive_absolute(d)
		if mk_err != OK:
			return {"ok": false, "error": "Failed to create Antigravity plugin directory: %s" % d}

	# 1. plugin.json
	var plugin_json := JSON.stringify({
		"name": PLUGIN_FOLDER_NAME,
		"displayName": "Godot Antigravity MCP",
		"version": ADDON_VERSION,
		"description": "Real-time WebSocket Godot 4 Editor, Runtime Playtest, Project Brain & Android ADB Debugger bridge for Antigravity.",
		"author": "kmaksuut",
	}, "  ") + "\n"
	if not _write_text(plugin_dir.path_join("plugin.json"), plugin_json):
		return {"ok": false, "error": "Failed to write plugin.json"}

	# 2. mcp_config.json
	var mcp_cfg_path := plugin_dir.path_join("mcp_config.json")
	if not _write_text(mcp_cfg_path, build_antigravity_snippet(addon_dir_res, cfg) + "\n"):
		return {"ok": false, "error": "Failed to write mcp_config.json"}

	# 3. Copy bundled scoped rules/AGENTS.md and skills/godot-workflow/SKILL.md if present
	var assets_dir := ProjectSettings.globalize_path(addon_dir_res.path_join("server/antigravity_plugin"))
	var src_rules := assets_dir.path_join("AGENTS.md")
	if FileAccess.file_exists(src_rules):
		_write_text(rules_dir.path_join("AGENTS.md"), FileAccess.get_file_as_string(src_rules))
	var src_skill := assets_dir.path_join("SKILL.md")
	if FileAccess.file_exists(src_skill):
		_write_text(skills_dir.path_join("SKILL.md"), FileAccess.get_file_as_string(src_skill))

	return {
		"ok": true,
		"already_configured": false,
		"plugin_dir": plugin_dir,
		"config_path": mcp_cfg_path,
		"server_path": server_path,
	}


static func _write_text(abs_path: String, content: String) -> bool:
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(content)
	f.close()
	return true
