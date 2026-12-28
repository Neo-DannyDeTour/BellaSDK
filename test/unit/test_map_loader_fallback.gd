## Unit tests verifying [MapLoader] clean-clone fallback, release routing, and dev map override.
class_name TestMapLoaderFallback
extends GutTest


## Verifies default dev_map_path points to testbed.tscn and fallback points to sdk_starter.tscn.
func test_map_loader_default_paths() -> void:
	var loader: MapLoader = MapLoader.new()
	assert_eq(loader.dev_map_path, "res://levels/testbed.tscn")
	assert_eq(loader.fallback_scene_path, "res://levels/sdk_starter.tscn")
	assert_eq(loader.release_scene_path, "res://ui/main_menu.tscn")
	assert_true(loader.auto_launch_in_debug)
	loader.free()


## Verifies release builds always route to release_scene_path regardless of assets.
func test_release_boot_routes_to_main_menu() -> void:
	var loader: MapLoader = MapLoader.new()
	assert_eq(loader.resolve_boot_scene_path(false), "res://ui/main_menu.tscn")
	loader.free()


## Verifies debug launch resolves to dev_map_path with full assets or fallback on clean clones.
func test_debug_launch_respects_asset_availability() -> void:
	var loader: MapLoader = MapLoader.new()
	loader.dev_map_path = "res://levels/game_test.tscn"
	loader.fallback_scene_path = "res://levels/sdk_starter.tscn"

	var expected: String = (
		loader.dev_map_path
		if AssetAvailability.has_full_production_assets()
		else loader.fallback_scene_path
	)
	assert_eq(loader.resolve_launch_scene_path(), expected)
	loader.free()


## Verifies missing partitioned dev_map_path falls back to monolithic testbed.tscn.
func test_missing_dev_map_falls_back_to_monolithic_testbed() -> void:
	var loader: MapLoader = MapLoader.new()
	loader.dev_map_path = "res://levels/does_not_exist_partitioned.tscn"
	loader.fallback_scene_path = "res://levels/sdk_starter.tscn"

	var expected: String = (
		MapLoader.DEFAULT_MONOLITHIC_DEV_MAP_PATH
		if AssetAvailability.has_full_production_assets()
		else loader.fallback_scene_path
	)
	assert_eq(loader.resolve_launch_scene_path(), expected)
	loader.free()


## Verifies [AssetAvailability] sentinel check returns false for missing files.
func test_asset_availability_detects_missing_sentinels() -> void:
	var missing: PackedStringArray = PackedStringArray(["res://assets/does_not_exist_xyz.glb"])
	assert_false(AssetAvailability.has_full_production_assets(missing, ""))


## Verifies [AssetAvailability] CLI flag detection for debug auto-launch.
func test_asset_availability_debug_flag_detection() -> void:
	assert_false(
		AssetAvailability.has_debug_auto_launch_flag(
			PackedStringArray(["--headless"]), PackedStringArray([])
		)
	)
	assert_true(
		AssetAvailability.has_debug_auto_launch_flag(
			PackedStringArray(["--testbed"]), PackedStringArray([])
		)
	)
	assert_true(
		AssetAvailability.has_debug_auto_launch_flag(
			PackedStringArray([]), PackedStringArray(["--auto-launch-testbed"])
		)
	)
