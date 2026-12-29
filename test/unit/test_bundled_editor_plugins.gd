extends GutTest

const CLOUDS_CONTROLLER_PATH: String = "res://addons/SunshineClouds2/Dock/CloudsEditorController.gd"
const CLOUDS_INC_PATH: String = "res://addons/SunshineClouds2/CloudsInc.comp"
const RENDERDOC_LAUNCHER_SCRIPT: GDScript = preload(
	"res://addons/renderdoc_launcher/renderdoc_launcher.gd"
)
const KGB_DOCK_SCRIPT: GDScript = preload("res://addons/KGB_Agent/kgb_dock.gd")

const TEST_TMP_DIR: String = "user://test_bundled_editor_plugins"

var _orig_env_key: String = ""
var _orig_renderdoc_path_tres: String = ""
var _orig_renderdoc_settings_path: String = ""


func before_each() -> void:
	_orig_env_key = OS.get_environment("GEMINI_API_KEY")
	_orig_renderdoc_path_tres = str(RENDERDOC_LAUNCHER_SCRIPT.get("path_tres"))
	_orig_renderdoc_settings_path = str(RENDERDOC_LAUNCHER_SCRIPT.get("renderdoc_settings_path"))
	_remove_dir_recursive(TEST_TMP_DIR)
	DirAccess.make_dir_recursive_absolute(TEST_TMP_DIR)


func after_each() -> void:
	OS.set_environment("GEMINI_API_KEY", _orig_env_key)
	RENDERDOC_LAUNCHER_SCRIPT.set("path_tres", _orig_renderdoc_path_tres)
	RENDERDOC_LAUNCHER_SCRIPT.set("renderdoc_settings_path", _orig_renderdoc_settings_path)
	_remove_dir_recursive(TEST_TMP_DIR)


func _remove_dir_recursive(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var child_path: String = dir_path.path_join(entry)
			if dir.current_is_dir():
				_remove_dir_recursive(child_path)
			else:
				DirAccess.remove_absolute(child_path)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)


func _write_text_file(path: String, content: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	assert_not_null(file, "Should open %s for writing" % path)
	file.store_string(content)
	file.close()


func test_clouds_inc_sync_truncates_and_updates_without_duplication() -> void:
	var source_text: String = FileAccess.get_file_as_string(CLOUDS_INC_PATH)
	assert_false(source_text.is_empty(), "CloudsInc.comp should be readable")

	var temp_comp: String = TEST_TMP_DIR.path_join("CloudsInc.comp")
	_write_text_file(temp_comp, source_text)

	var changed: bool = CloudsEditorController.sync_clouds_inc_version(temp_comp, 4, 10)
	assert_true(changed, "Mismatched version should update CloudsInc.comp")

	var updated_text: String = FileAccess.get_file_as_string(temp_comp)
	assert_eq(
		updated_text.count("#define GODOT_VERSION_MAJOR"),
		1,
		"GODOT_VERSION_MAJOR should appear exactly once (no appended duplicate)"
	)
	assert_eq(
		updated_text.count("#define GODOT_VERSION_MINOR"),
		1,
		"GODOT_VERSION_MINOR should appear exactly once (no appended duplicate)"
	)
	assert_true(
		updated_text.contains("#define GODOT_VERSION_MAJOR 4"),
		"Major version directive should be updated"
	)
	assert_true(
		updated_text.contains("#define GODOT_VERSION_MINOR 10"),
		"Multi-digit minor version directive should be updated cleanly"
	)
	assert_eq(
		updated_text.split("\n").size(),
		source_text.split("\n").size(),
		"Rewriting CloudsInc.comp should preserve line count"
	)

	var changed_again: bool = CloudsEditorController.sync_clouds_inc_version(temp_comp, 4, 10)
	assert_false(changed_again, "Matching version should be a no-op")


func test_clouds_editor_controller_uses_editor_interface_singleton() -> void:
	var source_text: String = FileAccess.get_file_as_string(CLOUDS_CONTROLLER_PATH)
	assert_false(
		source_text.contains("EditorPlugin.new()"),
		"CloudsEditorController.gd must not allocate orphan EditorPlugin nodes"
	)
	assert_true(
		source_text.contains("EditorInterface.get_edited_scene_root()"),
		"FindSceneNode() should use the Godot 4 EditorInterface singleton"
	)


func test_sunshine_clouds_scenes_have_no_missing_dependencies() -> void:
	var removed_test_scene: String = "res://addons/SunshineClouds2".path_join(
		"compositor_test_scene.tscn"
	)
	assert_false(
		FileAccess.file_exists(removed_test_scene),
		"Broken C# compositor_test_scene.tscn should not exist"
	)
	var scene_paths: Array[String] = []
	_collect_tscn_files("res://addons/SunshineClouds2", scene_paths)
	assert_gt(scene_paths.size(), 0, "Expected tracked scenes under addons/SunshineClouds2")

	var ext_regex: RegEx = RegEx.new()
	ext_regex.compile('path="(res://[^"]+)"')
	for scene_path: String in scene_paths:
		var text: String = FileAccess.get_file_as_string(scene_path)
		for regex_match: RegExMatch in ext_regex.search_all(text):
			var dep_path: String = regex_match.get_string(1)
			assert_true(
				FileAccess.file_exists(dep_path),
				"Scene %s references missing dependency %s" % [scene_path, dep_path]
			)


func _collect_tscn_files(dir_path: String, out_paths: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var full_path: String = dir_path.path_join(entry)
			if dir.current_is_dir():
				_collect_tscn_files(full_path, out_paths)
			elif entry.ends_with(".tscn"):
				out_paths.append(full_path)
		entry = dir.get_next()
	dir.list_dir_end()


func test_renderdoc_launcher_stores_configs_under_user_dir() -> void:
	assert_true(
		_orig_renderdoc_path_tres.begins_with("user://renderdoc_launcher/"),
		"renderdoc_path.tres must default to user://renderdoc_launcher/"
	)
	assert_true(
		_orig_renderdoc_settings_path.begins_with("user://renderdoc_launcher/"),
		"settings.cap must default to user://renderdoc_launcher/"
	)
	assert_true(
		FileAccess.file_exists("res://addons/renderdoc_launcher/res/default_settings.cap"),
		"default_settings.cap template must remain in repository"
	)

	var test_user_dir: String = TEST_TMP_DIR.path_join("renderdoc_launcher")
	var test_path_tres: String = test_user_dir.path_join("renderdoc_path.tres")
	var test_settings_cap: String = test_user_dir.path_join("settings.cap")

	var loaded_path: RenderDocPath = (
		RENDERDOC_LAUNCHER_SCRIPT.call("load_or_create_renderdoc_path", test_path_tres)
		as RenderDocPath
	)
	assert_not_null(loaded_path, "load_or_create_renderdoc_path() should create dir and resource")
	assert_true(FileAccess.file_exists(test_path_tres), "renderdoc_path.tres should be written")

	var cap_err: Error = (
		RENDERDOC_LAUNCHER_SCRIPT.call("ensure_renderdoc_settings_file", test_settings_cap) as Error
	)
	assert_eq(cap_err, OK, "ensure_renderdoc_settings_file() should copy default_settings.cap")
	assert_true(FileAccess.file_exists(test_settings_cap), "settings.cap should be written")

	var tracked_res_dir: String = "res://addons/renderdoc_launcher/res"
	assert_false(
		FileAccess.file_exists(tracked_res_dir.path_join("renderdoc_path.tres")),
		"Must not write renderdoc_path.tres into tracked res://addons/"
	)
	assert_false(
		FileAccess.file_exists(tracked_res_dir.path_join("settings.cap")),
		"Must not write settings.cap into tracked res://addons/"
	)


func test_kgb_agent_key_precedence_and_missing_key_guidance() -> void:
	var user_cfg: String = TEST_TMP_DIR.path_join("kgb_agent/gemini_key.cfg")
	var legacy_cfg: String = TEST_TMP_DIR.path_join("legacy/gemini_key.cfg")

	# 1. Missing key shows clear setup instructions in dock
	OS.set_environment("GEMINI_API_KEY", "")
	var dock_missing: Control = KGB_DOCK_SCRIPT.new() as Control
	dock_missing.set("user_key_cfg_path", user_cfg)
	dock_missing.set("legacy_key_cfg_path", legacy_cfg)
	add_child_autofree(dock_missing)

	assert_eq(str(dock_missing.get("api_key")), "", "No key should be loaded when none configured")
	var ai_output: RichTextLabel = dock_missing.get("ai_output") as RichTextLabel
	assert_not_null(ai_output, "ai_output RichTextLabel should be built")
	assert_true(
		ai_output.text.contains("GEMINI_API_KEY"),
		"Missing-key guidance should explain GEMINI_API_KEY"
	)
	assert_true(
		ai_output.text.contains(user_cfg), "Missing-key guidance should mention user config path"
	)

	# 2. Legacy fallback works when env and user config are absent
	_write_text_file(legacy_cfg, 'api_key="dummy-legacy"\n')
	dock_missing.call("_load_api_key")
	assert_eq(
		str(dock_missing.get("api_key")),
		"dummy-legacy",
		"Should fall back to legacy cfg when env and user cfg are absent"
	)

	# 3. user:// config takes precedence over legacy fallback
	_write_text_file(user_cfg, 'api_key="dummy-user"\n')
	dock_missing.call("_load_api_key")
	assert_eq(
		str(dock_missing.get("api_key")),
		"dummy-user",
		"user:// config should override legacy fallback"
	)

	# 4. GEMINI_API_KEY environment variable takes highest precedence
	OS.set_environment("GEMINI_API_KEY", "dummy-env")
	dock_missing.call("_load_api_key")
	assert_eq(
		str(dock_missing.get("api_key")),
		"dummy-env",
		"GEMINI_API_KEY environment variable should take highest precedence"
	)
