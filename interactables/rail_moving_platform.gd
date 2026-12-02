## Rail-mounted industrial trolley platform driven smoothly along a local travel vector.
class_name RailMovingPlatform
extends AnimatableBody3D

## Emitted whenever normalized travel progress changes in [0.0, 1.0].
signal progress_changed(progress: float)

## Emitted when the platform arrives at either endpoint ([param at_target] = true at end).
signal movement_finished(at_target: bool)

## Local-space displacement vector from start position to target endpoint.
@export var travel_offset: Vector3 = Vector3(-21.0, 0.0, 0.0)

## Total duration in seconds to travel the full span between endpoints.
@export var travel_duration: float = 4.5

## Optional [Marker3D] where a winch cable attaches to the platform frame.
@export var cable_anchor: Marker3D

## Starting position in parent space captured on [_ready].
var _start_position: Vector3 = Vector3.ZERO

## Target endpoint position in parent space computed from [member travel_offset].
var _end_position: Vector3 = Vector3.ZERO

## Current normalized linear travel progress in [0.0, 1.0].
var _progress: float = 0.0

## Active movement direction: 1.0 toward target, -1.0 toward start, 0.0 idle.
var _direction: float = 0.0

## Indicates whether the platform last targeted the near/end position.
var _moving_to_target: bool = false


## Initializes endpoint coordinates and disables physics processing while idle.
func _ready() -> void:
	sync_to_physics = true
	_start_position = position
	_end_position = _start_position + (basis * travel_offset)
	set_process(false)
	set_physics_process(false)


## Advances platform position smoothly along rails while movement is active.
func _physics_process(delta: float) -> void:
	if _direction == 0.0:
		set_physics_process(false)
		return

	var step: float = delta / maxf(travel_duration, 0.1)
	_progress = clampf(_progress + (_direction * step), 0.0, 1.0)
	var eased: float = _smoothstep_progress(_progress)
	position = _start_position.lerp(_end_position, eased)
	progress_changed.emit(_progress)

	if (_direction > 0.0 and _progress >= 1.0) or (_direction < 0.0 and _progress <= 0.0):
		var arrived_at_target: bool = _direction > 0.0
		_direction = 0.0
		set_physics_process(false)
		print("RailMovingPlatform: Arrived at ", "target" if arrived_at_target else "start")
		movement_finished.emit(arrived_at_target)


## Toggles movement direction (toward target or back to start) and returns new target state.
func toggle_direction() -> bool:
	_moving_to_target = not _moving_to_target
	_direction = 1.0 if _moving_to_target else -1.0
	set_physics_process(true)
	print(
		"RailMovingPlatform: Moving toward ",
		"target" if _moving_to_target else "start",
		" (progress=",
		snappedf(_progress, 0.01),
		")"
	)
	return _moving_to_target


## Returns current normalized travel progress in [0.0, 1.0].
func get_progress() -> float:
	return _progress


## Returns true if the platform is currently moving toward its target endpoint.
func is_targeting_end() -> bool:
	return _moving_to_target


## Returns true while the platform is actively traveling.
func is_moving() -> bool:
	return _direction != 0.0


## Returns the cable attachment anchor node (falls back to self if unset).
func get_cable_anchor() -> Node3D:
	if is_instance_valid(cable_anchor):
		return cable_anchor
	return self


## Computes smooth cubic ease-in-out curve for normalized progress [param t].
func _smoothstep_progress(t: float) -> float:
	var c: float = clampf(t, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)
