## 3-tier 3D World Partition streaming manager (ACTIVE / HLOD / UNLOADED) with budgeted attach.
class_name WorldPartitionManager
extends Node3D

## Lifecycle states for every cell and named zone in the partition manifest.
enum CellState {
	UNLOADED,
	HLOD_LOADING,
	HLOD_ACTIVE,
	CELL_QUEUED,
	CELL_LOADING,
	CELL_READY,
	CELL_ACTIVE,
	UNLOADING,
}

## Maximum full cell scenes instantiated and attached per frame.
const MAX_ATTACHES_PER_FRAME: int = 1

## Maximum full cell scenes detached and freed per frame.
const MAX_DETACHES_PER_FRAME: int = 1

## Polling interval in seconds for in-flight threaded [ResourceLoader] requests.
const IO_POLL_INTERVAL: float = 0.04

## Forensic scope name for streaming evaluation and queue scheduling.
const SCOPE_EVAL: StringName = &"wp_eval"

## Forensic scope name for per-frame budgeted cell attachment.
const SCOPE_ATTACH: StringName = &"wp_attach"

## Forensic scope name for per-frame budgeted cell unload/detach.
const SCOPE_DETACH: StringName = &"wp_detach"

## Physics mask matching Interactive (Layer 3) and Enemies (Layer 5) for roamer extraction.
const ROAMING_LAYER_MASK: int = CollisionLayers.MASK_INTERACTIVE | CollisionLayers.MASK_ENEMIES

## Partition manifest defining all 3D cells, named zones, HLOD paths, and chapter anchors.
@export var manifest: WorldPartitionManifest

## World state ledger persisting deltas and deduplicating roaming actors across unloads.
@export var ledger: WorldStateLedger

## Persistent container hosting extracted roaming entities across cell unloads.
@export var dynamic_container: Node3D

## Horizontal (XZ) active load radius in meters around the streaming focus.
@export_range(16.0, 1000.0, 8.0) var active_radius_xz: float = 140.0

## Vertical (Y) active load radius in meters so stacked floors stay unloaded until approached.
@export_range(8.0, 500.0, 4.0) var active_radius_y: float = 96.0

## Outer sightline radius in meters where lightweight HLOD proxies remain visible.
@export_range(32.0, 4000.0, 16.0) var hlod_radius: float = 450.0

## Extra distance margin beyond load radius before a cell becomes eligible to unload.
@export_range(4.0, 200.0, 4.0) var unload_margin: float = 64.0

## Seconds a cell must stay outside the unload margin before actually unloading.
@export_range(0.0, 30.0, 0.5) var unload_grace_sec: float = 10.0

## Strict main-thread time budget in milliseconds spent attaching ready cells per frame.
@export_range(0.5, 8.0, 0.25) var attach_budget_ms: float = 2.0

## Strict main-thread time budget in milliseconds spent detaching unloaded cells per frame.
@export_range(0.5, 4.0, 0.25) var detach_budget_ms: float = 1.5

## Maximum concurrent background threaded I/O requests.
@export_range(1, 16, 1) var max_concurrent_io: int = 4

## Extra concurrent threaded I/O slots reserved for immediate spawn/near-ring cells.
@export_range(0, 8, 1) var priority_io_reserve: int = 2

## Current lifecycle state keyed by [member WorldCellDescriptor.cell_id].
var _cell_states: Dictionary[StringName, CellState] = {}

## Active full scene instances keyed by cell ID.
var _active_cells: Dictionary[StringName, Node3D] = {}

## Active lightweight HLOD proxy nodes keyed by cell ID.
var _active_hlods: Dictionary[StringName, Node3D] = {}

## Loaded full cell [PackedScene]s awaiting budgeted main-thread attach.
var _ready_cells: Dictionary[StringName, PackedScene] = {}

## Loaded HLOD [Resource]s awaiting budgeted main-thread attach.
var _ready_hlods: Dictionary[StringName, Resource] = {}

## Priority queue of near-ring full cell IDs awaiting threaded I/O.
var _priority_io: Array[StringName] = []

## Background queue of outer full cell IDs awaiting threaded I/O.
var _pending_cell_io: Array[StringName] = []

## Queue of HLOD proxy IDs awaiting threaded I/O.
var _pending_hlod_io: Array[StringName] = []

## In-flight threaded load requests: cell_id -> { "path": String, "is_hlod": bool }.
var _in_flight_io: Dictionary[StringName, Dictionary] = {}

## Grace timers for active cells outside unload radius (cell_id -> seconds elapsed).
var _unload_timers: Dictionary[StringName, float] = {}

## Queue of active cell IDs approved for budgeted main-thread unload/detach.
var _pending_unloads: Array[StringName] = []

## Active cells waiting for their HLOD proxy to mount before full detach completes.
var _pending_unload_hlod: Dictionary[StringName, bool] = {}

## Consecutive slow frames skipped during frame-budget back-off.
var _backoff_frames: int = 0

## Active zone pins keyed by source_id -> Array[StringName].
var _pin_sources: Dictionary[StringName, Array] = {}

## Current streaming focus position in world space.
var _focus_pos: Vector3 = Vector3.ZERO

## Predicted streaming focus position using lookahead velocity.
var _predicted_pos: Vector3 = Vector3.ZERO

## Last grid coordinate occupied by the streaming focus.
var _last_grid_coord: Vector3i = Vector3i(999999, 999999, 999999)

## Last entered cell ID used to emit [signal Events.world_cell_entered] on change.
var _last_cell_id: StringName = &""

## Duration in milliseconds of the most recent cell attachment.
var _last_attach_ms: float = 0.0

## Duration in milliseconds of the most recent cell detachment.
var _last_detach_ms: float = 0.0

## Container node holding live full cell instances.
var _cells_container: Node3D = null

## Container node holding live HLOD proxy instances.
var _hlod_container: Node3D = null

## Timer driving threaded I/O completion polling.
var _io_timer: Timer = null


## Initializes internal containers and polling timer while keeping _process idle.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)

	_cells_container = get_node_or_null("CellsContainer") as Node3D
	if _cells_container == null:
		_cells_container = Node3D.new()
		_cells_container.name = "CellsContainer"
		add_child(_cells_container)

	_hlod_container = get_node_or_null("HLODContainer") as Node3D
	if _hlod_container == null:
		_hlod_container = Node3D.new()
		_hlod_container.name = "HLODContainer"
		add_child(_hlod_container)

	if dynamic_container == null:
		dynamic_container = get_node_or_null("DynamicContainer") as Node3D
		if dynamic_container == null:
			dynamic_container = Node3D.new()
			dynamic_container.name = "DynamicContainer"
			add_child(dynamic_container)

	if ledger == null:
		ledger = get_node_or_null("WorldStateLedger") as WorldStateLedger

	_io_timer = get_node_or_null("IOTimer") as Timer
	if _io_timer == null:
		_io_timer = Timer.new()
		_io_timer.name = "IOTimer"
		add_child(_io_timer)
	_io_timer.wait_time = IO_POLL_INTERVAL
	_io_timer.one_shot = false
	Utilities.safe_connect(_io_timer.timeout, _on_io_timer_timeout)


## Runs budgeted main-thread attach/detach and unload grace timers only while work is queued.
func _process(delta: float) -> void:
	_tick_unload_timers(delta)

	if delta > 0.025 and _backoff_frames < 2:
		_backoff_frames += 1
		return
	_backoff_frames = 0

	var start_usec: int = Time.get_ticks_usec()
	var attach_budget_usec: int = maxi(0, int(attach_budget_ms * 1000.0))
	var attached: int = 0
	if not _ready_cells.is_empty():
		_begin_forensics(SCOPE_ATTACH)
		while attached < MAX_ATTACHES_PER_FRAME and not _ready_cells.is_empty():
			if attached > 0 and (Time.get_ticks_usec() - start_usec) >= attach_budget_usec:
				break
			var next_id: StringName = _pop_nearest_ready_cell()
			var packed: PackedScene = _ready_cells[next_id]
			_ready_cells.erase(next_id)
			var cell_start: int = Time.get_ticks_usec()
			if _attach_full_cell(next_id, packed):
				attached += 1
				_last_attach_ms = float(Time.get_ticks_usec() - cell_start) / 1000.0
		_end_forensics(SCOPE_ATTACH)
	elif not _ready_hlods.is_empty():
		var hlod_id: StringName = _ready_hlods.keys()[0]
		var hlod_res: Resource = _ready_hlods[hlod_id]
		_ready_hlods.erase(hlod_id)
		_attach_hlod(hlod_id, hlod_res)

	var detach_start_usec: int = Time.get_ticks_usec()
	var detach_budget_usec: int = maxi(0, int(detach_budget_ms * 1000.0))
	var detached: int = 0
	if attached == 0 and not _pending_unloads.is_empty():
		_begin_forensics(SCOPE_DETACH)
		while detached < MAX_DETACHES_PER_FRAME and not _pending_unloads.is_empty():
			if detached > 0 and (Time.get_ticks_usec() - detach_start_usec) >= detach_budget_usec:
				break
			var unload_id: StringName = _pending_unloads[0]
			_pending_unloads.remove_at(0)
			var one_start: int = Time.get_ticks_usec()
			_detach_full_cell(unload_id)
			detached += 1
			_last_detach_ms = float(Time.get_ticks_usec() - one_start) / 1000.0
		_end_forensics(SCOPE_DETACH)

	if _is_work_idle():
		set_process(false)
		Events.world_streaming_idle.emit()


## Stops timer, drains in-flight threaded loads, and clears state dictionaries on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(_io_timer):
		_io_timer.stop()
		if _io_timer.timeout.is_connected(_on_io_timer_timeout):
			_io_timer.timeout.disconnect(_on_io_timer_timeout)
	var in_flight_keys: Array[StringName] = _in_flight_io.keys()
	for id: StringName in in_flight_keys:
		_drain_in_flight_io(id)
	_priority_io.clear()
	_pending_cell_io.clear()
	_pending_hlod_io.clear()
	_in_flight_io.clear()
	_ready_cells.clear()
	_ready_hlods.clear()
	_pending_unloads.clear()
	_pending_unload_hlod.clear()
	_active_cells.clear()
	_active_hlods.clear()
	_cell_states.clear()
	_unload_timers.clear()
	_pin_sources.clear()


## Updates streaming focus and evaluates ACTIVE / HLOD / UNLOADED transitions for all cells.
func update_streaming_focus(focus_pos: Vector3, predicted_pos: Vector3 = focus_pos) -> void:
	_focus_pos = focus_pos
	_predicted_pos = predicted_pos
	if not is_instance_valid(manifest):
		return

	_begin_forensics(SCOPE_EVAL)
	manifest.ensure_index()

	var current_grid: Vector3i = manifest.world_to_grid_coord(focus_pos)
	var current_desc: WorldCellDescriptor = manifest.get_cell_at_coord(current_grid)
	var current_id: StringName = current_desc.cell_id if current_desc != null else &""
	if current_grid != _last_grid_coord or current_id != _last_cell_id:
		_last_grid_coord = current_grid
		_last_cell_id = current_id
		Events.world_cell_entered.emit(current_id, current_grid)

	var pinned_map: Dictionary[StringName, bool] = _build_pinned_map()
	_clear_queued_io()

	var priority_candidates: Array[Dictionary] = []
	var bg_candidates: Array[Dictionary] = []
	var hlod_candidates: Array[Dictionary] = []

	for desc: WorldCellDescriptor in manifest.cells:
		if desc == null or desc.cell_id == &"":
			continue
		var id: StringName = desc.cell_id
		var state: CellState = _cell_states.get(id, CellState.UNLOADED)
		var is_pinned: bool = pinned_map.has(id)
		var want_active: bool = is_pinned or _is_within_active_range(desc, focus_pos, predicted_pos)
		var want_hlod: bool = (
			(not desc.hlod_path.is_empty()) and _is_within_hlod_range(desc, focus_pos)
		)
		var dist_sq: float = _distance_sq_to_aabb(desc.bounds, focus_pos)

		if want_active:
			_unload_timers.erase(id)
			_pending_unloads.erase(id)
			if state == CellState.UNLOADING:
				_pending_unload_hlod.erase(id)
				if _active_cells.has(id) and is_instance_valid(_active_cells[id]):
					_set_cell_state(id, CellState.CELL_ACTIVE)
					_free_hlod(id)
					continue
			if (
				state == CellState.CELL_ACTIVE
				or state == CellState.CELL_LOADING
				or state == CellState.CELL_READY
			):
				continue
			if dist_sq <= (manifest.cell_size.x * manifest.cell_size.x) or is_pinned:
				priority_candidates.append({"id": id, "dist": dist_sq})
			else:
				bg_candidates.append({"id": id, "dist": dist_sq})
			for neighbor_str: String in desc.neighbor_ids:
				var neighbor_id: StringName = StringName(neighbor_str)
				var n_state: CellState = _cell_states.get(neighbor_id, CellState.UNLOADED)
				if n_state == CellState.UNLOADED or n_state == CellState.HLOD_ACTIVE:
					var n_desc: WorldCellDescriptor = manifest.get_cell(neighbor_id)
					if n_desc != null:
						var n_dist: float = _distance_sq_to_aabb(n_desc.bounds, focus_pos)
						bg_candidates.append({"id": neighbor_id, "dist": n_dist})
		elif state == CellState.CELL_ACTIVE:
			if not _is_within_unload_margin(desc, focus_pos):
				if unload_grace_sec <= 0.001:
					_queue_cell_unload(id)
				elif not _unload_timers.has(id):
					_unload_timers[id] = 0.0
			else:
				_unload_timers.erase(id)
		elif state == CellState.UNLOADING and _pending_unload_hlod.has(id) and not want_hlod:
			_pending_unload_hlod.erase(id)
			_pending_hlod_io.erase(id)
			_finalize_detach_full_cell(id)
		elif (
			state == CellState.UNLOADING
			and _pending_unload_hlod.has(id)
			and want_hlod
			and not _in_flight_io.has(id)
			and not _ready_hlods.has(id)
		):
			hlod_candidates.append({"id": id, "dist": dist_sq})
		elif want_hlod and state == CellState.UNLOADED:
			hlod_candidates.append({"id": id, "dist": dist_sq})
		elif (not want_hlod) and state == CellState.HLOD_ACTIVE:
			_free_hlod(id)
			_set_cell_state(id, CellState.UNLOADED)

	_sort_candidates_by_dist(priority_candidates)
	_sort_candidates_by_dist(bg_candidates)
	_sort_candidates_by_dist(hlod_candidates)

	for item: Dictionary in priority_candidates:
		var id: StringName = item["id"] as StringName
		_enqueue_cell_io(id, true)
	for item: Dictionary in bg_candidates:
		var id: StringName = item["id"] as StringName
		_enqueue_cell_io(id, false)
	for item: Dictionary in hlod_candidates:
		var id: StringName = item["id"] as StringName
		_enqueue_hlod_io(id)

	_pump_io_queue()
	if not _is_work_idle():
		set_process(true)
	_end_forensics(SCOPE_EVAL)


## Ensures the cell containing [param world_pos] is synchronously active before gameplay begins.
func ensure_spawn_ready(world_pos: Vector3) -> void:
	update_streaming_focus(world_pos, world_pos)
	if not is_instance_valid(manifest):
		return
	manifest.ensure_index()

	var spawn_coord: Vector3i = manifest.world_to_grid_coord(world_pos)
	var spawn_desc: WorldCellDescriptor = manifest.get_cell_at_coord(spawn_coord)
	if spawn_desc == null:
		for desc: WorldCellDescriptor in manifest.cells:
			if desc != null and desc.bounds.has_point(world_pos):
				spawn_desc = desc
				break
	if spawn_desc == null:
		return

	var spawn_id: StringName = spawn_desc.cell_id
	if _cell_states.get(spawn_id, CellState.UNLOADED) != CellState.CELL_ACTIVE:
		_priority_io.erase(spawn_id)
		_pending_cell_io.erase(spawn_id)
		var drained_packed: PackedScene = null
		if _in_flight_io.has(spawn_id):
			var meta: Dictionary = _in_flight_io[spawn_id]
			var raw_hlod: Variant = meta.get("is_hlod", false)
			var is_hlod: bool = raw_hlod as bool if raw_hlod is bool else false
			var raw_path: Variant = meta.get("path", "")
			var req_path: String = raw_path as String if raw_path is String else ""
			var is_full_cell_request: bool = not is_hlod and req_path == spawn_desc.scene_path
			var drained_res: Resource = _drain_in_flight_io(spawn_id)
			if is_full_cell_request:
				drained_packed = drained_res as PackedScene
		if _in_flight_io.is_empty() and is_instance_valid(_io_timer):
			_io_timer.stop()
		if _ready_cells.has(spawn_id):
			var ready_packed: PackedScene = _ready_cells[spawn_id]
			_ready_cells.erase(spawn_id)
			_attach_full_cell(spawn_id, ready_packed)
		elif is_instance_valid(drained_packed):
			_attach_full_cell(spawn_id, drained_packed)
		elif not spawn_desc.scene_path.is_empty():
			var res: Resource = ResourceLoader.load(spawn_desc.scene_path, "PackedScene")
			var packed: PackedScene = res as PackedScene
			if is_instance_valid(packed):
				_attach_full_cell(spawn_id, packed)
	if is_inside_tree():
		var tree: SceneTree = get_tree()
		if is_instance_valid(tree):
			await tree.process_frame


## Soft-resets dirty active cells using [member ledger] without reloading clean static geometry.
func soft_reset_world() -> void:
	if not is_instance_valid(ledger):
		return

	var dirty_before: Array[StringName] = ledger.get_dirty_cell_ids()
	ledger.restore_checkpoint()
	var dirty_after: Array[StringName] = ledger.get_dirty_cell_ids()

	var to_reload: Dictionary[StringName, bool] = {}
	for cid: StringName in dirty_before:
		to_reload[cid] = true
	for cid: StringName in dirty_after:
		to_reload[cid] = true

	if is_instance_valid(dynamic_container):
		for child: Node in dynamic_container.get_children():
			child.queue_free()
	ledger.clear_roamer_registry()

	for cid: StringName in to_reload.keys():
		if _cell_states.get(cid, CellState.UNLOADED) == CellState.CELL_ACTIVE:
			_finalize_detach_full_cell(cid, false)
			var desc: WorldCellDescriptor = (
				manifest.get_cell(cid) if is_instance_valid(manifest) else null
			)
			if desc != null and not desc.scene_path.is_empty():
				var packed: PackedScene = (
					ResourceLoader.load(desc.scene_path, "PackedScene") as PackedScene
				)
				if is_instance_valid(packed):
					_attach_full_cell(cid, packed)
	ledger.clear_dirty_flags()


## Pins [param cell_ids] active on behalf of [param source_id] (used by [WorldStreamingZone]).
func pin_cells(source_id: StringName, cell_ids: PackedStringArray) -> void:
	var list: Array = []
	for raw_id: String in cell_ids:
		if not raw_id.is_empty():
			list.append(StringName(raw_id))
	_pin_sources[source_id] = list
	update_streaming_focus(_focus_pos, _predicted_pos)


## Releases pins registered by [param source_id] and re-evaluates streaming priorities.
func unpin_cells(source_id: StringName) -> void:
	if not _pin_sources.has(source_id):
		return
	_pin_sources.erase(source_id)
	update_streaming_focus(_focus_pos, _predicted_pos)


## Returns the current [enum CellState] for [param cell_id].
func get_cell_state(cell_id: StringName) -> CellState:
	return _cell_states.get(cell_id, CellState.UNLOADED)


## Returns live telemetry dictionary for [WorldPartitionDebugHUD] and tests.
func get_debug_stats() -> Dictionary:
	return {
		"grid_coord": _last_grid_coord,
		"cell_id": _last_cell_id,
		"active_cells": _active_cells.size(),
		"active_hlods": _active_hlods.size(),
		"in_flight_io": _in_flight_io.size(),
		"queued_io": _priority_io.size() + _pending_cell_io.size() + _pending_hlod_io.size(),
		"pending_unloads": _pending_unloads.size(),
		"last_attach_ms": _last_attach_ms,
		"last_detach_ms": _last_detach_ms,
		"ledger_deltas": ledger.get_delta_count() if is_instance_valid(ledger) else 0,
	}


## Polls in-flight threaded [ResourceLoader] requests and stages ready resources.
func _on_io_timer_timeout() -> void:
	if _in_flight_io.is_empty():
		_io_timer.stop()
		return

	var keys: Array[StringName] = _in_flight_io.keys()
	for id: StringName in keys:
		var meta: Dictionary = _in_flight_io[id]
		var path: String = meta["path"] as String
		var is_hlod: bool = meta["is_hlod"] as bool
		var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_in_flight_io.erase(id)
			var res: Resource = ResourceLoader.load_threaded_get(path)
			if is_hlod:
				var cur_state: CellState = _cell_states.get(id, CellState.UNLOADED)
				var is_blocked_state: bool = (
					cur_state == CellState.CELL_ACTIVE
					or cur_state == CellState.CELL_LOADING
					or cur_state == CellState.CELL_READY
				)
				var desc: WorldCellDescriptor = (
					manifest.get_cell(id) if is_instance_valid(manifest) else null
				)
				var in_range: bool = desc != null and _is_within_hlod_range(desc, _focus_pos)
				var pending_handoff: bool = _pending_unload_hlod.has(id)
				if is_blocked_state or (not in_range and not pending_handoff):
					if cur_state == CellState.HLOD_LOADING:
						_set_cell_state(id, CellState.UNLOADED)
					continue
				if is_instance_valid(res):
					_ready_hlods[id] = res
					set_process(true)
				elif pending_handoff:
					_pending_unload_hlod.erase(id)
					_finalize_detach_full_cell(id)
				else:
					_set_cell_state(id, CellState.UNLOADED)
			else:
				var cell_state: CellState = _cell_states.get(id, CellState.UNLOADED)
				if (
					cell_state == CellState.CELL_ACTIVE
					or (_active_cells.has(id) and is_instance_valid(_active_cells[id]))
				):
					continue
				var packed: PackedScene = res as PackedScene
				if is_instance_valid(packed):
					_ready_cells[id] = packed
					_set_cell_state(id, CellState.CELL_READY)
					set_process(true)
				else:
					_set_cell_state(
						id, CellState.HLOD_ACTIVE if _active_hlods.has(id) else CellState.UNLOADED
					)
		elif (
			status == ResourceLoader.THREAD_LOAD_FAILED
			or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
		):
			_in_flight_io.erase(id)
			if is_hlod and _pending_unload_hlod.has(id):
				_pending_unload_hlod.erase(id)
				_finalize_detach_full_cell(id)
			elif not is_hlod and _cell_states.get(id, CellState.UNLOADED) == CellState.CELL_ACTIVE:
				continue
			else:
				_set_cell_state(
					id, CellState.HLOD_ACTIVE if _active_hlods.has(id) else CellState.UNLOADED
				)

	_pump_io_queue()
	if _in_flight_io.is_empty():
		_io_timer.stop()


## Instantiates a full cell scene, applies ledger deltas, extracts roamers, and hides its HLOD.
func _attach_full_cell(cell_id: StringName, packed: PackedScene) -> bool:
	_priority_io.erase(cell_id)
	_pending_cell_io.erase(cell_id)
	_in_flight_io.erase(cell_id)
	_ready_cells.erase(cell_id)
	if _active_cells.has(cell_id):
		if is_instance_valid(_active_cells[cell_id]):
			_free_hlod(cell_id)
			_unload_timers.erase(cell_id)
			_pending_unload_hlod.erase(cell_id)
			_set_cell_state(cell_id, CellState.CELL_ACTIVE)
			return false
		_active_cells.erase(cell_id)
	if not is_instance_valid(packed):
		_set_cell_state(cell_id, CellState.UNLOADED)
		return false
	var raw_node: Node = packed.instantiate()
	var instance: Node3D = raw_node as Node3D
	if instance == null:
		if is_instance_valid(raw_node):
			raw_node.queue_free()
		_set_cell_state(cell_id, CellState.UNLOADED)
		return false

	var cell_root: WorldCellRoot = instance as WorldCellRoot
	if cell_root != null:
		cell_root.cell_id = cell_id
		if is_instance_valid(ledger):
			var deltas: Dictionary = ledger.get_cell_deltas(cell_id)
			if not deltas.is_empty():
				cell_root.apply_ledger_deltas(deltas)

	_cells_container.add_child(instance)
	_active_cells[cell_id] = instance
	if cell_root != null:
		_extract_roamers(cell_id, cell_root)

	# Drop HLOD only AFTER the full cell is mounted to prevent visual pop.
	_free_hlod(cell_id)
	_unload_timers.erase(cell_id)
	_pending_unload_hlod.erase(cell_id)
	_set_cell_state(cell_id, CellState.CELL_ACTIVE)

	GraphicsManager.enqueue_shader_prewarm_subtree(instance)
	return true


## Begins detaching an active cell, deferring free until its HLOD proxy mounts when in range.
func _detach_full_cell(cell_id: StringName) -> void:
	var instance: Node3D = _active_cells.get(cell_id, null)
	if not is_instance_valid(instance):
		_pending_unload_hlod.erase(cell_id)
		_active_cells.erase(cell_id)
		_set_cell_state(cell_id, CellState.UNLOADED)
		return

	if _needs_hlod_before_unload(cell_id):
		_pending_unload_hlod[cell_id] = true
		_set_cell_state(cell_id, CellState.UNLOADING)
		_enqueue_hlod_io(cell_id)
		_pump_io_queue()
		return

	_finalize_detach_full_cell(cell_id)


## Flushes persistent deltas to [member ledger] (unless skipped) and frees the full cell instance.
func _finalize_detach_full_cell(cell_id: StringName, flush_ledger: bool = true) -> void:
	var instance: Node3D = _active_cells.get(cell_id, null)
	if is_instance_valid(instance):
		var cell_root: WorldCellRoot = instance as WorldCellRoot
		if flush_ledger and cell_root != null and is_instance_valid(ledger):
			cell_root.flush_to_ledger(ledger)
		_active_cells.erase(cell_id)
		instance.queue_free()
	else:
		_active_cells.erase(cell_id)

	if _active_hlods.has(cell_id):
		_set_cell_state(cell_id, CellState.HLOD_ACTIVE)
	else:
		_set_cell_state(cell_id, CellState.UNLOADED)


## Mounts a lightweight visual-only HLOD proxy node (Mesh or PackedScene) for distant sightlines.
func _attach_hlod(cell_id: StringName, res: Resource) -> void:
	var state: CellState = _cell_states.get(cell_id, CellState.UNLOADED)
	if (
		state == CellState.CELL_ACTIVE
		or state == CellState.CELL_LOADING
		or state == CellState.CELL_READY
	):
		return
	var is_pending_unload: bool = state == CellState.UNLOADING and _pending_unload_hlod.has(cell_id)
	var desc: WorldCellDescriptor = (
		manifest.get_cell(cell_id) if is_instance_valid(manifest) else null
	)
	var in_hlod_range: bool = desc != null and _is_within_hlod_range(desc, _focus_pos)
	if is_pending_unload and not in_hlod_range:
		_pending_unload_hlod.erase(cell_id)
		_finalize_detach_full_cell(cell_id)
		return
	if not is_pending_unload and not in_hlod_range:
		if state == CellState.HLOD_LOADING:
			_set_cell_state(cell_id, CellState.UNLOADED)
		return
	if state == CellState.UNLOADING and not is_pending_unload:
		return

	var proxy: Node3D = null
	if res is PackedScene:
		proxy = (res as PackedScene).instantiate() as Node3D
	elif res is Mesh:
		var mesh_inst: MeshInstance3D = MeshInstance3D.new()
		mesh_inst.name = "HLOD_" + String(cell_id)
		mesh_inst.mesh = res as Mesh
		mesh_inst.layers = CollisionLayers.RENDER_MASK_ENVIRONMENT
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		proxy = mesh_inst
	if proxy == null:
		if is_pending_unload:
			_pending_unload_hlod.erase(cell_id)
			_finalize_detach_full_cell(cell_id)
		else:
			_set_cell_state(cell_id, CellState.UNLOADED)
		return

	_free_hlod(cell_id)
	_hlod_container.add_child(proxy)
	_active_hlods[cell_id] = proxy
	if is_pending_unload:
		_pending_unload_hlod.erase(cell_id)
		_finalize_detach_full_cell(cell_id)
	else:
		_set_cell_state(cell_id, CellState.HLOD_ACTIVE)


## Removes and frees an active HLOD proxy node for [param cell_id].
func _free_hlod(cell_id: StringName) -> void:
	if not _active_hlods.has(cell_id):
		return
	var proxy: Node3D = _active_hlods[cell_id]
	_active_hlods.erase(cell_id)
	if is_instance_valid(proxy):
		proxy.queue_free()


## Reparents roaming actors/props into [member dynamic_container] and registers them in ledger.
func _extract_roamers(cell_id: StringName, cell_root: WorldCellRoot) -> void:
	if not is_instance_valid(dynamic_container):
		return
	for node: Node in cell_root.get_roaming_nodes():
		var col_obj: CollisionObject3D = node as CollisionObject3D
		if col_obj == null or (col_obj.collision_layer & ROAMING_LAYER_MASK) == 0:
			continue
		var uid: StringName = col_obj.name
		if col_obj.has_meta(WorldCellRoot.META_ENTITY_UID):
			var raw_uid: Variant = col_obj.get_meta(WorldCellRoot.META_ENTITY_UID)
			if raw_uid is StringName:
				uid = raw_uid as StringName
			elif raw_uid is String:
				uid = StringName(raw_uid as String)
		if is_instance_valid(ledger):
			ledger.register_roamer(cell_id, uid, col_obj)
		Utilities.reparent_keep_transform(col_obj, dynamic_container, true)


## Advances unload grace timers and moves expired cells into [member _pending_unloads].
func _tick_unload_timers(delta: float) -> void:
	if _unload_timers.is_empty():
		return
	var keys: Array[StringName] = _unload_timers.keys()
	for id: StringName in keys:
		var elapsed: float = _unload_timers[id] + delta
		if elapsed >= unload_grace_sec:
			_unload_timers.erase(id)
			_queue_cell_unload(id)
		else:
			_unload_timers[id] = elapsed


## Returns true if [param cell_id] should load its HLOD proxy before freeing the full cell.
func _needs_hlod_before_unload(cell_id: StringName) -> bool:
	if _active_hlods.has(cell_id) or not is_instance_valid(manifest):
		return false
	var desc: WorldCellDescriptor = manifest.get_cell(cell_id)
	return (
		desc != null and not desc.hlod_path.is_empty() and _is_within_hlod_range(desc, _focus_pos)
	)


## Marks [param cell_id] as pending unload for budgeted detachment.
func _queue_cell_unload(cell_id: StringName) -> void:
	if _cell_states.get(cell_id, CellState.UNLOADED) != CellState.CELL_ACTIVE:
		return
	if _needs_hlod_before_unload(cell_id):
		_pending_unload_hlod[cell_id] = true
		_set_cell_state(cell_id, CellState.UNLOADING)
		_enqueue_hlod_io(cell_id)
		_pump_io_queue()
		set_process(true)
		return
	if not _pending_unloads.has(cell_id):
		_pending_unloads.append(cell_id)
		_set_cell_state(cell_id, CellState.UNLOADING)
		set_process(true)


## Returns true if [param desc] falls within anisotropic XZ/Y active load radii.
func _is_within_active_range(
	desc: WorldCellDescriptor,
	focus_pos: Vector3,
	predicted_pos: Vector3,
) -> bool:
	var rxz: float = (
		desc.load_distance_override if desc.load_distance_override > 0.0 else active_radius_xz
	)
	var ry: float = active_radius_y
	return (
		_aabb_within_cylinder(desc.bounds, focus_pos, rxz, ry)
		or _aabb_within_cylinder(desc.bounds, predicted_pos, rxz, ry)
	)


## Returns true if [param desc] remains inside active radius plus [member unload_margin].
func _is_within_unload_margin(desc: WorldCellDescriptor, focus_pos: Vector3) -> bool:
	var rxz: float = (
		(desc.load_distance_override if desc.load_distance_override > 0.0 else active_radius_xz)
		+ unload_margin
	)
	var ry: float = active_radius_y + (unload_margin * 0.5)
	return _aabb_within_cylinder(desc.bounds, focus_pos, rxz, ry)


## Returns true if [param desc] falls within HLOD sightline distance.
func _is_within_hlod_range(desc: WorldCellDescriptor, focus_pos: Vector3) -> bool:
	var r_hlod: float = (
		desc.hlod_distance_override if desc.hlod_distance_override > 0.0 else hlod_radius
	)
	return _distance_sq_to_aabb(desc.bounds, focus_pos) <= (r_hlod * r_hlod)


## Checks whether [param aabb] overlaps an axis-aligned cylinder centered at [param pos].
func _aabb_within_cylinder(aabb: AABB, pos: Vector3, radius_xz: float, half_y: float) -> bool:
	var min_p: Vector3 = aabb.position
	var max_p: Vector3 = aabb.end
	var cx: float = clampf(pos.x, min_p.x, max_p.x)
	var cy: float = clampf(pos.y, min_p.y, max_p.y)
	var cz: float = clampf(pos.z, min_p.z, max_p.z)
	if absf(pos.y - cy) > half_y:
		return false
	var dx: float = pos.x - cx
	var dz: float = pos.z - cz
	return (dx * dx + dz * dz) <= (radius_xz * radius_xz)


## Returns squared 3D distance from [param pos] to the closest point on [param aabb].
func _distance_sq_to_aabb(aabb: AABB, pos: Vector3) -> float:
	var min_p: Vector3 = aabb.position
	var max_p: Vector3 = aabb.end
	var cx: float = clampf(pos.x, min_p.x, max_p.x)
	var cy: float = clampf(pos.y, min_p.y, max_p.y)
	var cz: float = clampf(pos.z, min_p.z, max_p.z)
	return pos.distance_squared_to(Vector3(cx, cy, cz))


## Enqueues a full cell load onto the priority or background I/O queue.
func _enqueue_cell_io(cell_id: StringName, high_priority: bool) -> void:
	if _in_flight_io.has(cell_id) or _ready_cells.has(cell_id):
		return
	var state: CellState = _cell_states.get(cell_id, CellState.UNLOADED)
	if state == CellState.CELL_ACTIVE or state == CellState.CELL_QUEUED:
		return
	var desc: WorldCellDescriptor = (
		manifest.get_cell(cell_id) if is_instance_valid(manifest) else null
	)
	if desc == null or desc.scene_path.is_empty():
		return
	_set_cell_state(cell_id, CellState.CELL_QUEUED)
	if high_priority:
		_priority_io.append(cell_id)
	else:
		_pending_cell_io.append(cell_id)


## Enqueues an HLOD proxy load if not already in flight or active.
func _enqueue_hlod_io(cell_id: StringName) -> void:
	if _in_flight_io.has(cell_id) or _ready_hlods.has(cell_id) or _active_hlods.has(cell_id):
		return
	var state: CellState = _cell_states.get(cell_id, CellState.UNLOADED)
	var allow_unloading: bool = state == CellState.UNLOADING and _pending_unload_hlod.has(cell_id)
	if state != CellState.UNLOADED and not allow_unloading:
		return
	if _pending_hlod_io.has(cell_id):
		return
	var desc: WorldCellDescriptor = (
		manifest.get_cell(cell_id) if is_instance_valid(manifest) else null
	)
	if desc == null or desc.hlod_path.is_empty():
		return
	_pending_hlod_io.append(cell_id)


## Pumps queued threaded I/O requests with priority slots reserved for near-ring cells.
func _pump_io_queue() -> void:
	var priority_cap: int = max_concurrent_io + priority_io_reserve
	while _in_flight_io.size() < priority_cap and not _priority_io.is_empty():
		var id: StringName = _priority_io[0]
		_priority_io.remove_at(0)
		_start_threaded_io(id, false)

	while _in_flight_io.size() < max_concurrent_io and not _pending_cell_io.is_empty():
		var id: StringName = _pending_cell_io[0]
		_pending_cell_io.remove_at(0)
		_start_threaded_io(id, false)

	while _in_flight_io.size() < max_concurrent_io and not _pending_hlod_io.is_empty():
		var id: StringName = _pending_hlod_io[0]
		_pending_hlod_io.remove_at(0)
		_start_threaded_io(id, true)

	if not _in_flight_io.is_empty() and is_instance_valid(_io_timer) and _io_timer.is_stopped():
		_io_timer.start()


## Starts a single threaded load request using use_sub_threads = false to prevent deadlocks.
func _start_threaded_io(cell_id: StringName, is_hlod: bool) -> void:
	var desc: WorldCellDescriptor = (
		manifest.get_cell(cell_id) if is_instance_valid(manifest) else null
	)
	if desc == null:
		if is_hlod and _pending_unload_hlod.has(cell_id):
			_pending_unload_hlod.erase(cell_id)
			_finalize_detach_full_cell(cell_id)
		else:
			_set_cell_state(cell_id, CellState.UNLOADED)
		return
	var path: String = desc.hlod_path if is_hlod else desc.scene_path
	if path.is_empty():
		if is_hlod and _pending_unload_hlod.has(cell_id):
			_pending_unload_hlod.erase(cell_id)
			_finalize_detach_full_cell(cell_id)
		else:
			_set_cell_state(cell_id, CellState.UNLOADED)
		return
	var err: Error = ResourceLoader.load_threaded_request(path, "", false)
	if err != OK:
		if is_hlod and _pending_unload_hlod.has(cell_id):
			_pending_unload_hlod.erase(cell_id)
			_finalize_detach_full_cell(cell_id)
		else:
			_set_cell_state(cell_id, CellState.UNLOADED)
		return
	_in_flight_io[cell_id] = {"path": path, "is_hlod": is_hlod}
	if is_hlod and _pending_unload_hlod.has(cell_id):
		_set_cell_state(cell_id, CellState.UNLOADING)
	else:
		_set_cell_state(cell_id, CellState.HLOD_LOADING if is_hlod else CellState.CELL_LOADING)


## Drains and removes an in-flight threaded load for [param cell_id], returning its resource.
func _drain_in_flight_io(cell_id: StringName) -> Resource:
	if not _in_flight_io.has(cell_id):
		return null
	var meta: Dictionary = _in_flight_io[cell_id]
	_in_flight_io.erase(cell_id)
	var raw_path: Variant = meta.get("path", "")
	var path: String = raw_path as String if raw_path is String else ""
	if path.is_empty():
		return null
	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		return null
	return ResourceLoader.load_threaded_get(path)


## Clears not-yet-started I/O queues before reprioritizing after a focus update.
func _clear_queued_io() -> void:
	for id: StringName in _priority_io:
		if _cell_states.get(id, CellState.UNLOADED) == CellState.CELL_QUEUED:
			_set_cell_state(
				id, CellState.HLOD_ACTIVE if _active_hlods.has(id) else CellState.UNLOADED
			)
	_priority_io.clear()
	for id: StringName in _pending_cell_io:
		if _cell_states.get(id, CellState.UNLOADED) == CellState.CELL_QUEUED:
			_set_cell_state(
				id, CellState.HLOD_ACTIVE if _active_hlods.has(id) else CellState.UNLOADED
			)
	_pending_cell_io.clear()
	var preserved_hlod: Array[StringName] = []
	for id: StringName in _pending_hlod_io:
		if _pending_unload_hlod.has(id):
			preserved_hlod.append(id)
	_pending_hlod_io = preserved_hlod


## Builds a flattened lookup dictionary of all currently pinned cell IDs.
func _build_pinned_map() -> Dictionary[StringName, bool]:
	var pinned: Dictionary[StringName, bool] = {}
	for source_id: StringName in _pin_sources.keys():
		var ids: Array = _pin_sources[source_id]
		for raw_id: Variant in ids:
			if raw_id is StringName:
				pinned[raw_id as StringName] = true
	return pinned


## Pops the ready full cell closest to [member _focus_pos].
func _pop_nearest_ready_cell() -> StringName:
	var best_id: StringName = &""
	var best_dist_sq: float = INF
	for id: StringName in _ready_cells.keys():
		var desc: WorldCellDescriptor = (
			manifest.get_cell(id) if is_instance_valid(manifest) else null
		)
		var d: float = _distance_sq_to_aabb(desc.bounds, _focus_pos) if desc != null else 0.0
		if best_id == &"" or d < best_dist_sq:
			best_id = id
			best_dist_sq = d
	return best_id


## Returns true when no ready attachments, pending unloads, or grace timers remain.
func _is_work_idle() -> bool:
	return (
		_ready_cells.is_empty()
		and _ready_hlods.is_empty()
		and _pending_unloads.is_empty()
		and _unload_timers.is_empty()
	)


## Sorts candidate dictionaries ascending by squared distance.
func _sort_candidates_by_dist(items: Array[Dictionary]) -> void:
	items.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var da: float = a["dist"] as float
			var db: float = b["dist"] as float
			return da < db
	)


## Updates cell state map and emits [signal Events.world_cell_state_changed] on transition.
func _set_cell_state(cell_id: StringName, new_state: CellState) -> void:
	var prev_state: CellState = _cell_states.get(cell_id, CellState.UNLOADED)
	if prev_state == new_state:
		return
	_cell_states[cell_id] = new_state
	Events.world_cell_state_changed.emit(cell_id, int(new_state))


## Starts a [SpikeForensics] timing scope if available.
func _begin_forensics(scope_name: StringName) -> void:
	if is_instance_valid(SpikeForensics):
		SpikeForensics.begin_scope(scope_name)


## Ends a [SpikeForensics] timing scope if available.
func _end_forensics(scope_name: StringName) -> void:
	if is_instance_valid(SpikeForensics):
		SpikeForensics.end_scope(scope_name)
