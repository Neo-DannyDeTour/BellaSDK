## Unit tests verifying 3D [WorldPartitionManager] radii, HLOD, pinning, hysteresis, and budgets.
class_name TestWorldPartitionManager
extends GutTest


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


## Verifies group registration on tree entry, removal on exit, and find_in_scene edge cases.
func test_group_registration_and_find_in_scene() -> void:
	assert_eq(WorldPartitionManager.GROUP_NAME, &"world_partition_manager")
	assert_null(WorldPartitionManager.find_in_scene(null))

	var scene_root: Node3D = Node3D.new()
	scene_root.name = "UnpartitionedScene"
	add_child(scene_root)
	assert_null(WorldPartitionManager.find_in_scene(scene_root))

	var mgr: WorldPartitionManager = WorldPartitionManager.new()
	mgr.name = "CustomPartitionNode"
	assert_same(WorldPartitionManager.find_in_scene(mgr), mgr)

	scene_root.add_child(mgr)
	assert_true(mgr.is_in_group(WorldPartitionManager.GROUP_NAME))
	assert_true(get_tree().get_nodes_in_group(WorldPartitionManager.GROUP_NAME).has(mgr))
	assert_same(WorldPartitionManager.find_in_scene(scene_root), mgr)
	assert_same(WorldPartitionManager.find_in_scene(mgr), mgr)

	scene_root.remove_child(mgr)
	assert_false(get_tree().get_nodes_in_group(WorldPartitionManager.GROUP_NAME).has(mgr))
	assert_null(WorldPartitionManager.find_in_scene(scene_root))

	scene_root.add_child(mgr)
	mgr.queue_free()
	assert_null(WorldPartitionManager.find_in_scene(scene_root))
	assert_null(WorldPartitionManager.find_in_scene(mgr))

	scene_root.free()


## Verifies find_in_scene returns incoming manager while outgoing scene is queued for deletion.
func test_find_in_scene_isolates_incoming_scene_during_atomic_swap() -> void:
	var old_scene: Node3D = Node3D.new()
	old_scene.name = "OutgoingScene"
	var old_mgr: WorldPartitionManager = WorldPartitionManager.new()
	old_scene.add_child(old_mgr)
	add_child(old_scene)

	var new_scene: Node3D = Node3D.new()
	new_scene.name = "IncomingScene"
	var new_mgr: WorldPartitionManager = WorldPartitionManager.new()
	new_scene.add_child(new_mgr)
	add_child(new_scene)

	old_scene.queue_free()

	assert_same(WorldPartitionManager.find_in_scene(new_scene), new_mgr)
	assert_same(FastLevelLoader._find_partition_manager(new_scene), new_mgr)
	assert_null(WorldPartitionManager.find_in_scene(old_scene))

	old_scene.free()
	new_scene.free()


## Verifies WorldStreamingSource and WorldStreamingZone prefer export overrides over group lookup.
func test_streaming_source_and_zone_override_and_group_fallback() -> void:
	var tree: SceneTree = get_tree()
	var prev_scene: Node = tree.current_scene

	var scene_root: Node3D = Node3D.new()
	scene_root.name = "StreamingTestScene"
	var scene_mgr: WorldPartitionManager = WorldPartitionManager.new()
	scene_root.add_child(scene_mgr)
	tree.root.add_child(scene_root)
	tree.current_scene = scene_root

	var override_mgr: WorldPartitionManager = WorldPartitionManager.new()
	add_child(override_mgr)

	var source: WorldStreamingSource = WorldStreamingSource.new()
	source.partition_manager = override_mgr
	scene_root.add_child(source)
	assert_same(source._resolve_manager(), override_mgr)
	source.partition_manager = null
	assert_same(source._resolve_manager(), scene_mgr)

	var zone: WorldStreamingZone = WorldStreamingZone.new()
	zone.partition_manager = override_mgr
	scene_root.add_child(zone)
	assert_same(zone._resolve_manager(), override_mgr)
	zone.partition_manager = null
	assert_same(zone._resolve_manager(), scene_mgr)

	tree.current_scene = prev_scene
	override_mgr.free()
	scene_root.free()


## Regression test proving unpartitioned lookup stays O(1) on a 2,000-node scene.
func test_find_in_scene_is_constant_time_on_large_unpartitioned_scene() -> void:
	var small_scene: Node3D = Node3D.new()
	for i: int in range(10):
		var child: Node3D = Node3D.new()
		child.name = "Small_%d" % i
		small_scene.add_child(child)
	add_child(small_scene)

	var large_scene: Node3D = Node3D.new()
	for i: int in range(2000):
		var child: Node3D = Node3D.new()
		child.name = "Large_%d" % i
		large_scene.add_child(child)
	add_child(large_scene)

	# Warm up GDScript dispatch before timing.
	assert_null(WorldPartitionManager.find_in_scene(small_scene))
	assert_null(WorldPartitionManager.find_in_scene(large_scene))
	assert_null(FastLevelLoader._find_partition_manager(large_scene))

	var iterations: int = 200
	var small_start: int = Time.get_ticks_usec()
	for i: int in range(iterations):
		assert_null(WorldPartitionManager.find_in_scene(small_scene))
	var small_avg_usec: float = float(Time.get_ticks_usec() - small_start) / float(iterations)

	var large_start: int = Time.get_ticks_usec()
	for i: int in range(iterations):
		assert_null(FastLevelLoader._find_partition_manager(large_scene))
	var large_avg_usec: float = float(Time.get_ticks_usec() - large_start) / float(iterations)

	small_scene.free()
	large_scene.free()

	assert_lt(
		large_avg_usec,
		100.0,
		(
			"O(1) lookup on 2,000-node unpartitioned scene exceeded 100 usec (%.2f usec)."
			% large_avg_usec
		)
	)
	assert_lt(
		large_avg_usec,
		maxf(small_avg_usec * 10.0, 50.0),
		(
			"Lookup time scaled with scene size (small=%.2f usec, large=%.2f usec)."
			% [small_avg_usec, large_avg_usec]
		)
	)
