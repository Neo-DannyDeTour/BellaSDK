## Throwable plastic utility shelf supporting kinematic grab windup and [RigidBody3D] fling.
class_name ThrowableShelf
extends RigidBody3D

## Emitted once the shelf is released and launched with a physics impulse.
signal shelf_thrown(throw_dir: Vector3)

## Action identifier used when an NPC throws this shelf aside.
const ACTION_THROW: StringName = &"shelf_throw"
## Default plastic shelf mass in kilograms.
const DEFAULT_MASS_KG: float = 8.0
## Vertical lift offset in meters during the kinematic grab windup phase.
const GRAB_LIFT_M: float = 0.14
## Roll tilt in radians during the grab windup before explosive release.
const GRAB_TILT_RAD: float = deg_to_rad(10.0)
## Minimum squared planar vector length treated as a valid throw direction.
const MIN_DIR_LEN_SQ: float = 0.0004
## Default physics mask matching solid world geometry and player characters.
const SHELF_COLLISION_MASK: int = CollisionLayers.MASK_SOLID_WORLD | CollisionLayers.MASK_PLAYER

## Enables NPC throw manipulation when true.
@export var throwable: bool = true
## Optional [NavigationLink3D] disabled automatically once this shelf is thrown clear.
@export var linked_nav_link: NodePath = NodePath()
## Linear horizontal impulse magnitude in N*s applied on throw release.
@export_range(10.0, 140.0, 1.0) var throw_impulse: float = 52.0
## Upward vertical impulse magnitude in N*s so the thrown shelf clears the floor.
@export_range(2.0, 60.0, 1.0) var throw_up_impulse: float = 16.0
## Rotational torque impulse magnitude in N*m*s for realistic plastic tumble spin.
@export_range(0.0, 40.0, 0.5) var throw_torque_impulse: float = 14.0

## True once the shelf has been thrown out of the path.
var _is_thrown: bool = false
## True while an NPC is actively lifting/winding up the shelf before release.
var _is_grabbed: bool = false
## Active [Tween] driving the brief kinematic windup lift before physics release.
var _grab_tween: Tween = null


## Keeps the shelf kinematically frozen upright on the floor until grabbed and thrown.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	can_sleep = true
	collision_layer = CollisionLayers.MASK_SOLID_WORLD
	collision_mask = SHELF_COLLISION_MASK
	if mass <= 0.1:
		mass = DEFAULT_MASS_KG
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true


## Kills any active grab windup [Tween] when leaving the scene tree.
func _exit_tree() -> void:
	Utilities.safe_kill_tween(_grab_tween)


## Returns true once this shelf has been thrown clear of the path.
func is_cleared() -> bool:
	return _is_thrown


## Returns true when [member throwable] is enabled and the shelf has not been grabbed or thrown.
func can_throw() -> bool:
	return throwable and not _is_thrown and not _is_grabbed


## Plays a brief kinematic windup lift and tilt synced to the NPC grab phase.
func begin_grab(approach_dir: Vector3, windup_duration: float = 0.55) -> void:
	if not can_throw():
		return
	_is_grabbed = true
	freeze = true

	var fwd: Vector3 = Vector3(approach_dir.x, 0.0, approach_dir.z)
	if fwd.length_squared() < MIN_DIR_LEN_SQ:
		fwd = -global_transform.basis.z
		fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() >= MIN_DIR_LEN_SQ else Vector3.FORWARD

	var target_pos: Vector3 = global_position + Vector3(0.0, GRAB_LIFT_M, 0.0)
	var target_basis: Basis = (
		(Basis(fwd, -GRAB_TILT_RAD) * global_transform.basis).orthonormalized()
	)
	var target_quat: Quaternion = _global_basis_to_local_quat(target_basis)

	if windup_duration <= 0.0 or not is_inside_tree():
		global_position = target_pos
		quaternion = target_quat
		return

	var tw: Tween = Utilities.reset_tween(self, _grab_tween)
	_grab_tween = tw
	if not is_instance_valid(tw):
		global_position = target_pos
		quaternion = target_quat
		return

	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "global_position", target_pos, windup_duration)
	tw.tween_property(self, "quaternion", target_quat, windup_duration)


## Unfreezes the shelf and launches it along [param throw_dir] with Jolt linear + torque impulses.
func release_throw(throw_dir: Vector3, thrower: PhysicsBody3D = null) -> void:
	if _is_thrown or not throwable:
		return
	Utilities.safe_kill_tween(_grab_tween)
	_is_grabbed = false
	_is_thrown = true

	var fling_dir: Vector3 = Vector3(throw_dir.x, 0.0, throw_dir.z)
	if fling_dir.length_squared() < MIN_DIR_LEN_SQ:
		fling_dir = global_transform.basis.x
		fling_dir.y = 0.0
	fling_dir = (
		fling_dir.normalized() if fling_dir.length_squared() >= MIN_DIR_LEN_SQ else Vector3.RIGHT
	)

	if is_instance_valid(thrower):
		add_collision_exception_with(thrower)

	freeze = false
	sleeping = false
	var linear_imp: Vector3 = fling_dir * throw_impulse + Vector3.UP * throw_up_impulse
	var spin_axis: Vector3 = Vector3.UP.cross(fling_dir)
	if spin_axis.length_squared() < MIN_DIR_LEN_SQ:
		spin_axis = Vector3.FORWARD
	else:
		spin_axis = spin_axis.normalized()

	apply_central_impulse(linear_imp)
	apply_torque_impulse((spin_axis + Vector3.UP * 0.45).normalized() * throw_torque_impulse)

	if not linked_nav_link.is_empty():
		var link_node: Node = get_node_or_null(linked_nav_link)
		if link_node is NavigationLink3D:
			(link_node as NavigationLink3D).enabled = false

	shelf_thrown.emit(fling_dir)
	print("ThrowableShelf: ", name, " thrown -> ", fling_dir)


## Converts a world-space [Basis] into a local [Quaternion] relative to the parent [Node3D].
func _global_basis_to_local_quat(world_basis: Basis) -> Quaternion:
	var parent_3d: Node3D = get_parent() as Node3D
	if is_instance_valid(parent_3d):
		var local_basis: Basis = (
			(parent_3d.global_transform.basis.inverse() * world_basis).orthonormalized()
		)
		return local_basis.get_rotation_quaternion()
	return world_basis.orthonormalized().get_rotation_quaternion()
