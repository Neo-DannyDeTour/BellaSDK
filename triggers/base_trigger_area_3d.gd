@tool
## Base 3D area trigger encapsulating player filtering, single-fire logic, and volume visuals.
class_name BaseTriggerArea3D
extends EditorVolumeArea3D

## Emitted when a valid player node enters the trigger volume.
signal player_entered(player: Node3D)

## Emitted when a valid player node exits the trigger volume.
signal player_exited(player: Node3D)

@export_group("Trigger Settings")
## Determines if the trigger action should only fire on the first player entry.
@export var trigger_once: bool = true

## Controls whether player entry immediately consumes this trigger as spent.
@export var auto_consume_on_entry: bool = true

## Tracks whether this trigger has already executed its action.
var _has_triggered: bool = false


## Initializes collision layers, connects signals, and prepares editor visuals.
func _ready() -> void:
	super._ready()

	if Engine.is_editor_hint():
		return

	collision_layer = CollisionLayers.MASK_NONE
	collision_mask = CollisionLayers.MASK_PLAYER

	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)


## Adopts uncustomized child collision shape dimensions for legacy trigger prefabs.
func _should_sync_from_collision_shape() -> bool:
	return true


## Validates whether [param body] represents an active player character.
func _is_player(body: Node3D) -> bool:
	if not is_instance_valid(body):
		return false
	return body.is_in_group(&"player") or body.name.begins_with("Player")


## Handles engine body entry signal, validates player identity, and dispatches callbacks.
func _on_body_entered(body: Node3D) -> void:
	if Engine.is_editor_hint() or not _is_player(body):
		return

	if trigger_once and _has_triggered:
		return

	if auto_consume_on_entry:
		_has_triggered = true
	print(name, ": Player entered volume -> ", body.name)
	player_entered.emit(body)
	_on_player_entered(body)


## Handles engine body exit signal, validates player identity, and dispatches callbacks.
func _on_body_exited(body: Node3D) -> void:
	if Engine.is_editor_hint() or not _is_player(body):
		return

	print(name, ": Player exited volume -> ", body.name)
	player_exited.emit(body)
	_on_player_exited(body)


## Virtual callback executed when a valid player enters the volume. Override in subclass.
func _on_player_entered(_player: Node3D) -> void:
	pass


## Virtual callback executed when a valid player exits the volume. Override in subclass.
func _on_player_exited(_player: Node3D) -> void:
	pass
