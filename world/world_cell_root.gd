## Root controller for a streamed 3D world cell or named zone scene.
class_name WorldCellRoot
extends Node3D

## Scene group marking stateful entities whose state persists across cell unloads.
const GROUP_PERSISTENT: StringName = &"persistent_entity"

## Scene group marking mobile actors/props extracted into the persistent dynamic container.
const GROUP_ROAMING: StringName = &"roaming"

## Metadata key storing a roaming entity's origin cell ID across reparenting.
const META_ORIGIN_CELL: StringName = &"origin_cell_id"

## Metadata key preserving an entity's stable unique identifier across reparenting.
const META_ENTITY_UID: StringName = &"entity_uid"

## Optional method invoked on persistent entities to restore saved dictionary state.
const METHOD_APPLY_STATE: StringName = &"apply_world_state"

## Optional method invoked on persistent entities before unload to capture dictionary state.
const METHOD_CAPTURE_STATE: StringName = &"capture_world_state"

## Unique identifier for this cell matching its [WorldCellDescriptor.cell_id].
@export var cell_id: StringName = &""

## 3D grid coordinate for uniform partition cells.
@export var grid_coord: Vector3i = Vector3i.ZERO

## Guards against redundant recursive tree walks when applying deltas and extracting roamers.
var _indexed: bool = false

## Cached persistent child nodes discovered in a single recursive pass.
var _persistent_nodes: Dictionary[StringName, Node] = {}

## Cached roaming child nodes discovered in a single recursive pass.
var _roaming_nodes: Array[Node] = []


## Disables per-frame processing and indexes persistent/roaming entities once.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_ensure_indexed()


## Applies saved [param deltas] from [WorldStateLedger] before cell activation completes.
func apply_ledger_deltas(deltas: Dictionary) -> void:
	if deltas.is_empty():
		return
	_ensure_indexed()
	for raw_uid: Variant in deltas.keys():
		var uid: StringName = raw_uid if raw_uid is StringName else StringName(str(raw_uid))
		var target: Node = _persistent_nodes.get(uid, null)
		if target == null:
			target = get_node_or_null("%" + String(uid))
		if not is_instance_valid(target):
			continue
		var raw_payload: Variant = deltas[raw_uid]
		if not (raw_payload is Dictionary):
			continue
		var payload: Dictionary = raw_payload as Dictionary
		var raw_freed: Variant = payload.get(WorldStateLedger.KEY_FREED, false)
		var is_freed: bool = raw_freed if raw_freed is bool else false
		if is_freed:
			_persistent_nodes.erase(uid)
			_roaming_nodes.erase(target)
			var parent: Node = target.get_parent()
			if parent != null:
				parent.remove_child(target)
			target.free()
			continue
		var raw_xform: Variant = payload.get(WorldStateLedger.KEY_TRANSFORM, null)
		if raw_xform is Transform3D and target is Node3D:
			(target as Node3D).transform = raw_xform as Transform3D
		if target.has_method(METHOD_APPLY_STATE):
			target.call(METHOD_APPLY_STATE, payload)


## Flushes live persistent entity state into [param ledger] immediately before cell unload.
func flush_to_ledger(ledger: WorldStateLedger) -> void:
	if not is_instance_valid(ledger) or cell_id == &"":
		return
	_ensure_indexed()
	for uid: StringName in _persistent_nodes.keys():
		var node: Node = _persistent_nodes[uid]
		if not is_instance_valid(node):
			continue
		if node.has_method(METHOD_CAPTURE_STATE):
			var raw_state: Variant = node.call(METHOD_CAPTURE_STATE)
			if raw_state is Dictionary:
				var state_dict: Dictionary = raw_state as Dictionary
				if not state_dict.is_empty():
					ledger.record_delta(cell_id, uid, state_dict)


## Returns valid roaming descendants discovered during the single-pass index.
func get_roaming_nodes() -> Array[Node]:
	_ensure_indexed()
	var valid: Array[Node] = []
	for node: Node in _roaming_nodes:
		if is_instance_valid(node):
			valid.append(node)
	return valid


## Emits [signal Events.world_entity_mutated] for [param entity] with [param delta].
func report_entity_mutation(entity: Node, delta: Dictionary) -> void:
	if not is_instance_valid(entity):
		return
	var origin: StringName = cell_id
	if entity.has_meta(META_ORIGIN_CELL):
		var raw_origin: Variant = entity.get_meta(META_ORIGIN_CELL)
		if raw_origin is StringName:
			origin = raw_origin as StringName
		elif raw_origin is String:
			origin = StringName(raw_origin as String)
	var uid: StringName = _resolve_entity_uid(entity)
	Events.world_entity_mutated.emit(origin, uid, delta)


## Ensures persistent and roaming entity caches are populated exactly once.
func _ensure_indexed() -> void:
	if _indexed:
		return
	_persistent_nodes.clear()
	_roaming_nodes.clear()
	_scan_recursive(self)
	_indexed = true


## Recursively stamps metadata and caches persistent/roaming entities in a single pass.
func _scan_recursive(parent: Node) -> void:
	var children: Array[Node] = parent.get_children()
	for child: Node in children:
		var is_persistent: bool = child.is_in_group(GROUP_PERSISTENT)
		var is_roaming: bool = child.is_in_group(GROUP_ROAMING)
		if is_persistent or is_roaming:
			var uid: StringName = _resolve_entity_uid(child)
			if not child.has_meta(META_ENTITY_UID):
				child.set_meta(META_ENTITY_UID, uid)
			if not child.has_meta(META_ORIGIN_CELL):
				child.set_meta(META_ORIGIN_CELL, cell_id)
			_persistent_nodes[uid] = child
			if is_roaming:
				_roaming_nodes.append(child)
		_scan_recursive(child)


## Resolves the stable entity UID from metadata or falls back to node name.
func _resolve_entity_uid(entity: Node) -> StringName:
	if entity.has_meta(META_ENTITY_UID):
		var raw_uid: Variant = entity.get_meta(META_ENTITY_UID)
		if raw_uid is StringName:
			return raw_uid as StringName
		if raw_uid is String:
			return StringName(raw_uid as String)
	return entity.name
