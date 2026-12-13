## Headless CI verification script validating a fresh-clone boot without asset stubs.
extends SceneTree

## Exit code returned when any fresh-clone boot invariant fails.
const EXIT_FAILURE: int = 1

## Tracks whether the post-ready verification pass has already run.
var _verified: bool = false

## Reference to the instantiated fallback scene while waiting for _ready().
var _fallback_node: Node = null


## Validates project settings and mounts the fallback scene for post-ready checks.
func _initialize() -> void:
	var errors: PackedStringArray = PackedStringArray()
	_verify_project_settings(errors)
	_verify_testbed_loader(errors)

	var fallback_packed: PackedScene = load("res://levels/fallback_blockout.tscn") as PackedScene
	if fallback_packed == null:
		errors.append("Failed to load res://levels/fallback_blockout.tscn.")
	else:
		_fallback_node = fallback_packed.instantiate()
		if _fallback_node == null:
			errors.append("Failed to instantiate res://levels/fallback_blockout.tscn.")
		else:
			root.add_child(_fallback_node)

	if not errors.is_empty():
		for err_msg: String in errors:
			push_error("FreshCloneBootCheck: " + err_msg)
		quit(EXIT_FAILURE)
		return


## Runs post-ready verification on the first frame after ProceduralBlockout._ready() executes.
func _process(_delta: float) -> bool:
	if _verified:
		return true
	_verified = true

	var errors: PackedStringArray = PackedStringArray()
	_verify_fallback_scene(errors)

	if is_instance_valid(_fallback_node):
		_fallback_node.queue_free()

	if not errors.is_empty():
		for err_msg: String in errors:
			push_error("FreshCloneBootCheck: " + err_msg)
		quit(EXIT_FAILURE)
		return true

	print("FreshCloneBootCheck: All fresh-clone boot checks passed.")
	quit(0)
	return true


## Checks project.godot for Godot 4.7, valid splash, auto Linux driver, and decoupled addons.
func _verify_project_settings(errors: PackedStringArray) -> void:
	var raw_features: Variant = ProjectSettings.get_setting("application/config/features", [])
	var features: PackedStringArray = (
		raw_features as PackedStringArray
		if raw_features is PackedStringArray
		else PackedStringArray()
	)
	if not features.has("4.7"):
		errors.append("Expected application/config/features to include '4.7'.")

	var splash_path: String = String(
		ProjectSettings.get_setting("application/boot_splash/image", "")
	)
	if splash_path != "res://assets/Bella_SDK_Logo.svg" or not FileAccess.file_exists(splash_path):
		errors.append("Invalid boot_splash/image: " + splash_path)

	var linux_driver: String = String(
		ProjectSettings.get_setting("display/display_server/driver.linuxbsd", "")
	)
	if linux_driver == "wayland":
		errors.append("Hardcoded display_server/driver.linuxbsd='wayland' must be removed.")

	for forbidden_autoload: String in ["HumanizerAPI"]:
		if ProjectSettings.has_setting("autoload/" + forbidden_autoload):
			errors.append(
				(
					"Gitignored autoload '%s' must not be required in project.godot."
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
		"res://addons/gut/plugin.cfg",
		"res://addons/humanizer/plugin.cfg",
	]:
		if plugins.has(forbidden_plugin):
			errors.append("Gitignored editor plugin must not be enabled: " + forbidden_plugin)


## Verifies testbed_loader.tscn loads cleanly and routes to fallback_blockout.tscn on fresh clones.
func _verify_testbed_loader(errors: PackedStringArray) -> void:
	var loader_packed: PackedScene = load("res://levels/testbed_loader.tscn") as PackedScene
	if loader_packed == null:
		errors.append("Failed to load res://levels/testbed_loader.tscn.")
		return

	var loader_node: Node = loader_packed.instantiate()
	if not (loader_node is DevTestbedLoader):
		errors.append("testbed_loader.tscn root does not instantiate DevTestbedLoader.")
		if is_instance_valid(loader_node):
			loader_node.free()
		return

	var loader: DevTestbedLoader = loader_node as DevTestbedLoader
	if DevTestbedLoader.has_full_production_assets():
		errors.append("Fresh clone unexpectedly reported full production assets present.")

	var resolved: String = loader.resolve_launch_scene_path()
	if resolved != "res://levels/fallback_blockout.tscn":
		errors.append("Expected fallback launch path, got: " + resolved)

	loader.free()


## Verifies levels/fallback_blockout.tscn generated rooms and mounted FallbackPlayer.
func _verify_fallback_scene(errors: PackedStringArray) -> void:
	if not is_instance_valid(_fallback_node):
		errors.append("Fallback scene node is not valid.")
		return

	if not (_fallback_node is ProceduralBlockout):
		errors.append("fallback_blockout.tscn root must be ProceduralBlockout.")
		return

	var blockout: ProceduralBlockout = _fallback_node as ProceduralBlockout

	var raw_grid: Variant = blockout.get(&"_grid")
	var grid: Dictionary = raw_grid if raw_grid is Dictionary else {}
	if grid.is_empty():
		errors.append("ProceduralBlockout generated an empty grid in fallback_blockout.tscn.")

	var player_node: Node = blockout.get_node_or_null("Player")
	if not (player_node is FallbackPlayer):
		errors.append("fallback_blockout.tscn must contain a FallbackPlayer at node 'Player'.")
	else:
		var camera: Node = player_node.get_node_or_null("Head/Camera3D")
		if not (camera is Camera3D):
			errors.append("FallbackPlayer is missing Head/Camera3D.")

	var world_env: WorldEnvironment = (
		blockout.get_node_or_null("WorldEnvironment") as WorldEnvironment
	)
	if (
		world_env == null
		or world_env.environment == null
		or world_env.environment.sky == null
		or not (world_env.environment.sky.sky_material is ProceduralSkyMaterial)
	):
		errors.append("fallback_blockout.tscn WorldEnvironment must use ProceduralSkyMaterial.")

	var banner: Node = blockout.get_node_or_null("FallbackBanner")
	if not (banner is FallbackStarterBanner):
		errors.append("fallback_blockout.tscn is missing FallbackStarterBanner.")
