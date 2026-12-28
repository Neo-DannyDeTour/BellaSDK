## Discrete timer-driven streaming focus attached to the player or cutscene camera.
class_name WorldStreamingSource
extends Node3D

## Interval in seconds between streaming position evaluations.
@export_range(0.05, 1.0, 0.05) var poll_interval: float = 0.15

## Forward velocity lookahead duration in seconds to preload destination cells.
@export_range(0.0, 3.0, 0.1) var lookahead_sec: float = 0.8

## Optional explicit reference to the scene's [WorldPartitionManager].
@export var partition_manager: WorldPartitionManager

## Last evaluated world position used for velocity estimation fallback.
var _last_world_pos: Vector3 = Vector3.ZERO

## Tracks whether [member _last_world_pos] has been initialized.
var _has_last_pos: bool = false

## Internal timer driving discrete streaming focus updates.
var _poll_timer: Timer = null


## Initializes timer-driven polling without enabling frame loops.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	_poll_timer = get_node_or_null("PollTimer") as Timer
	if _poll_timer == null:
		_poll_timer = Timer.new()
		_poll_timer.name = "PollTimer"
		add_child(_poll_timer)
	_poll_timer.wait_time = poll_interval
	_poll_timer.one_shot = false
	Utilities.safe_connect(_poll_timer.timeout, _on_poll_timeout)
	_poll_timer.start()
	evaluate_now()


## Disconnects timer signal on tree exit.
func _exit_tree() -> void:
	if is_instance_valid(_poll_timer) and _poll_timer.timeout.is_connected(_on_poll_timeout):
		_poll_timer.timeout.disconnect(_on_poll_timeout)


## Evaluates current 3D position and lookahead point and notifies [WorldPartitionManager].
func evaluate_now() -> void:
	var current_pos: Vector3 = global_position
	var velocity: Vector3 = Vector3.ZERO
	var parent_body: CharacterBody3D = get_parent() as CharacterBody3D
	if is_instance_valid(parent_body):
		velocity = parent_body.velocity
	elif _has_last_pos and poll_interval > 0.001:
		velocity = (current_pos - _last_world_pos) / poll_interval
	_last_world_pos = current_pos
	_has_last_pos = true

	var predicted_pos: Vector3 = current_pos + (velocity * lookahead_sec)
	var mgr: WorldPartitionManager = _resolve_manager()
	if is_instance_valid(mgr):
		mgr.update_streaming_focus(current_pos, predicted_pos)


## Timer callback driving periodic streaming focus updates.
func _on_poll_timeout() -> void:
	evaluate_now()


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
