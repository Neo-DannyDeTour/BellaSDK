## Headless CI verification script validating a fresh-clone boot without asset stubs.
extends SceneTree

## Exit code returned when any fresh-clone boot invariant fails.
const EXIT_FAILURE: int = 1

## Core scripts that previously held broken compile-time preload() calls or optional refs.
const CORE_SCRIPTS_TO_PARSE: PackedStringArray = [
	"res://core/asset_resolver.gd",
	"res://core/audio/sonar_manager.gd",
	"res://core/console/console_cheat_commands.gd",
	"res://enemies/dark_man/dark_man_visuals.gd",
	"res://enemies/imp/imp.gd",
	"res://enemies/imp/imp_homing_orb.gd",
	"res://environment/dynamic_ocean/ocean.gd",
	"res://environment/supply_shell.gd",
	"res://interactables/door_exit_interactable.gd",
	"res://interactables/drop_ladder.gd",
	"res://interactables/dynamic_metal_ladder.gd",
	"res://interactables/emergency_vent_button.gd",
	"res://interactables/floor_grate_door.gd",
	"res://interactables/hand_winch.gd",
	"res://interactables/health_dispenser.gd",
	"res://interactables/industrial_door.gd",
	"res://interactables/mannequin_ragdoll.gd",
	"res://interactables/metro_hermetic_gate.gd",
	"res://interactables/ui_circle_keypad.gd",
	"res://player/flashlight_controller.gd",
	"res://player/footstep_manager.gd",
	"res://player/player.gd",
	"res://player/player_interaction_scanner.gd",
	"res://props/ventilator_neon_plaque/ventilator_neon_plaque.gd",
	"res://ui/InputHelper.gd",
	"res://ui/crosshair_hud.gd",
	"res://ui/death_screen.gd",
	"res://ui/notification_hud.gd",
	"res://ui/player_status_hud.gd",
	"res://weapons/shephard_wrench/shephard_wrench.gd",
]

## Tracks whether the post-ready verification pass has already run.
var _verified: bool = false

## Reference to the instantiated starter scene while waiting for _ready().
var _starter_node: Node = null


## Validates project settings, core script parsing, and mounts levels/sdk_starter.tscn.
func _initialize() -> void:
	var errors: PackedStringArray = PackedStringArray()
	_verify_project_settings(errors)
	_verify_core_scripts_parse(errors)
	_verify_testbed_loader(errors)
	_verify_main_menu_scene(errors)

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
	if splash_path != "res://assets/Bella_SDK_Logo.svg" or not FileAccess.file_exists(splash_path):
		errors.append("Invalid boot_splash/image: " + splash_path)

	var linux_driver: String = String(
		ProjectSettings.get_setting("display/display_server/driver.linuxbsd", "")
	)
	if linux_driver == "wayland":
		errors.append("Hardcoded display_server/driver.linuxbsd='wayland' must be removed.")

	for forbidden_autoload: String in ["HumanizerAPI", "ARKitSingleton"]:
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
		"res://addons/gut/plugin.cfg",
		"res://addons/humanizer/plugin.cfg",
	]:
		if plugins.has(forbidden_plugin):
			errors.append("Gitignored editor plugin must not be enabled: " + forbidden_plugin)


## Verifies all core scripts compile cleanly without external assets or synthetic stubs.
func _verify_core_scripts_parse(errors: PackedStringArray) -> void:
	for script_path: String in CORE_SCRIPTS_TO_PARSE:
		var loaded: Resource = ResourceLoader.load(script_path)
		if not (loaded is GDScript):
			errors.append("Failed to load GDScript without stubs: " + script_path)
			continue
		var gd_script: GDScript = loaded as GDScript
		if not gd_script.can_instantiate():
			errors.append("GDScript failed to compile cleanly without stubs: " + script_path)


## Verifies testbed_loader.tscn loads cleanly and routes to sdk_starter.tscn on fresh clones.
func _verify_testbed_loader(errors: PackedStringArray) -> void:
	var loader_packed: PackedScene = load("res://levels/testbed_loader.tscn") as PackedScene
	if loader_packed == null:
		errors.append("Failed to load res://levels/testbed_loader.tscn.")
		return

	var loader_node: Node = loader_packed.instantiate()
	var loader_script: Script = loader_node.get_script() as Script
	if loader_script == null or loader_script.resource_path != "res://levels/testbed_loader.gd":
		errors.append("testbed_loader.tscn root does not instantiate DevTestbedLoader.")
		if is_instance_valid(loader_node):
			loader_node.free()
		return

	if loader_node.call(&"has_full_production_assets"):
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
		door_node.call(&"interact", player_node as Node3D)
		if not bool(door_node.get(&"is_open")):
			errors.append("IndustrialDoor failed to toggle open on interact().")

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

	var banner: Node = _starter_node.get_node_or_null("FallbackBanner")
	var banner_script: Script = banner.get_script() as Script if banner != null else null
	if banner_script == null or banner_script.resource_path != "res://levels/fallback_banner.gd":
		errors.append("sdk_starter.tscn is missing FallbackStarterBanner.")
