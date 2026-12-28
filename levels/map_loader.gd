## Boot router launching the configured dev map in debug builds or main menu in release.
class_name MapLoader
extends Node

## Default monolithic dev map used when [member dev_map_path] is unbaked or absent.
const DEFAULT_MONOLITHIC_DEV_MAP_PATH: String = "res://levels/testbed.tscn"

## Self-contained starter scene used when optional full production assets are absent.
const DEFAULT_FALLBACK_SCENE_PATH: String = "res://levels/sdk_starter.tscn"

## Main menu scene launched when running an exported release build as the main scene.
const DEFAULT_RELEASE_SCENE_PATH: String = "res://ui/main_menu.tscn"

## Default map launched in debug builds and via the F5 shortcut.
@export_file("*.tscn", "*.scn") var dev_map_path: String = "res://levels/testbed.tscn"

## Optional chapter/spawn anchor ID used when [member dev_map_path] is a partitioned world.
@export var dev_spawn_anchor: StringName = &""

## Self-contained fallback scene launched when full production assets are absent.
@export_file("*.tscn", "*.scn") var fallback_scene_path: String = DEFAULT_FALLBACK_SCENE_PATH

## Main menu scene path launched when running as the main scene in exported release builds.
@export_file("*.tscn", "*.scn") var release_scene_path: String = DEFAULT_RELEASE_SCENE_PATH

## If true, automatically boots into [member dev_map_path] when running in debug mode.
@export var auto_launch_in_debug: bool = true


## Registers dev map settings with [FastLevelLoader] and dispatches boot routing.
func _ready() -> void:
	if is_instance_valid(FastLevelLoader):
		var resolved_dev: String = (
			dev_map_path
			if not dev_map_path.is_empty() and ResourceLoader.exists(dev_map_path)
			else DEFAULT_MONOLITHIC_DEV_MAP_PATH
		)
		FastLevelLoader.register_dev_map(resolved_dev, dev_spawn_anchor, fallback_scene_path)

	var is_main_scene: bool = _is_direct_main_scene()
	if should_auto_launch(
		OS.is_debug_build(), is_main_scene, AssetAvailability.has_debug_auto_launch_flag()
	):
		print("MapLoader: Fast-booting dev map.")
		_launch_target.call_deferred(resolve_launch_scene_path(), dev_spawn_anchor)
	elif not OS.is_debug_build() and is_main_scene:
		print("MapLoader: Routing release build to main menu.")
		_launch_target.call_deferred(resolve_boot_scene_path(false), &"")


## Resolves the target level path based on whether full production assets are installed.
func resolve_launch_scene_path() -> String:
	if AssetAvailability.has_full_production_assets() and not dev_map_path.is_empty():
		if ResourceLoader.exists(dev_map_path):
			return dev_map_path
		if ResourceLoader.exists(DEFAULT_MONOLITHIC_DEV_MAP_PATH):
			return DEFAULT_MONOLITHIC_DEV_MAP_PATH
	return fallback_scene_path


## Resolves the boot target scene for debug runs or exported release builds.
func resolve_boot_scene_path(is_debug_build: bool = OS.is_debug_build()) -> String:
	if not is_debug_build:
		return (
			release_scene_path if not release_scene_path.is_empty() else DEFAULT_RELEASE_SCENE_PATH
		)
	return resolve_launch_scene_path()


## Returns true when auto-launch is permitted (debug builds only, direct launch or opt-in flag).
func should_auto_launch(
	is_debug: bool = OS.is_debug_build(),
	is_direct_launch: bool = _is_direct_main_scene(),
	has_flag: bool = AssetAvailability.has_debug_auto_launch_flag(),
) -> bool:
	if not is_debug or not auto_launch_in_debug:
		return false
	return is_direct_launch or has_flag


## Returns true when this loader is running as the direct current scene of the [SceneTree].
func _is_direct_main_scene() -> bool:
	var tree: SceneTree = get_tree()
	return is_instance_valid(tree) and tree.current_scene == self


## Dispatches the resolved scene through [FastLevelLoader] with direct SceneTree fallback.
func _launch_target(scene_path: String, anchor_id: StringName) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if scene_path.is_empty():
		push_error("MapLoader: No launch scene path configured!")
		return
	if is_instance_valid(FastLevelLoader):
		FastLevelLoader.load_scene_fast(scene_path, anchor_id)
		return
	var err: Error = get_tree().change_scene_to_file(scene_path)
	if err != OK:
		push_error("MapLoader: Failed to change scene to " + scene_path)
