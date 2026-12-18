## Optical-illusion hallway twisting [member visual_pivot] along Z as player traverses it.
class_name TwistedHallway
extends Node3D

## Group identifier matching player character bodies.
const GROUP_PLAYER: StringName = &"player"

## The node grouping visual meshes (floor, walls, ceiling) rotated along local Z.
@export var visual_pivot: Node3D

## Trigger volume at the start of the hallway activating twist tracking.
@export var entry_trigger: Area3D

## Trigger volume at the far end of the hallway activating twist tracking.
@export var exit_trigger: Area3D

## Maximum rotation applied to [member visual_pivot] in degrees over the 10m span.
@export var max_twist_degrees: float = -90.0

## Active player [Node3D] currently tracked inside the hallway bounds.
var _player_node: Node3D = null


## Validates trigger references, connects entry signals, and disables idle physics polling.
func _ready() -> void:
	assert(is_instance_valid(visual_pivot), "TwistedHallway requires visual_pivot.")
	assert(is_instance_valid(entry_trigger), "TwistedHallway requires entry_trigger.")
	assert(is_instance_valid(exit_trigger), "TwistedHallway requires exit_trigger.")
	set_process(false)
	set_physics_process(false)
	print("TwistedHallway: Ready. Connecting triggers.")
	Utilities.safe_connect(entry_trigger.body_entered, _on_trigger_entered)
	Utilities.safe_connect(exit_trigger.body_entered, _on_trigger_entered)


## Disconnects trigger callbacks on scene tree exit.
func _exit_tree() -> void:
	if (
		is_instance_valid(entry_trigger)
		and entry_trigger.body_entered.is_connected(_on_trigger_entered)
	):
		entry_trigger.body_entered.disconnect(_on_trigger_entered)
	if (
		is_instance_valid(exit_trigger)
		and exit_trigger.body_entered.is_connected(_on_trigger_entered)
	):
		exit_trigger.body_entered.disconnect(_on_trigger_entered)


## Updates hallway twist rotation while a valid player remains within bounds.
func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_player_node):
		_player_node = null
		set_physics_process(false)
		return
	_process_hallway_twist()


## Activates physics tracking when a body in [constant GROUP_PLAYER] enters either end.
func _on_trigger_entered(body: Node3D) -> void:
	if body.is_in_group(GROUP_PLAYER):
		print("TwistedHallway: Player entered a trigger. Tracking activated.")
		_player_node = body
		set_physics_process(true)


## Interpolates [member visual_pivot] Z rotation from player local Z and sleeps on exit.
func _process_hallway_twist() -> void:
	var local_pos: Vector3 = to_local(_player_node.global_position)
	var progress: float = clampf(local_pos.z / -10.0, 0.0, 1.0)
	visual_pivot.rotation.z = deg_to_rad(max_twist_degrees) * progress

	if local_pos.z > 2.0 or local_pos.z < -12.0:
		print("TwistedHallway: Player exited extended bounds. Deactivating.")
		_player_node = null
		set_physics_process(false)
