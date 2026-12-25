## GUT regression suite verifying [ChunkManager] chunk indexing, async near-ring
## priority streaming, time-budgeted nearest-first attachment, single-pass
## [ChunkRoot] roaming extraction, and [SpikeForensics] instrumentation.
class_name TestChunkManager
extends GutTest


## Builds an isolated [ChunkManager] wired to a fresh [Node3D] dynamic container.
func _make_manager(dir_path: String = "res://world/chunks/") -> ChunkManager:
	var dyn_container: Node3D = Node3D.new()
	dyn_container.name = "DynamicContainer"
	add_child_autofree(dyn_container)

	var manager: ChunkManager = ChunkManager.new()
	manager.chunk_dir = dir_path
	manager.dynamic_container = dyn_container

	var io_timer: Timer = Timer.new()
	io_timer.name = "IOTimer"
	manager.add_child(io_timer)

	add_child_autofree(manager)
	return manager


## Builds a minimal [PackedScene] containing a [ChunkRoot] and optional child nodes.
func _pack_chunk_scene(root: ChunkRoot) -> PackedScene:
	var packed: PackedScene = PackedScene.new()
	var err: Error = packed.pack(root)
	assert_eq(err, OK, "Synthetic chunk scene must pack cleanly.")
	root.free()
	return packed


## Verifies [ChunkManager._ready] indexes all testbed `.scn` and world `.tscn` chunks
## and rebuilds automatically when [member ChunkManager.chunk_dir] changes at runtime.
func test_chunk_manager_indexes_testbed_and_world_chunks() -> void:
	assert_almost_eq(ChunkManager.CHUNK_SIZE, 50.0, 0.001)
	assert_eq(ChunkManager.GRID_MIN, -50)
	assert_eq(ChunkManager.GRID_MAX, 50)
	assert_eq(ChunkManager.LOAD_RADIUS, 12)
	assert_almost_eq(ChunkManager.IMMEDIATE_RADIUS_SQ, 2.0, 0.001)
	assert_almost_eq(ChunkManager.LOAD_RADIUS_SQ, 144.0, 0.001)
	assert_eq(ChunkManager.MAX_CONCURRENT_IO, 4)
	assert_eq(ChunkManager.MAX_ATTACHES_PER_FRAME, 2)
	assert_almost_eq(ChunkManager.DEFAULT_ATTACH_BUDGET_MS, 4.0, 0.001)
	assert_almost_eq(ChunkManager.IO_POLL_INTERVAL, 0.05, 0.001)
	assert_eq(ChunkManager.DELTA_FREED, &"freed")

	var manager: ChunkManager = _make_manager("res://levels/chunks/testbed/")
	assert_eq(
		manager._chunk_index.size(),
		58,
		"ChunkManager must index all 58 .scn chunks in levels/chunks/testbed/."
	)
	assert_eq(
		manager._get_chunk_path(Vector2i(1, -3)), "res://levels/chunks/testbed/chunk_1_-3.scn"
	)
	assert_eq(manager._get_chunk_path(Vector2i(49, 49)), "")

	manager.chunk_dir = "res://world/chunks/"
	assert_eq(
		manager._get_chunk_path(Vector2i(0, 0)),
		"res://world/chunks/chunk_0_0.tscn",
		"Changing chunk_dir at runtime must rebuild the index."
	)
	assert_eq(
		manager._chunk_index.size(),
		25,
		"ChunkManager must index all 25 valid .tscn chunks in world/chunks/."
	)


## Verifies precomputed relative offsets cover [constant ChunkManager.LOAD_RADIUS] nearest-first.
func test_precomputed_sorted_load_offsets() -> void:
	var manager: ChunkManager = _make_manager("res://world/chunks/")
	assert_false(manager._sorted_load_offsets.is_empty())
	assert_eq(manager._sorted_load_offsets[0], Vector2i.ZERO)

	var prev_dist_sq: int = -1
	for offset: Vector2i in manager._sorted_load_offsets:
		var dist_sq: int = offset.length_squared()
		assert_true(
			float(dist_sq) <= ChunkManager.LOAD_RADIUS_SQ,
			"Every precomputed offset must fall within LOAD_RADIUS_SQ."
		)
		assert_true(dist_sq >= prev_dist_sq, "Precomputed offsets must be sorted nearest-first.")
		prev_dist_sq = dist_sq


## Verifies boundary crossings after spawn perform zero synchronous loads and use priority I/O.
func test_boundary_crossing_uses_async_priority_queue_without_sync_loads() -> void:
	var manager: ChunkManager = _make_manager("res://world/chunks/")
	manager.sync_load_spawn_chunk = false

	manager._on_player_chunk_changed(Vector2i(0, 0))
	assert_eq(
		manager._active_nodes.size(),
		0,
		"Async traversal must not synchronously attach chunks during boundary crossing."
	)
	assert_true(
		manager._in_flight_loads.size() > 0,
		"Near-ring chunks must be scheduled onto threaded ResourceLoader slots."
	)
	assert_true(
		manager._chunk_states.get(Vector2i(0, 0)) == ChunkManager.ChunkState.LOADING,
		"Center chunk must enter LOADING state asynchronously."
	)

	var active_before: int = manager._active_nodes.size()
	manager._on_player_chunk_changed(Vector2i(1, 0))
	assert_eq(
		manager._active_nodes.size(),
		active_before,
		"Crossing into an adjacent chunk must perform zero synchronous loads."
	)


## Verifies fast teleports drop stale queued entries and reprioritize around the new coordinate.
func test_fast_teleport_cancels_stale_queued_entries_and_reprioritizes() -> void:
	var manager: ChunkManager = _make_manager("res://world/chunks/")
	manager.sync_load_spawn_chunk = false

	manager._on_player_chunk_changed(Vector2i(0, 0))
	assert_true(
		not manager._pending_io.is_empty() or not manager._priority_io.is_empty(),
		"Initial boundary evaluation should queue chunks beyond concurrent I/O cap."
	)

	manager._on_player_chunk_changed(Vector2i(40, 40))
	assert_true(
		manager._priority_io.is_empty() and manager._pending_io.is_empty(),
		"Teleporting far outside existing chunks must cancel stale QUEUED entries."
	)
	for state: ChunkManager.ChunkState in manager._chunk_states.values():
		assert_ne(
			state,
			ChunkManager.ChunkState.QUEUED,
			"No stale QUEUED states should remain after teleporting out of range."
		)


## Verifies [method ChunkManager._process] attaches nearest ready chunk first and stops on budget.
func test_process_attaches_nearest_ready_chunk_and_respects_time_budget() -> void:
	var manager: ChunkManager = _make_manager("res://world/chunks/")
	manager._last_player_coord = Vector2i(0, 0)
	manager.attach_budget_ms = 0.0

	var far_coord: Vector2i = Vector2i(5, 0)
	var near_coord: Vector2i = Vector2i(1, 0)
	var mid_coord: Vector2i = Vector2i(3, 0)

	for coord: Vector2i in [far_coord, near_coord, mid_coord]:
		var root: ChunkRoot = ChunkRoot.new()
		root.name = "Chunk_%d_%d" % [coord.x, coord.y]
		manager._ready_to_attach[coord] = _pack_chunk_scene(root)
		manager._chunk_states[coord] = ChunkManager.ChunkState.READY_TO_ATTACH

	manager.set_process(true)
	manager._process(0.016)
	assert_true(manager.is_chunk_active(near_coord), "Nearest ready chunk must attach first.")
	assert_false(
		manager.is_chunk_active(mid_coord),
		"Time budget cutoff must stop attaching additional chunks in the same frame."
	)
	assert_false(manager.is_chunk_active(far_coord))
	assert_true(manager.is_processing())

	manager._process(0.016)
	assert_true(manager.is_chunk_active(mid_coord))
	assert_false(manager.is_chunk_active(far_coord))

	manager._process(0.016)
	assert_true(manager.is_chunk_active(far_coord))
	assert_false(manager.is_processing())


## Verifies single-pass roaming indexing preserves metadata, deltas, and dynamic reparenting.
func test_single_pass_roaming_extraction_and_deltas() -> void:
	var manager: ChunkManager = _make_manager("res://world/chunks/")
	var coord: Vector2i = Vector2i(1, 2)

	var root: ChunkRoot = ChunkRoot.new()
	root.name = "Chunk_1_2"

	var roamer: StaticBody3D = StaticBody3D.new()
	roamer.name = "RoamerBox"
	roamer.unique_name_in_owner = true
	roamer.collision_layer = CollisionLayers.MASK_INTERACTIVE
	roamer.add_to_group(ChunkRoot.GROUP_ROAMING, true)
	root.add_child(roamer)
	roamer.owner = root

	var doomed: Node3D = Node3D.new()
	doomed.name = "DoomedCrate"
	doomed.unique_name_in_owner = true
	root.add_child(doomed)
	doomed.owner = root

	var packed: PackedScene = _pack_chunk_scene(root)
	manager.record_delta(coord, &"DoomedCrate", ChunkManager.DELTA_FREED)

	assert_true(manager._instantiate_and_attach(coord, packed))
	assert_true(manager.is_chunk_active(coord))

	var attached_root: ChunkRoot = manager._active_nodes[coord] as ChunkRoot
	assert_not_null(attached_root)
	assert_true(
		attached_root._roaming_indexed,
		"ChunkRoot must mark roaming scan complete after its single pass."
	)
	assert_null(
		attached_root.get_node_or_null("%DoomedCrate"),
		"Delta-freed entity must be removed before tree attachment."
	)

	var extracted: Node = manager.dynamic_container.get_node_or_null("RoamerBox")
	assert_not_null(extracted, "Roaming entity must be reparented into dynamic_container.")
	assert_eq(extracted.get_meta(ChunkManager.META_ORIGIN_CHUNK), coord)
	assert_eq(extracted.get_meta(ChunkManager.META_ENTITY_ID), &"RoamerBox")


## Verifies [SpikeForensics] records [ChunkManager] boundary and attachment scopes.
func test_spike_forensics_scopes_recorded() -> void:
	var manager: ChunkManager = _make_manager("res://world/chunks/")
	manager.sync_load_spawn_chunk = false

	manager._on_player_chunk_changed(Vector2i(0, 0))

	var root: ChunkRoot = ChunkRoot.new()
	root.name = "ScopedChunk"
	var packed: PackedScene = _pack_chunk_scene(root)
	manager._ready_to_attach[Vector2i(9, 9)] = packed
	manager._chunk_states[Vector2i(9, 9)] = ChunkManager.ChunkState.READY_TO_ATTACH
	manager._process(0.016)

	var record: Dictionary = SpikeForensics.evaluate_frame_sample(25.0)
	var scopes: Dictionary = record.get("scopes", {})
	assert_true(
		scopes.has(String(ChunkManager.SCOPE_BOUNDARY_EVAL)),
		"SpikeForensics must capture boundary evaluation scope."
	)
	assert_true(
		scopes.has(String(ChunkManager.SCOPE_PROCESS_ATTACH)),
		"SpikeForensics must capture _process attachment scope."
	)
	assert_true(
		scopes.has(String(ChunkManager.SCOPE_ATTACH_CHUNK)),
		"SpikeForensics must capture individual chunk attach scope."
	)


## Verifies [method ChunkManager._exit_tree] clears all tracking dictionaries and preserves
## in-flight threaded load paths until they finish draining.
func test_exit_tree_clears_all_dictionaries_and_preserves_in_flight_paths() -> void:
	var manager: ChunkManager = _make_manager("res://world/chunks/")
	manager.sync_load_spawn_chunk = false

	# Populate active nodes, roamers, deltas, missing coords, and in-flight loads.
	var coord: Vector2i = Vector2i(0, 0)
	var root: ChunkRoot = ChunkRoot.new()
	root.name = "Chunk_0_0"
	var roamer: StaticBody3D = StaticBody3D.new()
	roamer.name = "ExitRoamer"
	roamer.unique_name_in_owner = true
	roamer.collision_layer = CollisionLayers.MASK_INTERACTIVE
	roamer.add_to_group(ChunkRoot.GROUP_ROAMING, true)
	root.add_child(roamer)
	roamer.owner = root
	var packed: PackedScene = _pack_chunk_scene(root)

	manager.record_delta(coord, &"DeletedCrate", ChunkManager.DELTA_FREED)
	assert_true(manager._instantiate_and_attach(coord, packed))
	manager._missing_coords[Vector2i(99, 99)] = true
	manager._on_player_chunk_changed(Vector2i(0, 0))

	var expected_paths: Array[String] = manager.get_threaded_load_paths()
	assert_gt(
		expected_paths.size(),
		0,
		"ChunkManager should report active threaded load paths before exit."
	)
	assert_false(manager._active_nodes.is_empty())
	assert_false(manager._active_roamers.is_empty())
	assert_false(manager._chunk_deltas.is_empty())
	assert_false(manager._chunk_index.is_empty())
	assert_false(manager._chunk_states.is_empty())
	assert_false(manager._missing_coords.is_empty())

	remove_child(manager)

	assert_true(manager._active_nodes.is_empty(), "_active_nodes must clear on _exit_tree().")
	assert_true(manager._active_roamers.is_empty(), "_active_roamers must clear on _exit_tree().")
	assert_true(manager._chunk_deltas.is_empty(), "_chunk_deltas must clear on _exit_tree().")
	assert_true(manager._chunk_index.is_empty(), "_chunk_index must clear on _exit_tree().")
	assert_true(manager._chunk_states.is_empty(), "_chunk_states must clear on _exit_tree().")
	assert_true(manager._missing_coords.is_empty(), "_missing_coords must clear on _exit_tree().")
	assert_true(manager._in_flight_loads.is_empty(), "_in_flight_loads must clear on _exit_tree().")

	var preserved_paths: Array[String] = manager.get_threaded_load_paths()
	for expected_path: String in expected_paths:
		assert_true(
			preserved_paths.has(expected_path),
			"In-flight threaded path must remain exposed after _exit_tree() for draining.",
		)

	await LeakValidator._drain_threaded_loads(get_tree(), preserved_paths)
	manager.free()
