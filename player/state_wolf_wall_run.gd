## Manages wolf wall running mechanics and high-speed dismount kicks.
class_name StateWolfWallRun
extends WolfWallTraversalState

## Sustained forward wall run speed magnitude in meters per second.
const WALL_RUN_SPEED: float = 12.0

## Maximum wall run duration in seconds before dropping.
const MAX_WALL_RUN_TIME: float = 2.5

## Lateral impulse applied when jumping off the wall (15m jump).
const WALL_JUMP_KICK_IMPULSE: float = 20.0

## Camera roll tilt angle in degrees during wall run.
const CAMERA_ROLL_ANGLE: float = 14.0

## Outward surface normal of active wall.
var current_wall_normal: Vector3 = Vector3.ZERO

## Normalized heading vector along wall.
var wall_run_dir: Vector3 = Vector3.ZERO

## Elapsed time on the current wall segment.
var wall_run_timer: float = 0.0

## Wall side sign multiplier (-1 left, 1 right).
var wall_side: float = 1.0


## Cleans up active wall run visual effects when removed from scene tree.
func _exit_tree() -> void:
	Events.wolf_wall_run_vfx_toggled.emit(false)


## Initializes wall run direction, speed, and camera roll.
func enter(msg: Dictionary = {}) -> void:
	print("StateWolfWallRun: enter() called. Initializing wall run.")
	Events.wolf_wall_run_vfx_toggled.emit(true)
	var p: Player = _get_player()
	if not is_instance_valid(p):
		return

	wall_run_timer = 0.0
	_wall_lost_time = 0.0
	current_wall_normal = msg.get(&"wall_normal", p.get_wall_normal())

	active_surface = _extract_climb_surface(msg)

	_snap_to_wall(p, current_wall_normal, "StateWolfWallRun")

	var cam_fwd: Vector3 = p.camera_controller.get_camera_look_dir().normalized()
	var tangent: Vector3 = Vector3.UP.cross(current_wall_normal).normalized()

	if tangent.dot(cam_fwd) < 0.0:
		tangent = -tangent

	wall_run_dir = tangent

	var cam_right: Vector3 = p.camera_controller.get_camera_right_dir()
	wall_side = 1.0 if current_wall_normal.dot(cam_right) < 0.0 else -1.0

	p.velocity.y = 1.5


## Solves forward wall run movement, gravity, and dismount.
func physics_update(delta: float) -> void:
	var p: Player = _get_player()
	if not is_instance_valid(p):
		return

	var is_interact_pressed: bool = (
		GestureInputManager.is_action_just_triggered(ACTION_INTERACT)
		or GestureInputManager.is_action_just_pressed(ACTION_INTERACT)
	)
	if is_interact_pressed:
		print("StateWolfWallRun: Interact pressed. Stopping wall run to hang.")
		_transition_msg.clear()
		_transition_msg[&"wall_normal"] = current_wall_normal
		_transition_msg[&"climb_surface"] = active_surface
		_transition_msg[&"hang_mode"] = true
		state_machine.transition_to(&"WolfClimb", _transition_msg)
		return

	var is_jump_pressed: bool = (
		GestureInputManager.is_action_just_triggered(ACTION_JUMP)
		or GestureInputManager.is_action_just_pressed(ACTION_JUMP)
	)

	if is_jump_pressed:
		if _try_surface_transfer_jump(p, current_wall_normal, "StateWolfWallRun"):
			return
		_perform_wall_jump(p)
		return

	if is_instance_valid(active_surface) and not active_surface.is_character_on_surface(p):
		print("StateWolfWallRun: Run off surface edge. Falling with coyote grace.")
		if is_instance_valid(active_surface):
			active_surface.set_dismount_cooldown(p, 500)
		_transition_msg.clear()
		_transition_msg[&"wall_coyote"] = true
		_transition_msg[&"wall_normal"] = current_wall_normal
		_transition_msg[&"wall_run_dir"] = wall_run_dir
		state_machine.transition_to(&"Air", _transition_msg)
		return

	wall_run_timer += delta

	p.velocity.y = move_toward(p.velocity.y, -1.5, 3.5 * delta)
	p.velocity.x = wall_run_dir.x * WALL_RUN_SPEED
	p.velocity.z = wall_run_dir.z * WALL_RUN_SPEED
	p.velocity -= current_wall_normal * (2.5 * delta * 60.0)

	p.move_and_slide()

	_apply_camera_roll(p, delta)

	if _update_wall_lost_time(p, delta) or wall_run_timer >= MAX_WALL_RUN_TIME or p.is_on_floor():
		print("StateWolfWallRun: Exiting wall run -> lost wall, ground hit, or timeout.")
		if is_instance_valid(active_surface):
			active_surface.set_dismount_cooldown(p, 500)
		state_machine.transition_to(&"Air")


## Restores camera roll angle to zero on state exit.
func exit() -> void:
	print("StateWolfWallRun: exit() resetting camera roll angle.")
	Events.wolf_wall_run_vfx_toggled.emit(false)
	var p: Player = _get_player()
	if is_instance_valid(p) and is_instance_valid(p.camera_controller):
		p.camera_controller.eyes.rotation.z = 0.0


## Smoothly rolls camera eyes into the wall run angle.
func _apply_camera_roll(p: Player, delta: float) -> void:
	if not is_instance_valid(p.camera_controller):
		return
	var target_roll: float = deg_to_rad(CAMERA_ROLL_ANGLE * wall_side)
	p.camera_controller.eyes.rotation.z = lerpf(
		p.camera_controller.eyes.rotation.z, target_roll, delta * 8.0
	)


## Launches player diagonally away from wall into [StateAir].
func _perform_wall_jump(p: Player) -> void:
	print("StateWolfWallRun: Performing wall run 15m dismount jump.")
	if is_instance_valid(active_surface):
		active_surface.set_dismount_cooldown(p, 600)

	p.global_position += current_wall_normal * 0.35

	var kick_dir: Vector3 = (current_wall_normal * 1.5 + wall_run_dir * 0.7).normalized()
	p.velocity = kick_dir * WALL_JUMP_KICK_IMPULSE
	p.velocity.y = 7.5

	_transition_msg.clear()
	_transition_msg[&"jump"] = true
	_transition_msg[&"wall_jump_launch"] = true
	_transition_msg[&"launch_duration"] = 0.85
	state_machine.transition_to(&"Air", _transition_msg)
