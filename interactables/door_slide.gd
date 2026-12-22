## A basic sliding door that responds to player proximity using physics triggers.
##
## Automatically manages its own state transitions (opening and closing animations)
## and incorporates logic to handle rapid enter/exit events gracefully.
class_name DoorSlide
extends Node3D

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

## Handles the actual spatial movement of the door meshes.
@onready var anim_player: AnimationPlayer = $Anim
## Delays the door closing automatically if the player steps out of the zone briefly.
@onready var close_timer: Timer = $CloseTimer


## Opens the door when energized by an [OutputTransmitter3D] or power source.
func power_on() -> void:
	_is_powered = true
	if is_instance_valid(close_timer):
		close_timer.stop()
	if not is_open and not is_moving:
		open()
	elif is_moving:
		pending_open = true


## Closes the door when de-energized by an [OutputTransmitter3D] unless a player is inside.
func power_off() -> void:
	_is_powered = false
	if is_open and not is_moving and not player_detected:
		close()
	elif is_moving:
		pending_open = false


## Opens the door if a player steps into the interaction bounds.
## [param body]: The 3D physics node that entered the area.
func _on_detector_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") and not is_open and not is_moving:
		close_timer.stop()
		open()
		player_detected = true
	elif body.is_in_group("player") and is_moving:
		pending_open = true
		player_detected = true


## Begins the auto-closing sequence once the player leaves the interaction bounds.
## [param body]: The 3D physics node that exited the area.
func _on_detector_body_exited(body: Node3D) -> void:
	if body.is_in_group("player") and is_open and not is_moving:
		player_detected = false
		pending_open = false
		if not _is_powered:
			close_timer.start()
			close()


## Triggers the animation to open the door, waiting for completion before updating internal states.
func open() -> void:
	if not is_instance_valid(anim_player):
		is_open = true
		return
	is_moving = true
	anim_player.play("Open")
	await anim_player.animation_finished
	is_open = true
	is_moving = false
	print("OPEN")

	if (is_instance_valid(close_timer) and close_timer.time_left > 0) or _is_powered:
		pass
	elif (not is_instance_valid(close_timer) or close_timer.time_left == 0) and not player_detected:
		close()


## Reverses the animation to close the door, checking for pending reopen requests afterward.
func close() -> void:
	if not is_instance_valid(anim_player):
		is_open = false
		return
	is_moving = true
	anim_player.play_backwards("Open")
	await anim_player.animation_finished
	is_open = false
	is_moving = false
	pending_open = false
	print("CLOSE")

	if pending_open or player_detected or _is_powered:
		open()
		pending_open = false
