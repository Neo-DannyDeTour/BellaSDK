## Unit tests verifying 3D [WorldPartitionManager] radii, HLOD, pinning, hysteresis, and budgets.
class_name TestWorldPartitionManager
extends GutTest

var _temp_files: Array[String] = []


func after_each() -> void:
	for path: String in _temp_files:
		var abs_path: String = ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(abs_path)
	_temp_files.clear()


## Helper building a minimal manifest with vertical stacked 3D cells.
func _make_manifest() -> WorldPartitionManifest:
	var m: WorldPartitionManifest = WorldPartitionManifest.new()
	m.world_id = &"test_vertical"
	m.cell_size = Vector3(64.0, 32.0, 64.0)

	var c_ground: WorldCellDescriptor = WorldCellDescriptor.new()
	c_ground.cell_id = &"cell_0_0_0"
	c_ground.grid_coord = Vector3i(0, 0, 0)
	c_ground.bounds = AABB(Vector3(0.0, 0.0, 0.0), m.cell_size)

	var c_upper: WorldCellDescriptor = WorldCellDescriptor.new()
	c_upper.cell_id = &"cell_0_3_0"
	c_upper.grid_coord = Vector3i(0, 3, 0)
	c_upper.bounds = AABB(Vector3(0.0, 96.0, 0.0), m.cell_size)

	var c_far: WorldCellDescriptor = WorldCellDescriptor.new()
	c_far.cell_id = &"cell_4_0_0"
	c_far.grid_coord = Vector3i(4, 0, 0)
	c_far.bounds = AABB(Vector3(256.0, 0.0, 0.0), m.cell_size)

	m.cells.append(c_ground)
	m.cells.append(c_upper)
	m.cells.append(c_far)
	m.rebuild_index()
	return m


## Helper building an isolated [WorldPartitionManager] wired to a fresh ledger and container.
func _make_manager(manifest: WorldPartitionManifest) -> WorldPartitionManager:
	var ledger: WorldStateLedger = WorldStateLedger.new()
	ledger.name = "WorldStateLedger"
	add_child_autofree(ledger)

	var dyn: Node3D = Node3D.new()
	dyn.name = "DynamicContainer"
	add_child_autofree(dyn)

	var mgr: WorldPartitionManager = WorldPartitionManager.new()
	mgr.manifest = manifest
	mgr.ledger = ledger
	mgr.dynamic_container = dyn
	mgr.active_radius_xz = 90.0
	mgr.active_radius_y = 40.0
	mgr.hlod_radius = 400.0
	mgr.unload_margin = 20.0
	mgr.unload_grace_sec = 0.0
	mgr.attach_budget_ms = 2.0
	mgr.detach_budget_ms = 1.5
	add_child_autofree(mgr)
	return mgr


## Verifies 3D grid coordinate math and manifest lookup caches.
func test_manifest_3d_indexing_and_anchors() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	assert_eq(m.world_to_grid_coord(Vector3(10.0, 5.0, 10.0)), Vector3i(0, 0, 0))
	assert_eq(m.world_to_grid_coord(Vector3(10.0, 100.0, 10.0)), Vector3i(0, 3, 0))
	assert_eq(m.world_to_grid_coord(Vector3(-1.0, -1.0, -1.0)), Vector3i(-1, -1, -1))
	assert_not_null(m.get_cell(&"cell_0_3_0"))
	assert_not_null(m.get_cell_at_coord(Vector3i(4, 0, 0)))

	var anchor: Transform3D = Transform3D(Basis.IDENTITY, Vector3(12.0, 4.0, 8.0))
	m.chapter_anchors[&"park_hub"] = anchor
	assert_true(m.has_anchor(&"park_hub"))
	assert_eq(m.get_anchor(&"park_hub"), anchor)


## Verifies asymmetric Y radius isolates vertically stacked floors.
func test_vertical_y_radius_isolation() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)
	var ground_desc: WorldCellDescriptor = m.get_cell(&"cell_0_0_0")
	var upper_desc: WorldCellDescriptor = m.get_cell(&"cell_0_3_0")
	var far_desc: WorldCellDescriptor = m.get_cell(&"cell_4_0_0")

	assert_true(
		mgr._is_within_active_range(ground_desc, Vector3(32.0, 8.0, 32.0), Vector3(32.0, 8.0, 32.0))
	)
	assert_false(
		mgr._is_within_active_range(upper_desc, Vector3(32.0, 8.0, 32.0), Vector3(32.0, 8.0, 32.0))
	)
	assert_false(
		mgr._is_within_active_range(far_desc, Vector3(32.0, 8.0, 32.0), Vector3(32.0, 8.0, 32.0))
	)
	assert_true(mgr._is_within_hlod_range(far_desc, Vector3(32.0, 8.0, 32.0)))


## Verifies HLOD mount/free, full cell attach, and true unload with zero orphan nodes.
func test_attach_hlod_swap_and_true_unload() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)

	var hlod_mesh: BoxMesh = BoxMesh.new()
	mgr._attach_hlod(&"cell_0_0_0", hlod_mesh)
	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.HLOD_ACTIVE)
	assert_eq(int(mgr.get_debug_stats()["active_hlods"]), 1)

	var cell_root: WorldCellRoot = WorldCellRoot.new()
	cell_root.name = "Cell000"
	cell_root.cell_id = &"cell_0_0_0"
	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(cell_root), OK)
	cell_root.free()

	assert_true(mgr._attach_full_cell(&"cell_0_0_0", packed))
	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.CELL_ACTIVE)
	assert_eq(int(mgr.get_debug_stats()["active_cells"]), 1)
	assert_eq(int(mgr.get_debug_stats()["active_hlods"]), 0)

	mgr._detach_full_cell(&"cell_0_0_0")
	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.UNLOADED)
	assert_eq(int(mgr.get_debug_stats()["active_cells"]), 0)


## Verifies pinned cells from [WorldStreamingZone] stay tracked in pin lookup.
func test_pin_and_unpin_cells() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)
	mgr.pin_cells(&"zone_test", PackedStringArray(["cell_0_3_0"]))
	var pinned: Dictionary[StringName, bool] = mgr._build_pinned_map()
	assert_true(pinned.has(&"cell_0_3_0"))

	mgr.unpin_cells(&"zone_test")
	var unpinned: Dictionary[StringName, bool] = mgr._build_pinned_map()
	assert_false(unpinned.has(&"cell_0_3_0"))


## Verifies unload grace timer prevents premature eviction until grace period elapses.
func test_unload_grace_timer_hysteresis() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)
	mgr.unload_grace_sec = 2.0
	mgr._cell_states[&"cell_0_0_0"] = WorldPartitionManager.CellState.CELL_ACTIVE
	mgr._unload_timers[&"cell_0_0_0"] = 0.0

	mgr._tick_unload_timers(1.0)
	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.CELL_ACTIVE)

	mgr._tick_unload_timers(1.1)
	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.UNLOADING)


## Verifies UNLOADING cell re-entering active range restores CELL_ACTIVE with no duplicate load.
func test_unloading_reentry_restores_active_without_duplicate_load() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)

	var cell_root: WorldCellRoot = WorldCellRoot.new()
	cell_root.name = "Cell000"
	cell_root.cell_id = &"cell_0_0_0"
	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(cell_root), OK)
	cell_root.free()

	assert_true(mgr._attach_full_cell(&"cell_0_0_0", packed))
	var original_instance: Node3D = mgr._active_cells[&"cell_0_0_0"]
	mgr._queue_cell_unload(&"cell_0_0_0")
	mgr._pending_unload_hlod[&"cell_0_0_0"] = true
	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.UNLOADING)

	mgr.update_streaming_focus(Vector3(32.0, 8.0, 32.0), Vector3(32.0, 8.0, 32.0))
	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.CELL_ACTIVE)
	assert_eq(mgr._active_cells[&"cell_0_0_0"], original_instance)
	assert_false(mgr._pending_unloads.has(&"cell_0_0_0"))
	assert_false(mgr._pending_unload_hlod.has(&"cell_0_0_0"))
	assert_eq(int(mgr.get_debug_stats()["in_flight_io"]), 0)
	assert_eq(int(mgr.get_debug_stats()["queued_io"]), 0)


## Verifies unloading within HLOD range mounts HLOD before freeing the full cell.
func test_unload_with_hlod_mounts_hlod_before_freeing_full_cell() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var far_desc: WorldCellDescriptor = m.get_cell(&"cell_4_0_0")
	far_desc.hlod_path = "res://nonexistent_hlod_handoff.tscn"
	var mgr: WorldPartitionManager = _make_manager(m)
	mgr._focus_pos = Vector3(32.0, 8.0, 32.0)

	var cell_root: WorldCellRoot = WorldCellRoot.new()
	cell_root.name = "Cell400"
	cell_root.cell_id = &"cell_4_0_0"
	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(cell_root), OK)
	cell_root.free()

	assert_true(mgr._attach_full_cell(&"cell_4_0_0", packed))
	mgr._pending_unload_hlod[&"cell_4_0_0"] = true
	mgr._set_cell_state(&"cell_4_0_0", WorldPartitionManager.CellState.UNLOADING)
	assert_true(mgr._active_cells.has(&"cell_4_0_0"))
	assert_eq(int(mgr.get_debug_stats()["active_hlods"]), 0)

	var hlod_mesh: BoxMesh = BoxMesh.new()
	mgr._attach_hlod(&"cell_4_0_0", hlod_mesh)
	assert_eq(mgr.get_cell_state(&"cell_4_0_0"), WorldPartitionManager.CellState.HLOD_ACTIVE)
	assert_eq(int(mgr.get_debug_stats()["active_hlods"]), 1)
	assert_eq(int(mgr.get_debug_stats()["active_cells"]), 0)
	assert_false(mgr._pending_unload_hlod.has(&"cell_4_0_0"))


## Verifies stale HLOD_LOADING completion outside HLOD range is discarded without mounting.
func test_stale_hlod_loading_outside_range_discarded() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)
	mgr._focus_pos = Vector3(2000.0, 0.0, 2000.0)
	mgr._set_cell_state(&"cell_4_0_0", WorldPartitionManager.CellState.HLOD_LOADING)

	var hlod_mesh: BoxMesh = BoxMesh.new()
	mgr._attach_hlod(&"cell_4_0_0", hlod_mesh)
	assert_eq(mgr.get_cell_state(&"cell_4_0_0"), WorldPartitionManager.CellState.UNLOADED)
	assert_eq(int(mgr.get_debug_stats()["active_hlods"]), 0)


## Verifies LVLInstanceHideBuilding ignores non-player CharacterBody3D and responds to Player.
func test_hide_building_ignores_non_player_character_body() -> void:
	var script_res: GDScript = load("res://ui/lvl_instance_hide_building.gd") as GDScript
	assert_not_null(script_res)
	var trigger: Area3D = script_res.new() as Area3D
	var building: Node3D = Node3D.new()
	building.name = "TargetBuilding"
	trigger.set("target_building", building)
	add_child_autofree(building)
	add_child_autofree(trigger)

	var enemy: CharacterBody3D = CharacterBody3D.new()
	enemy.name = "EnemyNPC"
	add_child_autofree(enemy)

	trigger.call("_on_body_entered", enemy)
	assert_true(building.visible)
	assert_eq(building.process_mode, Node.PROCESS_MODE_INHERIT)

	var player: CharacterBody3D = CharacterBody3D.new()
	player.name = "Player"
	add_child_autofree(player)

	trigger.call("_on_body_entered", player)
	assert_false(building.visible)
	assert_eq(building.process_mode, Node.PROCESS_MODE_DISABLED)

	trigger.call("_on_body_exited", enemy)
	assert_false(building.visible)
	assert_eq(building.process_mode, Node.PROCESS_MODE_DISABLED)

	trigger.call("_on_body_exited", player)
	assert_true(building.visible)
	assert_eq(building.process_mode, Node.PROCESS_MODE_INHERIT)


## Verifies duplicate _attach_full_cell does not overwrite/leak an existing active cell instance.
func test_attach_full_cell_prevents_duplicate_active_leak() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)

	var cell_root: WorldCellRoot = WorldCellRoot.new()
	cell_root.name = "Cell000"
	cell_root.cell_id = &"cell_0_0_0"
	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(cell_root), OK)
	cell_root.free()

	assert_true(mgr._attach_full_cell(&"cell_0_0_0", packed))
	var first_instance: Node3D = mgr._active_cells[&"cell_0_0_0"]
	mgr._in_flight_io[&"cell_0_0_0"] = {"path": "res://fake.scn", "is_hlod": false}
	mgr._ready_cells[&"cell_0_0_0"] = packed

	assert_false(mgr._attach_full_cell(&"cell_0_0_0", packed))
	assert_eq(mgr._active_cells[&"cell_0_0_0"], first_instance)
	assert_eq(mgr._cells_container.get_child_count(), 1)
	assert_false(mgr._in_flight_io.has(&"cell_0_0_0"))
	assert_false(mgr._ready_cells.has(&"cell_0_0_0"))


## Verifies _clear_queued_io restores HLOD_ACTIVE for queued cells that still have active HLODs.
func test_clear_queued_io_preserves_hlod_active_and_pending_unload_hlod() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)

	var hlod_mesh: BoxMesh = BoxMesh.new()
	mgr._focus_pos = Vector3(32.0, 8.0, 32.0)
	mgr._attach_hlod(&"cell_4_0_0", hlod_mesh)
	assert_eq(mgr.get_cell_state(&"cell_4_0_0"), WorldPartitionManager.CellState.HLOD_ACTIVE)

	mgr._set_cell_state(&"cell_4_0_0", WorldPartitionManager.CellState.CELL_QUEUED)
	mgr._pending_cell_io.append(&"cell_4_0_0")
	mgr._pending_unload_hlod[&"cell_0_3_0"] = true
	mgr._pending_hlod_io.append(&"cell_0_3_0")
	mgr._pending_hlod_io.append(&"cell_0_0_0")

	mgr._clear_queued_io()
	assert_eq(mgr.get_cell_state(&"cell_4_0_0"), WorldPartitionManager.CellState.HLOD_ACTIVE)
	assert_true(mgr._pending_hlod_io.has(&"cell_0_3_0"))
	assert_false(mgr._pending_hlod_io.has(&"cell_0_0_0"))


## Verifies pending unload HLOD out of range finalizes detach without mounting an HLOD proxy.
func test_pending_unload_hlod_out_of_range_finalizes_without_mounting() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var far_desc: WorldCellDescriptor = m.get_cell(&"cell_4_0_0")
	far_desc.hlod_path = "res://nonexistent_hlod_far.tscn"
	var mgr: WorldPartitionManager = _make_manager(m)
	mgr._focus_pos = Vector3(2000.0, 0.0, 2000.0)

	var cell_root: WorldCellRoot = WorldCellRoot.new()
	cell_root.name = "Cell400"
	cell_root.cell_id = &"cell_4_0_0"
	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(cell_root), OK)
	cell_root.free()

	assert_true(mgr._attach_full_cell(&"cell_4_0_0", packed))
	mgr._pending_unload_hlod[&"cell_4_0_0"] = true
	mgr._set_cell_state(&"cell_4_0_0", WorldPartitionManager.CellState.UNLOADING)

	var hlod_mesh: BoxMesh = BoxMesh.new()
	mgr._attach_hlod(&"cell_4_0_0", hlod_mesh)
	assert_eq(mgr.get_cell_state(&"cell_4_0_0"), WorldPartitionManager.CellState.UNLOADED)
	assert_eq(int(mgr.get_debug_stats()["active_hlods"]), 0)
	assert_eq(int(mgr.get_debug_stats()["active_cells"]), 0)
	assert_false(mgr._pending_unload_hlod.has(&"cell_4_0_0"))


## Helper saving a temporary persistent cell scene and entity script under user:// for tests.
func _save_temp_persistent_cell_scene(scene_path: String, script_path: String) -> PackedScene:
	var script_code: String = (
		"extends Node3D\n"
		+ "var health: int = 100\n"
		+ "func capture_world_state() -> Dictionary:\n"
		+ '\treturn {"health": health}\n'
		+ "func apply_world_state(state: Dictionary) -> void:\n"
		+ '\thealth = int(state.get("health", health))\n'
	)
	var file: FileAccess = FileAccess.open(script_path, FileAccess.WRITE)
	assert_not_null(file)
	file.store_string(script_code)
	file.close()
	_temp_files.append(script_path)

	var entity_script: GDScript = (
		ResourceLoader.load(script_path, "GDScript", ResourceLoader.CACHE_MODE_REPLACE) as GDScript
	)
	assert_not_null(entity_script)

	var cell_root: WorldCellRoot = WorldCellRoot.new()
	cell_root.name = "Cell000"
	cell_root.cell_id = &"cell_0_0_0"

	var entity: Node3D = entity_script.new() as Node3D
	entity.name = "TestEntity"
	entity.add_to_group(WorldCellRoot.GROUP_PERSISTENT, true)
	cell_root.add_child(entity)
	entity.owner = cell_root

	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(cell_root), OK)
	cell_root.free()

	assert_eq(ResourceSaver.save(packed, scene_path), OK)
	_temp_files.append(scene_path)
	return ResourceLoader.load(scene_path, "PackedScene") as PackedScene


## Verifies soft_reset_world restores checkpoint state without flushing pre-reset live mutations.
func test_soft_reset_world_preserves_checkpoint_state() -> void:
	var scene_path: String = "user://test_wp_checkpoint_cell.tscn"
	var script_path: String = "user://test_wp_checkpoint_entity.gd"
	var packed: PackedScene = _save_temp_persistent_cell_scene(scene_path, script_path)
	assert_not_null(packed)

	var m: WorldPartitionManifest = _make_manifest()
	var ground_desc: WorldCellDescriptor = m.get_cell(&"cell_0_0_0")
	ground_desc.scene_path = scene_path
	var mgr: WorldPartitionManager = _make_manager(m)

	assert_true(mgr._attach_full_cell(&"cell_0_0_0", packed))
	var before_cell: Node3D = mgr._active_cells[&"cell_0_0_0"]
	var before_entity: Node = before_cell.get_node("TestEntity")
	before_entity.set(&"health", 75)
	mgr.ledger.record_delta(&"cell_0_0_0", &"TestEntity", {"health": 75})
	mgr.ledger.capture_checkpoint()

	# Mutate live entity and ledger after checkpoint.
	before_entity.set(&"health", 10)
	mgr.ledger.record_delta(&"cell_0_0_0", &"TestEntity", {"health": 10})

	mgr.soft_reset_world()
	await get_tree().process_frame

	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.CELL_ACTIVE)
	var after_cell: Node3D = mgr._active_cells[&"cell_0_0_0"]
	assert_ne(after_cell, before_cell)
	var after_entity: Node = after_cell.get_node("TestEntity")
	assert_eq(int(after_entity.get(&"health")), 75)

	var deltas: Dictionary = mgr.ledger.get_cell_deltas(&"cell_0_0_0")
	assert_true(deltas.has(&"TestEntity"))
	assert_eq(int((deltas[&"TestEntity"] as Dictionary)["health"]), 75)


## Verifies soft_reset_world reloads only dirty cells and normal detach still flushes ledger state.
func test_soft_reset_reloads_only_dirty_cells_and_normal_detach_flushes() -> void:
	var scene_path: String = "user://test_wp_dirty_cell.tscn"
	var script_path: String = "user://test_wp_dirty_entity.gd"
	var packed_dirty: PackedScene = _save_temp_persistent_cell_scene(scene_path, script_path)
	assert_not_null(packed_dirty)

	var clean_root: WorldCellRoot = WorldCellRoot.new()
	clean_root.name = "Cell030"
	clean_root.cell_id = &"cell_0_3_0"
	var packed_clean: PackedScene = PackedScene.new()
	assert_eq(packed_clean.pack(clean_root), OK)
	clean_root.free()

	var m: WorldPartitionManifest = _make_manifest()
	m.get_cell(&"cell_0_0_0").scene_path = scene_path
	var mgr: WorldPartitionManager = _make_manager(m)

	assert_true(mgr._attach_full_cell(&"cell_0_0_0", packed_dirty))
	assert_true(mgr._attach_full_cell(&"cell_0_3_0", packed_clean))
	var original_dirty_cell: Node3D = mgr._active_cells[&"cell_0_0_0"]
	var original_clean_cell: Node3D = mgr._active_cells[&"cell_0_3_0"]

	mgr.ledger.capture_checkpoint()
	mgr.ledger.record_delta(&"cell_0_0_0", &"TestEntity", {"health": 20})
	mgr.soft_reset_world()
	await get_tree().process_frame

	assert_ne(mgr._active_cells[&"cell_0_0_0"], original_dirty_cell)
	assert_eq(mgr._active_cells[&"cell_0_3_0"], original_clean_cell)

	# Normal detach (default flush_ledger = true) must still flush live entity state to ledger.
	var reloaded_entity: Node = mgr._active_cells[&"cell_0_0_0"].get_node("TestEntity")
	reloaded_entity.set(&"health", 42)
	mgr._finalize_detach_full_cell(&"cell_0_0_0")
	await get_tree().process_frame

	var flushed: Dictionary = mgr.ledger.get_cell_deltas(&"cell_0_0_0")
	assert_true(flushed.has(&"TestEntity"))
	assert_eq(int((flushed[&"TestEntity"] as Dictionary)["health"]), 42)


## Verifies ensure_spawn_ready drains active in-flight threaded I/O and attaches the full cell.
func test_ensure_spawn_ready_drains_in_flight_io_and_attaches_cell() -> void:
	var scene_path: String = "user://test_wp_spawn_drain.tscn"
	var cell_root: WorldCellRoot = WorldCellRoot.new()
	cell_root.name = "SpawnCell"
	cell_root.cell_id = &"cell_0_0_0"
	var packed: PackedScene = PackedScene.new()
	assert_eq(packed.pack(cell_root), OK)
	cell_root.free()
	assert_eq(ResourceSaver.save(packed, scene_path), OK)
	_temp_files.append(scene_path)

	var m: WorldPartitionManifest = _make_manifest()
	m.get_cell(&"cell_0_0_0").scene_path = scene_path
	var mgr: WorldPartitionManager = _make_manager(m)

	var req_err: Error = ResourceLoader.load_threaded_request(scene_path, "", false)
	assert_eq(req_err, OK)
	mgr._in_flight_io[&"cell_0_0_0"] = {"path": scene_path, "is_hlod": false}
	mgr._set_cell_state(&"cell_0_0_0", WorldPartitionManager.CellState.CELL_LOADING)

	await mgr.ensure_spawn_ready(Vector3(32.0, 8.0, 32.0))

	assert_false(mgr._in_flight_io.has(&"cell_0_0_0"))
	assert_eq(mgr.get_cell_state(&"cell_0_0_0"), WorldPartitionManager.CellState.CELL_ACTIVE)
	assert_true(mgr._active_cells.has(&"cell_0_0_0"))
	assert_eq(
		ResourceLoader.load_threaded_get_status(scene_path),
		ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
	)


## Verifies ensure_spawn_ready safely skips awaiting process_frame when outside the scene tree.
func test_ensure_spawn_ready_outside_tree_does_not_crash() -> void:
	var m: WorldPartitionManifest = _make_manifest()
	var mgr: WorldPartitionManager = _make_manager(m)
	remove_child(mgr)
	assert_false(mgr.is_inside_tree())

	await mgr.ensure_spawn_ready(Vector3(32.0, 8.0, 32.0))
	assert_false(mgr.is_inside_tree())
