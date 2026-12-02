## A 3D component that continually rotates its parent along a specified axis.
##
## Attach this as a child to rotate objects like fans, gears, or platforms automatically.
class_name RotatorComponent
extends Node3D

@export_group("Rotation Settings")
## The speed of rotation in radians per second. Negative values reverse the direction.
@export var speed: float = 5.0

## The axis to rotate around: 0 for X, 1 for Y, 2 for Z.
@export_enum("X (Pitch)", "Y (Yaw)", "Z (Roll)") var axis: int = 2

## Visibility notifier gating off-screen continuous rotation.
var _vis_notifier: VisibleOnScreenNotifier3D = null


## Disables processing until visible inside the active camera frustum.
func _ready() -> void:
	set_process(false)
	_setup_visibility_gating()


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
	set_process(_vis_notifier.is_on_screen())


## Resumes rotation when entering the camera frustum.
func _on_screen_entered() -> void:
	set_process(true)


## Pauses rotation when leaving the camera frustum.
func _on_screen_exited() -> void:
	set_process(false)
