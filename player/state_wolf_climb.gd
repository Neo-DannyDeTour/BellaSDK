## Manages vertical wall climbing and sliding in [StateWolfClimb].
class_name StateWolfClimb
extends WolfWallTraversalState

## Ascending and lateral climbing movement speed in meters per second.
const CLIMB_SPEED: float = 4.5

## Downward slide speed along wall when holding crouch.
const SLIDE_DOWN_SPEED: float = 7.5

## Normal vector of the climbing wall plane.
var wall_normal: Vector3 = Vector3.ZERO

## Whether the player is hanging stationary on the wall.
var is_hanging: bool = false


## Clings to wall, zeroes momentum, and caches wall normal.
func enter(msg: Dictionary = {}) -> void:
	print("StateWolfClimb: enter() called. Clinging to climbable wall.")
	var p: Player = _get_player()
	if not is_instance_valid(p):
		return

	_wall_lost_time = 0.0
	is_hanging = msg.get(&"hang_mode", false) == true
	wall_normal = msg.get(&"wall_normal", p.get_wall_normal())

	active_surface = _extract_climb_surface(msg)

	_snap_to_wall(p, wall_normal, "StateWolfClimb")
	p.velocity = Vector3.ZERO


## Solves vertical climb, crouch slide, and dismount inputs.
func physics_update(delta: float) -> void:
	var p: Player = _get_player()
	if not is_instance_valid(p):
		return

	if is_instance_valid(active_surface) and not active_surface.is_character_on_surface(p):
		print("StateWolfClimb: Character moved past surface bounds. Falling to ground.")
		active_surface.set_dismount_cooldown(p, 500)
		state_machine.transition_to(&"Air")
		return

	var is_jump_pressed: bool = (
		GestureInputManager.is_action_just_triggered(ACTION_JUMP)
		or GestureInputManager.is_action_just_pressed(ACTION_JUMP)
	)
	if is_jump_pressed:
		if _try_surface_transfer_jump(p, wall_normal, "StateWolfClimb"):
			return
		_perform_dismount_jump(p)
		return

	var is_interact_pressed: bool = (
		GestureInputManager.is_action_just_triggered(ACTION_INTERACT)
		or GestureInputManager.is_action_just_pressed(ACTION_INTERACT)
	)
	if is_interact_pressed:
		is_hanging = not is_hanging
		print("StateWolfClimb: Toggled stationary hang mode -> ", is_hanging)

	var is_crouching: bool = (
		GestureInputManager.is_action_active(ACTION_CROUCH)
		or GestureInputManager.is_action_pressed(ACTION_CROUCH)
	)

	var input_dir: Vector2 = GestureInputManager.get_vector(
		&"left", &"right", &"forward", &"backward"
	)

	var lateral_dir: Vector3 = Vector3.UP.cross(wall_normal).normalized()
	var horizontal_move: Vector3 = Vector3.ZERO
	var vertical_move: float = 0.0

	if not is_hanging:
		horizontal_move = lateral_dir * (-input_dir.x * CLIMB_SPEED)
		if is_crouching:
			vertical_move = -SLIDE_DOWN_SPEED
		else:
			vertical_move = -input_dir.y * CLIMB_SPEED

	p.velocity = horizontal_move
	p.velocity.y = vertical_move
	p.velocity -= wall_normal * 4.0

	p.move_and_slide()

	if p.is_on_floor() and (is_crouching or input_dir.y > 0.0):
		print("StateWolfClimb: Reached floor ground. Exiting to Ground.")
		state_machine.transition_to(&"Ground")
		return

	if _update_wall_lost_time(p, delta):
		print("StateWolfClimb: Lost wall contact beyond grace duration. Falling to Air.")
		if is_instance_valid(active_surface):
			active_surface.set_dismount_cooldown(p, 500)
		state_machine.transition_to(&"Air")


## Launches player away from wall into [StateAir].
func _perform_dismount_jump(p: Player) -> void:
	print("StateWolfClimb: Performing wall dismount jump.")
	if is_instance_valid(active_surface):
		active_surface.set_dismount_cooldown(p, 500)

	p.velocity = wall_normal * 6.5 + Vector3.UP * 5.0
	_transition_msg.clear()
	_transition_msg[&"jump"] = true
	state_machine.transition_to(&"Air", _transition_msg)
