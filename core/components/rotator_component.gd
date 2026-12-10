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

## Visibility notifier gating off-screen continuous rotation.
var _vis_notifier: VisibleOnScreenNotifier3D = null


## Disables processing until visible inside the active camera frustum.
func _ready() -> void:
	_initial_speed = speed
	set_process(false)
	_setup_visibility_gating()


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
	var on_screen: bool = not is_instance_valid(_vis_notifier) or _vis_notifier.is_on_screen()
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


## Configures [VisibleOnScreenNotifier3D] to sleep rotation when off-screen.
func _setup_visibility_gating() -> void:
	var existing: Node = NodeQuery.find_first_child_of_type(self, VisibleOnScreenNotifier3D)
	if existing is VisibleOnScreenNotifier3D:
		_vis_notifier = existing as VisibleOnScreenNotifier3D
	else:
		_vis_notifier = VisibleOnScreenNotifier3D.new()
		_vis_notifier.name = "RotatorVisibilityNotifier"
		_vis_notifier.aabb = AABB(Vector3(-2.0, -2.0, -2.0), Vector3(4.0, 4.0, 4.0))
		add_child(_vis_notifier)

	Utilities.safe_connect(_vis_notifier.screen_entered, _on_screen_entered)
	Utilities.safe_connect(_vis_notifier.screen_exited, _on_screen_exited)
	set_process(is_running and _vis_notifier.is_on_screen())


## Resumes rotation when entering the camera frustum if running.
func _on_screen_entered() -> void:
	if is_running:
		set_process(true)


## Pauses rotation when leaving the camera frustum.
func _on_screen_exited() -> void:
	set_process(false)
