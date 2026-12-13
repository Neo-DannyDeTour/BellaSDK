@tool
## Trigger volume requesting camera trauma through [ScreenEffectsCore].
class_name ScreenshakeEffect
extends EditorVolumeArea3D

@export_group("Shake Settings")
## Dictates whether the screen shake triggers once or repetitively.
@export var trigger_once: bool = true

## Peak trauma intensity requested from [ScreenEffectsCore].
@export_range(0.0, 16.0) var shake_intensity: float = 4.0

## Duration in seconds of sustained screen shake trauma.
@export var shake_duration: float = 2.5

## Tracks if the trigger has already activated to enforce single-fire.
var _triggered: bool = false


## Configures default debug visualizer styling for screenshake trigger volumes.
func _init() -> void:
	trigger_color = Color(1.0, 0.5, 0.0, 0.25)
	outline_color = Color(1.0, 0.7, 0.2, 0.9)
	trigger_text = "SCREENSHAKE"


## Configures player-only physics mask and connects body entry signal.
func _ready() -> void:
	print("ScreenshakeEffect: Initializing trigger volume: ", name)
	super._ready()

	if Engine.is_editor_hint():
		return

	collision_layer = CollisionLayers.MASK_NONE
	collision_mask = CollisionLayers.MASK_PLAYER

	Utilities.safe_connect(body_entered, _on_body_entered)


## Requests trauma via [signal Events.screenshake_requested] on player entry.
func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group(&"player"):
		return
	if trigger_once and _triggered:
		return

	_triggered = true
	print("ScreenshakeEffect: Activated by: ", body.name, ". Adding trauma.")
	var normalized_trauma: float = clampf(shake_intensity / 16.0, 0.0, 1.0)
	Events.screenshake_requested.emit(normalized_trauma, shake_duration)
