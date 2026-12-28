@tool
extends RefCounted

## Provides instant (non-blocking) Android SDK, ADB path, and Android export preset
## metadata from the running Godot Editor to the Antigravity MCP server.


static func get_android_editor_info() -> Dictionary:
	var es := EditorInterface.get_editor_settings() if Engine.is_editor_hint() else null
	var sdk_path := ""
	var java_path := ""
	var debug_keystore := ""
	if es != null:
		if es.has_setting("export/android/android_sdk_path"):
			sdk_path = String(es.get_setting("export/android/android_sdk_path")).strip_edges()
		if es.has_setting("export/android/java_sdk_path"):
			java_path = String(es.get_setting("export/android/java_sdk_path")).strip_edges()
		if es.has_setting("export/android/debug_keystore"):
			debug_keystore = String(es.get_setting("export/android/debug_keystore")).strip_edges()

	if sdk_path.is_empty():
		sdk_path = OS.get_environment("ANDROID_HOME").strip_edges()
	if sdk_path.is_empty():
		sdk_path = OS.get_environment("ANDROID_SDK_ROOT").strip_edges()

	var adb_path := _resolve_adb_path(sdk_path)
	var presets := _read_android_export_presets()

	return {
		"status": 200,
		"data": {
			"ok": true,
			"android_sdk_path": sdk_path,
			"java_sdk_path": java_path,
			"debug_keystore": debug_keystore,
			"adb_path": adb_path,
			"adb_found": not adb_path.is_empty(),
			"project_path": ProjectSettings.globalize_path("res://"),
			"project_name": String(ProjectSettings.get_setting("application/config/name", "")),
			"android_presets": presets,
		},
	}


static func _resolve_adb_path(sdk_path: String) -> String:
	var exe := "adb.exe" if OS.get_name() == "Windows" else "adb"
	var candidates: Array[String] = []
	if not sdk_path.is_empty():
		candidates.append(sdk_path.replace("\\", "/").path_join("platform-tools").path_join(exe))

	var home := OS.get_environment("USERPROFILE").strip_edges()
	if home.is_empty():
		home = OS.get_environment("HOME").strip_edges()
	home = home.replace("\\", "/")

	if OS.get_name() == "Windows":
		var local_app := OS.get_environment("LOCALAPPDATA").strip_edges().replace("\\", "/")
		if local_app.is_empty():
			local_app = home.path_join("AppData/Local")
		candidates.append(local_app.path_join("Android/Sdk/platform-tools/adb.exe"))
	elif OS.get_name() == "macOS":
		candidates.append(home.path_join("Library/Android/sdk/platform-tools/adb"))
	else:
		candidates.append(home.path_join("Android/Sdk/platform-tools/adb"))
		candidates.append("/usr/bin/adb")

	for c in candidates:
		if FileAccess.file_exists(c):
			return c
	return ""


static func _read_android_export_presets() -> Array[Dictionary]:
	var presets: Array[Dictionary] = []
	var cfg_path := ProjectSettings.globalize_path("res://export_presets.cfg")
	if not FileAccess.file_exists(cfg_path):
		return presets

	var cfg := ConfigFile.new()
	if cfg.load(cfg_path) != OK:
		return presets

	for section in cfg.get_sections():
		if not section.begins_with("preset.") or section.ends_with(".options"):
			continue
		var platform := String(cfg.get_value(section, "platform", ""))
		if platform.to_lower() != "android":
			continue
		var opt_sec := section + ".options"
		var pkg_name := ""
		var use_gradle := false
		var export_format := 0
		if cfg.has_section(opt_sec):
			pkg_name = String(cfg.get_value(opt_sec, "package/unique_name", ""))
			use_gradle = bool(cfg.get_value(opt_sec, "gradle_build/use_gradle_build", false))
			export_format = int(cfg.get_value(opt_sec, "gradle_build/export_format", 0))
		presets.append({
			"section": section,
			"name": String(cfg.get_value(section, "name", "")),
			"runnable": bool(cfg.get_value(section, "runnable", false)),
			"export_path": String(cfg.get_value(section, "export_path", "")),
			"package_name": pkg_name,
			"use_gradle_build": use_gradle,
			"export_format": "aab" if export_format == 1 else "apk",
		})
	return presets
