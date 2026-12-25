class_name ChunkManager
extends Node3D
## Streams 50x50m world chunks around the player using an indexed chunk catalog,
## prioritized threaded I/O, main-thread time-budgeted nearest-first instantiation,
## and single-pass roaming entity extraction without unloading.

## State tracking enum for chunk lifecycle transitions.
enum ChunkState {
	QUEUED,
	LOADING,
	READY_TO_ATTACH,
	ACTIVE,
}

## World-space width and depth of a single chunk in meters.
const CHUNK_SIZE: float = 50.0

## Minimum chunk grid coordinate along X and Z axes (-2500m).
const GRID_MIN: int = -50

## Maximum chunk grid coordinate along X and Z axes (+2500m).
const GRID_MAX: int = 50

## Integer grid radius scanned when scheduling new chunk loads (600m).
const LOAD_RADIUS: int = 12

## Squared grid distance threshold for high-priority near-ring loading (3x3 around player).
const IMMEDIATE_RADIUS_SQ: float = 2.0

## Squared grid distance threshold for background loading (12 chunks / 600m).
const LOAD_RADIUS_SQ: float = 144.0

## Maximum concurrent [ResourceLoader] threaded requests in flight for background loads.
const MAX_CONCURRENT_IO: int = 4

## Extra concurrent threaded I/O slots reserved so near-ring chunks are never starved.
const PRIORITY_IO_RESERVE: int = 2

## Maximum chunks instantiated and attached to the scene tree per frame.
const MAX_ATTACHES_PER_FRAME: int = 2

## Default per-frame main-thread attachment budget in milliseconds.
const DEFAULT_ATTACH_BUDGET_MS: float = 4.0

## Polling interval in seconds for active [ResourceLoader] threaded requests.
const IO_POLL_INTERVAL: float = 0.05

## Binary file name format string for chunk scenes indexed by X and Z grid coordinates.
const CHUNK_SCN_FMT: String = "chunk_%d_%d.scn"

## Text file name format string fallback for chunk scenes indexed by X and Z coordinates.
const CHUNK_TSCN_FMT: String = "chunk_%d_%d.tscn"

## Expected filename prefix for chunk scene files.
const CHUNK_FILE_PREFIX: String = "chunk_"

## Binary chunk file extension preferred over text scenes.
const EXT_SCN: String = ".scn"

## Text chunk file extension fallback.
const EXT_TSCN: String = ".tscn"

## Remap suffix emitted in exported Godot builds for packed scenes.
const EXT_REMAP: String = ".remap"

## Resource type hint passed to [method ResourceLoader.load_threaded_request].
const TYPE_HINT_SCENE: String = "PackedScene"

## Sentinel payload indicating an entity was destroyed or suppressed as a duplicate.
const DELTA_FREED: StringName = &"freed"

## Scene group identifying entities that persist across chunk boundaries.
const GROUP_ROAMING: StringName = &"roaming"

## Metadata key storing a roaming entity's original spawn chunk coordinate.
const META_ORIGIN_CHUNK: StringName = &"origin_chunk"

## Metadata key preserving an entity's original scene-unique name across reparenting.
const META_ENTITY_ID: StringName = &"entity_id"

## Optional method invoked on chunk root nodes during setup to apply saved deltas.
const METHOD_APPLY_DELTAS: StringName = &"apply_chunk_deltas"

## Physics collision mask matching Layer 3 (Interactive) and Layer 5 (Enemies).
const ROAMING_LAYER_MASK: int = CollisionLayers.MASK_INTERACTIVE | CollisionLayers.MASK_ENEMIES

## Forensic timing scope for boundary evaluation and queue reprioritization.
const SCOPE_BOUNDARY_EVAL: StringName = &"chunk_manager_boundary_eval"

## Forensic timing scope for per-frame budgeted chunk attachment loop.
const SCOPE_PROCESS_ATTACH: StringName = &"chunk_manager_process_attach"

## Forensic timing scope for individual chunk instantiation and scene attachment.
const SCOPE_ATTACH_CHUNK: StringName = &"chunk_manager_attach_chunk"

## Directory path containing streaming chunk scenes.
@export var chunk_dir: String = "res://world/chunks/"

## Scene container hosting extracted roaming entities.
@export var dynamic_container: Node3D

## Maximum milliseconds spent attaching ready chunks per frame before deferring to next frame.
@export_range(0.5, 16.0, 0.5) var attach_budget_ms: float = DEFAULT_ATTACH_BUDGET_MS

## Whether the very first spawn chunk under the player loads synchronously for collision safety.
@export var sync_load_spawn_chunk: bool = true

## Active and transitioning state per chunk grid coordinate.
var _chunk_states: Dictionary[Vector2i, ChunkState] = {}

## Live active scene instances keyed by chunk coordinate.
var _active_nodes: Dictionary[Vector2i, Node3D] = {}

## Registered living roamers mapped by origin chunk and entity ID.
var _active_roamers: Dictionary[Vector2i, Dictionary] = {}

## High-priority nearest-first queue of near-ring chunk coordinates for threaded I/O.
var _priority_io: Array[Vector2i] = []

## Nearest-first sorted queue of remaining chunk coordinates waiting for threaded I/O.
var _pending_io: Array[Vector2i] = []

## In-flight [ResourceLoader] scene paths keyed by chunk coordinate.
var _in_flight_loads: Dictionary[Vector2i, String] = {}

## In-flight [ResourceLoader] paths preserved across teardown until drained.
var _pending_drain_paths: Array[String] = []

## Loaded chunk [PackedScene]s queued for main-thread instantiation and attachment.
var _ready_to_attach: Dictionary[Vector2i, PackedScene] = {}

## Persisted state deltas mapped by origin chunk and entity ID.
var _chunk_deltas: Dictionary[Vector2i, Dictionary] = {}

## Missing chunk files skipped from redundant load attempts.
var _missing_coords: Dictionary[Vector2i, bool] = {}

## In-memory catalog mapping existing chunk coordinates to resolved `.scn`/`.tscn` paths.
var _chunk_index: Dictionary[Vector2i, String] = {}

## Normalized [member chunk_dir] path currently reflected by [member _chunk_index].
var _indexed_chunk_dir: String = ""

## Precomputed relative grid offsets within [constant LOAD_RADIUS], sorted nearest-first.
var _sorted_load_offsets: Array[Vector2i] = []

## Most recent player grid coordinate used to prioritize attachment order.
var _last_player_coord: Vector2i = Vector2i.ZERO

## Tracks whether the initial spawn boundary event has already been handled.
var _has_spawned_initial_chunk: bool = false

## Timer driving I/O status checks for background scene loading.
@onready var _io_timer: Timer = $IOTimer as Timer


## Validates required nodes, indexes chunk directory, precomputes offsets, and binds signals.
func _ready() -> void:
	assert(dynamic_container != null, "ChunkManager requires dynamic_container assigned.")
	assert(_io_timer != null, "ChunkManager requires an IOTimer child node.")
	set_process(false)
	set_physics_process(false)
	_build_sorted_load_offsets()
	_ensure_chunk_index()
	_io_timer.wait_time = IO_POLL_INTERVAL
	_io_timer.one_shot = false
	Utilities.safe_connect(_io_timer.timeout, _on_io_timer_timeout)
	Utilities.safe_connect(Events.player_chunk_changed, _on_player_chunk_changed)
	Utilities.safe_connect(Events.chunk_entity_mutated, record_delta)


## Instantiates and attaches nearest ready chunks within [member attach_budget_ms] and cap.
func _process(_delta: float) -> void:
	_begin_forensics_scope(SCOPE_PROCESS_ATTACH)
	var start_usec: int = Time.get_ticks_usec()
	var budget_usec: int = maxi(0, int(attach_budget_ms * 1000.0))
	var attached: int = 0
	while attached < MAX_ATTACHES_PER_FRAME and not _ready_to_attach.is_empty():
		if attached > 0 and (Time.get_ticks_usec() - start_usec) >= budget_usec:
			break
		var coord: Vector2i = _pop_nearest_ready_coord()
		var packed: PackedScene = _ready_to_attach[coord]
		_ready_to_attach.erase(coord)
		if _instantiate_and_attach(coord, packed):
			attached += 1
	if _ready_to_attach.is_empty():
		set_process(false)
	_end_forensics_scope(SCOPE_PROCESS_ATTACH)


## Disconnects signals, preserves pending threaded load paths, and clears all chunk state on exit.
func _exit_tree() -> void:
	set_process(false)
	if Events.player_chunk_changed.is_connected(_on_player_chunk_changed):
		Events.player_chunk_changed.disconnect(_on_player_chunk_changed)
	if Events.chunk_entity_mutated.is_connected(record_delta):
		Events.chunk_entity_mutated.disconnect(record_delta)
	if is_instance_valid(_io_timer):
		_io_timer.stop()
		if _io_timer.timeout.is_connected(_on_io_timer_timeout):
			_io_timer.timeout.disconnect(_on_io_timer_timeout)
	for path: String in _in_flight_loads.values():
		if not path.is_empty() and not _pending_drain_paths.has(path):
			_pending_drain_paths.append(path)
	_priority_io.clear()
	_pending_io.clear()
	_in_flight_loads.clear()
	_ready_to_attach.clear()
	_active_nodes.clear()
	_active_roamers.clear()
	_chunk_deltas.clear()
	_chunk_index.clear()
	_chunk_states.clear()
	_missing_coords.clear()
	_indexed_chunk_dir = ""


## Returns all unique in-flight or pending-drain [ResourceLoader] threaded load paths.
func get_threaded_load_paths() -> Array[String]:
	var paths: Array[String] = []
	for path: String in _in_flight_loads.values():
		if not path.is_empty() and not paths.has(path):
			paths.append(path)
	for path: String in _pending_drain_paths:
		if not path.is_empty() and not paths.has(path):
			paths.append(path)
	return paths


## Records a state mutation for [param entity_id] inside chunk [param coord].
func record_delta(coord: Vector2i, entity_id: StringName, data: Variant) -> void:
	if not _chunk_deltas.has(coord):
		var new_map: Dictionary[StringName, Variant] = {}
		_chunk_deltas[coord] = new_map
	var chunk_map: Dictionary = _chunk_deltas[coord]
	chunk_map[entity_id] = data

	if data is StringName and data == DELTA_FREED and _active_roamers.has(coord):
		var roamer_map: Dictionary = _active_roamers[coord]
		roamer_map.erase(entity_id)
		if roamer_map.is_empty():
			_active_roamers.erase(coord)

	print("Chunk delta recorded: ", coord, " -> ", entity_id)


## Returns true if chunk [param coord] is currently in [constant ChunkState.ACTIVE].
func is_chunk_active(coord: Vector2i) -> bool:
	return _chunk_states.has(coord) and _chunk_states[coord] == ChunkState.ACTIVE


## Returns true if chunk [param coord] has one or more recorded entity deltas.
func has_chunk_delta(coord: Vector2i) -> bool:
	return _chunk_deltas.has(coord) and not _chunk_deltas[coord].is_empty()


## Schedules near-ring chunks onto priority async I/O and queues remaining chunks nearest-first.
func _on_player_chunk_changed(player_coord: Vector2i) -> void:
	_begin_forensics_scope(SCOPE_BOUNDARY_EVAL)
	_ensure_chunk_index()
	if _sorted_load_offsets.is_empty():
		_build_sorted_load_offsets()

	_last_player_coord = player_coord
	var is_initial_spawn: bool = not _has_spawned_initial_chunk
	_has_spawned_initial_chunk = true

	_clear_queued_io()

	for offset: Vector2i in _sorted_load_offsets:
		var coord: Vector2i = player_coord + offset
		if coord.x < GRID_MIN or coord.x > GRID_MAX or coord.y < GRID_MIN or coord.y > GRID_MAX:
			continue
		if not _chunk_index.has(coord):
			continue
		if _chunk_states.has(coord):
			continue
		var dist_sq: float = float(offset.length_squared())
		if dist_sq <= IMMEDIATE_RADIUS_SQ:
			if is_initial_spawn and sync_load_spawn_chunk and offset == Vector2i.ZERO:
				_load_chunk_immediate(coord)
			else:
				_enqueue_chunk_load(coord, true)
		else:
			_enqueue_chunk_load(coord, false)

	_pump_io_queue()
	if not _ready_to_attach.is_empty():
		set_process(true)
	_end_forensics_scope(SCOPE_BOUNDARY_EVAL)


## Resolves the cached chunk scene path for [param coord], rebuilding if [member chunk_dir] changed.
func _get_chunk_path(coord: Vector2i) -> String:
	_ensure_chunk_index()
	return _chunk_index.get(coord, "")


## Synchronously loads, instantiates, and attaches a single chunk at [param coord].
func _load_chunk_immediate(coord: Vector2i) -> void:
	if _missing_coords.has(coord):
		return
	if _chunk_states.has(coord):
		var state: ChunkState = _chunk_states[coord]
		if state == ChunkState.ACTIVE:
			return
		if state == ChunkState.READY_TO_ATTACH and _ready_to_attach.has(coord):
			var queued_packed: PackedScene = _ready_to_attach[coord]
			_ready_to_attach.erase(coord)
			_instantiate_and_attach(coord, queued_packed)
		return

	var path: String = _get_chunk_path(coord)
	if path.is_empty():
		_missing_coords[coord] = true
		return

	var res: Resource = ResourceLoader.load(path, TYPE_HINT_SCENE)
	var packed: PackedScene = res as PackedScene
	if packed == null:
		return

	_instantiate_and_attach(coord, packed)


## Appends [param coord] to the priority or background I/O queue using the cached chunk index.
func _enqueue_chunk_load(coord: Vector2i, high_priority: bool = false) -> void:
	if _missing_coords.has(coord) or _chunk_states.has(coord):
		return
	var path: String = _get_chunk_path(coord)
	if path.is_empty():
		_missing_coords[coord] = true
		return
	_chunk_states[coord] = ChunkState.QUEUED
	if high_priority:
		_priority_io.append(coord)
	else:
		_pending_io.append(coord)


## Fills open threaded I/O slots, draining near-ring [member _priority_io] before background queue.
func _pump_io_queue() -> void:
	var priority_cap: int = MAX_CONCURRENT_IO + PRIORITY_IO_RESERVE
	while _in_flight_loads.size() < priority_cap and not _priority_io.is_empty():
		var coord: Vector2i = _priority_io[0]
		_priority_io.remove_at(0)
		_request_threaded_load(coord)

	while _in_flight_loads.size() < MAX_CONCURRENT_IO and not _pending_io.is_empty():
		var coord: Vector2i = _pending_io[0]
		_pending_io.remove_at(0)
		_request_threaded_load(coord)

	if not _in_flight_loads.is_empty() and _io_timer.is_stopped():
		_io_timer.start()


## Polls [ResourceLoader] status for in-flight chunks and pumps the next queued loads.
func _on_io_timer_timeout() -> void:
	if _in_flight_loads.is_empty():
		_io_timer.stop()
		return

	var pending_coords: Array[Vector2i] = _in_flight_loads.keys()
	for coord: Vector2i in pending_coords:
		var path: String = _in_flight_loads[coord]
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_in_flight_loads.erase(coord)
			_pending_drain_paths.erase(path)
			var res: Resource = ResourceLoader.load_threaded_get(path)
			var packed: PackedScene = res as PackedScene
			if packed == null:
				_chunk_states.erase(coord)
				continue
			_chunk_states[coord] = ChunkState.READY_TO_ATTACH
			_ready_to_attach[coord] = packed
			set_process(true)
		elif (
			status == ResourceLoader.THREAD_LOAD_FAILED
			or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
		):
			_in_flight_loads.erase(coord)
			_pending_drain_paths.erase(path)
			_chunk_states.erase(coord)
			print("Chunk I/O load failed: ", coord)

	_pump_io_queue()
	if _in_flight_loads.is_empty() and _priority_io.is_empty() and _pending_io.is_empty():
		_io_timer.stop()


## Instantiates [param packed] on the main thread, applies deltas, and attaches it.
func _instantiate_and_attach(coord: Vector2i, packed: PackedScene) -> bool:
	_begin_forensics_scope(SCOPE_ATTACH_CHUNK)
	if not is_instance_valid(packed):
		_chunk_states.erase(coord)
		_end_forensics_scope(SCOPE_ATTACH_CHUNK)
		return false
	var deltas_snapshot: Dictionary = _build_deltas_snapshot(coord)
	var raw_node: Node = packed.instantiate()
	var instance: Node3D = raw_node as Node3D
	if instance == null:
		if is_instance_valid(raw_node):
			raw_node.queue_free()
		_chunk_states.erase(coord)
		_end_forensics_scope(SCOPE_ATTACH_CHUNK)
		return false
	instance.position = Vector3(float(coord.x) * CHUNK_SIZE, 0.0, float(coord.y) * CHUNK_SIZE)
	if not deltas_snapshot.is_empty() and instance.has_method(METHOD_APPLY_DELTAS):
		instance.call(METHOD_APPLY_DELTAS, deltas_snapshot)
	_attach_chunk(coord, instance)
	_end_forensics_scope(SCOPE_ATTACH_CHUNK)
	return true


## Builds a delta snapshot with active roamer deduplication for [param coord].
func _build_deltas_snapshot(coord: Vector2i) -> Dictionary:
	var deltas_snapshot: Dictionary = {}
	if _chunk_deltas.has(coord):
		deltas_snapshot = _chunk_deltas[coord].duplicate()
	if _active_roamers.has(coord):
		var roamer_map: Dictionary = _active_roamers[coord]
		for entity_id: StringName in roamer_map.keys():
			var roamer: Node3D = roamer_map[entity_id] as Node3D
			if is_instance_valid(roamer):
				deltas_snapshot[entity_id] = DELTA_FREED
	return deltas_snapshot


## Attaches [param instance] to the scene tree, extracts roamers, and marks it active.
func _attach_chunk(coord: Vector2i, instance: Node3D) -> void:
	add_child(instance)
	_extract_roaming_entities(coord, instance)
	_active_nodes[coord] = instance
	_chunk_states[coord] = ChunkState.ACTIVE
	print("Chunk active: ", coord)


## Registers and reparents roaming [CollisionObject3D] nodes using single-pass [ChunkRoot] cache.
func _extract_roaming_entities(coord: Vector2i, parent: Node) -> void:
	var chunk_root: ChunkRoot = parent as ChunkRoot
	if chunk_root != null:
		var roaming_nodes: Array[Node] = chunk_root.get_roaming_nodes()
		for node: Node in roaming_nodes:
			var col_obj: CollisionObject3D = node as CollisionObject3D
			if col_obj != null and (col_obj.collision_layer & ROAMING_LAYER_MASK) != 0:
				_register_and_reparent_roamer(coord, col_obj)
		return

	var children: Array[Node] = parent.get_children()
	for child: Node in children:
		var col_obj: CollisionObject3D = child as CollisionObject3D
		if (
			child.is_in_group(GROUP_ROAMING)
			and col_obj != null
			and (col_obj.collision_layer & ROAMING_LAYER_MASK) != 0
		):
			_register_and_reparent_roamer(coord, col_obj)
		else:
			_extract_roaming_entities(coord, child)


## Stamps roaming metadata, registers [param col_obj], and reparents to dynamic container.
func _register_and_reparent_roamer(coord: Vector2i, col_obj: CollisionObject3D) -> void:
	var entity_id: StringName = col_obj.name
	if col_obj.has_meta(META_ENTITY_ID):
		var raw_id: Variant = col_obj.get_meta(META_ENTITY_ID)
		if raw_id is StringName:
			entity_id = raw_id
		elif raw_id is String:
			entity_id = StringName(raw_id)
	else:
		col_obj.set_meta(META_ENTITY_ID, entity_id)
	if not col_obj.has_meta(META_ORIGIN_CHUNK):
		col_obj.set_meta(META_ORIGIN_CHUNK, coord)
	if not _active_roamers.has(coord):
		var new_roamer_map: Dictionary[StringName, Node3D] = {}
		_active_roamers[coord] = new_roamer_map
	var roamer_map: Dictionary = _active_roamers[coord]
	roamer_map[entity_id] = col_obj
	Utilities.reparent_keep_transform(col_obj, dynamic_container, true)


## Precomputes all relative grid offsets within [constant LOAD_RADIUS] sorted nearest-first.
func _build_sorted_load_offsets() -> void:
	_sorted_load_offsets.clear()
	for dx: int in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
		for dy: int in range(-LOAD_RADIUS, LOAD_RADIUS + 1):
			var dist_sq: float = float(dx * dx + dy * dy)
			if dist_sq <= LOAD_RADIUS_SQ:
				_sorted_load_offsets.append(Vector2i(dx, dy))
	_sorted_load_offsets.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			var da: int = a.length_squared()
			var db: int = b.length_squared()
			if da != db:
				return da < db
			if a.x != b.x:
				return a.x < b.x
			return a.y < b.y
	)


## Ensures [member _chunk_index] matches the current [member chunk_dir], rebuilding if changed.
func _ensure_chunk_index() -> void:
	var normalized: String = chunk_dir if chunk_dir.ends_with("/") else chunk_dir + "/"
	if normalized == _indexed_chunk_dir:
		return
	_rebuild_chunk_index(normalized)


## Scans [param normalized_dir] once via [ResourceLoader.list_directory] with [DirAccess] fallback.
func _rebuild_chunk_index(normalized_dir: String) -> void:
	_chunk_index.clear()
	_missing_coords.clear()
	_indexed_chunk_dir = normalized_dir

	var entries: PackedStringArray = _list_chunk_directory(normalized_dir)
	for raw_entry: String in entries:
		if raw_entry.is_empty() or raw_entry.ends_with("/"):
			continue
		var entry: String = raw_entry
		if entry.ends_with(EXT_REMAP):
			entry = entry.left(entry.length() - EXT_REMAP.length())
		var is_scn: bool = entry.ends_with(EXT_SCN)
		var is_tscn: bool = entry.ends_with(EXT_TSCN)
		if not is_scn and not is_tscn:
			continue
		if not entry.begins_with(CHUNK_FILE_PREFIX):
			continue
		var ext_len: int = EXT_SCN.length() if is_scn else EXT_TSCN.length()
		var stem: String = entry.substr(
			CHUNK_FILE_PREFIX.length(), entry.length() - CHUNK_FILE_PREFIX.length() - ext_len
		)
		var parts: PackedStringArray = stem.split("_")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			continue
		var coord: Vector2i = Vector2i(parts[0].to_int(), parts[1].to_int())
		if is_scn or not _chunk_index.has(coord):
			_chunk_index[coord] = normalized_dir + entry


## Lists file names in [param normalized_dir] via [ResourceLoader] with [DirAccess] fallback.
func _list_chunk_directory(normalized_dir: String) -> PackedStringArray:
	var entries: PackedStringArray = ResourceLoader.list_directory(normalized_dir)
	if not entries.is_empty():
		return entries
	var dir_access: DirAccess = DirAccess.open(normalized_dir)
	if dir_access == null:
		return PackedStringArray()
	var fallback: PackedStringArray = PackedStringArray()
	dir_access.list_dir_begin()
	var file_name: String = dir_access.get_next()
	while not file_name.is_empty():
		if not dir_access.current_is_dir():
			fallback.append(file_name)
		file_name = dir_access.get_next()
	dir_access.list_dir_end()
	return fallback


## Drops queued (not yet started) I/O entries so boundary crossings reprioritize cleanly.
func _clear_queued_io() -> void:
	for coord: Vector2i in _priority_io:
		if _chunk_states.get(coord) == ChunkState.QUEUED:
			_chunk_states.erase(coord)
	_priority_io.clear()
	for coord: Vector2i in _pending_io:
		if _chunk_states.get(coord) == ChunkState.QUEUED:
			_chunk_states.erase(coord)
	_pending_io.clear()


## Issues a threaded [ResourceLoader] request for queued [param coord] using cached index path.
func _request_threaded_load(coord: Vector2i) -> void:
	if not _chunk_states.has(coord) or _chunk_states[coord] != ChunkState.QUEUED:
		return
	var path: String = _get_chunk_path(coord)
	if path.is_empty():
		_missing_coords[coord] = true
		_chunk_states.erase(coord)
		return
	var err: Error = ResourceLoader.load_threaded_request(path, TYPE_HINT_SCENE)
	if err != OK:
		_chunk_states.erase(coord)
		return
	_chunk_states[coord] = ChunkState.LOADING
	_in_flight_loads[coord] = path
	print("Chunk load requested: ", coord)


## Returns the coordinate in [member _ready_to_attach] closest to [member _last_player_coord].
func _pop_nearest_ready_coord() -> Vector2i:
	var best_coord: Vector2i = Vector2i.ZERO
	var best_dist_sq: int = 2147483647
	var has_best: bool = false
	for coord: Vector2i in _ready_to_attach.keys():
		var dist_sq: int = (coord - _last_player_coord).length_squared()
		if not has_best or dist_sq < best_dist_sq:
			has_best = true
			best_dist_sq = dist_sq
			best_coord = coord
	return best_coord


## Starts a [SpikeForensics] timing scope if the autoload is active.
func _begin_forensics_scope(scope_name: StringName) -> void:
	if is_instance_valid(SpikeForensics):
		SpikeForensics.begin_scope(scope_name)


## Ends a [SpikeForensics] timing scope if the autoload is active.
func _end_forensics_scope(scope_name: StringName) -> void:
	if is_instance_valid(SpikeForensics):
		SpikeForensics.end_scope(scope_name)
