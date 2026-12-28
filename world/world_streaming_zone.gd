## Trigger volume pinning or preloading specific 3D cells ahead of doors or elevators.
class_name WorldStreamingZone
extends Area3D

## Emitted when the player enters this streaming zone.
signal zone_entered(zone: WorldStreamingZone)

## Emitted when the player exits this streaming zone.
signal zone_exited(zone: WorldStreamingZone)

## Cell or zone IDs to preload/pin when the player is inside this trigger volume.
@export var preload_cell_ids: PackedStringArray = PackedStringArray()

## When true, keeps [member preload_cell_ids] pinned active until the player exits.
@export var pin_while_inside: bool = true

## Optional explicit reference to the scene's [WorldPartitionManager].
@export var partition_manager: WorldPartitionManager

## Unique pin source key identifying this zone inside [WorldPartitionManager].
var _pin_source_id: StringName = &""


## Connects body enter/exit signals and resolves [member partition_manager].
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_pin_source_id = StringName("zone_" + str(get_instance_id()))
	collision_layer = CollisionLayers.MASK_NONE
	collision_mask = CollisionLayers.MASK_PLAYER
	Utilities.safe_connect(body_entered, _on_body_entered)
	Utilities.safe_connect(body_exited, _on_body_exited)


## Disconnects signals and releases any pinned cells when leaving the tree.
func _exit_tree() -> void:
	if body_entered.is_connected(_on_body_entered):
		body_entered.disconnect(_on_body_entered)
	if body_exited.is_connected(_on_body_exited):
		body_exited.disconnect(_on_body_exited)
	var mgr: WorldPartitionManager = _resolve_manager()
	if is_instance_valid(mgr):
		mgr.unpin_cells(_pin_source_id)


## Pins or preloads configured cells when the player enters this volume.
func _on_body_entered(body: Node3D) -> void:
	if not is_instance_valid(body):
		return
	zone_entered.emit(self)
	if preload_cell_ids.is_empty():
		return
	var mgr: WorldPartitionManager = _resolve_manager()
	if is_instance_valid(mgr):
		mgr.pin_cells(_pin_source_id, preload_cell_ids)


## Releases pinned cells when the player exits this volume.
func _on_body_exited(body: Node3D) -> void:
	if not is_instance_valid(body):
		return
	zone_exited.emit(self)
	if not pin_while_inside:
		return
	var mgr: WorldPartitionManager = _resolve_manager()
	if is_instance_valid(mgr):
		mgr.unpin_cells(_pin_source_id)


## Resolves the assigned or scene-level [WorldPartitionManager].
func _resolve_manager() -> WorldPartitionManager:
	if is_instance_valid(partition_manager):
		return partition_manager
	var scene_root: Node = get_tree().current_scene if is_instance_valid(get_tree()) else null
	if not is_instance_valid(scene_root):
		return null
	var found: Node = scene_root.find_child("WorldPartitionManager", true, false)
	if found is WorldPartitionManager:
		partition_manager = found as WorldPartitionManager
	return partition_manager
