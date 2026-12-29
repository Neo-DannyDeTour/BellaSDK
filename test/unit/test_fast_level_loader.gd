## Unit tests verifying [FastLevelLoader] caching, error recovery, hotkeys, and soft reset.
class_name TestFastLevelLoader
extends GutTest

var _temp_files: Array[String] = []


func before_each() -> void:
	FastLevelLoader.dismiss_error_overlay()
	FastLevelLoader.clear_scene_cache()
	FastLevelLoader.fade_duration = 0.0


func after_each() -> void:
	clear_signal_watcher()
	FastLevelLoader.dismiss_error_overlay()
	FastLevelLoader.clear_scene_cache()
	FastLevelLoader.fade_duration = FastLevelLoader.DEFAULT_FADE_DURATION
	for path: String in _temp_files:
		var abs_path: String = ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(abs_path)
	_temp_files.clear()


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


## Helper creating an isolated FastLevelLoader instance attached to the test scene tree.
func _make_isolated_loader() -> CanvasLayer:
	var loader_script: GDScript = load("res://core/fast_level_loader.gd") as GDScript
	assert_not_null(loader_script)
	var loader: CanvasLayer = loader_script.new() as CanvasLayer
	loader.set(&"fade_duration", 0.0)
	add_child_autofree(loader)
	return loader


## Helper creating a minimal partitioned world scene with a Player and WorldPartitionManager.
func _make_partitioned_world(anchor_id: StringName, anchor_xform: Transform3D) -> Dictionary:
	var scene: Node3D = Node3D.new()
	scene.name = "MockPartitionedWorld"
	add_child_autofree(scene)

	var manifest: WorldPartitionManifest = WorldPartitionManifest.new()
	manifest.world_id = &"test_fast_loader_world"
	manifest.cell_size = Vector3(64.0, 32.0, 64.0)
	var cell_desc: WorldCellDescriptor = WorldCellDescriptor.new()
	cell_desc.cell_id = &"cell_0_0_0"
	cell_desc.grid_coord = Vector3i(0, 0, 0)
	cell_desc.bounds = AABB(Vector3.ZERO, manifest.cell_size)
	manifest.cells.append(cell_desc)
	if anchor_id != &"":
		manifest.chapter_anchors[anchor_id] = anchor_xform
	manifest.rebuild_index()

	var ledger: WorldStateLedger = WorldStateLedger.new()
	ledger.name = "WorldStateLedger"
	scene.add_child(ledger)

	var dyn: Node3D = Node3D.new()
	dyn.name = "DynamicContainer"
	scene.add_child(dyn)

	var mgr: WorldPartitionManager = WorldPartitionManager.new()
	mgr.name = "WorldPartitionManager"
	mgr.manifest = manifest
	mgr.ledger = ledger
	mgr.dynamic_container = dyn
	scene.add_child(mgr)

	var player: CharacterBody3D = CharacterBody3D.new()
	player.name = "Player"
	scene.add_child(player)

	return {
		"scene": scene,
		"mgr": mgr,
		"player": player,
	}


## Helper saving a minimal Node3D PackedScene to user:// for threaded load teardown tests.
func _save_temp_scene(scene_path: String) -> void:
	var root: Node3D = Node3D.new()
	root.name = "TempScene"
	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(root), OK)
	root.free()
	assert_eq(ResourceSaver.save(packed, scene_path), OK)
	_temp_files.append(scene_path)


## Verifies in-place soft reset restores player transform/velocity and emits transition signals.
func test_in_place_soft_reset_resets_player_and_completes() -> void:
	var loader: CanvasLayer = _make_isolated_loader()
	var world: Dictionary = _make_partitioned_world(&"", Transform3D.IDENTITY)
	var scene: Node3D = world["scene"] as Node3D
	var mgr: WorldPartitionManager = world["mgr"] as WorldPartitionManager
	var player: CharacterBody3D = world["player"] as CharacterBody3D

	var spawn_xform: Transform3D = Transform3D(Basis.IDENTITY, Vector3(12.0, 2.0, 8.0))
	player.set_meta(&"spawn_transform", spawn_xform)
	player.global_transform = Transform3D(Basis.IDENTITY, Vector3(50.0, 5.0, 40.0))
	player.velocity = Vector3(5.0, 1.0, -3.0)

	watch_signals(loader)
	await loader.call("_perform_in_place_soft_reset", scene, mgr)

	assert_signal_emitted(loader, &"load_started")
	assert_signal_emitted(loader, &"load_completed")
	assert_eq(int(loader.call("get_state")), FastLevelLoader.LoadState.IDLE)
	assert_eq(player.velocity, Vector3.ZERO)
	assert_eq(player.global_transform, spawn_xform)


## Verifies same-world anchor warp moves player to anchor, zeroes velocity, and completes.
func test_warp_to_anchor_moves_player_and_completes() -> void:
	var loader: CanvasLayer = _make_isolated_loader()
	var anchor_xform: Transform3D = Transform3D(Basis.IDENTITY, Vector3(24.0, 3.0, 16.0))
	var world: Dictionary = _make_partitioned_world(&"park_hub", anchor_xform)
	var scene: Node3D = world["scene"] as Node3D
	var mgr: WorldPartitionManager = world["mgr"] as WorldPartitionManager
	var player: CharacterBody3D = world["player"] as CharacterBody3D
	player.velocity = Vector3(4.0, 0.0, 2.0)

	loader.set(&"_target_path", "res://fake/world.tscn")
	loader.set(&"_load_start_usec", Time.get_ticks_usec())
	loader.set(&"_state", FastLevelLoader.LoadState.SWAPPING)
	watch_signals(loader)

	await loader.call("_warp_to_anchor_and_finish", scene, mgr, &"park_hub")

	assert_signal_emitted(loader, &"load_completed")
	assert_eq(int(loader.call("get_state")), FastLevelLoader.LoadState.IDLE)
	assert_eq(player.global_transform, anchor_xform)
	assert_eq(player.velocity, Vector3.ZERO)


## Verifies a superseded in-place soft reset does not emit load_completed or clobber state.
func test_stale_soft_reset_epoch_cancels_after_await() -> void:
	var loader: CanvasLayer = _make_isolated_loader()
	var world: Dictionary = _make_partitioned_world(&"", Transform3D.IDENTITY)
	var scene: Node3D = world["scene"] as Node3D
	var mgr: WorldPartitionManager = world["mgr"] as WorldPartitionManager

	watch_signals(loader)
	loader.call("_perform_in_place_soft_reset", scene, mgr)

	# Supersede the active transition while suspended at ensure_spawn_ready.
	loader.call(
		"_enter_error_state",
		"res://fake/superseded.tscn",
		"Superseded",
		"[Test] Superseding soft reset"
	)
	assert_push_error_count(1)

	await get_tree().process_frame
	await get_tree().process_frame

	assert_signal_not_emitted(loader, &"load_completed")
	assert_eq(int(loader.call("get_state")), FastLevelLoader.LoadState.ERROR)


## Verifies a superseded anchor warp does not emit load_completed or reset state to IDLE.
func test_stale_anchor_warp_epoch_cancels_after_await() -> void:
	var loader: CanvasLayer = _make_isolated_loader()
	var anchor_xform: Transform3D = Transform3D(Basis.IDENTITY, Vector3(16.0, 2.0, 16.0))
	var world: Dictionary = _make_partitioned_world(&"park_hub", anchor_xform)
	var scene: Node3D = world["scene"] as Node3D
	var mgr: WorldPartitionManager = world["mgr"] as WorldPartitionManager

	loader.set(&"_target_path", "res://fake/world.tscn")
	loader.set(&"_load_start_usec", Time.get_ticks_usec())
	loader.set(&"_state", FastLevelLoader.LoadState.SWAPPING)
	watch_signals(loader)

	loader.call("_warp_to_anchor_and_finish", scene, mgr, &"park_hub")

	# Reset state and start a new transition epoch while the first warp is suspended.
	loader.call("dismiss_error_overlay")
	loader.set(&"_state", FastLevelLoader.LoadState.LOADING)

	await get_tree().process_frame
	await get_tree().process_frame

	assert_signal_not_emitted(loader, &"load_completed")
	assert_eq(int(loader.call("get_state")), FastLevelLoader.LoadState.LOADING)


## Verifies _exit_tree drains active threaded loads, frees pending scenes, and advances epoch.
func test_exit_tree_drains_threaded_load_and_advances_epoch() -> void:
	var temp_path: String = "user://test_fast_loader_exit_scene.tscn"
	_save_temp_scene(temp_path)

	var loader: CanvasLayer = _make_isolated_loader()
	var req_err: Error = ResourceLoader.load_threaded_request(temp_path, "PackedScene", false)
	assert_eq(req_err, OK)

	var pending: Node = Node.new()
	loader.set(&"_target_path", temp_path)
	loader.set(&"_is_threaded_load", true)
	loader.set(&"_state", FastLevelLoader.LoadState.LOADING)
	loader.set(&"_pending_scene", pending)
	var epoch_before: int = int(loader.get(&"_transition_epoch"))

	remove_child(loader)

	assert_false(bool(loader.get(&"_is_threaded_load")))
	assert_gt(int(loader.get(&"_transition_epoch")), epoch_before)
	assert_null(loader.get(&"_pending_scene"))
	assert_false(is_instance_valid(pending))
	assert_eq(
		ResourceLoader.load_threaded_get_status(temp_path),
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
	)


## Verifies dismiss_error_overlay drains active threaded loads and advances transition epoch.
func test_dismiss_error_overlay_drains_threaded_load() -> void:
	var temp_path: String = "user://test_fast_loader_dismiss_scene.tscn"
	_save_temp_scene(temp_path)

	var loader: CanvasLayer = _make_isolated_loader()
	var req_err: Error = ResourceLoader.load_threaded_request(temp_path, "PackedScene", false)
	assert_eq(req_err, OK)

	loader.set(&"_target_path", temp_path)
	loader.set(&"_is_threaded_load", true)
	loader.set(&"_state", FastLevelLoader.LoadState.LOADING)
	var epoch_before: int = int(loader.get(&"_transition_epoch"))

	loader.call("dismiss_error_overlay")

	assert_false(bool(loader.get(&"_is_threaded_load")))
	assert_gt(int(loader.get(&"_transition_epoch")), epoch_before)
	assert_eq(int(loader.call("get_state")), FastLevelLoader.LoadState.IDLE)
	assert_eq(
		ResourceLoader.load_threaded_get_status(temp_path),
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
	)
