@tool
## A volume that instantly moves the player to a connected portal node.
##
## Facilitates instant relocation from this [Area3D] to the assigned [member connect_portal].
class_name Teleport
extends BaseTriggerArea3D

## Default cooldown in seconds suppressing immediate re-trigger on a linked destination portal.
const ARRIVAL_SUPPRESSION_COOLDOWN: float = 0.5

## The target portal [Area3D] to teleport the player to.
@export_category("Portal References")
@export var connect_portal: Area3D

## The audio player for the teleportation sound effect.
@export var portal_sound: AudioStreamPlayer

## Tracks arriving body instance IDs to suppression expiry timestamps in milliseconds.
var _suppressed_bodies: Dictionary = {}


## Configures default trigger properties allowing continuous portal re-entry.
func _init() -> void:
	trigger_once = false


## Prepares audio player references and initializes base trigger bounds.
func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return

	if portal_sound == null:
		portal_sound = get_node_or_null("AudioStreamPlayer") as AudioStreamPlayer


## Suppresses immediate re-triggering for [param body] arriving from a linked portal.
func suppress_body_arrival(
	body: Node3D, cooldown_sec: float = ARRIVAL_SUPPRESSION_COOLDOWN
) -> void:
	if not is_instance_valid(body):
		return
	var expiry_msec: int = Time.get_ticks_msec() + int(round(maxf(0.0, cooldown_sec) * 1000.0))
	_suppressed_bodies[body.get_instance_id()] = expiry_msec


## Triggers the teleport action when the player enters the volume.
func _on_player_entered(player: Node3D) -> void:
	if _is_body_suppressed(player):
		print("Portal suppressed: Ignoring immediate re-trigger for arriving player.")
		return

	print("Portal triggered: Player detected, starting teleport sequence.")

	if is_instance_valid(connect_portal):
		if connect_portal is Teleport:
			(connect_portal as Teleport).suppress_body_arrival(player)
		var destination: Vector3 = connect_portal.global_position
		player.global_position = destination
		print("Portal executing: Player transformed to destination.")

		_play_portal_sounds()
	else:
		print("Portal executing: Warning - No connect_portal assigned.")


## Clears arrival suppression once the player leaves this portal volume.
func _on_player_exited(player: Node3D) -> void:
	if is_instance_valid(player):
		_suppressed_bodies.erase(player.get_instance_id())


## Returns true while [param body] is suppressed after arriving from a linked portal.
func _is_body_suppressed(body: Node3D) -> bool:
	if not is_instance_valid(body):
		return false
	var body_id: int = body.get_instance_id()
	if not _suppressed_bodies.has(body_id):
		return false
	var expiry_msec: int = int(_suppressed_bodies[body_id])
	if Time.get_ticks_msec() >= expiry_msec:
		_suppressed_bodies.erase(body_id)
		return false
	return true


## Plays the portal sound effect if valid.
func _play_portal_sounds() -> void:
	if not is_instance_valid(portal_sound):
		print("Portal executing: Warning - No portal_sound node found.")
		return

	print("Portal executing: Playing random portal stream.")
	if is_instance_valid(AudioManager):
		AudioManager.play_player_with_caption(portal_sound)
	else:
		portal_sound.play()
