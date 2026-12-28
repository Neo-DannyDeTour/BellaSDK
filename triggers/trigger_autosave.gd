@tool
## Physics trigger volume updating the checkpoint position and writing a rolling autosave.
##
## Inspired by Source [code]trigger_autosave[/code], [TriggerAutosave] verifies that the
## entering player is alive and meets [member minimum_health] before updating
## [member SaveManager.last_checkpoint_pos] and queueing an off-thread rolling autosave.
class_name TriggerAutosave
extends BaseTriggerArea3D

@export_category("Autosave Settings")
## Optional display label stored in the autosave metadata. Defaults to "Checkpoint" when empty.
@export var checkpoint_name: String = ""

## Minimum player health required to trigger an autosave. Prevents saving near death.
@export_range(0, 1000, 1) var minimum_health: int = 1

## If true, displays a brief non-blocking HUD notice when the autosave is triggered.
@export var notify_hud: bool = true


## Initializes editor visualizer defaults and defers consumption until health checks pass.
func _ready() -> void:
	auto_consume_on_entry = false
	if trigger_text == "TRIGGER":
		trigger_text = "AUTOSAVE"
	if trigger_color == Color(0.9, 0.5, 0.1, 0.25):
		trigger_color = Color(0.2, 0.85, 0.4, 0.25)
	if outline_color == Color(1.0, 0.8, 0.3, 0.9):
		outline_color = Color(0.35, 1.0, 0.55, 0.9)
	super._ready()


## Validates player survival and health threshold, updates checkpoint, and queues an autosave.
func _on_player_entered(player_node: Node3D) -> void:
	if not _is_player_eligible_for_autosave(player_node):
		print("TriggerAutosave: Skipping autosave because player failed health/alive check.")
		return

	if not is_instance_valid(SaveManager) or SaveManager.is_loading_save():
		return

	var checkpoint_pos: Vector3 = global_position
	if checkpoint_pos == Vector3.ZERO and is_instance_valid(player_node):
		checkpoint_pos = player_node.global_position
	SaveManager.last_checkpoint_pos = checkpoint_pos

	var trimmed_name: String = checkpoint_name.strip_edges()
	var label: String = tr(trimmed_name) if not trimmed_name.is_empty() else tr("Checkpoint")
	var queued: bool = SaveManager.autosave(label, false, notify_hud)
	if queued and trigger_once:
		_has_triggered = true


## Returns true when [param player_node] is alive and meets [member minimum_health].
func _is_player_eligible_for_autosave(player_node: Node3D) -> bool:
	if not is_instance_valid(player_node):
		return false

	if "is_dead" in player_node and bool(player_node.get(&"is_dead")):
		return false

	var health_comp: HealthComponent = _resolve_health_component(player_node)
	if is_instance_valid(health_comp):
		return health_comp.current_health > 0 and health_comp.current_health >= minimum_health

	if "current_health" in player_node:
		var hp: int = int(player_node.get(&"current_health"))
		return hp > 0 and hp >= minimum_health

	if "health" in player_node:
		var hp_alt: int = int(player_node.get(&"health"))
		return hp_alt > 0 and hp_alt >= minimum_health

	return true


## Resolves a [HealthComponent] from [param player_node] via property or child lookup.
func _resolve_health_component(player_node: Node3D) -> HealthComponent:
	if "health_component" in player_node:
		var raw_hc: Variant = player_node.get(&"health_component")
		if raw_hc is HealthComponent and is_instance_valid(raw_hc):
			return raw_hc as HealthComponent
	var found: Node = NodeQuery.find_first_child_of_type(player_node, HealthComponent)
	if found is HealthComponent and is_instance_valid(found):
		return found as HealthComponent
	return null
