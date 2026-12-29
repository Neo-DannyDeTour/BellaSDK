## A collectible item that permanently expands the player's maximum health pool.
##
## Animates a visual heartbeat effect when looked at and dynamically binds to the global
## interact keymapping to display a contextual prompt label.
class_name HealthUpgrade
extends StaticBody3D

## The total amount of maximum health capacity granted to the player upon collection.
@export var health_bonus: int = 25

## The [Node3D] node representing the visual jar or health item in the world.
@export var heart_visual: Node3D

## The [InteractComponent] responsible for detecting player interaction and focus events.
@export var interact_component: Node

## The 3D text label that displays the interaction prompt to the player.
@export var prompt_label: Label3D

## Enables the legacy floating 3D prompt label instead of relying solely on the unified HUD prompt.
@export var use_legacy_3d_prompt: bool = false

## The active [Tween] responsible for managing the heartbeat scaling animation.
var _beat_tween: Tween


## Disables the prompt label and connects all required signals from the [member interact_component].
func _ready() -> void:
	#print("HealthUpgrade: _ready() - Initializing upgrade.")

	if is_instance_valid(prompt_label):
		prompt_label.hide()

	if is_instance_valid(interact_component):
		var typed_interact: InteractComponent = interact_component as InteractComponent
		if is_instance_valid(typed_interact):
			if not typed_interact.focused.is_connected(_on_focused):
				typed_interact.focused.connect(_on_focused)
			if not typed_interact.unfocused.is_connected(_on_unfocused):
				typed_interact.unfocused.connect(_on_unfocused)
			if not typed_interact.interacted.is_connected(_on_interacted):
				typed_interact.interacted.connect(_on_interacted)
	else:
		print("HealthUpgrade: _ready() - Missing InteractComponent reference!")


## Returns the localized HUD interaction prompt for this health upgrade.
func get_interaction_prompt() -> String:
	return tr("Health Upgrade")


## Redirects parent-level interaction calls directly to the assigned [member interact_component].
## [param character]: The player character initiating the interaction.
func interact_with(character: CharacterBody3D) -> void:
	print("HealthUpgrade: interact_with() - Called on root. Passing to component...")
	if is_instance_valid(interact_component) and interact_component.has_method("interact_with"):
		interact_component.call("interact_with", character)


## Parses the global input map to display the exact key bound to the "interact" action.
func _update_label_text() -> void:
	print("HealthUpgrade: _update_label_text() - Fetching dynamic interact key.")
	if not is_instance_valid(prompt_label):
		return

	var key_name: String = InputHelper.get_action_key_label(&"interact")
	prompt_label.text = "Press [%s] to Interact" % [key_name]


## Initiates the looping heartbeat scaling animation when the player's crosshair hovers the mesh.
func _on_focused() -> void:
	print(
		"HealthUpgrade: _on_focused() - Player focused. ",
		"Starting beat animation and showing label."
	)

	if use_legacy_3d_prompt and is_instance_valid(prompt_label):
		_update_label_text()
		prompt_label.show()
	elif is_instance_valid(prompt_label):
		prompt_label.hide()

	if not is_instance_valid(heart_visual):
		return

	_beat_tween = Utilities.reset_tween(self, _beat_tween)
	if _beat_tween == null:
		return

	_beat_tween.set_loops()
	_beat_tween.tween_property(heart_visual, "scale", Vector3(1.12, 1.12, 1.12), 0.22).set_trans(
		Tween.TRANS_SINE
	)
	_beat_tween.tween_property(heart_visual, "scale", Vector3(1.0, 1.0, 1.0), 0.22).set_trans(
		Tween.TRANS_SINE
	)
	_beat_tween.tween_interval(0.5)


## Cancels the heartbeat animation and restores the base mesh scale when the player looks away.
func _on_unfocused() -> void:
	print(
		"HealthUpgrade: _on_unfocused() - Player unfocused. ",
		"Stopping beat animation and hiding label."
	)

	if is_instance_valid(prompt_label):
		prompt_label.hide()

	# Safely kill the tween to prevent errors
	if is_instance_valid(_beat_tween):
		_beat_tween.kill()
		_beat_tween = null

	# Reset the heart visual back to its default state
	if is_instance_valid(heart_visual):
		heart_visual.scale = Vector3(1.0, 1.0, 1.0)


## Verifies the interacting player has a valid health component and applies the upgrade.
## [param character]: The player character node.
func _on_interacted(character: CharacterBody3D) -> void:
	print("HealthUpgrade: _on_interacted() - Signal received. Searching for HealthComp...")

	var health_comp: Node = null
	if "health_component" in character:
		var raw_comp: Variant = character.get("health_component")
		if raw_comp is Node:
			health_comp = raw_comp
	if not is_instance_valid(health_comp):
		health_comp = NodeQuery.find_first_child_of_type(character, HealthComponent)

	if is_instance_valid(health_comp) and health_comp.has_method("increase_max_health"):
		print("HealthUpgrade: _on_interacted() - Success! Granting ", health_bonus, " max hp.")
		health_comp.call("increase_max_health", health_bonus)
		queue_free()
	else:
		print(
			"HealthUpgrade: _on_interacted() - ERROR: No HealthComponent found on ", character.name
		)
