## A 3D component that continually rotates its parent along a specified axis.
##
## Attach this as a child to rotate objects like fans, gears, or platforms automatically.
class_name RotatorComponent
extends Node3D

## Emitted once deceleration completes and rotation stops completely.
signal rotation_stopped

@export_group("Rotation Settings")
## The speed of rotation in radians per second. Negative values reverse the direction.
@export var speed: float = 5.0

## The axis to rotate around: 0 for X, 1 for Y, 2 for Z.
@export_enum("X (Pitch)", "Y (Yaw)", "Z (Roll)") var axis: int = 2

## Whether continuous rotation is currently enabled.
@export var is_running: bool = true

## Cached initial rotation speed restored when powered back on.
var _initial_speed: float = 5.0

## Active tween decelerating [member speed] to zero.
var _decel_tween: Tween = null

## Visibility gate component pausing off-screen continuous rotation.
var _vis_gate: VisibilityGateComponent = null


## Disables processing until visible inside the active camera frustum.
func _ready() -> void:
	_initial_speed = speed
	set_process(false)
	_vis_gate = (
		VisibilityGateComponent
		. attach(
			self,
			AABB(Vector3(-2.0, -2.0, -2.0), Vector3(4.0, 4.0, 4.0)),
			&"RotatorVisibilityNotifier",
		)
	)
	Utilities.safe_connect(_vis_gate.visibility_changed, _on_visibility_changed)
	set_process(is_running and _vis_gate.is_on_screen)


## Kills any active deceleration tween when leaving the scene tree.
func _exit_tree() -> void:
	Utilities.safe_kill_tween(_decel_tween)


## Called every frame to rotate the [Node3D] around its local axis.
## Lifecycle trigger: _process.
## [param delta] The time elapsed since the previous frame.
## Returns void.
func _process(delta: float) -> void:
	# We use rotate_object_local so if you tilt the fan on a wall,
	# it still spins correctly around its own center, not the world's center.
	if axis == 0:
		rotate_object_local(Vector3.RIGHT, speed * delta)
	elif axis == 1:
		rotate_object_local(Vector3.UP, speed * delta)
	elif axis == 2:
		rotate_object_local(Vector3.FORWARD, speed * delta)


## Enables continuous rotation, restoring [member _initial_speed] if stopped.
func power_on() -> void:
	Utilities.safe_kill_tween(_decel_tween)
	_decel_tween = null
	if is_zero_approx(speed) and not is_zero_approx(_initial_speed):
		speed = _initial_speed
	is_running = true
	var on_screen: bool = not is_instance_valid(_vis_gate) or _vis_gate.is_on_screen
	set_process(on_screen)


## Smoothly spins down rotation via [method stop_rotation].
func power_off() -> void:
	stop_rotation()


## Smoothly decelerates [member speed] to zero over [param decel_sec], then disables processing.
func stop_rotation(decel_sec: float = 1.8) -> void:
	if not is_running and is_zero_approx(speed):
		return
	if not is_zero_approx(speed):
		_initial_speed = speed
	is_running = false
	Utilities.safe_kill_tween(_decel_tween)
	_decel_tween = null

	if decel_sec <= 0.0 or not is_inside_tree():
		speed = 0.0
		set_process(false)
		rotation_stopped.emit()
		return

	_decel_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_decel_tween.tween_property(self, "speed", 0.0, decel_sec)
	_decel_tween.tween_callback(_on_decel_finished)


## Finalizes stop state once [member speed] reaches zero.
func _on_decel_finished() -> void:
	speed = 0.0
	set_process(false)
	rotation_stopped.emit()


## Updates rotation processing when camera frustum visibility changes.
func _on_visibility_changed(on_screen: bool) -> void:
	set_process(is_running and on_screen)


## Resumes rotation when entering the camera frustum if running.
func _on_screen_entered() -> void:
	if is_instance_valid(_vis_gate):
		_vis_gate.set_on_screen(true)
	if is_running:
		set_process(true)
