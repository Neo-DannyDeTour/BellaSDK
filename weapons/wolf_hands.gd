## First-person wolf claw overlay controller toggled during player wolf transformation.
class_name WolfHands
extends Node3D

# --------------------------------------
# PUBLIC VARIABLES
# --------------------------------------
## Tracks whether the wolf hands overlay is currently active.
var is_active: bool = false


# --------------------------------------
# LIFECYCLE METHODS
# --------------------------------------
## Initializes the overlay hidden and disables per-frame processing at idle.
func _ready() -> void:
	set_process(false)
	set_physics_process(false)
	visible = is_active


# --------------------------------------
# PUBLIC METHODS
# --------------------------------------
## Toggles visibility and active state of the first-person wolf claw overlay.
func set_active(active: bool) -> void:
	is_active = active
	visible = active
