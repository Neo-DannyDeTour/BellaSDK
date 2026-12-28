## A basic sliding door that responds to player proximity using physics triggers.
##
## Automatically manages its own state transitions (opening and closing animations)
## and incorporates logic to handle rapid enter/exit events gracefully.
class_name DoorSlide
extends Node3D

## Explicit door motion lifecycle states.
enum DoorState {
	CLOSED,
	OPENING,
	OPEN,
	CLOSING,
}

## Indicates whether the door's geometry is currently in motion.
var is_moving: bool = false
## Tracks if the door has reached its fully open state.
var is_open: bool = false
## Caches if the player is currently standing inside the proximity trigger zone.
var player_detected: bool = false
## Flags whether an open command was issued while the door was still closing.
var pending_open: bool = false
## Tracks whether an external [OutputTransmitter3D] is currently holding the door open.
var _is_powered: bool = false

## Current door state machine state.
var _state: DoorState = DoorState.CLOSED

## Handles the actual spatial movement of the door meshes.
@onready var anim_player: AnimationPlayer = $Anim
## Delays the door closing automatically if the player steps out of the zone briefly.
@onready var close_timer: Timer = $CloseTimer


## Connects animation and close timer signals to drive state transitions.
func _ready() -> void:
	if (
		is_instance_valid(anim_player)
		and not anim_player.animation_finished.is_connected(_on_animation_finished)
	):
		anim_player.animation_finished.connect(_on_animation_finished)
	if (
		is_instance_valid(close_timer)
		and not close_timer.timeout.is_connected(_on_close_timer_timeout)
	):
		close_timer.timeout.connect(_on_close_timer_timeout)


## Stops active timers and animations and resets transient motion state on teardown.
func _exit_tree() -> void:
	if is_instance_valid(close_timer):
		close_timer.stop()
	if is_instance_valid(anim_player):
		anim_player.stop()
	player_detected = false
	pending_open = false
	if _state == DoorState.OPENING or _state == DoorState.CLOSING:
		_set_state(DoorState.CLOSED)


## Opens the door when energized by an [OutputTransmitter3D] or power source.
func power_on() -> void:
	_is_powered = true
	if is_instance_valid(close_timer):
		close_timer.stop()
	match _state:
		DoorState.CLOSED:
			pending_open = false
			open()
		DoorState.CLOSING:
			pending_open = true
		DoorState.OPENING, DoorState.OPEN:
			pending_open = false


## Closes the door when de-energized by an [OutputTransmitter3D] unless a player is inside.
func power_off() -> void:
	_is_powered = false
	match _state:
		DoorState.OPEN:
			if not player_detected:
				close()
		DoorState.CLOSING:
			if not player_detected:
				pending_open = false
		DoorState.OPENING, DoorState.CLOSED:
			pending_open = false


## Opens the door if a player steps into the interaction bounds.
## [param body]: The 3D physics node that entered the area.
func _on_detector_body_entered(body: Node3D) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if not is_instance_valid(body) or not body.is_in_group(&"player"):
		return

	player_detected = true
	if is_instance_valid(close_timer):
		close_timer.stop()

	match _state:
		DoorState.CLOSED:
			pending_open = false
			open()
		DoorState.CLOSING:
			pending_open = true
		DoorState.OPENING, DoorState.OPEN:
			pending_open = false


## Begins the auto-closing delay once the player leaves the interaction bounds.
## [param body]: The 3D physics node that exited the area.
func _on_detector_body_exited(body: Node3D) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if not is_instance_valid(body) or not body.is_in_group(&"player"):
		return

	player_detected = false
	if not _is_powered:
		pending_open = false
		if _state == DoorState.OPEN and is_instance_valid(close_timer):
			close_timer.start()


## Triggers the animation to open the door.
func open() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if _state == DoorState.OPENING or _state == DoorState.OPEN:
		return

	if is_instance_valid(close_timer):
		close_timer.stop()
	pending_open = false
	_set_state(DoorState.OPENING)
	if is_instance_valid(anim_player) and anim_player.has_animation(&"Open"):
		anim_player.play(&"Open")


## Reverses the animation to close the door.
func close() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if _state == DoorState.CLOSING or _state == DoorState.CLOSED:
		return

	if is_instance_valid(close_timer):
		close_timer.stop()
	_set_state(DoorState.CLOSING)
	if is_instance_valid(anim_player) and anim_player.has_animation(&"Open"):
		anim_player.play_backwards(&"Open")


## Closes the door when the close delay timer finishes and no player is inside the zone.
func _on_close_timer_timeout() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if _state == DoorState.OPEN and not player_detected and not _is_powered:
		close()


## Advances the door state machine when the Open animation completes forward or backward.
func _on_animation_finished(anim_name: StringName) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if anim_name != &"Open":
		return

	match _state:
		DoorState.OPENING:
			_set_state(DoorState.OPEN)
			print("OPEN")
			if (
				not player_detected
				and not _is_powered
				and is_instance_valid(close_timer)
				and close_timer.is_stopped()
			):
				close_timer.start()
		DoorState.CLOSING:
			_set_state(DoorState.CLOSED)
			print("CLOSE")
			var should_reopen: bool = pending_open or player_detected or _is_powered
			pending_open = false
			if should_reopen:
				open()


## Updates the explicit door state and synchronizes public boolean state fields.
func _set_state(new_state: DoorState) -> void:
	_state = new_state
	is_moving = _state == DoorState.OPENING or _state == DoorState.CLOSING
	is_open = _state == DoorState.OPEN
