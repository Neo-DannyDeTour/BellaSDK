## Persists key world deltas, roaming actors, and checkpoints across cell unloads and saves.
class_name WorldStateLedger
extends Node

## Delta dictionary key marking an entity as destroyed, collected, or extracted.
const KEY_FREED: StringName = &"freed"

## Delta dictionary key storing an entity's saved local or world transform.
const KEY_TRANSFORM: StringName = &"transform"

## Cell delta maps keyed by cell_id -> { entity_uid: StringName -> delta: Dictionary }.
var _cell_deltas: Dictionary[StringName, Dictionary] = {}

## Cells mutated since clean boot or last checkpoint, used for fast in-place soft reset.
var _dirty_cells: Dictionary[StringName, bool] = {}

## Live extracted roaming entities keyed by origin_cell_id -> { entity_uid -> Node3D }.
var _active_roamers: Dictionary[StringName, Dictionary] = {}

## Deep snapshot of [member _cell_deltas] captured for fast Shift+F5 checkpoint resets.
var _checkpoint_snapshot: Dictionary = {}


## Registers with the saveable group so [SaveManager] serializes ledger state automatically.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	if not is_in_group(&"saveable"):
		add_to_group(&"saveable")
	Utilities.safe_connect(Events.world_entity_mutated, record_delta)


## Disconnects event bus listener on tree exit.
func _exit_tree() -> void:
	if Events.world_entity_mutated.is_connected(record_delta):
		Events.world_entity_mutated.disconnect(record_delta)


## Records a persistent state [param delta] for [param entity_uid] in [param cell_id].
func record_delta(cell_id: StringName, entity_uid: StringName, delta: Dictionary) -> void:
	if cell_id == &"" or entity_uid == &"":
		return
	if not _cell_deltas.has(cell_id):
		var new_cell_map: Dictionary = {}
		_cell_deltas[cell_id] = new_cell_map
	var cell_map: Dictionary = _cell_deltas[cell_id]
	var merged: Dictionary = {}
	if cell_map.has(entity_uid):
		var existing: Variant = cell_map[entity_uid]
		if existing is Dictionary:
			merged = (existing as Dictionary).duplicate(true)
	for key: Variant in delta.keys():
		merged[key] = delta[key]
	cell_map[entity_uid] = merged
	_dirty_cells[cell_id] = true

	var raw_freed: Variant = merged.get(KEY_FREED, false)
	var is_freed: bool = raw_freed if raw_freed is bool else false
	if is_freed:
		unregister_roamer(cell_id, entity_uid)


## Returns a merged delta snapshot for [param cell_id] including live roamer deduplication.
func get_cell_deltas(cell_id: StringName) -> Dictionary:
	var snapshot: Dictionary = {}
	if _cell_deltas.has(cell_id):
		var stored: Dictionary = _cell_deltas[cell_id]
		for entity_uid: Variant in stored.keys():
			var raw_delta: Variant = stored[entity_uid]
			if raw_delta is Dictionary:
				snapshot[entity_uid] = (raw_delta as Dictionary).duplicate(true)

	if _active_roamers.has(cell_id):
		var roamer_map: Dictionary = _active_roamers[cell_id]
		for entity_uid: Variant in roamer_map.keys():
			var raw_node: Variant = roamer_map[entity_uid]
			var roamer: Node3D = raw_node as Node3D if raw_node is Node3D else null
			if is_instance_valid(roamer):
				var suppress: Dictionary = {KEY_FREED: true}
				snapshot[entity_uid] = suppress
	return snapshot


## Returns true if [param cell_id] has recorded persistent deltas.
func has_cell_deltas(cell_id: StringName) -> bool:
	return _cell_deltas.has(cell_id) and not _cell_deltas[cell_id].is_empty()


## Registers an extracted live roaming entity to prevent duplicate spawning on cell reload.
func register_roamer(origin_cell_id: StringName, entity_uid: StringName, node: Node3D) -> void:
	if origin_cell_id == &"" or entity_uid == &"" or not is_instance_valid(node):
		return
	if not _active_roamers.has(origin_cell_id):
		var roamer_map: Dictionary = {}
		_active_roamers[origin_cell_id] = roamer_map
	var target_map: Dictionary = _active_roamers[origin_cell_id]
	target_map[entity_uid] = node
	_dirty_cells[origin_cell_id] = true


## Removes a roaming entity registration (e.g. when killed or cleared during soft reset).
func unregister_roamer(origin_cell_id: StringName, entity_uid: StringName) -> void:
	if not _active_roamers.has(origin_cell_id):
		return
	var target_map: Dictionary = _active_roamers[origin_cell_id]
	target_map.erase(entity_uid)
	if target_map.is_empty():
		_active_roamers.erase(origin_cell_id)


## Clears all tracked roaming entity references without freeing nodes.
func clear_roamer_registry() -> void:
	_active_roamers.clear()


## Returns cell IDs modified since clean start or last cleared dirty pass.
func get_dirty_cell_ids() -> Array[StringName]:
	var result: Array[StringName] = []
	for cell_id: StringName in _dirty_cells.keys():
		result.append(cell_id)
	return result


## Clears dirty cell markers while retaining persisted delta data.
func clear_dirty_flags() -> void:
	_dirty_cells.clear()


## Returns the total number of persisted entity delta entries across all cells.
func get_delta_count() -> int:
	var total: int = 0
	for cell_id: StringName in _cell_deltas.keys():
		var cell_map: Dictionary = _cell_deltas[cell_id]
		total += cell_map.size()
	return total


## Clears all persisted deltas, dirty markers, and roamer registrations.
func clear_all() -> void:
	_cell_deltas.clear()
	_dirty_cells.clear()
	_active_roamers.clear()


## Captures a deep snapshot of current deltas for fast checkpoint resets.
func capture_checkpoint() -> void:
	_checkpoint_snapshot = _cell_deltas.duplicate(true)


## Restores deltas to the captured checkpoint and marks changed cells dirty for reload.
func restore_checkpoint() -> void:
	var affected: Dictionary[StringName, bool] = {}
	for cell_id: StringName in _cell_deltas.keys():
		affected[cell_id] = true
	for raw_cell_id: Variant in _checkpoint_snapshot.keys():
		var cell_id: StringName = (
			raw_cell_id if raw_cell_id is StringName else StringName(str(raw_cell_id))
		)
		affected[cell_id] = true

	_cell_deltas.clear()
	for raw_cell_id: Variant in _checkpoint_snapshot.keys():
		var cell_id: StringName = (
			raw_cell_id if raw_cell_id is StringName else StringName(str(raw_cell_id))
		)
		var raw_map: Variant = _checkpoint_snapshot[raw_cell_id]
		if raw_map is Dictionary:
			_cell_deltas[cell_id] = (raw_map as Dictionary).duplicate(true)

	_dirty_cells = affected
	_active_roamers.clear()


## Serializes ledger state for [SaveManager] persistence.
func get_save_data() -> Dictionary:
	var serialized_cells: Dictionary = {}
	for cell_id: StringName in _cell_deltas.keys():
		var cell_map: Dictionary = _cell_deltas[cell_id]
		var entity_out: Dictionary = {}
		for entity_uid: Variant in cell_map.keys():
			var raw_delta: Variant = cell_map[entity_uid]
			if raw_delta is Dictionary:
				entity_out[String(entity_uid)] = (raw_delta as Dictionary).duplicate(true)
		serialized_cells[String(cell_id)] = entity_out

	var serialized_roamers: Array[Dictionary] = []
	for origin_id: StringName in _active_roamers.keys():
		var roamer_map: Dictionary = _active_roamers[origin_id]
		for entity_uid: Variant in roamer_map.keys():
			var raw_node: Variant = roamer_map[entity_uid]
			var roamer: Node3D = raw_node as Node3D if raw_node is Node3D else null
			if is_instance_valid(roamer):
				var entry: Dictionary = {
					"origin_cell": String(origin_id),
					"entity_uid": String(entity_uid),
					"transform": roamer.global_transform,
				}
				serialized_roamers.append(entry)

	return {
		"cell_deltas": serialized_cells,
		"roamers": serialized_roamers,
	}


## Restores ledger state from a [SaveManager] save dictionary and marks affected cells dirty.
func load_save_data(data: Dictionary) -> void:
	_cell_deltas.clear()
	_dirty_cells.clear()
	var raw_cells: Variant = data.get("cell_deltas", {})
	if raw_cells is Dictionary:
		var cells_dict: Dictionary = raw_cells as Dictionary
		for raw_cell_key: Variant in cells_dict.keys():
			var cell_id: StringName = StringName(str(raw_cell_key))
			var raw_entities: Variant = cells_dict[raw_cell_key]
			if not (raw_entities is Dictionary):
				continue
			var entities_in: Dictionary = raw_entities as Dictionary
			var entities_out: Dictionary = {}
			for raw_uid: Variant in entities_in.keys():
				var uid: StringName = StringName(str(raw_uid))
				var raw_delta: Variant = entities_in[raw_uid]
				if raw_delta is Dictionary:
					entities_out[uid] = (raw_delta as Dictionary).duplicate(true)
			if not entities_out.is_empty():
				_cell_deltas[cell_id] = entities_out
				_dirty_cells[cell_id] = true

	var raw_roamers: Variant = data.get("roamers", [])
	if raw_roamers is Array:
		for raw_entry: Variant in raw_roamers as Array:
			if not (raw_entry is Dictionary):
				continue
			var entry: Dictionary = raw_entry as Dictionary
			var origin_str: String = (
				entry["origin_cell"] if entry.get("origin_cell") is String else ""
			)
			var uid_str: String = entry["entity_uid"] if entry.get("entity_uid") is String else ""
			if origin_str.is_empty() or uid_str.is_empty():
				continue
			var origin_id: StringName = StringName(origin_str)
			var entity_uid: StringName = StringName(uid_str)
			var raw_xform: Variant = entry.get("transform", null)
			if raw_xform is Transform3D:
				record_delta(origin_id, entity_uid, {KEY_TRANSFORM: raw_xform})
