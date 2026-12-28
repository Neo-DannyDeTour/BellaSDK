## Unit tests verifying [FastLevelLoader] caching, error recovery, hotkeys, and soft reset.
class_name TestFastLevelLoader
extends GutTest


func before_each() -> void:
	FastLevelLoader.dismiss_error_overlay()
	FastLevelLoader.clear_scene_cache()
	FastLevelLoader.fade_duration = 0.0


func after_each() -> void:
	FastLevelLoader.dismiss_error_overlay()
	FastLevelLoader.clear_scene_cache()
	FastLevelLoader.fade_duration = FastLevelLoader.DEFAULT_FADE_DURATION


## Verifies missing scene paths enter ERROR state, restore cursor, and emit load_failed.
func test_missing_path_enters_error_state_and_recovers() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	watch_signals(FastLevelLoader)

	var bad_path: String = "res://levels/does_not_exist_fast_loader_test.tscn"
	FastLevelLoader.load_scene_fast(bad_path)
	assert_push_error_count(1)

	assert_eq(FastLevelLoader.get_state(), FastLevelLoader.LoadState.ERROR)
	assert_false(FastLevelLoader.is_loading())
	assert_signal_emitted(FastLevelLoader, &"load_failed")
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)

	var overlay: Control = FastLevelLoader.get_node_or_null("FastLoaderErrorOverlay") as Control
	assert_not_null(overlay)
	assert_true(overlay.visible)

	FastLevelLoader.dismiss_error_overlay()
	assert_eq(FastLevelLoader.get_state(), FastLevelLoader.LoadState.IDLE)
	assert_false(overlay.visible)


## Verifies register_dev_map updates F5 dev map target, anchor, and fallback paths.
func test_register_dev_map_updates_configuration() -> void:
	var prev_map: String = FastLevelLoader.dev_map_path
	var prev_anchor: StringName = FastLevelLoader.dev_spawn_anchor
	var prev_fallback: String = FastLevelLoader.fallback_scene_path

	(
		FastLevelLoader
		. register_dev_map(
			"res://levels/game_test.tscn",
			&"park_hub",
			"res://levels/fallback_blockout.tscn",
		)
	)
	assert_eq(FastLevelLoader.dev_map_path, "res://levels/game_test.tscn")
	assert_eq(FastLevelLoader.dev_spawn_anchor, &"park_hub")
	assert_eq(FastLevelLoader.fallback_scene_path, "res://levels/fallback_blockout.tscn")

	FastLevelLoader.register_dev_map(prev_map, prev_anchor, prev_fallback)


## Verifies bounded RAM scene cache evicts oldest entry past MAX_CACHED_SCENES.
func test_scene_cache_is_bounded() -> void:
	for i: int in range(FastLevelLoader.MAX_CACHED_SCENES + 2):
		var packed: PackedScene = PackedScene.new()
		FastLevelLoader._cache_scene("res://fake/scene_%d.tscn" % i, packed)

	assert_false(FastLevelLoader.is_scene_cached("res://fake/scene_0.tscn"))
	assert_false(FastLevelLoader.is_scene_cached("res://fake/scene_1.tscn"))
	assert_true(
		FastLevelLoader.is_scene_cached(
			"res://fake/scene_%d.tscn" % (FastLevelLoader.MAX_CACHED_SCENES + 1)
		)
	)
