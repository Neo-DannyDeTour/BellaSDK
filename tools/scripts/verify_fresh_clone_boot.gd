## Headless CI verification script validating a fresh-clone boot without asset stubs.
extends SceneTree

## Exit code returned when any fresh-clone boot invariant fails.
const EXIT_FAILURE: int = 1

## Maximum directory traversal depth to prevent infinite recursion.
const MAX_SEARCH_DEPTH: int = 32

## Root directory scanned for non-addon, non-test GDScript files.
const SCAN_ROOT_PATH: String = "res://"

## Top-level directories skipped during clean-clone GDScript discovery.
const EXCLUDED_DIRS: PackedStringArray = [
	"addons",
	"test",
]

## Minimal exclusion list for scripts that intentionally require gitignored production assets.
## Keep this list as small as possible and document every entry.
const EXCLUDED_SCRIPTS: PackedStringArray = [
	# References VisualTestGrid (res://test/visual_grid/visual_test_grid.gd), whose cells
	# preload asset-dependent scenes (door_interact.tscn, evil_goon.tscn) requiring gitignored art.
	"res://tools/run_visual_tests.gd",
]

## Additional boot-critical UI scenes verified alongside res://ui/main_menu.tscn.
const BOOT_CRITICAL_UI_SCENES: PackedStringArray = [
	"res://ui/menu_chapter_screen.tscn",
	"res://ui/loading_screen_anim.tscn",
]

## Tracks whether the post-ready verification pass has already run.
var _verified: bool = false

## Reference to the instantiated starter scene while waiting for _ready().
var _starter_node: Node = null


## Validates project settings, core script parsing, and mounts levels/sdk_starter.tscn.
func _initialize() -> void:
	var errors: PackedStringArray = PackedStringArray()
	_verify_project_settings(errors)
	_verify_autoloads(errors)
	_verify_all_scripts_parse(errors)
	_verify_screen_filter_shaders(errors)
	_verify_testbed_loader(errors)
	_verify_main_menu_scene(errors)
	_verify_boot_ui_scenes(errors)

	var starter_packed: PackedScene = load("res://levels/sdk_starter.tscn") as PackedScene
	if starter_packed == null:
		errors.append("Failed to load res://levels/sdk_starter.tscn.")
	else:
		_starter_node = starter_packed.instantiate()
		if _starter_node == null:
			errors.append("Failed to instantiate res://levels/sdk_starter.tscn.")
		else:
			root.add_child(_starter_node)

	if not errors.is_empty():
		_verified = true
		for err_msg: String in errors:
			push_error("FreshCloneBootCheck: " + err_msg)
		quit(EXIT_FAILURE)
		return


## Runs post-ready verification on the first frame after sdk_starter.tscn _ready() executes.
func _process(_delta: float) -> bool:
	if _verified:
		return true
	_verified = true

	var errors: PackedStringArray = PackedStringArray()
	_verify_starter_scene(errors)

	if is_instance_valid(_starter_node):
		_starter_node.queue_free()

	if not errors.is_empty():
		for err_msg: String in errors:
			push_error("FreshCloneBootCheck: " + err_msg)
		quit(EXIT_FAILURE)
		return true

	print("FreshCloneBootCheck: All fresh-clone boot and core script checks passed.")
	quit(0)
	return true


## Checks project.godot for Godot 4.8, valid splash, auto Linux driver, and decoupled addons.
func _verify_project_settings(errors: PackedStringArray) -> void:
	var raw_features: Variant = ProjectSettings.get_setting("application/config/features", [])
	var features: PackedStringArray = (
		raw_features as PackedStringArray
		if raw_features is PackedStringArray
		else PackedStringArray()
	)
	if not features.has("4.8"):
		errors.append("Expected application/config/features to include '4.8'.")

	var splash_path: String = String(
		ProjectSettings.get_setting("application/boot_splash/image", "")
	)
	if (
		splash_path != "res://assets/Bella_SDK_Logo.png"
		or not splash_path.ends_with(".png")
		or not FileAccess.file_exists(splash_path)
	):
		errors.append("Invalid boot_splash/image: " + splash_path)

	var linux_driver: String = String(
		ProjectSettings.get_setting("display/display_server/driver.linuxbsd", "")
	)
	if linux_driver == "wayland":
		errors.append("Hardcoded display_server/driver.linuxbsd='wayland' must be removed.")

	for forbidden_autoload: String in [
		"HumanizerAPI",
		"ARKitSingleton",
		"GodotAntigravityRuntime",
	]:
		if ProjectSettings.has_setting("autoload/" + forbidden_autoload):
			errors.append(
				(
					"Autoload '%s' must not be globally registered in project.godot."
					% forbidden_autoload
				)
			)

	if ProjectSettings.has_setting("autoload/TTSManager"):
		var tts_autoload: String = String(ProjectSettings.get_setting("autoload/TTSManager", ""))
		var tts_path: String = tts_autoload.trim_prefix("*")
		if not FileAccess.file_exists(tts_path):
			errors.append("TTSManager autoload target is missing on disk: " + tts_autoload)

	var raw_plugins: Variant = ProjectSettings.get_setting("editor_plugins/enabled", [])
	var plugins: PackedStringArray = (
		raw_plugins as PackedStringArray
		if raw_plugins is PackedStringArray
		else PackedStringArray()
	)
	for forbidden_plugin: String in [
		"res://addons/gdLinter/plugin.cfg",
		"res://addons/godot_antigravity_mcp/plugin.cfg",
		"res://addons/gut/plugin.cfg",
		"res://addons/humanizer/plugin.cfg",
	]:
		if plugins.has(forbidden_plugin):
			errors.append("Editor plugin must not be enabled by default: " + forbidden_plugin)


## Dynamically reads all [autoload] entries from project.godot, resolves uid:// targets,
## and verifies each autoload script or scene loads and instantiates cleanly without stubs.
func _verify_autoloads(errors: PackedStringArray) -> void:
	var config: ConfigFile = ConfigFile.new()
	var load_err: Error = config.load("res://project.godot")
	if load_err != OK:
		errors.append("Failed to load res://project.godot (error %d)." % int(load_err))
		return

	if not config.has_section("autoload"):
		errors.append("res://project.godot is missing the [autoload] section.")
		return

	var autoload_keys: PackedStringArray = config.get_section_keys("autoload")
	if autoload_keys.is_empty():
		errors.append("res://project.godot [autoload] section contains no entries.")
		return

	var verified_count: int = 0
	for key: String in autoload_keys:
		var raw_value: String = String(config.get_value("autoload", key, ""))
		var target: String = raw_value.trim_prefix("*")
		if target.is_empty():
			errors.append("Autoload '%s' has an empty target path." % key)
			continue

		var resolved_path: String = target
		if target.begins_with("uid://"):
			var uid_id: int = ResourceUID.text_to_id(target)
			if uid_id == ResourceUID.INVALID_ID or not ResourceUID.has_id(uid_id):
				errors.append("Autoload '%s' has an unresolved UID: %s" % [key, target])
				continue
			resolved_path = ResourceUID.get_id_path(uid_id)

		if not FileAccess.file_exists(resolved_path):
			errors.append("Autoload '%s' target does not exist on disk: %s" % [key, resolved_path])
			continue

		var loaded: Resource = ResourceLoader.load(resolved_path)
		if loaded == null:
			errors.append("Autoload '%s' failed to load: %s" % [key, resolved_path])
			continue

		var instance: Variant = null
		if loaded is PackedScene:
			instance = (loaded as PackedScene).instantiate()
		elif loaded is GDScript:
			var gd_script: GDScript = loaded as GDScript
			if not gd_script.can_instantiate():
				errors.append("Autoload '%s' script cannot instantiate: %s" % [key, resolved_path])
				continue
			instance = gd_script.new()
		else:
			errors.append(
				"Autoload '%s' resolved to unsupported resource type: %s" % [key, resolved_path]
			)
			continue

		if instance == null:
			errors.append("Autoload '%s' failed to instantiate: %s" % [key, resolved_path])
			continue

		if instance is Node:
			(instance as Node).free()
		verified_count += 1

	print(
		(
			"FreshCloneBootCheck: Verified %d/%d project.godot autoload(s)."
			% [verified_count, autoload_keys.size()]
		)
	)


## Recursively discovers all non-addon, non-test .gd files and verifies clean compilation.
func _verify_all_scripts_parse(errors: PackedStringArray) -> void:
	var discovered: Array[String] = _gather_project_scripts(SCAN_ROOT_PATH, 0, errors)
	discovered.sort()
	if discovered.is_empty():
		errors.append("Recursive script discovery found 0 .gd files under res://.")
		return

	var verified_count: int = 0
	var excluded_count: int = 0
	for script_path: String in discovered:
		if EXCLUDED_SCRIPTS.has(script_path):
			excluded_count += 1
			continue
		var loaded: Resource = ResourceLoader.load(script_path)
		if not (loaded is GDScript):
			errors.append("Failed to load GDScript without stubs: " + script_path)
			continue
		var gd_script: GDScript = loaded as GDScript
		if not gd_script.can_instantiate():
			errors.append("GDScript failed to compile cleanly without stubs: " + script_path)
			continue
		verified_count += 1

	print(
		(
			"FreshCloneBootCheck: Verified %d clean-clone GDScript(s) (%d excluded)."
			% [verified_count, excluded_count]
		)
	)


## Recursively gathers .gd files under [param dir_path], skipping dot-dirs, addons/, and test/.
func _gather_project_scripts(
	dir_path: String, depth: int, errors: PackedStringArray
) -> Array[String]:
	var results: Array[String] = []
	if depth > MAX_SEARCH_DEPTH:
		errors.append("Maximum recursion depth exceeded while scanning: " + dir_path)
		return results

	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		errors.append("Failed to open directory during script discovery: " + dir_path)
		return results

	dir.list_dir_begin()
	var entry_name: String = dir.get_next()
	while entry_name != "":
		var full_path: String = dir_path.path_join(entry_name)
		if dir.current_is_dir():
			var skip_top_level: bool = depth == 0 and EXCLUDED_DIRS.has(entry_name)
			if not entry_name.begins_with(".") and not skip_top_level:
				results.append_array(_gather_project_scripts(full_path, depth + 1, errors))
		elif entry_name.ends_with(".gd"):
			results.append(full_path)
		entry_name = dir.get_next()
	dir.list_dir_end()
	return results


## Verifies every non-empty shader path in GlobalSettings.SCREEN_FILTER_REGISTRY exists on disk.
func _verify_screen_filter_shaders(errors: PackedStringArray) -> void:
	var settings_script: GDScript = ResourceLoader.load("res://core/global_settings.gd") as GDScript
	if settings_script == null:
		errors.append("Failed to load res://core/global_settings.gd for shader registry check.")
		return

	var raw_registry: Variant = settings_script.get(&"SCREEN_FILTER_REGISTRY")
	if not (raw_registry is Array):
		errors.append("GlobalSettings.SCREEN_FILTER_REGISTRY is missing or not an Array.")
		return

	var registry: Array = raw_registry as Array
	for item_var: Variant in registry:
		if not (item_var is Dictionary):
			continue
		var item: Dictionary = item_var as Dictionary
		var shader_path: String = String(item.get("path", ""))
		if shader_path.is_empty():
			continue
		if not FileAccess.file_exists(shader_path):
			errors.append("GlobalSettings screen filter shader missing on disk: " + shader_path)


## Verifies additional boot-critical UI scenes load and instantiate cleanly without stubs.
func _verify_boot_ui_scenes(errors: PackedStringArray) -> void:
	for scene_path: String in BOOT_CRITICAL_UI_SCENES:
		if not FileAccess.file_exists(scene_path):
			errors.append("Boot-critical UI scene missing on disk: " + scene_path)
			continue
		var packed: PackedScene = ResourceLoader.load(scene_path) as PackedScene
		if packed == null:
			errors.append("Failed to load boot-critical UI scene: " + scene_path)
			continue
		var instance: Node = packed.instantiate()
		if instance == null:
			errors.append("Failed to instantiate boot-critical UI scene: " + scene_path)
			continue
		instance.free()
	print(
		(
			"FreshCloneBootCheck: Verified %d additional boot-critical UI scene(s)."
			% BOOT_CRITICAL_UI_SCENES.size()
		)
	)


## Verifies map_loader.tscn loads cleanly and routes to sdk_starter.tscn on fresh clones.
func _verify_testbed_loader(errors: PackedStringArray) -> void:
	var loader_packed: PackedScene = load("res://levels/map_loader.tscn") as PackedScene
	if loader_packed == null:
		errors.append("Failed to load res://levels/map_loader.tscn.")
		return

	var loader_node: Node = loader_packed.instantiate()
	var loader_script: Script = loader_node.get_script() as Script
	if loader_script == null or loader_script.resource_path != "res://levels/map_loader.gd":
		errors.append("map_loader.tscn root does not instantiate MapLoader.")
		if is_instance_valid(loader_node):
			loader_node.free()
		return

	if AssetAvailability.has_full_production_assets():
		errors.append("Fresh clone unexpectedly reported full production assets present.")

	var resolved: String = String(loader_node.call(&"resolve_launch_scene_path"))
	if resolved != "res://levels/sdk_starter.tscn":
		errors.append("Expected sdk_starter launch path, got: " + resolved)

	var release_path: String = String(loader_node.call(&"resolve_boot_scene_path", false))
	if release_path != "res://ui/main_menu.tscn":
		errors.append("Expected release boot path res://ui/main_menu.tscn, got: " + release_path)

	loader_node.free()


## Verifies ui/main_menu.tscn has no gitignored texture dependencies and instantiates cleanly.
func _verify_main_menu_scene(errors: PackedStringArray) -> void:
	var menu_path: String = "res://ui/main_menu.tscn"
	var deps: PackedStringArray = ResourceLoader.get_dependencies(menu_path)
	for dep: String in deps:
		if dep.contains("Key_art.PNG") or dep.contains("MainMenuPlate.png"):
			errors.append("ui/main_menu.tscn must not hard-reference gitignored texture: " + dep)

	var menu_packed: PackedScene = load(menu_path) as PackedScene
	if menu_packed == null:
		errors.append("Failed to load res://ui/main_menu.tscn.")
		return

	var menu_node: Node = menu_packed.instantiate()
	if menu_node == null:
		errors.append("Failed to instantiate res://ui/main_menu.tscn.")
		return

	var bg_panel: Panel = menu_node.get_node_or_null("Background") as Panel
	if bg_panel == null:
		errors.append("ui/main_menu.tscn is missing Background Panel.")
	elif bg_panel.get_theme_stylebox(&"panel") == null:
		errors.append("ui/main_menu.tscn Background Panel is missing a fallback stylebox.")

	var plate: TextureRect = (
		menu_node.get_node_or_null("PlateCenterContainer/MarginContainer/PlateContainer/MetalPlate")
		as TextureRect
	)
	if plate == null:
		errors.append("ui/main_menu.tscn is missing MetalPlate TextureRect.")

	menu_node.free()


## Verifies levels/sdk_starter.tscn mounted Player, UI, IndustrialDoor, and lighting.
func _verify_starter_scene(errors: PackedStringArray) -> void:
	if not is_instance_valid(_starter_node):
		errors.append("Starter scene node is not valid.")
		return

	var player_node: Node = _starter_node.get_node_or_null("Player")
	var player_script: Script = player_node.get_script() as Script if player_node != null else null
	if player_script == null or player_script.resource_path != "res://player/player.gd":
		errors.append("sdk_starter.tscn must contain a Player at node 'Player'.")
	else:
		var camera: Node = player_node.get_node_or_null("Head/Eyes/Camera3D")
		if not (camera is Camera3D):
			errors.append("Player is missing Head/Eyes/Camera3D.")
		var ui_node: Node = player_node.get_node_or_null("UI")
		var ui_script: Script = ui_node.get_script() as Script if ui_node != null else null
		if ui_script == null or ui_script.resource_path != "res://ui/ui.gd":
			errors.append("Player is missing UIController at node 'UI'.")

	var door_node: Node = _starter_node.get_node_or_null("IndustrialDoor")
	var door_script: Script = door_node.get_script() as Script if door_node != null else null
	if door_script == null or door_script.resource_path != "res://interactables/industrial_door.gd":
		errors.append("sdk_starter.tscn is missing IndustrialDoor.")
	else:
		var interact_comp: Node = door_node.get_node_or_null("InteractComponent")
		if interact_comp == null or not interact_comp.has_method(&"interact_with"):
			errors.append("IndustrialDoor is missing a valid InteractComponent child.")
		else:
			interact_comp.call(&"interact_with", player_node as CharacterBody3D)
			if not bool(door_node.get(&"is_open")):
				errors.append(
					"IndustrialDoor failed to toggle open via InteractComponent.interact_with()."
				)

	var ladder_node: Area3D = _starter_node.get_node_or_null("StarterLadder") as Area3D
	var ladder_script: Script = ladder_node.get_script() as Script if ladder_node != null else null
	if (
		ladder_script == null
		or ladder_script.resource_path != "res://interactables/dynamic_metal_ladder.gd"
	):
		errors.append("sdk_starter.tscn is missing StarterLadder with dynamic_metal_ladder.gd.")
	else:
		if (ladder_node.collision_mask & 2) == 0:
			errors.append("StarterLadder collision_mask must include player layer 2.")
		var ladder_col: CollisionShape3D = (
			ladder_node.get_node_or_null("CollisionShape3D") as CollisionShape3D
		)
		if (
			ladder_col == null
			or not (ladder_col.shape is BoxShape3D)
			or (ladder_col.shape as BoxShape3D).size.y <= 0.0
		):
			errors.append("StarterLadder is missing a valid root CollisionShape3D with BoxShape3D.")
		var ladder_height: float = float(ladder_node.get(&"ladder_height"))
		if ladder_node.global_position.y - ladder_height * 0.5 < -0.05:
			errors.append("StarterLadder extends below Floor (y < -0.05).")

	var world_env: WorldEnvironment = (
		_starter_node.get_node_or_null("WorldEnvironment") as WorldEnvironment
	)
	if (
		world_env == null
		or world_env.environment == null
		or world_env.environment.sky == null
		or not (world_env.environment.sky.sky_material is ProceduralSkyMaterial)
	):
		errors.append("sdk_starter.tscn WorldEnvironment must use ProceduralSkyMaterial.")

	var banner: CanvasLayer = _starter_node.get_node_or_null("FallbackBanner") as CanvasLayer
	var banner_script: Script = banner.get_script() as Script if banner != null else null
	if banner_script == null or banner_script.resource_path != "res://levels/fallback_banner.gd":
		errors.append("sdk_starter.tscn is missing FallbackStarterBanner.")
	else:
		if banner.process_mode != Node.PROCESS_MODE_ALWAYS:
			errors.append("FallbackBanner must use Node.PROCESS_MODE_ALWAYS.")
		if banner.layer >= 100:
			errors.append("FallbackBanner layer must be < 100 to stay below MainMenu.")
		var banner_margin: Control = banner.get_node_or_null("BannerMargin") as Control
		if banner_margin == null:
			errors.append("FallbackBanner is missing BannerMargin child.")
		else:
			paused = true
			if not banner.can_process():
				errors.append("FallbackBanner must remain active while SceneTree is paused.")
			banner.call(&"_process", 0.0)
			if banner_margin.visible:
				errors.append("FallbackBanner BannerMargin must hide while SceneTree is paused.")
			paused = false
			banner.call(&"_process", 0.0)
			if not banner_margin.visible:
				errors.append("FallbackBanner BannerMargin must reappear after unpausing.")

			var dismiss_key_val: Key = int(banner.get(&"dismiss_key")) as Key
			var dismiss_event: InputEventKey = InputEventKey.new()
			dismiss_event.pressed = true
			dismiss_event.keycode = dismiss_key_val
			banner.call(&"_unhandled_input", dismiss_event)
			if banner_margin.visible:
				errors.append("FallbackBanner dismiss_key failed to hide BannerMargin.")
			banner.call(&"_unhandled_input", dismiss_event)
			if not banner_margin.visible:
				errors.append("FallbackBanner dismiss_key failed to restore BannerMargin.")

			var hide_buttons: Array[Node] = banner.find_children("", "Button", true, false)
			var dismissed: bool = false
			for btn_node: Node in hide_buttons:
				var btn: Button = btn_node as Button
				if btn != null and btn.text == "Hide":
					btn.pressed.emit()
					dismissed = true
					break
			if not dismissed or banner_margin.visible:
				errors.append("FallbackBanner Hide button failed to hide BannerMargin.")
