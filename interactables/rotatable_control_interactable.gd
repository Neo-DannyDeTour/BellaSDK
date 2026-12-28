## Base class for rotatable laser-puzzle interactables with shared player control lifecycle.
class_name RotatableControlInteractable
extends StaticBody3D

## Cooldown duration in seconds before player detachment is permitted.
const DETACH_COOLDOWN_SEC: float = 0.35

## Cooldown duration in seconds preventing immediate re-attachment.
const REATTACH_COOLDOWN_SEC: float = 0.4

## Duration in seconds of smooth stance transition tween when taking control.
const ALIGN_TWEEN_DURATION_SEC: float = 0.3

## Angular rotation speed of the rotatable pivot in radians per second.
@export var rotation_speed: float = 2.0

## Mouse sensitivity factor for yaw rotation during player control.
@export var mouse_sensitivity: float = 0.003

## Tracks whether a player currently exercises active manual control.
var is_controlled: bool = false

## Reference to [CharacterBody3D] currently operating this interactable.
var controlling_player: CharacterBody3D = null

## Active tween smoothly aligning player to stance marker position.
var _stance_tween: Tween = null

## Indicates whether player is actively tweening into operating stance.
var _is_aligning: bool = false

## Elapsed seconds since control was acquired to prevent instant detach.
var _control_timer: float = 0.0

## Timer preventing immediate re-attachment right after detaching.
var _reattach_cooldown_timer: float = 0.0

## Accumulated horizontal mouse input angle applied on next physics tick.
var _pending_mouse_rotation: float = 0.0


## Ticks re-attach cooldown and updates rotation, player tracking, and auto-release.
func _physics_process(delta: float) -> void:
	if _reattach_cooldown_timer > 0.0:
		_reattach_cooldown_timer = maxf(0.0, _reattach_cooldown_timer - delta)
		if _reattach_cooldown_timer <= 0.0:
			_on_control_state_changed()

	if is_controlled:
		_control_timer += delta
		_handle_rotation_input(delta)
		_update_controlled_player_transform()
		_check_auto_release()


## Captures mouse motion to steer the pivot and handles clean detachment.
func _unhandled_input(event: InputEvent) -> void:
	if not is_controlled:
		return

	if event is InputEventMouseMotion:
		var mouse_event: InputEventMouseMotion = event as InputEventMouseMotion
		_pending_mouse_rotation -= mouse_event.relative.x * mouse_sensitivity
		return

	if _control_timer >= DETACH_COOLDOWN_SEC:
		if (
			event.is_action_pressed(&"interact")
			or event.is_action_pressed(&"jump")
			or event.is_action_pressed(&"crouch")
			or event.is_action_pressed(&"ui_cancel")
		):
			print("%s: Detachment requested via unhandled input." % name)
			_release_control()
			var viewport: Viewport = get_viewport()
			if is_instance_valid(viewport):
				viewport.set_input_as_handled()


## Dispatches direct interaction call initiated by player character.
func interact_with(character: CharacterBody3D) -> void:
	var char_name: String = String(character.name) if is_instance_valid(character) else "null"
	print("%s: interact_with() called by: " % name, char_name)
	_on_interacted(character)


## Secondary alias for interaction triggers from external systems.
func interact(character: CharacterBody3D) -> void:
	print("%s: interact() alias called." % name)
	interact_with(character)


## Returns the [Node3D] pivot rotated during manual control; subclasses should override.
func _get_pivot_node() -> Node3D:
	return null


## Returns the [Marker3D] stance anchor for player alignment; subclasses should override.
func _get_stance_marker() -> Marker3D:
	return null


## Returns whether [param character] is permitted to assume control.
func _can_be_controlled_by(character: CharacterBody3D) -> bool:
	return is_instance_valid(character)


## Updates physics processing when control or cooldown state changes; subclasses may override.
func _on_control_state_changed() -> void:
	set_physics_process(is_controlled or _reattach_cooldown_timer > 0.0)


## Applies keyboard and mouse yaw rotation to the pivot node.
func _handle_rotation_input(delta: float) -> void:
	var turn_axis: float = GestureInputManager.get_axis(&"left", &"right")
	if is_zero_approx(turn_axis):
		if InputMap.has_action(&"ui_left") and InputMap.has_action(&"ui_right"):
			turn_axis = GestureInputManager.get_axis(&"ui_left", &"ui_right")

	var keyboard_rot: float = -turn_axis * rotation_speed * delta
	var total_rot: float = keyboard_rot + _pending_mouse_rotation
	_pending_mouse_rotation = 0.0

	if not is_zero_approx(total_rot):
		var pivot: Node3D = _get_pivot_node()
		if is_instance_valid(pivot):
			pivot.rotate_y(total_rot)


## Keeps player positioned and oriented facing stand during control.
func _update_controlled_player_transform() -> void:
	if not is_instance_valid(controlling_player):
		return
	var marker: Marker3D = _get_stance_marker()
	if not is_instance_valid(marker):
		return

	if not _is_aligning:
		controlling_player.global_position = marker.global_position

	var center_point: Vector3 = Vector3(
		global_position.x, controlling_player.global_position.y, global_position.z
	)
	if not controlling_player.global_position.is_equal_approx(center_point):
		controlling_player.look_at(center_point, Vector3.UP)


## Releases control if player moves beyond maximum allowed range.
func _check_auto_release() -> void:
	if not is_instance_valid(controlling_player):
		return

	var marker: Marker3D = _get_stance_marker()
	var check_pos: Vector3 = (
		marker.global_position if is_instance_valid(marker) else global_position
	)
	var dist_sq: float = check_pos.distance_squared_to(controlling_player.global_position)
	if dist_sq > 9.0:
		print("%s: Player out of range. Auto-releasing." % name)
		_release_control()


## Toggles control state upon receiving interaction signal.
func _on_interacted(character: CharacterBody3D) -> void:
	if _reattach_cooldown_timer > 0.0:
		print("%s: Interaction rejected during re-attach cooldown." % name)
		return

	if not _can_be_controlled_by(character):
		return

	if not is_controlled:
		_take_control(character)
	elif _control_timer >= DETACH_COOLDOWN_SEC:
		_release_control()


## Binds player, locks physics, and tweens character to stance marker.
func _take_control(character: CharacterBody3D) -> void:
	if not is_instance_valid(character):
		return

	print("%s: Player took control: " % name, character.name)
	is_controlled = true
	_control_timer = 0.0
	_pending_mouse_rotation = 0.0
	controlling_player = character

	if controlling_player.has_method(&"set_machine_lock"):
		controlling_player.call(&"set_machine_lock", true)
	_on_control_state_changed()

	var marker: Marker3D = _get_stance_marker()
	if is_instance_valid(marker):
		_stance_tween = Utilities.reset_tween_ext(
			self, _stance_tween, Tween.TRANS_CUBIC, Tween.EASE_OUT
		)
		if _stance_tween != null:
			_is_aligning = true
			_stance_tween.tween_property(
				controlling_player,
				"global_position",
				marker.global_position,
				ALIGN_TWEEN_DURATION_SEC
			)
			_stance_tween.tween_callback(
				func() -> void:
					_is_aligning = false
					print("%s: Player aligned to stance marker." % name)
			)
		else:
			_is_aligning = false
	else:
		if is_instance_valid(_stance_tween):
			_stance_tween.kill()
		_is_aligning = false


## Restores player physics state and disengages active control.
func _release_control() -> void:
	print("%s: Player released control." % name)
	is_controlled = false
	_is_aligning = false
	_control_timer = 0.0
	_reattach_cooldown_timer = REATTACH_COOLDOWN_SEC
	_pending_mouse_rotation = 0.0

	if is_instance_valid(_stance_tween):
		_stance_tween.kill()

	if is_instance_valid(controlling_player):
		if controlling_player.has_method(&"set_machine_lock"):
			controlling_player.call(&"set_machine_lock", false)

	controlling_player = null
	_on_control_state_changed()
