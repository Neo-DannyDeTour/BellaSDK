## Unit tests verifying [MapLoader] clean-clone fallback, release routing, and dev map override.
class_name TestMapLoaderFallback
extends GutTest


## Subclass of [LoadingScreen] counting [_has_full_production_assets] calls across frames.
class CountingAssetLoadingScreen:
	extends LoadingScreen

	var asset_check_calls: int = 0
	var simulate_full_assets: bool = false

	func _ready() -> void:
		set_process(false)

	func _has_full_production_assets() -> bool:
		asset_check_calls += 1
		return simulate_full_assets

	func _abort_transition(_user_reason: String, _internal_detail: String = "") -> void:
		return


func before_each() -> void:
	AssetAvailability.reset_asset_detection_cache()


func after_each() -> void:
	AssetAvailability.reset_asset_detection_cache()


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


## Verifies default calls cache their boolean result and reset_asset_detection_cache() re-evaluates.
func test_default_asset_check_caches_result_and_resets() -> void:
	assert_eq(
		AssetAvailability._cached_full_assets_result,
		-1,
		"Cache must start unset after reset_asset_detection_cache().",
	)

	var actual_result: bool = AssetAvailability.has_full_production_assets()
	var expected_cached_int: int = 1 if actual_result else 0
	assert_eq(
		AssetAvailability._cached_full_assets_result,
		expected_cached_int,
		"Default call must populate _cached_full_assets_result.",
	)

	# Flip the cached int to prove subsequent default calls reuse the cache without re-reading disk.
	AssetAvailability._cached_full_assets_result = 0 if actual_result else 1
	assert_eq(
		AssetAvailability.has_full_production_assets(),
		not actual_result,
		"Subsequent default calls must return the cached boolean.",
	)

	# Resetting the cache must force re-evaluation against disk.
	AssetAvailability.reset_asset_detection_cache()
	assert_eq(
		AssetAvailability._cached_full_assets_result,
		-1,
		"reset_asset_detection_cache() must clear _cached_full_assets_result to -1.",
	)
	assert_eq(
		AssetAvailability.has_full_production_assets(),
		actual_result,
		"Default call after reset must re-evaluate from disk.",
	)


## Verifies custom-argument calls always inspect disk immediately without touching default cache.
func test_custom_arguments_bypass_cache_and_reflect_mutations() -> void:
	var sentinel_path: String = "user://test_asset_cache_sentinel.tscn"
	var ledger_path: String = "user://test_asset_cache_ledger.json"
	var custom_sentinels: PackedStringArray = PackedStringArray([sentinel_path])

	# Prime default cache to ensure custom calls neither read nor overwrite it.
	var default_result: bool = AssetAvailability.has_full_production_assets()
	var cached_before: int = AssetAvailability._cached_full_assets_result

	_remove_user_file(sentinel_path)
	_remove_user_file(ledger_path)

	# 1. Missing sentinel file -> false.
	assert_false(
		AssetAvailability.has_full_production_assets(custom_sentinels, ledger_path),
		"Missing custom sentinel must return false.",
	)

	# 2. Valid non-stub scene payload -> true.
	_write_text_file(sentinel_path, '[gd_scene format=3]\n[node name="RealScene" type="Node3D"]\n')
	assert_true(
		AssetAvailability.has_full_production_assets(custom_sentinels, ledger_path),
		"Valid custom sentinel must immediately return true without cache reset.",
	)

	# 3. Overwritten with synthetic dummy stub marker -> false.
	_write_text_file(
		sentinel_path,
		"[gd_scene format=3]\n" + AssetAvailability.DUMMY_TSCN_MARKER + "\n",
	)
	assert_false(
		AssetAvailability.has_full_production_assets(custom_sentinels, ledger_path),
		"Synthetic dummy stub mutation must immediately return false.",
	)

	# 4. Restored to valid payload, then marked as active stub in custom ledger -> false.
	_write_text_file(sentinel_path, '[gd_scene format=3]\n[node name="RealScene" type="Node3D"]\n')
	var sha256: String = FileAccess.get_sha256(sentinel_path)
	var ledger_json: String = JSON.stringify({"files": {sentinel_path: {"sha256": sha256}}})
	_write_text_file(ledger_path, ledger_json)
	assert_false(
		AssetAvailability.has_full_production_assets(custom_sentinels, ledger_path),
		"Active ledger stub mutation must immediately return false.",
	)

	# 5. Replacing sentinel so hash no longer matches ledger -> true.
	_write_text_file(
		sentinel_path,
		'[gd_scene format=3]\n[node name="UpdatedProductionScene" type="Node3D"]\n',
	)
	assert_true(
		AssetAvailability.has_full_production_assets(custom_sentinels, ledger_path),
		"Replacing stubbed file with new payload must immediately return true.",
	)

	assert_eq(
		AssetAvailability._cached_full_assets_result,
		cached_before,
		"Custom-argument calls must not mutate the default cache.",
	)
	assert_eq(
		AssetAvailability.has_full_production_assets(),
		default_result,
		"Default cached result must remain intact after custom-argument calls.",
	)

	_remove_user_file(sentinel_path)
	_remove_user_file(ledger_path)


## Verifies 100 repeated default calls are measurably faster when served from the cache.
func test_repeated_default_asset_checks_show_clear_speedup() -> void:
	const ITERATIONS: int = 100

	var uncached_start: int = Time.get_ticks_usec()
	var uncached_result: bool = false
	for _i: int in range(ITERATIONS):
		AssetAvailability.reset_asset_detection_cache()
		uncached_result = AssetAvailability.has_full_production_assets()
	var uncached_elapsed: int = Time.get_ticks_usec() - uncached_start

	# Warm cache once, then measure 100 cached lookups.
	AssetAvailability.reset_asset_detection_cache()
	var warmed_result: bool = AssetAvailability.has_full_production_assets()
	var cached_start: int = Time.get_ticks_usec()
	var cached_result: bool = warmed_result
	for _i: int in range(ITERATIONS):
		cached_result = AssetAvailability.has_full_production_assets()
	var cached_elapsed: int = Time.get_ticks_usec() - cached_start

	assert_eq(
		cached_result,
		uncached_result,
		"Cached and uncached default checks must return the same boolean.",
	)
	assert_lt(
		cached_elapsed,
		uncached_elapsed,
		(
			"100 cached default calls (%d us) must be faster than 100 uncached calls (%d us)."
			% [cached_elapsed, uncached_elapsed]
		),
	)


## Verifies LoadingScreen._process() evaluates _has_full_production_assets() once per transition.
func test_loading_screen_process_reuses_cached_full_assets_state() -> void:
	var loader: CountingAssetLoadingScreen = CountingAssetLoadingScreen.new()
	loader.simulate_full_assets = true
	loader._is_frames_loaded = true
	loader._is_animation_finished = true
	loader._is_resource_loaded = false
	loader.level_scene_path = ""
	_attach_loading_screen_children(loader)
	add_child_autofree(loader)

	# _ready() was bypassed by the test subclass; first _process() lazily caches the state.
	for _frame: int in range(5):
		loader._process(0.016)

	assert_eq(
		loader.asset_check_calls,
		1,
		"LoadingScreen._process() must lazily compute full-asset state once across frames.",
	)

	# When _transition_full_assets_state is already initialized (as in _ready()), _process() skips.
	var primed_loader: CountingAssetLoadingScreen = CountingAssetLoadingScreen.new()
	primed_loader.simulate_full_assets = false
	primed_loader._transition_full_assets_state = 0
	primed_loader._is_frames_loaded = true
	primed_loader._is_animation_finished = true
	primed_loader._is_resource_loaded = false
	primed_loader.level_scene_path = ""
	_attach_loading_screen_children(primed_loader)
	add_child_autofree(primed_loader)

	for _frame: int in range(5):
		primed_loader._process(0.016)

	assert_eq(
		primed_loader.asset_check_calls,
		0,
		"LoadingScreen._process() must not re-query _has_full_production_assets() once primed.",
	)


func _attach_loading_screen_children(loader: LoadingScreen) -> void:
	var visual_root: Control = Control.new()
	visual_root.name = "VisualRoot"
	loader.add_child(visual_root)

	var static_splash: TextureRect = TextureRect.new()
	static_splash.name = "StaticSplash"
	visual_root.add_child(static_splash)

	var center: CenterContainer = CenterContainer.new()
	center.name = "CenterContainer"
	visual_root.add_child(center)

	var anchor: Control = Control.new()
	anchor.name = "SpriteAnchor"
	center.add_child(anchor)

	var anim: AnimatedSprite2D = AnimatedSprite2D.new()
	anim.name = "AnimatedSprite2D"
	anchor.add_child(anim)

	var pbar: ProgressBar = ProgressBar.new()
	pbar.name = "ProgressBar"
	anchor.add_child(pbar)

	var audio: AudioStreamPlayer = AudioStreamPlayer.new()
	audio.name = "AudioStreamPlayer"
	visual_root.add_child(audio)


func _write_text_file(path: String, content: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	assert_not_null(file, "Failed to open temporary test file for writing: " + path)
	if file != null:
		file.store_string(content)
		file.close()


func _remove_user_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
